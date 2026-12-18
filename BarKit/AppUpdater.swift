import Foundation
import Observation

@MainActor @Observable
final class AppUpdater {
    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case available(UpdateRelease)
        case downloading(UpdateRelease, progress: Double)
        case verifying(UpdateRelease)
        case ready(UpdateRelease, URL)
        case installing(UpdateRelease)
        case failed(AppText, UpdateRelease?)
    }

    private(set) var phase: Phase = .idle
    private(set) var lastChecked: Date?

    var autoCheck: Bool {
        didSet { defaults.set(autoCheck, forKey: Keys.autoCheck) }
    }

    var autoInstall: Bool {
        didSet { defaults.set(autoInstall, forKey: Keys.autoInstall) }
    }

    let currentVersion: AppVersion
    var onPresentWindow: (() -> Void)?
    var onRequestTermination: (() -> Void)?
    var onLanguageChange: (() -> Void)?

    @ObservationIgnored private let client: any UpdateClientProtocol
    @ObservationIgnored private let installer: any AppUpdateInstalling
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let destinationApp: URL
    @ObservationIgnored private let updatesDirectory: URL
    @ObservationIgnored private let feed: UpdateFeed
    @ObservationIgnored private var backgroundTask: Task<Void, Never>?
    @ObservationIgnored private var pendingInstall: (release: UpdateRelease, staged: URL)?
    @ObservationIgnored private var started = false

    private static let checkInterval: TimeInterval = 24 * 60 * 60
    private static let pollInterval: TimeInterval = 30 * 60

    enum Keys {
        static let autoCheck = "BarKit.Updater.AutoCheck"
        static let autoInstall = "BarKit.Updater.AutoInstall"
        static let lastChecked = "BarKit.Updater.LastChecked"
    }

    init(
        client: any UpdateClientProtocol = GitHubUpdateClient(),
        installer: any AppUpdateInstalling = AppUpdateInstaller(),
        currentVersion: AppVersion = .current(),
        destinationApp: URL = Bundle.main.bundleURL,
        defaults: UserDefaults = .standard,
        updatesDirectory: URL? = nil,
        feed: UpdateFeed? = nil
    ) {
        self.client = client
        self.installer = installer
        self.currentVersion = currentVersion
        self.destinationApp = destinationApp
        self.defaults = defaults
        let version = currentVersion.description
        self.feed = feed ?? UpdateFeed(owner: "rafaelreverberi", repository: "BarKit", userAgentVersion: version)
        let support = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        self.updatesDirectory = updatesDirectory ?? support.appendingPathComponent("BarKit/Updates", isDirectory: true)
        self.autoCheck = defaults.object(forKey: Keys.autoCheck) as? Bool ?? true
        self.autoInstall = defaults.object(forKey: Keys.autoInstall) as? Bool ?? true
        self.lastChecked = defaults.object(forKey: Keys.lastChecked) as? Date
    }

    var isWorking: Bool {
        switch phase {
        case .checking, .downloading, .verifying, .installing: true
        default: false
        }
    }

    var statusText: String {
        switch phase {
        case .idle:
            if let lastChecked {
                return tr("Last checked: \(lastChecked.formatted(date: .abbreviated, time: .shortened))",
                          "Zuletzt geprüft: \(lastChecked.formatted(date: .abbreviated, time: .shortened))")
            }
            return tr("Updates are checked automatically in the background.", "Updates werden automatisch im Hintergrund geprüft.")
        case .checking:
            return tr("Checking for updates…", "Suche nach Updates …")
        case .upToDate:
            return tr("BarKit is up to date.", "BarKit ist auf dem neusten Stand.")
        case .available(let release):
            return tr("Version \(release.version) is available.", "Version \(release.version) ist verfügbar.")
        case .downloading(let release, let progress):
            return tr("Downloading version \(release.version)… \(Int((progress * 100).rounded())) %",
                      "Lade Version \(release.version) herunter … \(Int((progress * 100).rounded())) %")
        case .verifying:
            return tr("Verifying update…", "Update wird geprüft …")
        case .ready(let release, _):
            return tr("Version \(release.version) is ready and installs when BarKit quits.",
                      "Version \(release.version) ist bereit und wird beim Beenden von BarKit installiert.")
        case .installing:
            return tr("Installing update…", "Update wird installiert …")
        case .failed(let message, _):
            return message.value
        }
    }

    func start() {
        guard !started else { return }
        started = true
        backgroundTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            while !Task.isCancelled {
                guard let self else { return }
                await self.checkInBackgroundIfDue()
                do { try await Task.sleep(for: .seconds(Self.pollInterval)) } catch { return }
            }
        }
    }

    func checkManually() {
        onPresentWindow?()
        guard !isWorking else { return }
        if case .ready = phase { return }
        Task { await self.check(manual: true) }
    }

    func check(manual: Bool) async {
        guard !isWorking else { return }
        if case .ready = phase { return }
        phase = .checking
        do {
            let github = try await client.latestRelease(from: feed)
            lastChecked = .now
            defaults.set(lastChecked, forKey: Keys.lastChecked)
            guard !github.draft, !github.prerelease else {
                phase = .upToDate
                return
            }
            let release = try UpdateRelease(githubRelease: github)
            guard release.version > currentVersion else {
                phase = .upToDate
                return
            }
            guard release.dmg != nil else {
                phase = manual ? .failed(UpdateError.noInstallableAsset.message, release) : .idle
                return
            }
            phase = .available(release)
            if autoInstall {
                await downloadAndStage(release, manual: manual)
            }
        } catch {
            let mapped = Self.mapError(error)
            phase = manual ? .failed(mapped.message, nil) : .idle
        }
    }

    func download(_ release: UpdateRelease) {
        guard !isWorking else { return }
        Task { await self.downloadAndStage(release, manual: true) }
    }

    func retry() {
        if case .failed(_, let release) = phase, let release {
            download(release)
        } else {
            checkManually()
        }
    }

    func installAndRelaunch() {
        guard case .ready(let release, let staged) = phase else { return }
        pendingInstall = (release, staged)
        phase = .installing(release)
        onRequestTermination?()
    }

    func launchInstallerIfNeeded() throws {
        let target: (release: UpdateRelease, staged: URL)?
        if let pendingInstall {
            target = pendingInstall
        } else if case .ready(let release, let staged) = phase {
            target = (release, staged)
        } else {
            target = nil
        }
        pendingInstall = nil
        guard let target else { return }
        do {
            try installer.launchInstall(stagedApp: target.staged, destinationApp: destinationApp, parentPID: getpid())
        } catch {
            phase = .failed(UpdateError.installationFailed.message, target.release)
            throw UpdateError.installationFailed
        }
    }

    private func checkInBackgroundIfDue() async {
        guard autoCheck, !isWorking else { return }
        if let lastChecked, Date().timeIntervalSince(lastChecked) < Self.checkInterval { return }
        await check(manual: false)
    }

    private func downloadAndStage(_ release: UpdateRelease, manual: Bool) async {
        guard let dmg = release.dmg else {
            phase = .failed(UpdateError.noInstallableAsset.message, release)
            return
        }
        let fileManager = FileManager.default
        let temp = fileManager.temporaryDirectory.appendingPathComponent("BarKitUpdate-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: temp) }
        do {
            try fileManager.createDirectory(at: temp, withIntermediateDirectories: true)
            try AppUpdateInstaller.requireWritableDestination(destinationApp)
            let fileURL = temp.appendingPathComponent(dmg.name)
            phase = .downloading(release, progress: 0)
            try await client.downloadAsset(from: dmg.url, to: fileURL) { [weak self] value in
                Task { @MainActor [weak self] in self?.setProgress(value, for: release) }
            }
            phase = .verifying(release)
            var checksum: String?
            if let checksumAsset = release.checksum {
                let data = try await client.fetchData(from: checksumAsset.url)
                let text = String(decoding: data, as: UTF8.self)
                guard let hash = ChecksumFile.hash(for: dmg.name, in: text) else { throw UpdateError.checksumUnavailable }
                checksum = hash
            }
            if let checksum {
                let actual = try AppUpdateInstaller.sha256(of: fileURL)
                guard actual == checksum.lowercased() else { throw UpdateError.checksumMismatch }
            }
            let installer = self.installer
            let destinationApp = self.destinationApp
            let updatesDirectory = self.updatesDirectory
            let staged = try await Task.detached(priority: .utility) {
                try installer.stage(dmgURL: fileURL, release: release, checksum: checksum,
                                    destinationApp: destinationApp, updatesDirectory: updatesDirectory)
            }.value
            phase = .ready(release, staged)
            onPresentWindow?()
        } catch {
            let mapped = Self.mapError(error)
            phase = .failed(mapped.message, release)
            if !manual && !isWorking { /* keep the window closed for silent background failures */ }
        }
    }

    private func setProgress(_ value: Double, for release: UpdateRelease) {
        guard case .downloading(let current, _) = phase, current.version == release.version else { return }
        phase = .downloading(release, progress: min(max(value, 0), 1))
    }

    private static func mapError(_ error: Error) -> UpdateError {
        if let update = error as? UpdateError { return update }
        if error is URLError { return .network }
        return .stagingFailed
    }
}
