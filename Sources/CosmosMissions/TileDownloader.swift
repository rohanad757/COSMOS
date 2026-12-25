import CosmosCore
import Foundation

/// Fetches single images of the sky survey from the astronomical data centre in Strasbourg and keeps them for use without internet.
/// The survey is finished, so an image is never asked for twice while it is kept.
public actor TileDownloader {
    private let policy: NetworkPolicy
    private let transport: any Transport
    private let folder: URL?
    private let capacity: Int
    private let now: @Sendable () -> Date
    private var isAllowed = false
    private var missing: Set<String> = []
    private var pausedUntil = Date.distantPast
    private var failures = 0
    private var bytesUntilCheck = 0
    /// Why nothing more arrives, for the user. Nil while all is well.
    public private(set) var problem: String?

    /// Larger than any image of the survey.
    private static let limit = 1_000_000

    /// Without `folder` nothing is kept. When the images take more than `capacity` bytes, those not looked at for longest go first.
    public init(policy: NetworkPolicy = .standard, transport: any Transport, folder: URL?, capacity: Int = 500_000_000, now: @escaping @Sendable () -> Date = { .now }) {
        self.policy = policy
        self.transport = transport
        self.folder = folder
        self.capacity = capacity
        self.now = now
    }

    public func setAllowed(_ allowed: Bool) {
        isAllowed = allowed
        problem = nil
    }

    public static func address(order: Int, index: Int) -> URL {
        URL(string: "https://alasky.cds.unistra.fr/DSS/DSSColor/Norder\(order)/Dir\(index / 10_000 * 10_000)/Npix\(index).jpg")!
    }

    /// The JPEG file, from the kept ones if possible. Nil when it cannot be had now.
    public func image(order: Int, index: Int) async -> Data? {
        let name = "\(order)-\(index).jpg", file = folder?.appending(path: name)
        if let file, let kept = try? Data(contentsOf: file), Self.isImage(kept) {
            // Says that it was used.
            try? FileManager.default.setAttributes([.modificationDate: now()], ofItemAtPath: file.path)
            return kept
        }
        let address = Self.address(order: order, index: index)
        guard isAllowed, !missing.contains(name), now() >= pausedUntil, !Task.isCancelled, (try? policy.validate(address)) != nil else { return nil }
        let status: Int, retryAfter: TimeInterval?, body: Data
        do {
            (status, retryAfter, body) = try await transport.fetch(address, limit: Self.limit)
        } catch {
            if Task.isCancelled { return nil }
            return pause(20, "Sharper images could not be loaded. \(error.localizedDescription)")
        }
        guard status == 200 else {
            if status == 404 { missing.insert(name); return nil }
            failures += 1
            return pause(max(retryAfter ?? 0, min(900, 30 * pow(2, Double(failures)))), "The data centre in Strasbourg asked for a pause (code \(status)).")
        }
        guard Self.isImage(body) else { missing.insert(name); return nil }
        (failures, problem) = (0, nil)
        keep(body, at: file)
        return body
    }

    private func pause(_ seconds: TimeInterval, _ reason: String) -> Data? {
        pausedUntil = max(pausedUntil, now() + seconds)
        problem = reason
        return nil
    }

    private static func isImage(_ data: Data) -> Bool { data.count > 100 && data.starts(with: [0xFF, 0xD8, 0xFF]) }

    // MARK: Kept images

    private func keep(_ body: Data, at file: URL?) {
        guard let folder, let file else { return }
        // A full disk only means that nothing is kept.
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? body.write(to: file, options: .atomic)
        bytesUntilCheck -= body.count
        if bytesUntilCheck < 0 { makeRoom() }
    }

    private func kept() -> [(file: URL, size: Int, used: Date)] {
        guard let folder else { return [] }
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])) ?? []
        return files.filter { $0.pathExtension == "jpg" }.compactMap { file in
            guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return nil }
            return (file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
    }

    private func makeRoom() {
        let files = kept().sorted { $0.used < $1.used }
        var total = files.reduce(0) { $0 + $1.size }
        if total > capacity {
            for file in files where total > capacity * 4 / 5 {
                try? FileManager.default.removeItem(at: file.file)
                total -= file.size
            }
        }
        bytesUntilCheck = max(capacity - total, capacity / 20)
    }

    public var keptBytes: Int { kept().reduce(0) { $0 + $1.size } }

    public func deleteKept() throws {
        for file in kept() { try FileManager.default.removeItem(at: file.file) }
        bytesUntilCheck = 0
    }
}
