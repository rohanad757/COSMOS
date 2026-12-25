import Foundation

/// The built-in part of a sky survey: the images of all tiles of the first orders in one file. Scripts/prepare-survey.sh writes it.
///
/// Layout, little-endian: "COSMOSKY", first and last order as UInt32, one UInt64 offset for each tile plus one for the end, then the JPEG files.
public struct SurveyMap: Sendable {
    public enum LoadError: Error, Equatable, Sendable { case invalidFile }

    public let orders: ClosedRange<Int>
    private let data: Data, offsets: [Int]

    public init(contentsOf url: URL) throws {
        data = try Data(contentsOf: url, options: .alwaysMapped)
        guard data.count > 16, data.prefix(8) == Data("COSMOSKY".utf8) else { throw LoadError.invalidFile }
        let numbers = data.withUnsafeBytes { bytes in (0..<2).map { Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: 8 + 4 * $0, as: UInt32.self))) } }
        guard numbers[0] <= numbers[1], numbers[1] <= 6 else { throw LoadError.invalidFile }
        orders = numbers[0]...numbers[1]
        let count = orders.reduce(1) { $0 + SkyTile.count(order: $1) }, start = 16 + 8 * count
        guard data.count >= start else { throw LoadError.invalidFile }
        offsets = data.withUnsafeBytes { bytes in (0..<count).map { Int(truncatingIfNeeded: UInt64(littleEndian: bytes.loadUnaligned(fromByteOffset: 16 + 8 * $0, as: UInt64.self))) } }
        guard offsets.first == start, offsets.last == data.count, zip(offsets, offsets.dropFirst()).allSatisfy({ $0 < $1 }) else { throw LoadError.invalidFile }
    }

    /// The JPEG file of a tile, or nil when its order is not built in.
    public func image(_ tile: SkyTile) -> Data? {
        guard orders.contains(tile.order), (0..<SkyTile.count(order: tile.order)).contains(tile.index) else { return nil }
        let place = (orders.lowerBound..<tile.order).reduce(tile.index) { $0 + SkyTile.count(order: $1) }
        return data.subdata(in: offsets[place]..<offsets[place + 1])
    }
}
