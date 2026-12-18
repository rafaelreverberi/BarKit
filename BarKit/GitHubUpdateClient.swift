import Foundation

struct UpdateFeed: Sendable {
    let owner: String
    let repository: String
    let userAgentVersion: String
}

protocol UpdateClientProtocol: Sendable {
    func latestRelease(from feed: UpdateFeed) async throws -> GitHubRelease
    func downloadAsset(from url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws
    func fetchData(from url: URL) async throws -> Data
}

final class GitHubUpdateClient: UpdateClientProtocol, Sendable {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func latestRelease(from feed: UpdateFeed) async throws -> GitHubRelease {
        let address = "https://api.github.com/repos/\(feed.owner)/\(feed.repository)/releases/latest"
        guard let url = URL(string: address) else { throw UpdateError.network }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("BarKit/\(feed.userAgentVersion)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw UpdateError.network
        }
        guard let http = response as? HTTPURLResponse else { throw UpdateError.network }
        switch http.statusCode {
        case 200..<300:
            do {
                return try JSONDecoder().decode(GitHubRelease.self, from: data)
            } catch {
                throw UpdateError.invalidRelease
            }
        case 404, 410:
            throw UpdateError.repositoryUnavailable
        case 403, 429:
            throw UpdateError.rateLimited
        default:
            throw UpdateError.network
        }
    }

    func downloadAsset(from url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let downloader = AssetDownloader(destination: destination, progress: progress)
        try await downloader.run(url: url)
    }

    func fetchData(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("BarKit", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw UpdateError.network }
            guard (200..<300).contains(http.statusCode) else {
                throw http.statusCode == 404 ? UpdateError.repositoryUnavailable : UpdateError.network
            }
            return data
        } catch let error as UpdateError {
            throw error
        } catch {
            throw UpdateError.network
        }
    }
}

private final class AssetDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let progress: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var session: URLSession?
    private var finished = false

    init(destination: URL, progress: @escaping @Sendable (Double) -> Void) {
        self.destination = destination
        self.progress = progress
    }

    func run(url: URL) async throws {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            self.continuation = continuation
            lock.unlock()
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 60
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            let session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
            lock.lock()
            self.session = session
            lock.unlock()
            session.downloadTask(with: URLRequest(url: url)).resume()
        }
    }

    private func finish(_ result: Result<Void, Error>) {
        lock.lock()
        guard !finished, let continuation else {
            lock.unlock()
            return
        }
        finished = true
        self.continuation = nil
        let session = self.session
        self.session = nil
        lock.unlock()
        session?.finishTasksAndInvalidate()
        continuation.resume(with: result)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let value = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        progress(min(max(value, 0), 1))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let error: UpdateError = http.statusCode == 404 ? .repositoryUnavailable : .network
            finish(.failure(error))
            return
        }
        do {
            let fileManager = FileManager.default
            try? fileManager.removeItem(at: destination)
            try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fileManager.moveItem(at: location, to: destination)
            finish(.success(()))
        } catch {
            finish(.failure(UpdateError.network))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(.failure(UpdateError.network))
    }
}
