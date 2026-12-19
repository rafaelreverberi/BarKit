import AppKit
import SwiftUI

struct SettingsView: View {
    enum Page: String, CaseIterable, Identifiable {
        case menu, general, keyboard, diagnostics
        var id: Self { self }
        var title: String {
            switch self {
            case .menu: tr("Menu Bar", "Menüleiste")
            case .general: tr("General", "Allgemein")
            case .keyboard: tr("Keyboard", "Tastatur")
            case .diagnostics: tr("Diagnostics", "Diagnose")
            }
        }
        var symbol: String {
            switch self {
            case .menu: "menubar.rectangle"
            case .general: "gearshape"
            case .keyboard: "keyboard"
            case .diagnostics: "stethoscope"
            }
        }
    }

    let controller: AppController
    private var page: Page { controller.settingsPage }
    @State private var appSearch = ""
    @State private var appIcons: [URL: NSImage] = [:]
    @FocusState private var searchFocused: Bool
    @State private var recording: ShortcutAction?
    @State private var eventMonitor: Any?
    @State private var confirmingReset = false
    @State private var confirmingSwitchRestore = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var engine: MenuBarEngine { controller.engine }
    private var prefs: Preferences { engine.configuration.preferences }
    private var session: SessionState { engine.configuration.session }

    var body: some View {
        ZStack {
            // Keep the grouped form mounted so switching back reuses its layout and scroll position.
            menuPage
                .opacity(page == .menu ? 1 : 0)
                .allowsHitTesting(page == .menu)
                .accessibilityHidden(page != .menu)

            Group {
                switch page {
                case .menu: EmptyView()
                case .general: generalPage
                case .keyboard: keyboardPage
                case .diagnostics: diagnosticsPage
                }
            }
            .id(page)
            .transition(.opacity)
        }
        .frame(maxWidth: 690, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .animation(prefs.animations && !reduceMotion ? .easeInOut(duration: 0.18) : nil, value: page)
        .task(id: Set(engine.apps.map(\.url))) {
            let urls = Set(engine.apps.map(\.url))
            appIcons = appIcons.filter { urls.contains($0.key) }
            let missing = urls.subtracting(appIcons.keys)
            guard !missing.isEmpty else { return }
            let images = await Task.detached(priority: .utility) {
                Dictionary(uniqueKeysWithValues: missing.map {
                    ($0, NSWorkspace.shared.icon(forFile: $0.path))
                })
            }.value
            guard !Task.isCancelled else { return }
            appIcons.merge(images) { _, image in image }
        }
        .task(id: page) {
            guard page == .menu else { return }
            // Let the tab render before its first status refresh.
            do { try await Task.sleep(for: .milliseconds(250)) }
            catch { return }
            while !Task.isCancelled {
                if controller.isSettingsWindowVisible && controller.tourPage == nil { engine.refreshSystemStatus() }
                do { try await Task.sleep(for: .seconds(2), tolerance: .milliseconds(250)) }
                catch { return }
            }
        }
        .onChange(of: page) { _, selected in
            if selected != .menu { searchFocused = false }
            cancelRecording()
        }
        .onChange(of: controller.tourPage) { _, _ in cancelRecording() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in cancelRecording() }
        .onDisappear { cancelRecording() }
    }

    private var menuPage: some View {
        let visibleApps = self.visibleApps
        let unavailableRules = self.unavailableRules
        return Form {
            if !engine.trusted {
                Section {
                    HStack(spacing: 14) {
                        Image(systemName: "folder.badge.gearshape")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr("Set Up Folder Access", "Ordnerzugriff einrichten")).font(.headline)
                            Text(tr("Grant access to the Control Center folder so BarKit can manage your app switches.", "Gib den Control-Center-Ordner frei, damit BarKit die App-Schalter verwalten kann."))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Button(tr("Set Up…", "Einrichten …"), action: controller.showAccessGuide)
                            .buttonStyle(.glassProminent)
                            .fixedSize()
                    }
                    .padding(.vertical, 5)
                }
            }

            Section(tr("Visibility", "Sichtbarkeit")) {
                HStack {
                    Image(systemName: session.suspended ? "pause.circle" : (session.revealed ? "eye" : "eye.slash"))
                        .font(.title2)
                        .frame(width: 32)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.suspended ? tr("Management paused", "Verwaltung pausiert") : (session.revealed ? tr("Hideable apps allowed", "Ausblendbare Apps zugelassen") : tr("Hideable apps hidden", "Ausblendbare Apps deaktiviert")))
                            .font(.headline)
                        Text(engine.hint).font(.callout).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    if engine.busy { ProgressView().controlSize(.small).accessibilityLabel(tr("Loading", "Lädt")) }
                    Button(session.suspended ? tr("Resume", "Fortsetzen") : (session.revealed ? tr("Hide", "Ausblenden") : tr("Show", "Einblenden"))) {
                        if session.suspended { engine.resume() } else { engine.toggle() }
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(!engine.trusted || !engine.storageReady || prefs.items.isEmpty)
                }
                if !prefs.items.isEmpty { preview }
            }

            Section {
                if engine.apps.isEmpty {
                    Text(engine.trusted
                         ? tr("Menu bar apps that macOS can identify appear here.", "Hier erscheinen die Menüleisten-Apps, die macOS eindeutig zuordnen kann.")
                         : tr("BarKit loads the app list from macOS after you grant folder access.", "Nach der Ordnerfreigabe lädt BarKit die App-Liste von macOS."))
                        .foregroundStyle(.secondary)
                }
                if !engine.apps.isEmpty && visibleApps.isEmpty && unavailableRules.isEmpty {
                    Text(tr("No matching apps.", "Keine passende App gefunden.")).foregroundStyle(.secondary)
                }
                ForEach(visibleApps) { item in
                    appRow(item)
                }
                ForEach(unavailableRules) { item in
                    HStack {
                        Label(item.name, systemImage: "app.dashed")
                        Spacer()
                        Text(tr("App or switch unavailable", "App oder Schalter nicht verfügbar")).foregroundStyle(.secondary)
                        Button(tr("Remove Rule", "Regel entfernen")) { engine.stopManaging(item.id) }
                    }
                }
            } header: {
                HStack {
                    Text(tr("Manageable Menu Bar Apps", "Apps mit Menüleistensteuerung"))
                    Spacer()
                    if !engine.apps.isEmpty {
                        TextField(tr("Search Apps", "Apps suchen"), text: $appSearch, prompt: Text(tr("Search Apps", "Apps suchen")))
                            .focused($searchFocused)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 144)
                            .accessibilityLabel(tr("Search menu bar apps", "Menüleisten-Apps suchen"))
                    }
                    Button(tr("Reload App List", "Liste laden"), systemImage: "arrow.clockwise") { engine.refresh() }
                        .labelStyle(.iconOnly)
                        .help(tr("Reload App List", "Liste laden"))
                        .disabled(!engine.trusted || engine.busy)
                }
            } footer: {
                Text(engine.systemStatusCurrent || engine.apps.isEmpty
                     ? tr("The status reflects the macOS switch. A BarKit rule applies to all icons from the same app.", "Der Status zeigt den macOS-Schalter. Eine BarKit-Regel gilt für alle Symbole derselben App.")
                     : tr("The list shows the last known values. Check folder access and reload the list.", "Die Liste zeigt die zuletzt gelesenen Werte. Prüfe den Zugriff und lade die Liste erneut."))
            }

            Section {
                Button(tr("Restore Default Visibility…", "Standardanordnung wiederherstellen…")) { confirmingReset = true }
                    .disabled(prefs.items.isEmpty && engine.configuration.journal.isEmpty)
            } footer: {
                Text(tr("Restores the visibility switches changed by BarKit and removes its rules. macOS stores the icon order.", "Setzt die von BarKit geänderten Sichtbarkeitsschalter zurück und entfernt die Regeln. Die Reihenfolge wird von macOS gespeichert."))
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(tr("Reset BarKit rules?", "BarKit-Regeln zurücksetzen?"), isPresented: $confirmingReset, titleVisibility: .visible) {
            Button(tr("Reset Rules", "Regeln zurücksetzen"), role: .destructive) { engine.recover(reset: true) }
        } message: {
            Text(tr("BarKit restores the previously saved macOS switches.", "BarKit stellt die zuvor gesicherten macOS-Schalter wieder her."))
        }
    }

    private func matchesAppSearch(_ name: String) -> Bool {
        let query = appSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty || name.localizedStandardContains(query)
    }

    private var visibleApps: [MenuBarApp] {
        engine.apps
            .filter { matchesAppSearch($0.name) }
            .sorted(using: KeyPathComparator(\.name, comparator: .localizedStandard))
    }

    private var unavailableRules: [ManagedItem] {
        let available = Set(engine.apps.map(\.id))
        return prefs.items.filter { !available.contains($0.id) && matchesAppSearch($0.name) }
    }

    private var preview: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) { previewGroups }
            VStack(alignment: .leading, spacing: 10) { previewGroups }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Rule preview", "Vorschau der Regeln"))
    }

    @ViewBuilder private var previewGroups: some View {
        ForEach(Visibility.allCases) { category in
            let items = prefs.items.filter { $0.visibility == category }
            VStack(alignment: .leading, spacing: 7) {
                Text(category.title).font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    if items.isEmpty {
                        Text("–").foregroundStyle(.tertiary)
                    }
                    ForEach(items.prefix(4)) { item in
                        if let matched = engine.apps.first(where: { $0.id == item.id }) {
                            icon(matched.url, size: 20).help(item.name).accessibilityLabel(item.name)
                        } else {
                            Image(systemName: "app.dashed").help(item.name).accessibilityLabel(item.name)
                        }
                    }
                    if items.count > 4 { Text("+\(items.count - 4)").font(.caption.monospacedDigit()) }
                }
                .opacity(category.allowsDisplay(revealed: session.revealed) || session.suspended ? 1 : 0.45)
            }
            .frame(minWidth: 108, alignment: .leading)
        }
    }

    private func appRow(_ item: MenuBarApp) -> some View {
        let rule = prefs.items.first { $0.id == item.id }?.visibility
        let category = rule ?? (item.allowed ? .always : .hidden)
        let status = item.allowed ? tr("Enabled", "Aktiviert") : tr("Disabled", "Deaktiviert")
        let systemStatus = engine.systemStatusCurrent ? status : tr("\(status), last known", "\(status), zuletzt gelesen")
        return HStack {
            icon(item.url, size: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                Label("macOS: \(systemStatus)", systemImage: item.allowed ? "checkmark.circle" : "minus.circle")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
            Spacer()
            Menu {
                if rule != nil {
                    Button(tr("Remove BarKit Rule", "BarKit-Regel entfernen")) { engine.stopManaging(item.id) }
                    Divider()
                }
                ForEach(Visibility.allCases) { visibility in
                    Button {
                        engine.setRule(visibility, for: item)
                    } label: {
                        if visibility == rule { Label(visibility.title, systemImage: "checkmark") }
                        else { Text(visibility.title) }
                    }
                }
            } label: {
                Text(category.title)
                    .frame(minWidth: 136, alignment: .trailing)
            }
            .fixedSize()
            .disabled(!engine.trusted || !engine.storageReady)
            .accessibilityLabel(tr("Visibility for \(item.name)", "Sichtbarkeit für \(item.name)"))
            .accessibilityValue("\(category.title), macOS: \(systemStatus)")
        }
        .padding(.vertical, 2)
    }

    private func icon(_ url: URL, size: CGFloat) -> some View {
        Group {
            if let image = appIcons[url] {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "app").foregroundStyle(.tertiary)
            }
        }
        .frame(width: size, height: size)
    }

    private var generalPage: some View {
        Form {
            Section(tr("Language", "Sprache")) {
                Picker(tr("App language", "App-Sprache"), selection: Binding(
                    get: { controller.language }, set: controller.setLanguage
                )) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
            }
            Section(tr("Startup", "Start")) {
                Toggle(tr("Start in the background at login", "Beim Anmelden im Hintergrund starten"), isOn: Binding(
                    get: { controller.loginEnabled },
                    set: controller.setLogin))
                Toggle(tr("Restore visibility after restarting", "Sichtbarkeitszustand nach Neustart wiederherstellen"), isOn: binding(\.resumeVisibility))
            }
            Section {
                Picker(tr("BarKit in the menu bar", "BarKit in der Menüleiste"), selection: Binding(
                    get: { prefs.menuItemStyle },
                    set: { style in engine.updatePreferences { $0.menuItemStyle = style } }
                )) {
                    ForEach(MenuItemStyle.allCases) { style in Text(style.title).tag(style) }
                }
            } header: {
                Text(tr("Menu Bar", "Menüleiste"))
            } footer: {
                Text(tr("Click to show or hide apps. Right-click to open the BarKit menu. The invisible click area keeps its place and remains clickable.", "Linksklick blendet die ausblendbaren Apps ein oder aus. Rechtsklick öffnet das BarKit-Menü. Die unsichtbare Fläche behält ihren Platz und bleibt anklickbar."))
            }
            Section(tr("Appearance", "Darstellung")) {
                Toggle(tr("Show Dock icon", "Dock-Symbol anzeigen"), isOn: binding(\.showDock))
                Toggle(tr("Enable animations in BarKit", "Animationen in BarKit aktivieren"), isOn: binding(\.animations))
            }
            Section {
                Picker(tr("Automatically hide", "Automatisch ausblenden"), selection: binding(\.autoHideMode)) {
                    ForEach(AutoHideMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                if prefs.autoHideMode == .timer {
                    Stepper(tr("After \(prefs.delay) seconds", "Nach \(prefs.delay) Sekunden"), value: binding(\.delay), in: 3...120)
                }
            } header: {
                Text(tr("Hideable Apps", "Ausblendbare Apps"))
            } footer: {
                Text(tr("Smart hides icons when you switch windows. The menu bar and its menus remain usable. Timer hides icons after the selected delay.", "Smart blendet beim Wechsel zu einem anderen Fenster aus. Die Menüleiste und ihre Menüs bleiben bedienbar. Timer blendet nach der eingestellten Zeit aus."))
            }
            Section {
                Toggle(tr("Check for updates automatically", "Automatisch nach Updates suchen"), isOn: Binding(
                    get: { controller.updater.autoCheck },
                    set: { controller.updater.autoCheck = $0 }))
                Toggle(tr("Install updates automatically", "Updates automatisch installieren"), isOn: Binding(
                    get: { controller.updater.autoInstall },
                    set: { controller.updater.autoInstall = $0 }))
                    .disabled(!controller.updater.autoCheck)
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("BarKit \(controller.updater.currentVersion.description)")
                        Text(controller.updater.statusText)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button(tr("Check for Updates…", "Nach Updates suchen …")) { controller.updater.checkManually() }
                        .disabled(controller.updater.isWorking)
                }
            } header: {
                Text(tr("Updates", "Updates"))
            } footer: {
                Text(tr("BarKit checks GitHub Releases in the background. New versions are verified, shown with their release notes and installed when you confirm or quit BarKit.", "BarKit sucht im Hintergrund auf GitHub Releases nach Updates. Neue Versionen werden geprüft, mit ihren Versionshinweisen angezeigt und installiert, wenn du bestätigst oder BarKit beendest."))
            }
        }.formStyle(.grouped)
    }

    private var keyboardPage: some View {
        Form {
            Section {
                ForEach(ShortcutAction.configurable) { action in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(action.title)
                            Spacer()
                            Button(recording == action ? tr("Press a Key…", "Taste drücken …") : (prefs.shortcuts[action] ?? action.standard).title) {
                                record(action)
                            }
                            .font(.body.monospacedDigit())
                            .accessibilityLabel(tr("Shortcut for \(action.title)", "Tastenkombination für \(action.title)"))
                            .accessibilityValue((prefs.shortcuts[action] ?? action.standard).title)
                        }
                        if let failure = controller.hotkeys.failures[action] {
                            Label(failure, systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(.orange)
                        }
                    }
                }
                LabeledContent(ShortcutAction.quit.title, value: ShortcutAction.quit.standard.title)

            } header: {
                Text(tr("Keyboard Shortcuts", "Globale Tastenkombinationen"))
            } footer: {
                Text(tr("Choose a combination with Control, Option or Command. Press Escape to cancel recording.", "Wähle eine Kombination mit ⌃, ⌥ oder ⌘. Escape bricht die Aufnahme ab."))
            }
            Section {
                Button(tr("Restore Default Shortcut", "Standardbelegung wiederherstellen")) {
                    cancelRecording()
                    engine.updatePreferences { $0.shortcuts = Preferences().shortcuts }
                    controller.updateShortcuts()
                }
                Button(tr("Check Shortcut Again", "Belegung erneut prüfen"), action: controller.updateShortcuts)
                Text(engine.hint).font(.callout).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }

    private var diagnosticsPage: some View {
        Form {
            Section {
                LabeledContent(tr("Status", "Status"), value: engine.trusted ? tr("Granted", "Freigegeben") : tr("Permission required", "Freigabe erforderlich"))
                HStack {
                    Button(tr("Set Up Folder Access…", "Ordnerzugriff einrichten …"), action: controller.showAccessGuide)
                    Button(tr("Check Folder Access", "Ordnerzugriff prüfen"), action: controller.checkAccess)
                }
            } header: {
                Text(tr("Folder Access", "Ordnerzugriff"))
            } footer: {
                Text(tr("BarKit needs access to the Control Center Preferences folder to manage the visibility of your menu bar apps.", "BarKit braucht Zugriff auf den Ordner «Preferences» von Control Center, um die Sichtbarkeit deiner Menüleisten-Apps zu verwalten."))
            }
            Section {
                Text(tr("If an icon does not match its rule, reload the macOS menu bar. BarKit briefly rebuilds it and applies your saved switches again.", "Wenn ein Symbol nicht zu seiner Regel passt, lade die macOS-Menüleiste neu. BarKit baut sie kurz neu auf und wendet deine gespeicherten Schalter erneut an."))
                    .foregroundStyle(.secondary)
                Button(tr("Reload Menu Bar", "Menüleiste neu laden"), action: engine.reloadMenuBar)
                    .disabled(engine.busy)
            } header: {
                Text(tr("Menu Bar Problem Solving", "Hilfe bei Menüleistenproblemen"))
            }
            Section {
                Text(engine.configuration.journal.isEmpty
                     ? tr("BarKit has not changed any macOS switches that need to be restored.", "BarKit hat keine macOS-Schalter geändert, die zurückgesetzt werden müssen.")
                     : tr("BarKit can restore the macOS switches it changed. Do this before you remove BarKit from your Mac.", "BarKit kann die geänderten macOS-Schalter zurücksetzen. Tu dies, bevor du BarKit von deinem Mac entfernst."))
                    .foregroundStyle(.secondary)
                Button(tr("Restore Switches…", "Schalter zurücksetzen …")) { confirmingSwitchRestore = true }
                    .disabled(engine.configuration.journal.isEmpty || engine.busy)
            } header: {
                Text(tr("Before Uninstalling", "Vor der Deinstallation"))
            }
            Section(tr("About", "Über BarKit")) {
                LabeledContent(tr("Version", "Version"), value: appVersionText)
                LabeledContent("macOS", value: macOSVersionText)
                Button(tr("Check for Updates…", "Nach Updates suchen …")) { controller.updater.checkManually() }
                    .disabled(controller.updater.isWorking)
                Button(tr("Report a Problem…", "Fehler melden …")) { reportIssue() }
                    .help(tr("Opens a GitHub issue with your version and macOS version filled in. You only need to describe what happened.", "Öffnet ein GitHub-Issue mit deiner Version und macOS-Version. Du musst nur beschreiben, was passiert ist."))
            }
            Section(tr("Introduction", "Einführung")) {
                Button(tr("Show Introduction Again…", "Einführung erneut anzeigen …"), systemImage: "arrow.counterclockwise",
                       action: controller.showTour)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(tr("Restore changed switches?", "Geänderte Schalter zurücksetzen?"), isPresented: $confirmingSwitchRestore, titleVisibility: .visible) {
            Button(tr("Restore Switches", "Schalter zurücksetzen"), role: .destructive) { engine.recover() }
        } message: {
            Text(tr("BarKit restores the macOS switches changed by BarKit and pauses its rules. You can remove BarKit afterwards.", "BarKit stellt die geänderten macOS-Schalter wieder her und pausiert die Regeln. Danach kannst du BarKit entfernen."))
        }
    }

    private var appVersionText: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }

    private var macOSVersionText: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    private var macArchitectureText: String {
        #if arch(arm64)
        return "Apple Silicon"
        #else
        return "Intel"
        #endif
    }

    private func reportIssue() {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        guard let url = IssueReport.url(
            version: short, build: build, macOS: macOSVersionText,
            architecture: macArchitectureText, language: controller.language
        ) else { return }
        NSWorkspace.shared.open(url)
    }

    private func binding<Value>(_ path: WritableKeyPath<Preferences, Value>) -> Binding<Value> {
        Binding(get: { prefs[keyPath: path] }, set: { newValue in engine.updatePreferences { $0[keyPath: path] = newValue } })
    }

    private func record(_ action: ShortcutAction) {
        cancelRecording()
        recording = action
        controller.hotkeys.beginRecording()
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { cancelRecording(); return nil }
            if let shortcut = HotkeyManager.shortcut(for: event) {
                removeMonitor()
                controller.setShortcut(shortcut, action: action)
            }
            return nil
        }
    }

    private func removeMonitor() {
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        recording = nil
    }

    private func cancelRecording() {
        guard recording != nil else { return }
        removeMonitor()
        controller.hotkeys.endRecording(prefs.shortcuts)
    }
}
