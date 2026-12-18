import Foundation

/// Starts BarKit at login with a user LaunchAgent.
/// Unlike `SMAppService`, a LaunchAgent is not tied to the app's code signature,
/// so an update with a new ad-hoc signature keeps the login setting working.
@MainActor
final class LoginItemManager {
    enum Failure: AppLocalizedError {
        case write
        case load

        var message: AppText {
            switch self {
            case .write:
                AppText("BarKit could not save the login item.", "BarKit konnte das Anmeldeobjekt nicht speichern.")
            case .load:
                AppText("macOS did not accept the login item. Try again or check Login Items in System Settings.",
                        "macOS hat das Anmeldeobjekt nicht angenommen. Versuche es erneut oder prüfe die Anmeldeobjekte in den Systemeinstellungen.")
            }
        }
    }

    static let label = "dev.privora.BarKit"

    private let fileManager: FileManager
    private let launchAgentsDirectory: URL
    private let executableURL: URL
    private let runLaunchctl: ([String]) -> Bool

    init(
        fileManager: FileManager = .default,
        launchAgentsDirectory: URL? = nil,
        executableURL: URL? = nil,
        runLaunchctl: (([String]) -> Bool)? = nil
    ) {
        self.fileManager = fileManager
        self.launchAgentsDirectory = launchAgentsDirectory
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        self.executableURL = executableURL ?? Bundle.main.executableURL ?? URL(fileURLWithPath: "/Applications/BarKit.app/Contents/MacOS/BarKit")
        self.runLaunchctl = runLaunchctl ?? Self.launchctl
    }

    var plistURL: URL {
        launchAgentsDirectory.appendingPathComponent("\(Self.label).plist")
    }

    var isEnabled: Bool {
        guard let arguments = programArguments, let first = arguments.first else { return false }
        return !first.isEmpty
    }

    private var programArguments: [String]? {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return nil
        }
        return plist["ProgramArguments"] as? [String]
    }

    func enable() throws {
        do {
            try fileManager.createDirectory(at: launchAgentsDirectory, withIntermediateDirectories: true)
        } catch {
            throw Failure.write
        }
        let plist: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": [executableURL.path, "--background"],
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive"
        ]
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            _ = runLaunchctl(["bootout", "\(domain)/\(Self.label)"])
            try data.write(to: plistURL, options: .atomic)
            guard runLaunchctl(["bootstrap", domain, plistURL.path]) else {
                try? fileManager.removeItem(at: plistURL)
                throw Failure.load
            }
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.write
        }
    }

    func disable() throws {
        _ = runLaunchctl(["bootout", "\(domain)/\(Self.label)"])
        do {
            if fileManager.fileExists(atPath: plistURL.path) {
                try fileManager.removeItem(at: plistURL)
            }
        } catch {
            throw Failure.write
        }
    }

    /// Points the login item at the current app location after an update or move.
    func refreshIfEnabled() {
        guard isEnabled, programArguments?.first != executableURL.path else { return }
        try? enable()
    }

    private var domain: String { "gui/\(getuid())" }

    private static func launchctl(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
