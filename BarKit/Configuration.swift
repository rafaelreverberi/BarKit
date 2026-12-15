import Foundation

enum Visibility: String, CaseIterable, Codable, Identifiable {
    case always, toggle, hidden
    var id: Self { self }
    var title: String {
        switch self {
        case .always: "Immer sichtbar"
        case .toggle: "Ausblendbar"
        case .hidden: "Immer ausgeblendet"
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
    // Keep decoding the old settings shortcut from existing configurations.
    case toggle, settings, recover, quit
    static let configurable: [Self] = [.toggle, .recover]
    static let registered: [Self] = configurable + [.quit]
    var id: Self { self }

    func binding(in preferences: [Self: Shortcut]) -> Shortcut {
        self == .quit ? standard : preferences[self] ?? standard
    }
    var title: String {
        switch self {
        case .toggle: "Ausblendbare Symbole umschalten"
        case .settings: "BarKit-Einstellungen öffnen"
        case .recover: "Ursprüngliche Sichtbarkeit wiederherstellen"
        case .quit: "BarKit beenden"
        }
    }
    var standard: Shortcut {
        switch self {
        case .toggle: Shortcut(key: 49, modifiers: 2048, label: "Leertaste")
        case .settings: Shortcut(key: 49, modifiers: 2560, label: "Leertaste")
        case .recover: Shortcut(key: 49, modifiers: 2304, label: "Leertaste")
        case .quit: Shortcut(key: 12, modifiers: 4096, label: "Q")
        }
    }
}

struct Shortcut: Codable, Equatable {
    let key: UInt32
    let modifiers: UInt32
    let label: String
    var title: String {
        let symbols: [(UInt32, String)] = [(4096, "⌃"), (2048, "⌥"), (512, "⇧"), (256, "⌘")]
        return symbols.filter { modifiers & $0.0 != 0 }.map(\.1).joined() + " " + label
    }
    func conflicts(with other: Shortcut) -> Bool {
        key == other.key && modifiers == other.modifiers
    }
}

enum MenuItemStyle: String, CaseIterable, Identifiable {
    case off = "Aus"
    case arrow = "Pfeil"
    case invisible = "Unsichtbare Klickfläche"
    var id: Self { self }
}

enum AutoHideMode: String, CaseIterable, Codable, Identifiable {
    case off, smart, timer
    var id: Self { self }
    var title: String {
        switch self {
        case .off: "Aus"
        case .smart: "Smart"
        case .timer: "Timer"
        }
    }
}

struct Preferences: Codable, Equatable {
    var items: [ManagedItem] = []
    var shortcuts = Dictionary(uniqueKeysWithValues: ShortcutAction.configurable.map { ($0, $0.standard) })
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

    enum Failure: LocalizedError {
        case version
        case unreadable
        var errorDescription: String? {
            switch self {
            case .version: "Diese Konfiguration benötigt eine andere BarKit-Version."
            case .unreadable: "Die Konfiguration und ihre Sicherung konnten nicht gelesen werden."
            }
        }
    }

    func load() throws -> LoadResult {
        let fm = FileManager.default
        for url in [primary, mirror] where fm.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode(Configuration.self, from: data) {
                guard decoded.version == 1 else { throw Failure.version }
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
