import CryptoKit
import Foundation
import Testing
@testable import BarKit

struct UpdateModelTests {
    @Test func issueReportIncludesVersionAndSystemDetails() throws {
        let url = try #require(IssueReport.url(
            version: "0.2.0", build: "5", macOS: "macOS 27.3.0",
            architecture: "Apple Silicon", language: .german
        ))
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        let body = components.queryItems?.first { $0.name == "body" }?.value ?? ""
        let title = components.queryItems?.first { $0.name == "title" }?.value ?? ""
        #expect(url.path == "/rafaelreverberi/BarKit/issues/new")
        #expect(title.hasPrefix("Fehlerbericht:"))
        #expect(body.contains("BarKit-Version: 0.2.0 (5)"))
        #expect(body.contains("macOS-Version: macOS 27.3.0"))
        #expect(body.contains("Mac: Apple Silicon"))
        #expect(body.contains("Was ist passiert?"))
    }

    @Test func preferencesKeepLoginItemChoiceAcrossSaves() throws {
        var preferences = Preferences()
        #expect(preferences.launchAtLogin == nil)
        preferences.launchAtLogin = true
        let reloaded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(preferences))
        #expect(reloaded.launchAtLogin == true)
        var legacyObject = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Preferences())) as? [String: Any])
        legacyObject.removeValue(forKey: "launchAtLogin")
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let legacy = try JSONDecoder().decode(Preferences.self, from: legacyData)
        #expect(legacy.launchAtLogin == nil)
    }
    @Test func versionComparisonHandlesTagsAndPadding() {
        #expect(AppVersion("v0.1.4")! > AppVersion("0.1.3")!)
        #expect(AppVersion("0.10.0")! > AppVersion("0.9.9")!)
        #expect(AppVersion("1.0")! == AppVersion("1.0.0")!)
        #expect(AppVersion("v2.0.0-beta.1")! == AppVersion("2.0.0")!)
        #expect(AppVersion("not-a-version") == nil)
    }

    @Test func releaseDecodingSelectsUniversalDMGAndChecksum() throws {
        let json = """
        {
          "tag_name": "v0.2.0",
          "name": "BarKit 0.2.0",
          "body": "## English\\n- New updater\\n## Deutsch\\n- Neuer Updater",
          "html_url": "https://github.com/rafaelreverberi/BarKit/releases/tag/v0.2.0",
          "published_at": "2026-12-18T10:00:00Z",
          "prerelease": false,
          "draft": false,
          "assets": [
            {"name": "BarKit-0.2.0-arm64.dmg", "browser_download_url": "https://example.com/arm64.dmg", "size": 10},
            {"name": "BarKit-0.2.0-macOS-Universal.dmg", "browser_download_url": "https://example.com/universal.dmg", "size": 20},
            {"name": "SHA256SUMS.txt", "browser_download_url": "https://example.com/SHA256SUMS.txt", "size": 1}
          ]
        }
        """
        let github = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
        let release = try UpdateRelease(githubRelease: github)
        #expect(release.version == AppVersion("0.2.0"))
        #expect(release.dmg?.name == "BarKit-0.2.0-macOS-Universal.dmg")
        #expect(release.checksum?.name == "SHA256SUMS.txt")
        #expect(release.notes.english == "- New updater")
        #expect(release.notes.german == "- Neuer Updater")
    }

    @Test func releaseNotesFallBackToSharedBody() {
        let notes = ReleaseNotes.parse("- Fixed a bug")
        #expect(notes.english == "- Fixed a bug")
        #expect(notes.german == "- Fixed a bug")
        let germanOnly = ReleaseNotes.parse("## Deutsch\n- Behoben")
        #expect(germanOnly.german == "- Behoben")
        #expect(germanOnly.english == "## Deutsch\n- Behoben")
        #expect(ReleaseNotes.parse(nil).english.isEmpty)
        #expect(notes.text(for: .english) == "- Fixed a bug")
        #expect(notes.text(for: .german) == "- Fixed a bug")
    }

    @Test func checksumFileMatchesFilename() {
        let hash = String(repeating: "a", count: 64)
        let other = String(repeating: "b", count: 64)
        let text = "\(other)  BarKit-0.2.0-arm64.dmg\n\(hash) *BarKit-0.2.0-macOS-Universal.dmg\n"
        #expect(ChecksumFile.hash(for: "BarKit-0.2.0-macOS-Universal.dmg", in: text) == hash)
        #expect(ChecksumFile.hash(for: "BarKit-0.2.0-arm64.dmg", in: text) == other)
        #expect(ChecksumFile.hash(for: "missing.dmg", in: text) == other)
        #expect(ChecksumFile.hash(for: "missing.dmg", in: "no checksums here") == nil)
    }
}

@MainActor
struct LoginItemTests {
    @Test func launchAgentPersistsUpdatesAndCanBeRemoved() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var commands: [[String]] = []
        let runner: ([String]) -> Bool = { arguments in
            commands.append(arguments)
            return true
        }
        let original = URL(fileURLWithPath: "/Applications/BarKit.app/Contents/MacOS/BarKit")
        let manager = LoginItemManager(launchAgentsDirectory: folder, executableURL: original, runLaunchctl: runner)
        #expect(!manager.isEnabled)
        try manager.enable()
        #expect(manager.isEnabled)
        let data = try Data(contentsOf: manager.plistURL)
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(plist["Label"] as? String == LoginItemManager.label)
        #expect(plist["ProgramArguments"] as? [String] == [original.path, "--background"])
        #expect(plist["RunAtLoad"] as? Bool == true)
        #expect(commands.contains { $0.first == "bootstrap" })

        let movedPath = "/Users/example/Applications/BarKit.app/Contents/MacOS/BarKit"
        let moved = LoginItemManager(launchAgentsDirectory: folder, executableURL: URL(fileURLWithPath: movedPath), runLaunchctl: runner)
        moved.refreshIfEnabled()
        let updated = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: manager.plistURL), format: nil) as? [String: Any])
        #expect((updated["ProgramArguments"] as? [String])?.first == movedPath)

        try moved.disable()
        #expect(!moved.isEnabled)
        #expect(commands.contains { $0.first == "bootout" })
    }

    @Test func rejectedLaunchAgentLeavesSettingOff() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let manager = LoginItemManager(
            launchAgentsDirectory: folder,
            executableURL: URL(fileURLWithPath: "/Applications/BarKit.app/Contents/MacOS/BarKit"),
            runLaunchctl: { $0.first == "bootout" }
        )
        #expect(throws: LoginItemManager.Failure.self) { try manager.enable() }
        #expect(!manager.isEnabled)
    }
}

@MainActor
struct UpdaterTests {
    private let testSuite = "dev.privora.BarKitTests.\(UUID().uuidString)"

    @Test func backgroundCheckDownloadsVerifiesAndStagesUpdate() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: testSuite)!
        defer { defaults.removePersistentDomain(forName: testSuite) }
        let dmgData = Data("fake disk image".utf8)
        let hash = SHA256.hash(data: dmgData).map { String(format: "%02x", $0) }.joined()
        let client = MockUpdateClient()
        client.release = makeRelease(tag: "v0.2.0")
        client.fileData = dmgData
        client.checksumText = "\(hash)  BarKit-0.2.0-macOS-Universal.dmg\n"
        let installer = MockInstaller()
        let updater = AppUpdater(
            client: client,
            installer: installer,
            currentVersion: AppVersion("0.1.3")!,
            destinationApp: folder.appendingPathComponent("BarKit.app"),
            defaults: defaults,
            updatesDirectory: folder.appendingPathComponent("Updates"),
            feed: UpdateFeed(owner: "owner", repository: "repo", userAgentVersion: "0.1.3")
        )
        var presented = 0
        updater.onPresentWindow = { presented += 1 }

        await updater.check(manual: true)

        guard case .ready(let release, let staged) = updater.phase else {
            Issue.record("Expected ready update, got \(updater.phase)")
            return
        }
        #expect(release.version == AppVersion("0.2.0"))
        #expect(staged == installer.stagedURL)
        #expect(installer.receivedChecksum == hash)
        #expect(presented == 1)
        #expect(updater.autoInstall)

        try updater.launchInstallerIfNeeded()
        #expect(installer.launchCount == 1)
    }

    @Test func checksumMismatchFailsUpdate() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: testSuite)!
        defer { defaults.removePersistentDomain(forName: testSuite) }
        let client = MockUpdateClient()
        client.release = makeRelease(tag: "v0.2.0")
        client.fileData = Data("fake disk image".utf8)
        client.checksumText = "\(String(repeating: "0", count: 64))  BarKit-0.2.0-macOS-Universal.dmg\n"
        let updater = AppUpdater(
            client: client,
            installer: MockInstaller(),
            currentVersion: AppVersion("0.1.3")!,
            destinationApp: folder.appendingPathComponent("BarKit.app"),
            defaults: defaults,
            updatesDirectory: folder.appendingPathComponent("Updates"),
            feed: UpdateFeed(owner: "owner", repository: "repo", userAgentVersion: "0.1.3")
        )

        await updater.check(manual: true)

        guard case .failed(let message, _) = updater.phase else {
            Issue.record("Expected failure, got \(updater.phase)")
            return
        }
        #expect(message == UpdateError.checksumMismatch.message)
    }

    @Test func upToDateAndUnavailableRepositoryStates() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: testSuite)!
        defer { defaults.removePersistentDomain(forName: testSuite) }
        let client = MockUpdateClient()
        client.release = makeRelease(tag: "v0.1.3")
        let updater = AppUpdater(
            client: client,
            installer: MockInstaller(),
            currentVersion: AppVersion("0.1.3")!,
            destinationApp: folder.appendingPathComponent("BarKit.app"),
            defaults: defaults,
            updatesDirectory: folder.appendingPathComponent("Updates"),
            feed: UpdateFeed(owner: "owner", repository: "repo", userAgentVersion: "0.1.3")
        )

        await updater.check(manual: true)
        #expect(updater.phase == .upToDate)

        client.release = nil
        client.error = .repositoryUnavailable
        await updater.check(manual: true)
        guard case .failed(let message, _) = updater.phase else {
            Issue.record("Expected failure, got \(updater.phase)")
            return
        }
        #expect(message == UpdateError.repositoryUnavailable.message)
    }

    @Test func manualCheckWithoutAutoInstallOffersDownload() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: testSuite)!
        defer { defaults.removePersistentDomain(forName: testSuite) }
        let client = MockUpdateClient()
        client.release = makeRelease(tag: "v0.2.0")
        let installer = MockInstaller()
        let updater = AppUpdater(
            client: client,
            installer: installer,
            currentVersion: AppVersion("0.1.3")!,
            destinationApp: folder.appendingPathComponent("BarKit.app"),
            defaults: defaults,
            updatesDirectory: folder.appendingPathComponent("Updates"),
            feed: UpdateFeed(owner: "owner", repository: "repo", userAgentVersion: "0.1.3")
        )
        updater.autoInstall = false

        await updater.check(manual: true)

        guard case .available(let release) = updater.phase else {
            Issue.record("Expected available update, got \(updater.phase)")
            return
        }
        #expect(release.version == AppVersion("0.2.0"))
        #expect(installer.receivedChecksum == nil)
    }

    private func makeRelease(tag: String) -> GitHubRelease {
        GitHubRelease(
            tagName: tag,
            name: "BarKit",
            body: "## English\n- Faster\n## Deutsch\n- Schneller",
            htmlURL: URL(string: "https://github.com/rafaelreverberi/BarKit/releases/tag/\(tag)")!,
            publishedAt: nil,
            prerelease: false,
            draft: false,
            assets: [
                UpdateAsset(name: "BarKit-0.2.0-macOS-Universal.dmg", url: URL(string: "https://example.com/BarKit.dmg")!),
                UpdateAsset(name: "SHA256SUMS.txt", url: URL(string: "https://example.com/SHA256SUMS.txt")!)
            ]
        )
    }
}

private final class MockUpdateClient: UpdateClientProtocol, @unchecked Sendable {
    var release: GitHubRelease?
    var error: UpdateError?
    var fileData = Data()
    var checksumText = ""

    func latestRelease(from feed: UpdateFeed) async throws -> GitHubRelease {
        if let error { throw error }
        guard let release else { throw UpdateError.invalidRelease }
        return release
    }

    func downloadAsset(from url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        try fileData.write(to: destination)
        progress(1)
    }

    func fetchData(from url: URL) async throws -> Data {
        Data(checksumText.utf8)
    }
}

private final class MockInstaller: AppUpdateInstalling, @unchecked Sendable {
    let stagedURL = URL(fileURLWithPath: "/tmp/barkit-test/BarKit.app")
    var receivedChecksum: String?
    var launchCount = 0
    var failLaunch = false

    func stage(dmgURL: URL, release: UpdateRelease, checksum: String?, destinationApp: URL, updatesDirectory: URL) throws -> URL {
        receivedChecksum = checksum
        return stagedURL
    }

    func launchInstall(stagedApp: URL, destinationApp: URL, parentPID: Int32) throws {
        if failLaunch { throw UpdateError.installationFailed }
        launchCount += 1
    }
}
