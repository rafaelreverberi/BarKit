import Foundation

/// Starts BarKit at login with a user LaunchAgent.
/// Launch Services opens the installed bundle from a launcher outside the app,
/// so replacing an ad-hoc signed BarKit leaves the registered launcher valid.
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
    private let launcherURL: URL
    private let currentApp: URL
    private let installedApps: [URL]
    private let runLaunchctl: ([String]) -> String?
    private let legacyJobOwnsProcess: Bool

    init(
        fileManager: FileManager = .default,
        launchAgentsDirectory: URL? = nil,
        launcherURL: URL? = nil,
        currentApp: URL = Bundle.main.bundleURL,
        installedApps: [URL]? = nil,
        runLaunchctl: (([String]) -> String?)? = nil,
        legacyJobOwnsProcess: Bool = ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == label
    ) {
        self.fileManager = fileManager
        self.launchAgentsDirectory = launchAgentsDirectory
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        self.launcherURL = launcherURL ?? fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BarKit/Login/BarKit Login")
        self.currentApp = currentApp
        self.installedApps = installedApps ?? [
            URL(fileURLWithPath: "/Applications/BarKit.app", isDirectory: true),
            fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications/BarKit.app", isDirectory: true)
        ]
        self.runLaunchctl = runLaunchctl ?? Self.launchctl
        self.legacyJobOwnsProcess = legacyJobOwnsProcess
    }

    var plistURL: URL {
        launchAgentsDirectory.appendingPathComponent("\(Self.label).plist")
    }

    var isEnabled: Bool { registeredApp.map(isValidApp) == true }
    var hasRegistration: Bool { registeredApp != nil }

    private var programArguments: [String]? {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["Label"] as? String == Self.label else { return nil }
        return plist["ProgramArguments"] as? [String]
    }

    private var registeredApp: URL? {
        guard let arguments = programArguments else { return nil }
        if arguments.count == 2, arguments.first == launcherURL.path, let target = arguments.last {
            return URL(fileURLWithPath: target, isDirectory: true)
        }
        if arguments.count == 5, arguments.first == "/bin/sh", let target = arguments.last {
            return URL(fileURLWithPath: target, isDirectory: true)
        }
        guard let program = arguments.first,
              program.hasSuffix(".app/Contents/MacOS/BarKit") else { return nil }
        return URL(fileURLWithPath: program).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func isValidApp(_ url: URL) -> Bool {
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.pathExtension == "app",
              !resolved.path.hasPrefix("/Volumes/"),
              !resolved.pathComponents.contains(where: { [".Trash", ".Trashes", "AppTranslocation"].contains($0) }),
              let bundle = Bundle(url: resolved), bundle.bundleIdentifier == Self.label,
              let executable = bundle.executableURL else { return false }
        return fileManager.isExecutableFile(atPath: executable.path)
    }

    func enable() throws {
        let current = currentApp.resolvingSymlinksInPath().standardizedFileURL
        let installed = installedApps.map { $0.resolvingSymlinksInPath().standardizedFileURL }
        let candidates = installed.contains(current) ? [current] : installed + [registeredApp, current].compactMap { $0 }
        guard let target = candidates.first(where: isValidApp) else { throw Failure.write }

        try prepareLauncher()
        let arguments = [launcherURL.path, target.path]
        let previous = try? Data(contentsOf: plistURL)
        let changed = programArguments != arguments
        if changed {
            do {
                try fileManager.createDirectory(at: launchAgentsDirectory, withIntermediateDirectories: true)
                let plist: [String: Any] = [
                    "Label": Self.label,
                    "ProgramArguments": arguments,
                    "AssociatedBundleIdentifiers": [Self.label],
                    "RunAtLoad": true,
                    "LimitLoadToSessionType": "Aqua",
                    "ProcessType": "Interactive"
                ]
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: plistURL, options: .atomic)
            } catch {
                throw Failure.write
            }
        }
        // bootout would kill a running BarKit started by the previous direct
        // executable registration. The repaired plist applies at next login,
        // or at the next foreground launch after the legacy process exits.
        guard !legacyJobOwnsProcess else { return }
        let loaded = runLaunchctl(["print", service])
        if !changed, loaded?.contains("\tprogram = \(launcherURL.path)\n") == true,
           loaded?.contains("\t\t\(target.path)\n") == true { return }
        if loaded != nil {
            guard runLaunchctl(["bootout", service]) != nil else {
                restore(previous)
                throw Failure.load
            }
        }
        guard runLaunchctl(["bootstrap", domain, plistURL.path]) != nil else {
            if changed {
                restore(previous)
                if previous != nil { _ = runLaunchctl(["bootstrap", domain, plistURL.path]) }
            }
            throw Failure.load
        }
    }

    func disable() throws {
        do {
            if fileManager.fileExists(atPath: plistURL.path) {
                try fileManager.removeItem(at: plistURL)
            }
        } catch {
            throw Failure.write
        }
        if !legacyJobOwnsProcess { _ = runLaunchctl(["bootout", service]) }
    }

    private func prepareLauncher() throws {
        // RunAtLoad also executes at registration time. Leave an open BarKit
        // alone, otherwise start the exact bundle through Launch Services.
        let launcher = """
        #!/bin/sh
        /usr/bin/pgrep -u "$(/usr/bin/id -u)" -x BarKit >/dev/null ||
            exec /usr/bin/open -g -a "$1" --args --background

        """
        let data = Data(launcher.utf8)
        do {
            if (try? Data(contentsOf: launcherURL)) != data {
                try fileManager.createDirectory(at: launcherURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: launcherURL, options: .atomic)
            }
            if !fileManager.isExecutableFile(atPath: launcherURL.path) {
                try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: launcherURL.path)
            }
        } catch {
            throw Failure.write
        }
    }

    private func restore(_ contents: Data?) {
        if let contents {
            try? contents.write(to: plistURL, options: .atomic)
        } else {
            try? fileManager.removeItem(at: plistURL)
        }
    }

    private var domain: String { "gui/\(getuid())" }
    private var service: String { "\(domain)/\(Self.label)" }

    private static func launchctl(_ arguments: [String]) -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
