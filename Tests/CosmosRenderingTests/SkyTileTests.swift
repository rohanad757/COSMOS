@testable import CosmosRendering
import Foundation
import simd
import Testing

private let file = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources/Survey/dss2.tiles")

@Suite struct SkyTileTests {
    /// Known places of the HEALPix division: polar caps, equator, and the corners where its largest squares meet.
    @Test func largestTilesLieWhereTheyShould() {
        #expect(SkyTile.whole.count == 12)
        for index in 0..<4 { #expect(abs(SkyTile(order: 0, index: index).centre.z - 2.0 / 3) < 1e-12) }
        for index in 4..<8 { #expect(abs(SkyTile(order: 0, index: index).centre.z) < 1e-12) }
        for index in 8..<12 { #expect(abs(SkyTile(order: 0, index: index).centre.z + 2.0 / 3) < 1e-12) }
        // The northern four meet at the pole, the southern four at the other.
        for index in 0..<4 { #expect(simd_length(SkyTile(order: 0, index: index).direction(u: 1, v: 1) - SIMD3(0, 0, 1)) < 1e-7) }
        for index in 8..<12 { #expect(simd_length(SkyTile(order: 0, index: index).direction(u: 0, v: 0) - SIMD3(0, 0, -1)) < 1e-7) }
        // The first is centred on right ascension 45°.
        #expect(abs(atan2(SkyTile(order: 0, index: 0).centre.y, SkyTile(order: 0, index: 0).centre.x) - .pi / 4) < 1e-12)
    }

    /// The parts of a tile cover exactly its image, and all tiles of an order have the same area.
    @Test func partsFitTogether() {
        for index in stride(from: 0, to: SkyTile.count(order: 4), by: 7) {
            let tile = SkyTile(order: 4, index: index)
            for part in tile.parts {
                #expect(part.ancestor(order: 4) == tile)
                let place = part.place(in: tile)
                #expect(place.side == 0.5)
                for (u, v) in [(0.0, 0.0), (1, 0), (0.3, 0.8), (1, 1)] {
                    #expect(simd_length(part.direction(u: u, v: v) - tile.direction(u: place.left + u * place.side, v: place.top + v * place.side)) < 1e-9)
                }
            }
            let deep = SkyTile(order: 9, index: index * 1_024 + 677), place = deep.place(in: tile)
            #expect(simd_length(deep.centre - tile.direction(u: place.left + place.side / 2, v: place.top + place.side / 2)) < 1e-12)
            // Area from the two diagonals' cross product, good to a few percent for small tiles.
            let small = SkyTile(order: 7, index: index * 64), diagonals = (small.direction(u: 1, v: 1) - small.direction(u: 0, v: 0), small.direction(u: 1, v: 0) - small.direction(u: 0, v: 1))
            #expect(abs(simd_length(simd_cross(diagonals.0, diagonals.1)) / 2 / (4 * .pi / Double(SkyTile.count(order: 7))) - 1) < 0.03)
        }
    }

    @Test func builtInMapHasEveryTile() throws {
        let map = try SurveyMap(contentsOf: file)
        #expect(map.orders == 1...3)
        for order in map.orders {
            for index in 0..<SkyTile.count(order: order) { #expect(try #require(map.image(SkyTile(order: order, index: index))).starts(with: [0xFF, 0xD8, 0xFF])) }
        }
        #expect(map.image(SkyTile(order: 4, index: 0)) == nil && map.image(SkyTile(order: 1, index: 48)) == nil && map.image(SkyTile(order: 3, index: -1)) == nil)
    }

    @Test func brokenFilesAreRefused() throws {
        let whole = try Data(contentsOf: file, options: .alwaysMapped), url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).tiles")
        defer { try? FileManager.default.removeItem(at: url) }
        var moved = whole.prefix(40_000)
        moved[20] ^= 0x7F
        for bad in [Data(), Data("COSMOSKY".utf8), whole.prefix(100), whole.prefix(200_000), moved] {
            try Data(bad).write(to: url)
            #expect(throws: (any Error).self) { try SurveyMap(contentsOf: url) }
        }
    }
}
