import AppKit
import Observation
import OSLog

@MainActor @Observable
final class MenuBarEngine {
    private(set) var configuration = Configuration()
    private(set) var apps: [MenuBarApp] = []
    private(set) var systemStatusCurrent = false
    private struct LogEntry {
        let date: Date
        let message: AppText
    }

    private var log: [LogEntry] = []
    var messages: [String] {
        log.map { entry in
            entry.date.formatted(.dateTime.hour().minute().second().locale(AppLanguage.current.locale))
                + "   " + entry.message.value
        }
    }
    private(set) var busy = false
    private(set) var trusted = false
    private(set) var storageReady = true
    private(set) var lastOperation: Double?
    var hint: String { status.value }
    private var status = AppText("Loading menu bar apps detected by macOS.", "Lade die von macOS erkannten Menüleisten-Apps.")
    var onPreferencesChange: (() -> Void)?
    var onVisibilityChange: (() -> Void)?
    var onSmartHideChange: ((Bool) -> Void)?
    var syncLiveMenuBar: ((Bool) async throws -> Bool)?
    private(set) var smartHideArmed = false

    @ObservationIgnored private let backend: any MenuBarBackend
    @ObservationIgnored private let store: ConfigurationStore
    @ObservationIgnored private let logger = Logger(subsystem: "dev.privora.BarKit", category: "Engine")
    @ObservationIgnored private var intents: [Intent] = []
    @ObservationIgnored private var draining = false
    @ObservationIgnored private var autoHideTask: Task<Void, Never>?
    @ObservationIgnored private var eventTask: Task<Void, Never>?
    @ObservationIgnored private var quitting = false
    @ObservationIgnored private var liveSyncPending = false

    private enum Intent {
        case scan
        case observe
        case reloadMenuBar
        case apply(only: String? = nil)
        case restore(only: String? = nil)
        case recoverInterruptedSession
        case resumeAfterRecovery(toggle: Bool)

        var isObservation: Bool {
            if case .observe = self { true } else { false }
        }
    }

    init(backend: any MenuBarBackend, store: ConfigurationStore) {
        self.backend = backend
        self.store = store
        trusted = backend.authorized
        do {
            let result = try store.load()
            configuration = result.configuration
            if result.recovered {
                record(AppText("The local backup was loaded.", "Die lokale Sicherung wurde geladen."))
            }
        } catch {
            storageReady = false
            record(error)
        }
    }

    func start() {
        guard storageReady else { return }
        let uncleanExit = configuration.session.cleanShutdown != true
        change { $0.session.cleanShutdown = false }
        if uncleanExit && !configuration.journal.isEmpty {
            enqueue(.recoverInterruptedSession)
        } else {
            resumeSavedVisibility()
        }
    }

    private func resumeSavedVisibility() {
        if configuration.preferences.resumeVisibility, !configuration.session.suspended,
           !configuration.preferences.items.isEmpty {
            enqueue(.apply())
        } else if !configuration.preferences.resumeVisibility {
            change { $0.session.suspended = true; $0.session.revealed = true }
        }
    }

    func refresh() { enqueue(.scan) }

    func reloadMenuBar() { enqueue(.reloadMenuBar) }

    func refreshSystemStatus() {
        guard !draining, trusted else { return }
        enqueue(.observe)
    }

    func updateAuthorization(report: Bool = false) {
        let wasTrusted = trusted
        trusted = backend.authorized
        if !trusted { systemStatusCurrent = false }
        if trusted && !wasTrusted {
            status = AppText("Access granted. Loading the app list.", "Zugriff erteilt. Die App-Liste wird geladen.")
            refresh()
        } else if report && !trusted {
            status = AppText("Folder access is required.", "Die Freigabe für den gewählten Zugriffsmodus fehlt noch.")
        }
    }

    func scheduleEnvironmentRefresh() {
        guard !quitting, configuration.preferences.items.isEmpty == false || apps.isEmpty == false else { return }
        eventTask?.cancel()
        eventTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard let self, !Task.isCancelled else { return }
            self.refreshSystemStatus()
        }
    }

    func setRule(_ visibility: Visibility, for app: MenuBarApp) {
        guard !quitting, change({ config in
            if let index = config.preferences.items.firstIndex(where: { $0.id == app.id }) {
                config.preferences.items[index].visibility = visibility
            } else {
                config.preferences.items.append(ManagedItem(id: app.id, name: app.name,
                    visibility: visibility, originalPositions: app.positions))
            }
        }) else { return }
        if visibility != .toggle && !configuration.preferences.items.contains(where: { $0.visibility == .toggle }) {
            stopAutoHide()
        }
        if !configuration.session.suspended { enqueue(.apply(only: app.id)) }
    }

    func stopManaging(_ id: String) {
        guard !quitting, change({ config in
            config.preferences.items.removeAll { $0.id == id }
        }) else { return }
        if !configuration.preferences.items.contains(where: { $0.visibility == .toggle }) { stopAutoHide() }
        if configuration.session.suspended {
            enqueue(.restore(only: id))
        } else {
            enqueue(.apply(only: id))
        }
    }

    func toggle() {
        guard !quitting else { return }
        guard !configuration.preferences.items.isEmpty else {
            status = AppText("Set a visibility rule for at least one app first.", "Wähle zuerst eine Sichtbarkeitsregel für mindestens eine App.")
            return
        }
        resumeOrToggle(toggle: true)
    }

    func resume() {
        guard !quitting else { return }
        resumeOrToggle(toggle: false)
    }

    private func resumeOrToggle(toggle: Bool) {
        if configuration.session.suspended && !configuration.journal.isEmpty {
            enqueue(.resumeAfterRecovery(toggle: toggle))
        } else {
            applyVisibility(toggle: toggle)
        }
    }

    private func applyVisibility(toggle: Bool) {
        guard change({
            if toggle { $0.session.revealed.toggle() }
            $0.session.suspended = false
        }) else { return }
        stopAutoHide()
        enqueue(.apply())
    }

    func recover(reset: Bool = false) {
        guard !quitting else { return }
        stopAutoHide()
        guard change({
            $0.session.suspended = true
            $0.session.revealed = true
            if reset { $0.preferences.items.removeAll() }
        }) else { return }
        enqueue(.restore())
    }

    func updatePreferences(_ edit: (inout Preferences) -> Void) {
        let before = configuration.preferences
        guard change({ edit(&$0.preferences) }) else { return }
        onPreferencesChange?()
        if before.autoHideMode != configuration.preferences.autoHideMode ||
            (configuration.preferences.autoHideMode == .timer && before.delay != configuration.preferences.delay) {
            scheduleAutoHide()
        }
    }

    func prepareToQuit() async {
        quitting = true
        stopAutoHide()
        eventTask?.cancel()
        while draining { try? await Task.sleep(for: .milliseconds(20)) }
        change { $0.session.cleanShutdown = true }
    }

    @discardableResult
    private func change(_ edit: (inout Configuration) -> Void) -> Bool {
        guard storageReady else { return false }
        var next = configuration
        edit(&next)
        if next == configuration { return true }
        do {
            try store.save(next)
            let visibilityChanged = next.session.revealed != configuration.session.revealed ||
                next.session.suspended != configuration.session.suspended
            configuration = next
            if visibilityChanged { onVisibilityChange?() }
            return true
        } catch {
            record(AppText("Could not save changes. \(error.localizedDescription)", "Speichern fehlgeschlagen. \(error.localizedDescription)"))
            return false
        }
    }

    func record(_ message: String) {
        record(AppText(message, message))
    }

    func record(_ error: any Error) {
        if let localized = error as? any AppLocalizedError {
            record(localized.message)
        } else {
            record(error.localizedDescription)
        }
    }

    func record(_ message: AppText) {
        status = message
        log.insert(LogEntry(date: .now, message: message), at: 0)
        if log.count > 60 { log.removeLast() }
        logger.notice("\(message.value, privacy: .private)")
    }

    func hideAfterMenuFocusLeaves() {
        guard smartHideArmed else { return }
        hideTemporarilyRevealedApps()
    }

    private func hideTemporarilyRevealedApps() {
        guard !quitting, configuration.session.revealed, !configuration.session.suspended,
              change({ $0.session.revealed = false }) else { return }
        stopAutoHide()
        enqueue(.apply())
    }

    private func setSmartHideArmed(_ armed: Bool) {
        guard smartHideArmed != armed else { return }
        smartHideArmed = armed
        onSmartHideChange?(armed)
    }

    private func stopAutoHide() {
        autoHideTask?.cancel()
        autoHideTask = nil
        setSmartHideArmed(false)
    }

    private var hasRevealedToggleApps: Bool {
        let toggleIDs = Set(configuration.preferences.items.filter { $0.visibility == .toggle }.map(\.id))
        return apps.contains { $0.allowed && toggleIDs.contains($0.id) }
    }

    private func scheduleAutoHide() {
        let prefs = configuration.preferences
        guard !quitting, configuration.session.revealed, !configuration.session.suspended,
              hasRevealedToggleApps else {
            stopAutoHide()
            return
        }
        autoHideTask?.cancel()
        autoHideTask = nil
        setSmartHideArmed(prefs.autoHideMode == .smart)
        guard prefs.autoHideMode == .timer else { return }
        autoHideTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(max(3, prefs.delay))) } catch { return }
            guard !Task.isCancelled else { return }
            self?.hideTemporarilyRevealedApps()
        }
    }

    private func enqueue(_ intent: Intent) {
        guard !quitting else { return }
        // Consecutive visibility requests collapse to the most recent desired state.
        if case .apply(nil) = intent, case .apply(nil) = intents.last { intents.removeLast() }
        intents.append(intent)
        if !intent.isObservation { busy = true }
        guard !draining else { return }
        draining = true
        Task {
            repeat {
                while !intents.isEmpty {
                    let next = intents.removeFirst()
                    await execute(next)
                }
                if liveSyncPending { await synchronizeLiveMenuBar(force: false) }
            } while !intents.isEmpty
            draining = false
            busy = false
        }
    }

    private func execute(_ intent: Intent) async {
        trusted = backend.authorized
        let clock = ContinuousClock()
        let begin = clock.now
        defer {
            if !intent.isObservation {
                let duration = begin.duration(to: clock.now).components
                lastOperation = Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15
            }
        }
        do {
            switch intent {
            case .reloadMenuBar:
                await synchronizeLiveMenuBar(force: true)
            case .scan:
                apps = try await backend.scan(includePositions: true)
                if !hasRevealedToggleApps { stopAutoHide() }
                systemStatusCurrent = true
                status = AppText("\(apps.count) matched app switches.", "\(apps.count) eindeutig zugeordnete App-Schalter.")
            case .observe:
                let detected = try await backend.scan(includePositions: false)
                updateRows(with: detected)
            case .recoverInterruptedSession:
                let detected = try await backend.scan(includePositions: false)
                let ids = Set(configuration.journal.keys)
                guard detected.contains(where: { ids.contains($0.id) }) else {
                    updateRows(with: detected)
                    resumeSavedVisibility()
                    return
                }
                change { $0.session.suspended = true }
                record(AppText("An interrupted change was detected. Safe mode is active.", "Eine unterbrochene Änderung wurde erkannt. Sicherer Modus aktiv."))
                let restored = await restoreEntries(detected, ids: ids)
                updateRows(with: detected, confirmed: restored.confirmed)
            case .resumeAfterRecovery(let toggle):
                let detected = try await backend.scan(includePositions: false)
                let restored = await restoreEntries(detected, ids: Set(configuration.journal.keys))
                updateRows(with: detected, confirmed: restored.confirmed)
                if !restored.failed { applyVisibility(toggle: toggle) }
            case .restore(let only):
                let pending = Set(configuration.journal.keys.filter { only == nil || $0 == only })
                guard !pending.isEmpty else {
                    status = AppText("There are no macOS switches to restore.", "Keine macOS-Schalter zur Wiederherstellung offen.")
                    return
                }
                let detected = try await backend.scan(includePositions: false)
                let restored = await restoreEntries(detected, ids: pending)
                updateRows(with: detected, confirmed: restored.confirmed)
                if !restored.failed {
                    status = restored.confirmed.isEmpty
                        ? AppText("The affected apps are currently unavailable.", "Die betroffenen Apps sind derzeit nicht verfügbar.")
                        : AppText("The available macOS switches were restored.", "Verfügbare macOS-Schalter wurden wiederhergestellt.")
                }
            case .apply(let only):
                guard !configuration.session.suspended else { return }
                let detected = try await backend.scan(includePositions: false)
                let enabled = configuration.session.revealed
                let rules = configuration.preferences.items.filter { only == nil || $0.id == only }
                let pending = Set(configuration.journal.keys.filter { only == nil || $0 == only })
                let restored = await restoreEntries(detected, ids: pending.subtracting(rules.map(\.id)))
                var confirmed = restored.confirmed
                let inventory = Dictionary(uniqueKeysWithValues: detected.map { ($0.id, $0) })
                var failures = 0
                var applied = 0
                for item in rules {
                    if configuration.session.suspended || configuration.session.revealed != enabled { break }
                    guard let observed = inventory[item.id] else { continue }
                    let allowed = item.visibility.allowsDisplay(revealed: enabled)
                    do {
                        try await apply(allowed, to: observed)
                        confirmed[item.id] = allowed
                        applied += 1
                    } catch MenuBarBackendError.appUnavailable {
                        continue
                    } catch {
                        failures += 1
                        record(error)
                    }
                }
                updateRows(with: detected, confirmed: confirmed)
                if applied > 0 { liveSyncPending = true }
                if only == nil && enabled && configuration.session.revealed { scheduleAutoHide() }
                if failures > 0 {
                    record(AppText("Could not apply \(failures) app rules. The rules are still saved.", "\(failures) App-Regel(n) konnten nicht angewendet werden. Die Einstellungen bleiben gespeichert."))
                } else if !restored.failed {
                    if applied == 0 && !rules.isEmpty {
                        status = AppText("The managed apps are currently unavailable.", "Die verwalteten Apps sind derzeit nicht verfügbar.")
                    } else if only != nil {
                        status = AppText("App rule updated.", "App-Regel aktualisiert.")
                    } else {
                        status = enabled ? AppText("Hideable apps are allowed.", "Ausblendbare Apps sind zugelassen.") : AppText("Hideable apps are hidden.", "Ausblendbare Apps sind deaktiviert.")
                    }
                }
            }
        } catch {
            if case .recoverInterruptedSession = intent { change { $0.session.suspended = true } }
            systemStatusCurrent = false
            if !intent.isObservation { record(error) }
        }
    }

    private func synchronizeLiveMenuBar(force: Bool) async {
        liveSyncPending = false
        do {
            if try await syncLiveMenuBar?(force) == true {
                record(AppText("macOS reloaded the menu bar.", "macOS hat die Menüleiste neu geladen."))
            }
        } catch {
            record(error)
        }
    }

    private func apply(_ allowed: Bool, to app: MenuBarApp) async throws {
        if app.allowed != allowed {
            guard change({ config in
                if config.journal[app.id] == nil {
                    config.journal[app.id] = JournalEntry(name: app.name, original: app.allowed)
                }
            }) else { throw ConfigurationStore.Failure.unreadable }
            try await backend.setAllowed(allowed, for: app.id)
        }
        change { config in
            config.session.lastApplied[app.id] = allowed
            if config.journal[app.id]?.original == allowed {
                config.journal.removeValue(forKey: app.id)
            }
        }
    }

    private func restoreEntries(_ detected: [MenuBarApp], ids: Set<String>) async
        -> (confirmed: [String: Bool], failed: Bool) {
        let inventory = Dictionary(uniqueKeysWithValues: detected.map { ($0.id, $0) })
        var restored: [String: Bool] = [:]
        var failed = false
        for id in ids.sorted() {
            guard let entry = configuration.journal[id], let app = inventory[id] else { continue }
            do {
                if app.allowed != entry.original {
                    try await backend.setAllowed(entry.original, for: id)
                }
                guard change({
                    $0.journal.removeValue(forKey: id)
                    $0.session.lastApplied[id] = entry.original
                }) else {
                    failed = true
                    continue
                }
                restored[id] = entry.original
                liveSyncPending = true
            } catch MenuBarBackendError.appUnavailable {
                continue
            } catch {
                failed = true
                record(error)
            }
        }
        return (restored, failed)
    }

    private func updateRows(with detected: [MenuBarApp], confirmed: [String: Bool] = [:]) {
        let oldPositions = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.positions) })
        let updated = detected.map { app in
            MenuBarApp(id: app.id, name: app.name, allowed: confirmed[app.id] ?? app.allowed,
                       url: app.url, running: app.running, positions: oldPositions[app.id] ?? app.positions)
        }
        if updated != apps { apps = updated }
        if !hasRevealedToggleApps { stopAutoHide() }
        systemStatusCurrent = true
    }
}
