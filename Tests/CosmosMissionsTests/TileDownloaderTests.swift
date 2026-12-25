import CosmosCore
@testable import CosmosMissions
import Foundation
import Testing

private actor DataCentre: Transport {
    var answers: [(status: Int, retryAfter: TimeInterval?, body: Data)], asked: [URL] = []
    init(_ answers: [(Int, TimeInterval?, Data)]) { self.answers = answers }
    func fetch(_ url: URL, limit: Int) async throws -> (status: Int, retryAfter: TimeInterval?, body: Data) {
        asked.append(url)
        guard !answers.isEmpty else { throw URLError(.notConnectedToInternet) }
        return answers.removeFirst()
    }
}

private final class Clock: @unchecked Sendable { var date = Date(timeIntervalSince1970: 1_800_000_000) }

@Suite struct TileDownloaderTests {
    private let picture = Data([0xFF, 0xD8, 0xFF]) + Data(repeating: 7, count: 997)
    private func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: "tiles-\(UUID())") }

    @Test func nothingIsAskedForUntilItIsAllowed() async {
        let centre = DataCentre([(200, nil, picture)]), tiles = TileDownloader(transport: centre, folder: nil)
        #expect(await tiles.image(order: 5, index: 3) == nil)
        #expect(await centre.asked.isEmpty)
        await tiles.setAllowed(true)
        #expect(await tiles.image(order: 5, index: 3) == picture)
        await tiles.setAllowed(false)
        #expect(await tiles.image(order: 5, index: 4) == nil)
        #expect(await centre.asked.count == 1)
    }

    /// The address names the tile and nothing else, on the one approved host.
    @Test func addressesSayOnlyWhichTile() async throws {
        let centre = DataCentre([(200, nil, picture)]), tiles = TileDownloader(transport: centre, folder: nil)
        await tiles.setAllowed(true)
        _ = await tiles.image(order: 9, index: 2_812_345)
        #expect(await centre.asked.map(\.absoluteString) == ["https://alasky.cds.unistra.fr/DSS/DSSColor/Norder9/Dir2810000/Npix2812345.jpg"])
        #expect(throws: Never.self) { try NetworkPolicy.standard.validate(TileDownloader.address(order: 4, index: 0)) }
        let strict = TileDownloader(policy: NetworkPolicy(allowedHosts: []), transport: centre, folder: nil)
        await strict.setAllowed(true)
        #expect(await strict.image(order: 4, index: 0) == nil)
        #expect(await centre.asked.count == 1)
    }

    @Test func keptImagesWorkWithoutInternetAndCanBeDeleted() async throws {
        let folder = folder(), centre = DataCentre([(200, nil, picture)])
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = TileDownloader(transport: centre, folder: folder)
        await first.setAllowed(true)
        _ = await first.image(order: 6, index: 11)
        let later = TileDownloader(transport: centre, folder: folder)
        #expect(await later.image(order: 6, index: 11) == picture)
        #expect(await centre.asked.count == 1)
        #expect(await later.keptBytes == picture.count)
        // Something that is not ours stays.
        try Data("x".utf8).write(to: folder.appending(path: "note.txt"))
        try await later.deleteKept()
        #expect(await later.keptBytes == 0)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "note.txt").path))
        #expect(await later.image(order: 6, index: 11) == nil)
    }

    @Test func theOldestImagesMakeRoom() async throws {
        let folder = folder(), clock = Clock(), centre = DataCentre(Array(repeating: (200, nil, picture), count: 40))
        defer { try? FileManager.default.removeItem(at: folder) }
        let tiles = TileDownloader(transport: centre, folder: folder, capacity: 10_000, now: { clock.date })
        await tiles.setAllowed(true)
        for index in 0..<40 {
            clock.date += 60
            _ = await tiles.image(order: 7, index: index)
        }
        #expect(await tiles.keptBytes <= 11_000)
        #expect(FileManager.default.fileExists(atPath: folder.appending(path: "7-39.jpg").path) && !FileManager.default.fileExists(atPath: folder.appending(path: "7-0.jpg").path))
    }

    /// After a refusal or a lost connection nothing is asked for a while, and the user learns why.
    @Test func errorsLeadToPauses() async {
        let clock = Clock(), centre = DataCentre([(503, 120, Data()), (200, nil, picture), (404, nil, Data()), (200, nil, Data("<html>".utf8))])
        let tiles = TileDownloader(transport: centre, folder: nil, now: { clock.date })
        await tiles.setAllowed(true)
        #expect(await tiles.image(order: 5, index: 1) == nil)
        #expect(await tiles.problem?.contains("503") == true)
        clock.date += 100
        #expect(await tiles.image(order: 5, index: 1) == nil)
        #expect(await centre.asked.count == 1)
        clock.date += 30
        #expect(await tiles.image(order: 5, index: 1) == picture)
        #expect(await tiles.problem == nil)
        // A tile that does not exist and one that is no picture are not asked for again.
        for index in [2, 2, 3, 3] { #expect(await tiles.image(order: 5, index: index) == nil) }
        #expect(await centre.asked.count == 4)
        #expect(await tiles.image(order: 5, index: 4) == nil)
        #expect(await tiles.problem != nil) // offline
        #expect(await tiles.image(order: 5, index: 5) == nil)
        #expect(await centre.asked.count == 5)
    }
}
