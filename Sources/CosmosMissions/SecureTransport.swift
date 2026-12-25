import Foundation

/// HTTPS without cookies, stored passwords, caches or redirects, and with nothing that identifies the user.
public final class SecureTransport: NSObject, Transport, URLSessionDataDelegate, @unchecked Sendable {
    public enum Failure: LocalizedError, Sendable {
        case tooLarge, invalidAnswer
        public var errorDescription: String? {
            switch self {
            case .tooLarge: "The answer was larger than expected."
            case .invalidAnswer: "The answer was not a web answer."
            }
        }
    }

    private struct Transfer {
        let continuation: CheckedContinuation<(status: Int, retryAfter: TimeInterval?, body: Data), any Error>
        let limit: Int
        var status = 0, retryAfter: TimeInterval?, body = Data(), failure: Failure?
    }

    private let lock = NSLock()
    private var transfers: [Int: Transfer] = [:] // only used while `lock` is held
    private var session: URLSession!

    public static let configuration: URLSessionConfiguration = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        // Keeps the system from looking for passwords in the Keychain.
        configuration.urlCredentialStorage = nil
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        // macOS would otherwise send the user's languages and system version.
        configuration.httpAdditionalHeaders = ["User-Agent": "COSMOS astronomy app", "Accept-Language": "en"]
        return configuration
    }()

    public override init() {
        super.init()
        session = URLSession(configuration: Self.configuration, delegate: self, delegateQueue: nil)
    }

    public func fetch(_ url: URL, limit: Int) async throws -> (status: Int, retryAfter: TimeInterval?, body: Data) {
        let task = session.dataTask(with: url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock { transfers[task.taskIdentifier] = Transfer(continuation: continuation, limit: limit) }
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    /// Never followed: the new address would not have been checked, and providers ask not to repeat such requests.
    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                           completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                           completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void) {
        let isFine = lock.withLock { () -> Bool in
            guard var transfer = transfers[dataTask.taskIdentifier] else { return false }
            if let answer = response as? HTTPURLResponse {
                transfer.status = answer.statusCode
                transfer.retryAfter = answer.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
                if answer.expectedContentLength > Int64(transfer.limit) { transfer.failure = .tooLarge }
            } else {
                transfer.failure = .invalidAnswer
            }
            transfers[dataTask.taskIdentifier] = transfer
            return transfer.failure == nil
        }
        completionHandler(isFine ? .allow : .cancel)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let isTooLarge = lock.withLock { () -> Bool in
            guard var transfer = transfers.removeValue(forKey: dataTask.taskIdentifier) else { return true }
            // Compressed answers only show their real size here.
            if transfer.body.count + data.count > transfer.limit { transfer.failure = .tooLarge } else { transfer.body.append(data) }
            transfers[dataTask.taskIdentifier] = transfer
            return transfer.failure != nil
        }
        if isTooLarge { dataTask.cancel() }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        guard let transfer = lock.withLock({ transfers.removeValue(forKey: task.taskIdentifier) }) else { return }
        if let failure = transfer.failure ?? error { transfer.continuation.resume(throwing: failure) } else {
            transfer.continuation.resume(returning: (transfer.status, transfer.retryAfter, transfer.body))
        }
    }
}
