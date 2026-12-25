import CosmosCore
import Foundation

/// What is kept of one download, so that it can be shown offline and is never asked for too often.
public struct DownloadRecord: Equatable, Sendable {
    public var key: String
    public var body: Data?
    public var fetched: Date?
    /// No request before this moment, whether the last one worked or not.
    public var notBefore: Date?

    public init(key: String, body: Data? = nil, fetched: Date? = nil, notBefore: Date? = nil) {
        self.key = key
        self.body = body
        self.fetched = fetched
        self.notBefore = notBefore
    }
}

public protocol DownloadStore: Sendable {
    func download(for key: String) async throws -> DownloadRecord?
    func save(_ record: DownloadRecord) async throws
    func removeAllDownloads() async throws
}

/// Sends one request. The only door to the internet; tests replace it.
public protocol Transport: Sendable {
    func fetch(_ url: URL, limit: Int) async throws -> (status: Int, retryAfter: TimeInterval?, body: Data)
}

public struct DownloadRequest: Sendable {
    public var provider: DataProvider
    /// Names the data. Answers are stored under it.
    public var key: String
    public var url: URL
    /// The least time between two requests for the same data.
    public var interval: TimeInterval
    /// Bytes. Larger answers are refused.
    public var limit: Int
    /// Throws if the answer is unusable, in which case the older one is kept.
    public var check: @Sendable (Data) throws -> Void

    public init(provider: DataProvider, key: String, url: URL, interval: TimeInterval, limit: Int = 4_000_000, check: @escaping @Sendable (Data) throws -> Void) {
        self.provider = provider
        self.key = key
        self.url = url
        self.interval = max(interval, provider.minimumRefreshInterval ?? 0)
        self.limit = limit
        self.check = check
    }
}

/// The newest data there is, with an explanation if it could not be renewed.
public struct Download: Sendable {
    public var body: Data?
    public var fetched: Date?
    public var problem: String?
}

/// Fetches data politely: only from approved hosts, one request at a time for each provider, never more often than its rules
/// allow, and not at all for a while after an error. Everything is remembered across restarts.
public actor Downloader {
    private let policy: NetworkPolicy
    private let store: any DownloadStore
    private let transport: any Transport
    private let now: @Sendable () -> Date
    private var isAllowed: Bool
    private var queues: [String: Task<Void, Never>] = [:]

    public init(policy: NetworkPolicy = .standard, store: any DownloadStore, transport: any Transport, isAllowed: Bool = true,
                now: @escaping @Sendable () -> Date = { .now }) {
        self.policy = policy
        self.store = store
        self.transport = transport
        self.isAllowed = isAllowed
        self.now = now
    }

    public func setAllowed(_ allowed: Bool) { isAllowed = allowed }

    public func forgetEverything() async throws {
        // The waiting times stay, so that this cannot be used to ask more often than allowed.
        try await store.removeAllDownloads()
    }

    /// What is stored, without using the internet.
    public func stored(_ key: String) async -> Download {
        let record = try? await store.download(for: key)
        return Download(body: record?.body, fetched: record?.fetched)
    }

    public func get(_ request: DownloadRequest) async -> Download {
        // One after another for each provider. The second of two equal requests then finds the answer of the first.
        let provider = request.provider.id, before = queues[provider]
        let task = Task { () -> Download in
            await before?.value
            return await fetchIfNeeded(request)
        }
        queues[provider] = Task { _ = await task.value }
        // Leaving a page cancels what has not started yet.
        return await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    private func fetchIfNeeded(_ request: DownloadRequest) async -> Download {
        let blockKey = "provider " + request.provider.id
        var record = DownloadRecord(key: request.key), block: DownloadRecord?
        do {
            record = try await store.download(for: request.key) ?? record
            block = try await store.download(for: blockKey)
        } catch {
            // Without the memory of earlier requests the provider's rules could be broken.
            return Download(problem: "Downloads are paused because the database could not be read. \(error)")
        }
        func answer(_ problem: String?) -> Download { Download(body: record.body, fetched: record.fetched, problem: problem) }
        let time = now()
        // A clock that was set back must not block requests for years.
        func isWaiting(_ date: Date?) -> Bool { date.map { $0 > time && $0 < time + 8 * 86_400 } ?? false }

        if isWaiting(record.notBefore) {
            let isFresh = record.fetched.map { $0 + request.interval > time } ?? false
            return answer(isFresh ? nil : "The last download from \(request.provider.name) failed. Next try after \(Self.time(record.notBefore!)).")
        }
        guard isAllowed else { return answer("Internet access is off in Settings.") }
        if let block, isWaiting(block.notBefore) { return answer("\(request.provider.name) asked for a pause. Next try after \(Self.time(block.notBefore!)).") }
        if Task.isCancelled { return answer(nil) }

        do { try policy.validate(request.url) } catch { return answer("The address is not on the list of approved sources.") }
        // Written before asking, so that quitting halfway cannot lead to a second request at once.
        var pending = record
        pending.notBefore = time + 60
        do { try await store.save(pending) } catch { return answer("Downloads are paused because the database could not be written. \(error)") }

        let status: Int, retryAfter: TimeInterval?, body: Data
        do {
            (status, retryAfter, body) = try await transport.fetch(request.url, limit: request.limit)
        } catch {
            return answer("\(request.provider.name) could not be reached. \(error.localizedDescription)")
        }
        guard status == 200 else {
            // CelesTrak asks for 15 minutes of silence when it is overloaded, and for no repeats after any other error.
            let isBusy = status == 429 || (500...599).contains(status)
            let pause = min(86_400, max(retryAfter ?? 0, isBusy ? 900 : 7_200))
            try? await store.save(DownloadRecord(key: blockKey, notBefore: time + pause))
            return answer("\(request.provider.name) refused the request (code \(status)). Next try after \(Self.time(time + pause)).")
        }
        do {
            try request.check(body)
        } catch {
            pending.notBefore = time + max(900, request.interval)
            try? await store.save(pending)
            return answer("\(request.provider.name) sent something COSMOS could not read. \(error)")
        }
        record = DownloadRecord(key: request.key, body: body, fetched: time, notBefore: time + request.interval)
        do { try await store.save(record) } catch { return answer("The new data could not be stored. \(error)") }
        return answer(nil)
    }

    private static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
