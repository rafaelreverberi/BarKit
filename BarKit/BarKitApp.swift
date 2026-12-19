import AppKit
import Carbon
import Observation
import SwiftUI

@main
@MainActor
struct BarKitApp {
    static func main() {
        let environment = ProcessInfo.processInfo.environment
        if environment["BARKIT_TEST_HOST"] == "1" || environment["XCTestConfigurationFilePath"] != nil {
            NSApplication.shared.run()
            return
        }

        let background = ProcessInfo.processInfo.arguments.contains("--background")
        let lockURL = FileManager.default.temporaryDirectory.appendingPathComponent("dev.privora.BarKit.instance")
        let lock = open(lockURL.path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        guard lock >= 0 else {
            NSLog("BarKit could not open its instance lock: %d", errno)
            return
        }
        defer { close(lock) }
        if flock(lock, LOCK_EX | LOCK_NB) != 0 {
            if !background && errno == EWOULDBLOCK {
                DistributedNotificationCenter.default().postNotificationName(
                    AppController.reopenNotification, object: nil, userInfo: nil, deliverImmediately: true
                )
            }
            return
        }

        // Earlier builds have no lock. Reopen an already running older copy
        // through Launch Services while users transition to this version.
        let current = NSRunningApplication.current
        if let bundleID = Bundle.main.bundleIdentifier,
           let existing = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first(where: {
               $0.processIdentifier != getpid() && $0.isFinishedLaunching && !$0.isTerminated &&
                   ($0.launchDate ?? .distantPast) < (current.launchDate ?? .now)
           }) {
            if !background, let url = existing.bundleURL {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
                process.arguments = [url.path]
                try? process.run()
            }
            return
        }
        let app = NSApplication.shared
        let delegate = AppController()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor @Observable
final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let reopenNotification = Notification.Name("dev.privora.BarKit.reopen")
    let engine: MenuBarEngine
    let updater: AppUpdater
    private let backend: DirectMenuBarBackend
    private let loginItem: LoginItemManager
    private let menuBarConnection = MenuBarConnection()
    private let smartHideMonitor = SmartAutoHideMonitor()
    let hotkeys = HotkeyManager()
    private static let completedTourKey = "BarKit.HasCompletedIntroduction"
    private(set) var language = AppLanguage.current
    private(set) var tourPage: OnboardingPage? {
        didSet { windowController?.window?.toolbar?.isVisible = tourPage == nil }
    }
    var settingsPage: SettingsView.Page = .menu {
        didSet { settingsToolbar?.syncSelection() }
    }
    private(set) var previewRevealed = true
    private(set) var testedPreview = false
    @ObservationIgnored private var settingsToolbar: SettingsToolbar?
    private(set) var accessError: String?
    private(set) var loginEnabled = false
    @ObservationIgnored private var windowController: NSWindowController?
    @ObservationIgnored private var updateWindowController: UpdateWindowController?
    @ObservationIgnored private var statusItem: NSStatusItem?
    @ObservationIgnored private var workspaceObservation: NSKeyValueObservation?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var terminationPending = false
    @ObservationIgnored private var backgroundLaunch = false

    override init() {
        let backend = DirectMenuBarBackend()
        let loginItem = LoginItemManager()
        self.backend = backend
        self.loginItem = loginItem
        self.loginEnabled = loginItem.isEnabled
        self.engine = MenuBarEngine(backend: backend, store: .applicationStore)
        self.updater = AppUpdater()
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(reopenFromOtherInstance), name: Self.reopenNotification,
            object: nil, suspensionBehavior: .deliverImmediately
        )
        updater.onPresentWindow = { [weak self] in self?.showUpdateWindow() }
        updater.onRequestTermination = { NSApp.terminate(nil) }
        updater.onLanguageChange = { [weak self] in self?.updateWindowController?.refreshLanguage() }
        if !UserDefaults.standard.bool(forKey: Self.completedTourKey) {
            tourPage = .welcome
        }
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        backgroundLaunch = Self.isLoginEvent || ProcessInfo.processInfo.arguments.contains("--background")
    }

    private static var isLoginEvent: Bool {
        NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        backgroundLaunch = backgroundLaunch || Self.isLoginEvent
        installMenu()
        engine.onPreferencesChange = { [weak self] in self?.syncAppearance() }
        engine.onVisibilityChange = { [weak self] in self?.updateStatusButton() }
        engine.syncLiveMenuBar = { [menuBarConnection] force in
            try await menuBarConnection.synchronize(force: force)
        }
        engine.onSmartHideChange = { [weak self] active in
            if active { self?.smartHideMonitor.start() } else { self?.smartHideMonitor.stop() }
        }
        smartHideMonitor.onLeave = { [weak engine] in engine?.hideAfterMenuFocusLeaves() }
        hotkeys.action = { [weak self] action in
            guard let self else { return }
            switch action {
            case .toggle:
                if self.isPracticingShortcut { self.togglePreview() }
                else { self.toggleVisibility() }
            case .settings, .recover, .quit: break
            }
        }
        updateShortcuts()
        syncAppearance()
        installObservers()
        engine.start()
        updater.start()
        reconcileLoginItem()
        if !backgroundLaunch { showSettings() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        loginEnabled = loginItem.isEnabled
        engine.updateAuthorization()
    }

    @objc private func reopenFromOtherInstance(_ notification: Notification) {
        showSettings()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !terminationPending else { return .terminateLater }
        terminationPending = true
        Task {
            await engine.prepareToQuit()
            do {
                try updater.launchInstallerIfNeeded()
                sender.reply(toApplicationShouldTerminate: true)
            } catch {
                terminationPending = false
                sender.reply(toApplicationShouldTerminate: false)
                showUpdateWindow()
            }
        }
        return .terminateLater
    }

    var isSettingsWindowVisible: Bool {
        guard let window = windowController?.window else { return false }
        return window.isVisible && !window.isMiniaturized && !NSApp.isHidden
    }

    @objc func showSettings() {
        if backgroundLaunch {
            backgroundLaunch = false
            syncAppearance()
        }
        if windowController == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false
            )
            window.title = "BarKit"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.isMovableByWindowBackground = true
            window.setFrameAutosaveName("BarKit.Settings")
            window.minSize = NSSize(width: 710, height: 515)
            window.isReleasedWhenClosed = false
            window.toolbarStyle = .unified
            let settingsToolbar = SettingsToolbar(controller: self)
            window.toolbar = settingsToolbar.makeToolbar()
            window.toolbar?.isVisible = tourPage == nil
            self.settingsToolbar = settingsToolbar
            window.contentViewController = NSHostingController(rootView: BarKitWindowView(controller: self))
            if !window.setFrameUsingName("BarKit.Settings") { window.center() }
            windowController = NSWindowController(window: window)
        }
        NSApp.activate()
        windowController?.showWindow(nil)
        windowController?.window?.makeKeyAndOrderFront(nil)
        engine.updateAuthorization()
        if engine.trusted && engine.apps.isEmpty && !engine.busy {
            engine.refresh()
        }
    }

    func showUpdateWindow() {
        if updateWindowController == nil {
            updateWindowController = UpdateWindowController(updater: updater)
        }
        updateWindowController?.present()
    }

    @objc private func checkForUpdatesFromMenu() {
        updater.checkManually()
    }

    @objc func showTour() {
        resetPreview()
        accessError = nil
        tourPage = .welcome
        showSettings()
    }

    @objc func showAccessGuide() {
        resetPreview()
        accessError = nil
        tourPage = .access
        showSettings()
    }

    func setTourPage(_ page: OnboardingPage) {
        tourPage = page
    }

    var isPracticingShortcut: Bool {
        tourPage == .practice && windowController?.window?.isKeyWindow == true
    }

    func togglePreview() {
        previewRevealed.toggle()
        testedPreview = true
    }

    func resetPreview() {
        previewRevealed = true
        testedPreview = false
    }

    static func menuChevron(revealed: Bool) -> String {
        revealed ? "chevron.forward" : "chevron.backward"
    }

    func dismissTour(completed: Bool) {
        if completed { UserDefaults.standard.set(true, forKey: Self.completedTourKey) }
        tourPage = nil
        accessError = nil
    }

    @objc private func openSettingsFromMenu() {
        dismissTour(completed: false)
        showSettings()
    }

    func openAccessSettings() {
        accessError = nil
        do {
            try backend.choosePreferencesFolder()
            engine.updateAuthorization()
        } catch {
            accessError = error.localizedDescription
            engine.record(error)
        }
    }

    func checkAccess() {
        engine.updateAuthorization(report: true)
    }

    func updateShortcuts() {
        hotkeys.register(engine.configuration.preferences.shortcuts)
    }

    func setShortcut(_ shortcut: Shortcut, action: ShortcutAction) {
        let existing = engine.configuration.preferences.shortcuts
        if shortcut.conflicts(with: ShortcutAction.quit.standard) ||
            HotkeyManager.systemShortcuts().contains(where: { $0.conflicts(with: shortcut) }) {
            engine.record(AppText("The shortcut \(shortcut.title) is already in use.", "Die Kombination \(shortcut.title) ist bereits belegt."))
            hotkeys.endRecording(existing)
            return
        }
        var proposed = existing
        proposed[action] = shortcut
        hotkeys.endRecording(proposed)
        if let failure = hotkeys.failures[action] {
            engine.record(failure)
            hotkeys.endRecording(existing)
        } else {
            engine.updatePreferences { $0.shortcuts = proposed }
            hotkeys.endRecording(engine.configuration.preferences.shortcuts)
        }
    }

    func setLogin(_ enabled: Bool) {
        engine.updatePreferences { $0.launchAtLogin = enabled }
        do {
            if enabled { try loginItem.enable() } else { try loginItem.disable() }
            loginEnabled = loginItem.isEnabled
        } catch {
            loginEnabled = loginItem.isEnabled
            engine.record(error)
        }
    }

    /// Restores the login setting after an update and keeps the LaunchAgent path current.
    /// It also migrates a saved setting from the earlier system login-item API.
    private func reconcileLoginItem() {
        let preference = engine.configuration.preferences.launchAtLogin
        defer { loginEnabled = loginItem.isEnabled }
        do {
            if preference == false && loginItem.hasRegistration {
                try loginItem.disable()
            } else if preference == true || (preference == nil && loginItem.hasRegistration) {
                try loginItem.enable()
            }
        } catch {
            engine.record(error)
        }
    }

    @objc private func toggleVisibility() {
        guard backend.authorized else {
            showAccessGuide()
            return
        }
        engine.toggle()
    }

    @objc private func performVisibilityMenuAction() {
        guard backend.authorized else {
            showAccessGuide()
            return
        }
        let session = engine.configuration.session
        if session.suspended && session.revealed { engine.resume() }
        else { engine.toggle() }
    }

    @objc private func statusButtonClicked(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            let menu = makeQuickMenu(includeQuit: true)
            menu.delegate = self
            statusItem?.menu = menu
            sender.performClick(nil)
        } else {
            toggleVisibility()
        }
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        makeQuickMenu(includeQuit: false)
    }

    private func makeQuickMenu(includeQuit: Bool) -> NSMenu {
        let menu = NSMenu()
        let session = engine.configuration.session
        let isRevealed = session.revealed && !session.suspended
        menu.autoenablesItems = false
        let toggle = addMenuItem(isRevealed ? tr("Hide Icons", "Symbole ausblenden") : tr("Show Icons", "Symbole einblenden"),
                                 symbol: isRevealed ? "eye.slash" : "eye",
                                 action: #selector(performVisibilityMenuAction), to: menu)
        toggle.isEnabled = !engine.trusted ||
            (engine.storageReady && (session.suspended || !engine.configuration.preferences.items.isEmpty))
        addMenuItem(tr("Settings…", "Einstellungen …"), symbol: "gearshape", action: #selector(openSettingsFromMenu), to: menu)
        addMenuItem(tr("Check for Updates…", "Nach Updates suchen …"), symbol: "arrow.triangle.2.circlepath", action: #selector(checkForUpdatesFromMenu), to: menu)
        if includeQuit {
            menu.addItem(.separator())
            let quit = addMenuItem(tr("Quit BarKit", "BarKit beenden"), symbol: "power", action: #selector(NSApplication.terminate(_:)), to: menu)
            quit.target = NSApp
            quit.keyEquivalent = "q"
        }
        return menu
    }

    func setLanguage(_ language: AppLanguage) {
        guard self.language != language else { return }
        UserDefaults.standard.set(language.rawValue, forKey: AppLanguage.preferenceKey)
        self.language = language
        installMenu()
        updateStatusButton()
        if let window = windowController?.window {
            let toolbar = SettingsToolbar(controller: self)
            settingsToolbar = toolbar
            window.toolbar = toolbar.makeToolbar()
            window.toolbar?.isVisible = tourPage == nil
        }
        updater.onLanguageChange?()
        updateShortcuts()
    }

    @discardableResult
    private func addMenuItem(_ title: String, symbol: String, action: Selector, to menu: NSMenu) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.image?.isTemplate = true
        return item
    }

    func menuDidClose(_ menu: NSMenu) {
        if statusItem?.menu === menu { statusItem?.menu = nil }
    }

    private func syncAppearance() {
        let preferences = engine.configuration.preferences
        let policy: NSApplication.ActivationPolicy = preferences.showDock && !backgroundLaunch ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }

        switch preferences.menuItemStyle {
        case .off:
            if let item = statusItem {
                NSStatusBar.system.removeStatusItem(item)
                statusItem = nil
            }
        case .arrow, .invisible:
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                item.autosaveName = NSStatusItem.AutosaveName("BarKit.Menu")
                item.button?.target = self
                item.button?.action = #selector(statusButtonClicked(_:))
                item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
                statusItem = item
            }
            updateStatusButton()
        }
    }

    private func updateStatusButton() {
        guard let button = statusItem?.button else { return }
        let revealed = engine.configuration.session.revealed
        let symbol = Self.menuChevron(revealed: revealed)
        let command = revealed ? tr("Hide hideable icons", "Ausblendbare Symbole ausblenden") : tr("Show hideable icons", "Ausblendbare Symbole einblenden")
        if engine.configuration.preferences.menuItemStyle == .arrow {
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: command)?
                .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
            image?.isTemplate = true
            button.image = image
        } else {
            button.image = nil
        }
        button.title = ""
        button.setAccessibilityLabel("BarKit")
        button.setAccessibilityHelp(tr("Click to \(command.lowercased()). Right-click to open the BarKit menu.", "Linksklick: \(command). Rechtsklick: BarKit-Menü öffnen."))
        button.toolTip = tr("\(command) · Right-click to open the BarKit menu", "\(command) · Rechtsklick öffnet das BarKit-Menü")
    }

    private func installMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let menu = NSMenu(title: "BarKit")
        menu.addItem(withTitle: tr("Settings…", "Einstellungen …"), action: #selector(openSettingsFromMenu), keyEquivalent: ",").target = self
        menu.addItem(withTitle: tr("Check for Updates…", "Nach Updates suchen …"), action: #selector(checkForUpdatesFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: tr("Close Window", "Fenster schliessen"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: tr("Quit BarKit", "BarKit beenden"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.keyEquivalentModifierMask = .command
        appItem.submenu = menu
        NSApp.mainMenu = main
    }

    private func installObservers() {
        let workspace = NSWorkspace.shared
        workspaceObservation = workspace.observe(\.runningApplications, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.engine.scheduleEnvironmentRefresh() }
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            observers.append(workspace.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.engine.scheduleEnvironmentRefresh() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.engine.scheduleEnvironmentRefresh() }
            })
    }
}
