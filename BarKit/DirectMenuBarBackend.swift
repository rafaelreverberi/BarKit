import AppKit

/// An explicitly granted, single-file route to the same app list used by macOS.
@MainActor
final class DirectMenuBarBackend: MenuBarBackend {
    static let file = URL.homeDirectory.appendingPathComponent(
        "Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter.plist"
    )
    private let bookmarkKey = "ControlCenterAppListBookmark"
    private var bookmarkURL: URL?
    private var filePickerOpen = false
    private var knownApps: [String: URL] = [:]
    private var observedValues: [String: Bool] = [:]

    enum Failure: AppLocalizedError {
        case access, format, missing(String), changed, writeAccess, unconfirmed, wrongFile

        var message: AppText {
            switch self {
            case .access: AppText("Grant BarKit access to the Control Center Preferences folder.", "Gib den Control-Center-Preferences-Ordner in BarKit frei.")
            case .format: AppText("BarKit does not recognize the format of the Control Center file.", "BarKit erkennt das Format der Control-Center-Datei nicht.")
            case .missing(let id): AppText("No unique third-party app entry for \(id).", "Kein eindeutiger Drittanbieter-Eintrag für \(id).")
            case .changed: AppText("macOS changed the app list. Try again.", "macOS hat die App-Liste zwischenzeitlich geändert. Versuche es erneut.")
            case .writeAccess: AppText("macOS could not write the file with the current access. Choose the Control Center folder in Diagnostics.", "macOS konnte die Datei mit dieser Freigabe nicht schreiben. Wähle in Diagnose den Control-Center-Ordner.")
            case .unconfirmed: AppText("BarKit could not confirm the new value in the Control Center file.", "Der neue Wert konnte in der Control-Center-Datei nicht bestätigt werden.")
            case .wrongFile: AppText("Select the Preferences folder in group.com.apple.controlcenter.", "Wähle den Preferences-Ordner von group.com.apple.controlcenter.")
            }
        }
    }

    var authorized: Bool {
        guard hasBookmark else { return false }
        activateBookmark()
        return FileManager.default.isReadableFile(atPath: Self.file.path)
    }

    private var hasBookmark: Bool { UserDefaults.standard.data(forKey: bookmarkKey) != nil }

    func choosePreferencesFolder() throws {
        guard !filePickerOpen else { return }
        filePickerOpen = true
        defer { filePickerOpen = false }

        let panel = NSOpenPanel()
        let target = Self.file.deletingLastPathComponent()
        panel.title = tr("Access the Menu Bar App List", "Zugriff auf die Menüleisten-App-Liste")
        panel.message = tr("Select the Preferences folder in group.com.apple.controlcenter. This lets BarKit change app switches while System Settings is closed.", "Wähle den Ordner Preferences von group.com.apple.controlcenter. So kann BarKit die App-Schalter bei geschlossenen Systemeinstellungen ändern.")
        panel.prompt = tr("Grant Folder Access", "Ordner freigeben")
        panel.directoryURL = target.deletingLastPathComponent()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        NSApp.activate()
        guard panel.runModal() == .OK, let selected = panel.url else { return }
        guard selected.standardizedFileURL.path == target.standardizedFileURL.path else { throw Failure.wrongFile }

        let bookmark = try makeBookmark(for: selected)
        bookmarkURL?.stopAccessingSecurityScopedResource()
        bookmarkURL = nil
        let previous = UserDefaults.standard.data(forKey: bookmarkKey)
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        activateBookmark()
        do {
            _ = try readList()
            let handle = try FileHandle(forWritingTo: Self.file)
            try handle.close()
        } catch {
            bookmarkURL?.stopAccessingSecurityScopedResource()
            bookmarkURL = nil
            UserDefaults.standard.set(previous, forKey: bookmarkKey)
            throw error
        }
    }

    private func makeBookmark(for url: URL) throws -> Data {
        do {
            return try url.bookmarkData(options: [.withSecurityScope])
        } catch {
            return try url.bookmarkData()
        }
    }

    private func activateBookmark() {
        guard bookmarkURL == nil, let bookmark = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var stale = false
        let url = (try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI], bookmarkDataIsStale: &stale))
            ?? (try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI], bookmarkDataIsStale: &stale))
        guard let url, [Self.file, Self.file.deletingLastPathComponent()].contains(where: {
            $0.standardizedFileURL.path == url.standardizedFileURL.path
        }) else { return }
        if url.startAccessingSecurityScopedResource() { bookmarkURL = url }
        if stale, let updated = try? makeBookmark(for: url) {
            UserDefaults.standard.set(updated, forKey: bookmarkKey)
        }
    }

    func scan(includePositions: Bool) async throws -> [MenuBarApp] {
        guard authorized else { throw Failure.access }
        let file = Self.file
        let knownApps = self.knownApps
        let (apps, states) = try await Task.detached(priority: .userInitiated) {
            let states = try TrackedMenuBarApps(preferences: Data(contentsOf: file)).states
            let workspace = NSWorkspace.shared
            let runningApps = workspace.runningApplications
            let apps = states.compactMap { id, allowed -> MenuBarApp? in
                let running = runningApps.first { $0.bundleIdentifier == id }
                let localURLs = [running?.bundleURL, knownApps[id]].compactMap { $0 }
                let url = localURLs.first { MenuBarInventory.isInstalled(id: id, url: $0) }
                    ?? workspace.urlForApplication(withBundleIdentifier: id).flatMap {
                        MenuBarInventory.isInstalled(id: id, url: $0) ? $0 : nil
                    }
                guard let url else { return nil }
                let name = running?.localizedName ?? FileManager.default.displayName(atPath: url.deletingPathExtension().path)
                return MenuBarApp(id: id, name: name, allowed: allowed, url: url, running: running != nil,
                                  positions: includePositions ? MenuBarInventory.positions(for: running) : [])
            }
            return (apps.sorted { $0.id < $1.id }, states)
        }.value
        self.knownApps = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0.url) })
        observedValues = states
        return apps
    }

    func setAllowed(_ allowed: Bool, for id: String) async throws {
        guard let url = knownApps[id], MenuBarInventory.isInstalled(id: id, url: url) else {
            throw MenuBarBackendError.appUnavailable
        }
        let original = try readList()
        guard let oldValue = original.states[id] else { throw MenuBarBackendError.appUnavailable }
        guard observedValues[id] == oldValue else { throw Failure.changed }
        guard oldValue != allowed else { return }
        let updated = try original.setting(allowed, for: id)
        let handle = try FileHandle(forWritingTo: Self.file)
        try handle.close()
        guard try readList().data == original.data else { throw Failure.changed }

        let key = TrackedMenuBarApps.key as CFString
        let domain = Self.file.deletingPathExtension().path as CFString
        // The per-key preferences API preserves unrelated Control Center settings.
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else { throw Failure.writeAccess }
        guard try readList().data == original.data else { throw Failure.changed }
        CFPreferencesSetValue(key, updated as CFData, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) else {
            throw Failure.writeAccess
        }
        for _ in 0..<24 {
            if try readList().states[id] == allowed {
                observedValues[id] = allowed
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw Failure.unconfirmed
    }

    private func readList() throws -> TrackedMenuBarApps {
        guard authorized else { throw Failure.access }
        return try TrackedMenuBarApps(preferences: Data(contentsOf: Self.file))
    }
}

struct TrackedMenuBarApps {
    static let key = "trackedApplications"
    let data: Data
    let states: [String: Bool]
    private let rows: [Any]
    private let offsets: [String: Int]

    init(preferences: Data) throws {
        guard let plist = try PropertyListSerialization.propertyList(from: preferences, format: nil) as? [String: Any],
              let data = plist[Self.key] as? Data,
              let rows = try PropertyListSerialization.propertyList(from: data, format: nil) as? [Any],
              rows.count.isMultiple(of: 2) else { throw DirectMenuBarBackend.Failure.format }
        var foundStates: [String: Bool] = [:]
        var foundOffsets: [String: Int] = [:]
        var ambiguous: Set<String> = []
        for i in stride(from: 0, to: rows.count, by: 2) {
            guard let tag = rows[i] as? [String: Any], let identity = tag["bundle"] as? [String: Any],
                  let id = identity["_0"] as? String else { continue }
            guard !ambiguous.contains(id), foundOffsets[id] == nil,
                  let record = rows[i + 1] as? [String: Any],
                  let value = record["isAllowed"] as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else {
                ambiguous.insert(id)
                foundStates.removeValue(forKey: id)
                foundOffsets.removeValue(forKey: id)
                continue
            }
            foundStates[id] = value.boolValue
            foundOffsets[id] = i + 1
        }
        self.data = data
        self.rows = rows
        self.states = foundStates
        self.offsets = foundOffsets
    }

    func setting(_ allowed: Bool, for id: String) throws -> Data {
        guard let offset = offsets[id], var value = rows[offset] as? [String: Any] else {
            throw DirectMenuBarBackend.Failure.missing(id)
        }
        var updated = rows
        value["isAllowed"] = allowed
        updated[offset] = value
        return try PropertyListSerialization.data(fromPropertyList: updated, format: .binary, options: 0)
    }
}
