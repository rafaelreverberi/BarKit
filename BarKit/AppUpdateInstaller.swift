import CryptoKit
import Foundation

protocol AppUpdateInstalling: Sendable {
    func stage(dmgURL: URL, release: UpdateRelease, checksum: String?, destinationApp: URL, updatesDirectory: URL) throws -> URL
    func launchInstall(stagedApp: URL, destinationApp: URL, parentPID: Int32) throws
}

struct AppUpdateInstaller: AppUpdateInstalling, Sendable {
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let data = try handle.read(upToCount: 1024 * 1024) ?? Data()
            if data.isEmpty { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func requireWritableDestination(_ app: URL) throws {
        let path = app.standardizedFileURL.path
        if path.contains("/AppTranslocation/") { throw UpdateError.destinationNotWritable }
        let parent = app.deletingLastPathComponent().path
        guard FileManager.default.isWritableFile(atPath: parent) else { throw UpdateError.destinationNotWritable }
    }

    func stage(dmgURL: URL, release: UpdateRelease, checksum: String?, destinationApp: URL, updatesDirectory: URL) throws -> URL {
        let fileManager = FileManager.default
        try Self.requireWritableDestination(destinationApp)
        if let checksum {
            let actual = try Self.sha256(of: dmgURL)
            guard actual == checksum.lowercased() else { throw UpdateError.checksumMismatch }
        }
        let mount = fileManager.temporaryDirectory.appendingPathComponent("BarKitMount-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: mount, withIntermediateDirectories: true)
        defer {
            try? Self.run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet", "-force"])
            try? fileManager.removeItem(at: mount)
        }
        try Self.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mount.path, dmgURL.path])
        let contents = try fileManager.contentsOfDirectory(at: mount, includingPropertiesForKeys: nil)
        guard let app = contents.first(where: { $0.lastPathComponent == "BarKit.app" })
            ?? contents.first(where: { $0.pathExtension == "app" }) else {
            throw UpdateError.stagingFailed
        }
        let infoURL = app.appendingPathComponent("Contents/Info.plist")
        let expectedBundleID = Bundle(url: destinationApp)?.bundleIdentifier
        guard let plist = NSDictionary(contentsOf: infoURL),
              let bundleID = plist["CFBundleIdentifier"] as? String,
              bundleID == (expectedBundleID ?? bundleID),
              let versionString = plist["CFBundleShortVersionString"] as? String,
              AppVersion(versionString) == release.version else {
            throw UpdateError.stagingFailed
        }
        let targetDirectory = updatesDirectory.appendingPathComponent(release.version.description, isDirectory: true)
        try? fileManager.removeItem(at: targetDirectory)
        try fileManager.createDirectory(at: targetDirectory, withIntermediateDirectories: true)
        let staged = targetDirectory.appendingPathComponent("BarKit.app", isDirectory: true)
        try Self.run("/usr/bin/ditto", [app.path, staged.path])
        do {
            try Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", staged.path])
        } catch {
            try? fileManager.removeItem(at: targetDirectory)
            throw UpdateError.verificationFailed
        }
        return staged
    }

    func launchInstall(stagedApp: URL, destinationApp: URL, parentPID: Int32) throws {
        let fileManager = FileManager.default
        let support = try fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                          appropriateFor: nil, create: true)
            .appendingPathComponent("BarKit/Logs", isDirectory: true)
        try fileManager.createDirectory(at: support, withIntermediateDirectories: true)
        let logURL = support.appendingPathComponent("updater.log")
        let scriptURL = fileManager.temporaryDirectory.appendingPathComponent("barkit-install-\(UUID().uuidString).sh")
        let script = """
        #!/bin/sh
        set -eu
        app="$1"
        staged="$2"
        pid="$3"
        log="$4"
        exec >>"$log" 2>&1
        printf '\\n[%s] Installing BarKit update\\n' "$(date)"
        i=0
        while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 600 ]; do
          sleep 0.1
          i=$((i + 1))
        done
        if kill -0 "$pid" 2>/dev/null; then
          printf '%s\\n' 'BarKit is still running. Update cancelled before replacing the app.'
          rm -f "$0"
          exit 1
        fi
        parent="$(dirname "$app")"
        incoming="$parent/.BarKit.incoming.$$"
        previous="$parent/.BarKit.previous.$$"
        rm -rf "$incoming" "$previous"
        /usr/bin/ditto "$staged" "$incoming"
        /usr/bin/xattr -dr com.apple.quarantine "$incoming" 2>/dev/null || true
        mv "$app" "$previous"
        if mv "$incoming" "$app"; then
          rm -rf "$previous"
          rm -rf "$(dirname "$staged")"
          rm -f "$0"
          /usr/bin/open "$app"
        else
          mv "$previous" "$app" 2>/dev/null || true
          rm -rf "$incoming"
          exit 1
        fi
        """
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [scriptURL.path, destinationApp.path, stagedApp.path, String(parentPID), logURL.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw UpdateError.installationFailed
        }
    }

    @discardableResult
    private static func run(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            throw UpdateError.stagingFailed
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw UpdateError.stagingFailed }
        return String(decoding: data, as: UTF8.self)
    }
}
