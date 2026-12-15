import Testing
import Foundation
@testable import BarKit

struct ConfigurationTests {
    @Test func toggleDoesNotChangePermanentRules() {
        #expect(Visibility.always.allowsDisplay(revealed: false))
        #expect(!Visibility.toggle.allowsDisplay(revealed: false))
        #expect(Visibility.toggle.allowsDisplay(revealed: true))
        #expect(!Visibility.hidden.allowsDisplay(revealed: true))
    }

    @Test func versionedStoreRecoversJournalFromBackup() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigurationStore(folder: folder)
        var config = Configuration()
        config.preferences.items = [ManagedItem(id: "example.App", name: "Test", visibility: .toggle)]
        config.session.revealed = false
        config.journal["example.App"] = JournalEntry(name: "Test", original: true)
        try store.save(config)
        #expect(try store.load().configuration == config)
        try Data("broken".utf8).write(to: folder.appendingPathComponent("configuration.json"))
        let recovery = try store.load()
        #expect(recovery.recovered)
        #expect(recovery.configuration == config)
    }

    @Test func unknownVersionAndCorruptCopiesFailClosed() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigurationStore(folder: folder)
        var newer = Configuration()
        newer.version = 2
        try store.save(newer)
        #expect(throws: ConfigurationStore.Failure.self) { try store.load() }
        for filename in ["configuration.json", "configuration-backup.json"] {
            try Data("broken".utf8).write(to: folder.appendingPathComponent(filename))
        }
        #expect(throws: ConfigurationStore.Failure.self) { try store.load() }
    }

    @Test func shortcutsCompareHardwareKeyAndModifiers() {
        let toggle = ShortcutAction.toggle.standard
        #expect(toggle.conflicts(with: Shortcut(key: 49, modifiers: 4096, label: "Space")))
        #expect(ShortcutAction.registered == [.toggle])
        #expect(ShortcutAction.quit.standard.conflicts(with: Shortcut(key: 12, modifiers: 256, label: "Q")))
    }

    @Test func shortcutMigrationUpdatesOldDefaultsAndKeepsNewCustomBindings() throws {
        let oldDefault = Shortcut(key: 49, modifiers: 2048, label: "Leertaste")
        var previous = Preferences()
        previous.shortcuts = [.toggle: oldDefault, .recover: ShortcutAction.recover.standard]
        let encoded = try JSONEncoder().encode(previous)
        var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "shortcutDefaultsVersion")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        var migrated = try JSONDecoder().decode(Preferences.self, from: legacyData)
        migrated.migrateShortcuts()
        #expect(migrated.shortcuts == [.toggle: ShortcutAction.toggle.standard])

        migrated.shortcuts[.toggle] = oldDefault
        let saved = try JSONEncoder().encode(migrated)
        var reloaded = try JSONDecoder().decode(Preferences.self, from: saved)
        reloaded.migrateShortcuts()
        #expect(reloaded.shortcuts == [.toggle: oldDefault])
    }

    @Test func menuItemStyleMigratesAndKeepsAnInvisibleClickTarget() throws {
        var previous = Preferences()
        previous.showMenuItem = true
        let oldData = try JSONEncoder().encode(previous)
        var decoded = try JSONDecoder().decode(Preferences.self, from: oldData)
        #expect(decoded.menuItemStyle == .arrow)
        decoded.menuItemStyle = .invisible
        #expect(decoded.showMenuItem)
        #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(decoded)).menuItemStyle == .invisible)
        decoded.menuItemStyle = .off
        #expect(!decoded.showMenuItem)
    }

    @Test func autoHideKeepsTheLegacyTimerAndPersistsSmartSeparately() throws {
        var legacy = Preferences()
        #expect(legacy.autoHideMode == .off)
        legacy.autoHide = true
        legacy.delay = 19
        var decoded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(legacy))
        #expect(decoded.autoHideMode == .timer)
        decoded.autoHideMode = .smart
        let reloaded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(decoded))
        #expect(reloaded.autoHideMode == .smart)
        #expect(reloaded.delay == 19)
    }

    @Test func onlyANewerPreferencesDaemonSignalsKnownStaleness() {
        #expect(MenuBarConnection.needsReload(agentStartedAt: 5, preferencesStartedAt: 10))
        #expect(!MenuBarConnection.needsReload(agentStartedAt: 10, preferencesStartedAt: 5))
        #expect(!MenuBarConnection.needsReload(agentStartedAt: 10, preferencesStartedAt: 10))
        #expect(!MenuBarConnection.needsReload(agentStartedAt: 10, preferencesStartedAt: nil))
    }

    @Test @MainActor func systemAppsAndProtectedLocationsAreExcluded() {
        #expect(!MenuBarInventory.isOrdinary(id: "com.apple.Terminal", url: URL(filePath: "/System/Applications/Utilities/Terminal.app")))
        #expect(!MenuBarInventory.isOrdinary(id: "org.example.system", url: URL(filePath: "/System/Example.app")))
        #expect(MenuBarInventory.isOrdinary(id: "org.example.utility", url: URL(filePath: "/Applications/Example.app")))
    }
}

@MainActor
struct EngineTests {
    private let id = "dev.example.Test"

    @Test func rapidToggleKeepsRulesAndSafeModeRestoresBaseline() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigurationStore(folder: folder)
        let backend = TestBackend()
        let engine = MenuBarEngine(backend: backend, store: store)
        let item = try #require(try await backend.scan(includePositions: false).first)
        backend.beforeWrite = { #expect((try? store.load().configuration.journal[id]?.original) == true) }
        engine.setRule(.toggle, for: item)
        await settle(engine)
        for _ in 0..<21 { engine.toggle() }
        await settle(engine)
        #expect(!backend.allowed)
        #expect(engine.configuration.preferences.items.first?.visibility == .toggle)
        #expect(try store.load().configuration.journal[id]?.original == true)
        engine.recover()
        await settle(engine)
        #expect(backend.allowed)
        #expect(engine.configuration.session.suspended)
        #expect(engine.configuration.journal.isEmpty)
    }

    @Test func failedApplyKeepsJournalAcrossRestart() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigurationStore(folder: folder)
        let backend = TestBackend()
        let initial = MenuBarEngine(backend: backend, store: store)
        let item = try #require(try await backend.scan(includePositions: false).first)
        backend.failAfterWrite = true
        initial.setRule(.hidden, for: item)
        await settle(initial)
        #expect(!backend.allowed)
        #expect(initial.configuration.journal[id]?.original == true)
        backend.failAfterWrite = false
        let restarted = MenuBarEngine(backend: backend, store: store)
        restarted.start()
        await settle(restarted)
        #expect(backend.allowed)
        #expect(restarted.configuration.journal.isEmpty)
        #expect(restarted.configuration.session.suspended)
        #expect(restarted.configuration.preferences.items.first?.visibility == .hidden)
    }

    @Test func grantingAccessLoadsInventoryOnReturn() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let backend = TestBackend()
        backend.authorized = false
        let engine = MenuBarEngine(backend: backend, store: ConfigurationStore(folder: folder))
        engine.updateAuthorization(report: true)
        #expect(!engine.trusted)
        #expect(engine.hint == tr("Folder access is required.", "Die Freigabe für den gewählten Zugriffsmodus fehlt noch."))
        backend.authorized = true
        engine.updateAuthorization()
        await settle(engine)
        #expect(engine.trusted)
        #expect(engine.apps.map(\.id) == [id])
    }

    @Test func observingAnExternalChangeUsesTheNativeValueWithoutReapplyingRules() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigurationStore(folder: folder)
        let backend = TestBackend()
        let engine = MenuBarEngine(backend: backend, store: store)
        let app = try #require(try await backend.scan(includePositions: false).first)
        engine.setRule(.always, for: app)
        await settle(engine)
        #expect(engine.apps.first?.allowed == true)

        backend.allowed = false
        backend.beforeWrite = { Issue.record("A read-only refresh must not change a macOS switch.") }
        engine.refreshSystemStatus()
        for _ in 0..<200 where engine.apps.first?.allowed != false {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(engine.apps.first?.allowed == false)
        #expect(engine.systemStatusCurrent)
        #expect(engine.configuration.preferences.items.first?.visibility == .always)
        #expect(engine.configuration.journal.isEmpty)

        backend.dialogAvailable = false
        engine.refreshSystemStatus()
        for _ in 0..<200 where engine.systemStatusCurrent {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(!engine.systemStatusCurrent)
        #expect(engine.apps.first?.allowed == false)
    }

    @Test func interruptedWriteStillHasRecoveryAfterQuitting() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let backend = TestBackend()
        backend.failAfterWrite = true
        let engine = MenuBarEngine(backend: backend, store: ConfigurationStore(folder: folder))
        let item = try #require(try await backend.scan(includePositions: false).first)
        engine.setRule(.hidden, for: item)
        await settle(engine)
        #expect(!backend.allowed)
        await engine.prepareToQuit()
        #expect(engine.configuration.journal[id]?.original == true)
    }

    @Test func cleanQuitKeepsNativeSwitchAcrossRestart() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ConfigurationStore(folder: folder)
        let backend = TestBackend()
        let engine = MenuBarEngine(backend: backend, store: store)
        let item = try #require(try await backend.scan(includePositions: false).first)
        engine.setRule(.toggle, for: item)
        engine.toggle()
        await engine.prepareToQuit()
        #expect(!backend.allowed)
        let saved = try store.load().configuration
        #expect(!saved.session.revealed)
        #expect(!saved.session.suspended)
        #expect(saved.session.cleanShutdown == true)
        #expect(saved.journal[id]?.original == true)
        let restarted = MenuBarEngine(backend: backend, store: store)
        restarted.start()
        await settle(restarted)
        #expect(!backend.allowed)
        #expect(!restarted.configuration.session.suspended)
        #expect(restarted.configuration.session.cleanShutdown == false)
    }

    @Test func temporaryRevealAutomaticallyHidesAgain() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let backend = TestBackend()
        let engine = MenuBarEngine(backend: backend, store: ConfigurationStore(folder: folder))
        let item = try #require(try await backend.scan(includePositions: false).first)
        engine.setRule(.toggle, for: item)
        await settle(engine)
        engine.toggle()
        await settle(engine)
        #expect(!backend.allowed)
        engine.updatePreferences { $0.autoHide = true; $0.delay = 3 }
        engine.toggle()
        await settle(engine)
        #expect(backend.allowed)
        for _ in 0..<100 where backend.allowed { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!backend.allowed)
        #expect(!engine.configuration.session.revealed)
    }

    @Test func smartRevealStaysOpenPastTheTimerAndHidesWhenFocusLeaves() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let backend = TestBackend()
        let engine = MenuBarEngine(backend: backend, store: ConfigurationStore(folder: folder))
        let item = try #require(try await backend.scan(includePositions: false).first)
        engine.setRule(.toggle, for: item)
        await settle(engine)
        engine.toggle()
        await settle(engine)
        engine.updatePreferences { $0.autoHideMode = .smart; $0.delay = 3 }
        engine.toggle()
        await settle(engine)
        #expect(engine.smartHideArmed)
        #expect(backend.allowed)

        try await Task.sleep(for: .milliseconds(3200))
        #expect(engine.smartHideArmed)
        #expect(backend.allowed)

        engine.hideAfterMenuFocusLeaves()
        await settle(engine)
        #expect(!engine.smartHideArmed)
        #expect(!backend.allowed)
        #expect(!engine.configuration.session.revealed)
    }

    @Test func uninstalledRuleDoesNotBlockOtherAppsOrSmartHiding() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let backend = TestBackend()
        backend.second = true
        let engine = MenuBarEngine(backend: backend, store: ConfigurationStore(folder: folder))
        for app in try await backend.scan(includePositions: false) {
            engine.setRule(.toggle, for: app)
        }
        await settle(engine)
        engine.toggle()
        await settle(engine)
        #expect(backend.second == false)

        backend.second = nil
        engine.updatePreferences { $0.autoHideMode = .smart }
        engine.toggle()
        await settle(engine)
        #expect(backend.allowed)
        #expect(engine.smartHideArmed)
        #expect(engine.messages.isEmpty)
        #expect(engine.configuration.preferences.items.count == 2)
        #expect(engine.configuration.journal[backend.secondID]?.original == true)

        engine.hideAfterMenuFocusLeaves()
        await settle(engine)
        #expect(!backend.allowed)
        #expect(!engine.configuration.session.revealed)

        backend.second = false
        engine.toggle()
        await settle(engine)
        #expect(backend.second == true)
        #expect(engine.configuration.journal[backend.secondID] == nil)
    }

    @Test func missingRecoveryAppDoesNotKeepBarKitPaused() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let backend = TestBackend()
        let store = ConfigurationStore(folder: folder)
        var previous = Configuration()
        previous.session.suspended = true
        previous.preferences.items = [ManagedItem(id: id, name: "Test", visibility: .hidden)]
        previous.journal[backend.secondID] = JournalEntry(name: "Unavailable", original: true)
        try store.save(previous)

        let engine = MenuBarEngine(backend: backend, store: store)
        engine.resume()
        await settle(engine)
        #expect(!engine.configuration.session.suspended)
        #expect(!backend.allowed)
        #expect(engine.configuration.journal[backend.secondID] != nil)
        #expect(engine.messages.isEmpty)
    }

    @Test func uncleanStartWithOnlyAnUninstalledRecoveryAppAppliesOtherRules() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let backend = TestBackend()
        let store = ConfigurationStore(folder: folder)
        var previous = Configuration()
        previous.session.cleanShutdown = false
        previous.preferences.items = [ManagedItem(id: id, name: "Test", visibility: .hidden)]
        previous.journal[backend.secondID] = JournalEntry(name: "Unavailable", original: true)
        try store.save(previous)

        let engine = MenuBarEngine(backend: backend, store: store)
        engine.start()
        await settle(engine)
        #expect(!engine.configuration.session.suspended)
        #expect(!backend.allowed)
        #expect(engine.configuration.journal[backend.secondID] != nil)
        #expect(engine.messages.isEmpty)
    }

    @Test func appThatVanishesBetweenScanAndWriteIsSkipped() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let backend = TestBackend()
        backend.second = true
        let engine = MenuBarEngine(backend: backend, store: ConfigurationStore(folder: folder))
        for app in try await backend.scan(includePositions: false) {
            engine.setRule(.toggle, for: app)
        }
        await settle(engine)
        backend.disappearOnWrite = true
        engine.toggle()
        await settle(engine)
        #expect(!backend.allowed)
        #expect(backend.second == nil)
        #expect(engine.messages.isEmpty)
    }

    @Test func reapplyingAStoredRuleChecksLiveMenuWithoutWritingTheSwitch() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let backend = TestBackend()
        let engine = MenuBarEngine(backend: backend, store: ConfigurationStore(folder: folder))
        let app = try #require(try await backend.scan(includePositions: false).first)
        backend.beforeWrite = { Issue.record("The switch already matches the rule.") }
        var requests: [Bool] = []
        engine.syncLiveMenuBar = { force in
            requests.append(force)
            return false
        }

        engine.refresh()
        await settle(engine)
        #expect(requests.isEmpty)

        engine.setRule(.always, for: app)
        await settle(engine)
        #expect(requests == [false])

        engine.reloadMenuBar()
        await settle(engine)
        #expect(requests == [false, true])
    }

    private func settle(_ engine: MenuBarEngine) async {
        for _ in 0..<200 where engine.busy { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(!engine.busy)
    }
}

@MainActor
private final class TestBackend: MenuBarBackend {
    var authorized = true
    var allowed = true
    let secondID = "dev.example.Second"
    var second: Bool?
    var disappearOnWrite = false
    var failAfterWrite = false
    var dialogAvailable = true
    var beforeWrite: (() -> Void)?
    func scan(includePositions: Bool) async throws -> [MenuBarApp] {
        guard dialogAvailable else { throw CocoaError(.fileReadNoSuchFile) }
        var apps = [MenuBarApp(id: "dev.example.Test", name: "Test", allowed: allowed,
                              url: URL(filePath: "/Applications/Test.app"), running: true, positions: [])]
        if let second {
            apps.append(MenuBarApp(id: secondID, name: "Second", allowed: second,
                                   url: URL(filePath: "/Applications/Second.app"), running: true, positions: []))
        }
        return apps
    }
    func setAllowed(_ allowed: Bool, for id: String) async throws {
        beforeWrite?()
        if id == secondID {
            if disappearOnWrite { second = nil }
            guard second != nil else { throw MenuBarBackendError.appUnavailable }
            second = allowed
        } else {
            self.allowed = allowed
        }
        if failAfterWrite { throw CocoaError(.fileWriteUnknown) }
    }
}


struct TrackedMenuBarAppsTests {
    @Test func onlySelectedRecordChangesAndUnknownFieldsSurvive() throws {
        let moved = "dev.example.First"
        let unchanged = "dev.example.Second"
        let rows: [Any] = [
            ["bundle": ["_0": moved]], ["isAllowed": true, "newSystemField": "keep"],
            ["bundle": ["_0": unchanged]], ["isAllowed": false, "untouched": 5],
            ["futureKind": true], ["opaque": Data([1, 2, 3])]
        ]
        let parsed = try TrackedMenuBarApps(preferences: encode(rows))
        #expect(parsed.states == [moved: true, unchanged: false])
        let updated = try parsed.setting(false, for: moved)
        let values = try #require(try PropertyListSerialization.propertyList(from: updated, format: nil) as? [Any])
        #expect((values[1] as? [String: Any])?["isAllowed"] as? Bool == false)
        #expect((values[1] as? [String: Any])?["newSystemField"] as? String == "keep")
        #expect((values[3] as? [String: Any])?["untouched"] as? Int == 5)
        #expect((values[5] as? [String: Any])?["opaque"] as? Data == Data([1, 2, 3]))
    }

    @Test func ambiguousAndMissingEntriesAreReadOnly() throws {
        let duplicate = "dev.example.Duplicate"
        let untyped = "dev.example.Number"
        let parsed = try TrackedMenuBarApps(preferences: encode([
            ["bundle": ["_0": duplicate]], ["isAllowed": true],
            ["bundle": ["_0": duplicate]], ["isAllowed": false],
            ["bundle": ["_0": untyped]], ["isAllowed": 1]
        ]))
        #expect(parsed.states.isEmpty)
        #expect(throws: DirectMenuBarBackend.Failure.self) { try parsed.setting(true, for: duplicate) }
        #expect(throws: DirectMenuBarBackend.Failure.self) { try parsed.setting(true, for: untyped) }
        #expect(throws: DirectMenuBarBackend.Failure.self) { try parsed.setting(true, for: "dev.example.Missing") }
        #expect(throws: DirectMenuBarBackend.Failure.self) {
            try TrackedMenuBarApps(preferences: encode([["truncated": true]]))
        }
    }

    private func encode(_ rows: [Any]) throws -> Data {
        let data = try PropertyListSerialization.data(fromPropertyList: rows, format: .binary, options: 0)
        return try PropertyListSerialization.data(
            fromPropertyList: [TrackedMenuBarApps.key: data], format: .binary, options: 0
        )
    }
}
