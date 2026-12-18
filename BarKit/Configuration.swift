import Foundation

enum Visibility: String, CaseIterable, Codable, Identifiable {
    case always, toggle, hidden
    var id: Self { self }
    var title: String {
        switch self {
        case .always: tr("Always visible", "Immer sichtbar")
        case .toggle: tr("Hideable", "Ausblendbar")
        case .hidden: tr("Always hidden", "Immer ausgeblendet")
        }
    }
    func allowsDisplay(revealed: Bool) -> Bool {
        self == .always || (self == .toggle && revealed)
    }
}

struct ManagedItem: Codable, Equatable, Identifiable {
    let id: String
    var name: String
    var visibility: Visibility
    var originalPositions: [Position] = []
}

struct Position: Codable, Equatable {
    var display: UInt32
    var x: Double
    var y: Double
}

enum ShortcutAction: String, Codable, CaseIterable, Identifiable {
    // Keep decoding retired shortcuts from existing configurations.
    case toggle, settings, recover, quit
    static let configurable: [Self] = [.toggle]
    static let registered: [Self] = configurable
    var id: Self { self }

    func binding(in preferences: [Self: Shortcut]) -> Shortcut {
        self == .quit ? standard : preferences[self] ?? standard
    }
    var title: String {
        switch self {
        case .toggle: tr("Toggle hideable icons", "Ausblendbare Symbole umschalten")
        case .settings: tr("Open BarKit Settings", "BarKit-Einstellungen öffnen")
        case .recover: tr("Restore original visibility", "Ursprüngliche Sichtbarkeit wiederherstellen")
        case .quit: tr("Quit BarKit", "BarKit beenden")
        }
    }
    var standard: Shortcut {
        switch self {
        case .toggle: Shortcut(key: 49, modifiers: 4096, label: "Space")
        case .settings: Shortcut(key: 49, modifiers: 2560, label: "Leertaste")
        case .recover: Shortcut(key: 49, modifiers: 2304, label: "Leertaste")
        case .quit: Shortcut(key: 12, modifiers: 256, label: "Q")
        }
    }
}

struct Shortcut: Codable, Equatable {
    let key: UInt32
    let modifiers: UInt32
    let label: String
    var title: String {
        let symbols: [(UInt32, String)] = [(4096, "⌃"), (2048, "⌥"), (512, "⇧"), (256, "⌘")]
        let keyTitle: String
        if key == 49 {
            keyTitle = tr("Space", "Leertaste")
        } else if label == "Key \(key)" || label == "Taste \(key)" {
            keyTitle = tr("Key \(key)", "Taste \(key)")
        } else {
            keyTitle = label
        }
        return symbols.filter { modifiers & $0.0 != 0 }.map(\.1).joined() + " " + keyTitle
    }
    func conflicts(with other: Shortcut) -> Bool {
        key == other.key && modifiers == other.modifiers
    }
}

enum MenuItemStyle: String, CaseIterable, Identifiable {
    case off, arrow, invisible
    var id: Self { self }
    var title: String {
        switch self {
        case .off: tr("Off", "Aus")
        case .arrow: tr("Arrow", "Pfeil")
        case .invisible: tr("Invisible click area", "Unsichtbare Klickfläche")
        }
    }
}

enum AutoHideMode: String, CaseIterable, Codable, Identifiable {
    case off, smart, timer
    var id: Self { self }
    var title: String {
        switch self {
        case .off: tr("Off", "Aus")
        case .smart: "Smart"
        case .timer: "Timer"
        }
    }
}

struct Preferences: Codable, Equatable {
    var items: [ManagedItem] = []
    var shortcuts = Dictionary(uniqueKeysWithValues: ShortcutAction.configurable.map { ($0, $0.standard) })
    private var shortcutDefaultsVersion: Int? = 1

    mutating func migrateShortcuts() {
        if shortcutDefaultsVersion == nil, shortcuts[.toggle]?.key == 49, shortcuts[.toggle]?.modifiers == 2048 {
            shortcuts[.toggle] = ShortcutAction.toggle.standard
        }
        shortcutDefaultsVersion = 1
        shortcuts = shortcuts.filter { ShortcutAction.configurable.contains($0.key) }
    }
    var showMenuItem = false
    var menuItemInvisible: Bool?
    var menuItemStyle: MenuItemStyle {
        get { !showMenuItem ? .off : menuItemInvisible == true ? .invisible : .arrow }
        set {
            showMenuItem = newValue != .off
            menuItemInvisible = newValue == .invisible
        }
    }
    var showDock = false
    var launchAtLogin: Bool?
    var resumeVisibility = true
    var autoHide = false
    private var selectedAutoHideMode: AutoHideMode?
    var autoHideMode: AutoHideMode {
        get { selectedAutoHideMode ?? (autoHide ? .timer : .off) }
        set {
            selectedAutoHideMode = newValue
            autoHide = newValue != .off
        }
    }
    var delay = 10
    var animations = true
}

struct SessionState: Codable, Equatable {
    var revealed = true
    var suspended = false
    var lastApplied: [String: Bool] = [:]
    var cleanShutdown: Bool?
}

struct JournalEntry: Codable, Equatable {
    let name: String
    let original: Bool
}

struct Configuration: Codable, Equatable {
    var version = 1
    var preferences = Preferences()
    var session = SessionState()
    var journal: [String: JournalEntry] = [:]
}

struct ConfigurationStore {
    let folder: URL
    private var primary: URL { folder.appendingPathComponent("configuration.json") }
    private var mirror: URL { folder.appendingPathComponent("configuration-backup.json") }

    static var applicationStore: Self {
        Self(folder: URL.applicationSupportDirectory.appendingPathComponent("BarKit", isDirectory: true))
    }

    struct LoadResult {
        let configuration: Configuration
        let recovered: Bool
    }

    enum Failure: AppLocalizedError {
        case version
        case unreadable
        var message: AppText {
            switch self {
            case .version: AppText("This configuration requires a different version of BarKit.", "Diese Konfiguration benötigt eine andere BarKit-Version.")
            case .unreadable: AppText("The configuration and its backup could not be read.", "Die Konfiguration und ihre Sicherung konnten nicht gelesen werden.")
            }
        }
    }

    func load() throws -> LoadResult {
        let fm = FileManager.default
        for url in [primary, mirror] where fm.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               var decoded = try? JSONDecoder().decode(Configuration.self, from: data) {
                guard decoded.version == 1 else { throw Failure.version }
                decoded.preferences.migrateShortcuts()
                return LoadResult(configuration: decoded, recovered: url == mirror)
            }
        }
        if fm.fileExists(atPath: primary.path) || fm.fileExists(atPath: mirror.path) {
            throw Failure.unreadable
        }
        return LoadResult(configuration: Configuration(), recovered: false)
    }

    func save(_ configuration: Configuration) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let bytes = try encoder.encode(configuration)
        // Commit both copies before a caller can change a macOS switch.
        try bytes.write(to: mirror, options: .atomic)
        try bytes.write(to: primary, options: .atomic)
    }
}
