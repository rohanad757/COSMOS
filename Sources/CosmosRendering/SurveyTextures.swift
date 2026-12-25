import Foundation
import Metal
import simd

/// Holds the images of the sky survey that are on screen. Until a sharp one has arrived, a part of a coarser one takes its place.
@MainActor public final class SurveyTextures {
    private struct Entry {
        var texture: (any MTLTexture)?
        var loading: Task<Void, Never>?
        var retry = Date.distantPast
        var lastUse = 0
    }

    private let device: any MTLDevice, queue: any MTLCommandQueue
    private let read: @Sendable (SkyTile) async -> Data?
    /// Always available, unlike the finer ones.
    private let builtIn: ClosedRange<Int>
    private var entries: [SkyTile: Entry] = [:]
    private var grids: [SkyTile: (corners: any MTLBuffer, lastUse: Int)] = [:]
    private var frame = 0
    /// Called when an image has arrived and a new picture would look better.
    public var changed: () -> Void = {}

    private static let keptTiles = 160, loadsAtOnce = 6, secondsUntilRetry = 20.0

    /// `read` returns the JPEG file of a tile, or nil when it cannot be had now.
    public init(context: MetalContext, builtIn: ClosedRange<Int>, read: @escaping @Sendable (SkyTile) async -> Data?) {
        device = context.device
        queue = context.queue
        self.builtIn = builtIn
        self.read = read
    }

    struct Piece { let corners: any MTLBuffer, texture: any MTLTexture, place: SIMD4<Float> }

    /// What to draw for `tiles`, the most important first, and starts loading what is missing. Each place in the sky is covered once at most.
    func pieces(for tiles: [SkyTile]) -> [Piece] {
        frame += 1
        var wanted: [SkyTile] = [], pieces: [Piece] = []
        for tile in tiles {
            var found: (texture: any MTLTexture, tile: SkyTile)?
            for order in stride(from: tile.order, through: builtIn.lowerBound, by: -1) {
                let candidate = tile.ancestor(order: order)
                guard let texture = entries[candidate]?.texture else { continue }
                entries[candidate]?.lastUse = frame
                found = (texture, candidate)
                break
            }
            // Something to look at first, then the details.
            if found == nil, tile.order > builtIn.upperBound { wanted.insert(tile.ancestor(order: builtIn.upperBound), at: 0) }
            if found?.tile != tile { wanted.append(tile) }
            guard let found, let corners = corners(of: tile) else { continue }
            let place = tile.place(in: found.tile)
            pieces.append(Piece(corners: corners, texture: found.texture, place: SIMD4(Float(place.left), Float(place.top), Float(place.side), 0)))
        }
        load(wanted)
        forget()
        return pieces
    }

    private func load(_ wanted: [SkyTile]) {
        let needed = Set(wanted), now = Date.now
        for (tile, entry) in entries where entry.loading != nil && !needed.contains(tile) { entry.loading?.cancel() } // no longer in view
        var free = Self.loadsAtOnce - entries.values.count { $0.loading != nil }
        for tile in wanted where free > 0 {
            var entry = entries[tile] ?? Entry()
            guard entry.loading == nil, entry.texture == nil, entry.retry < now else { continue }
            entry.lastUse = frame
            entry.loading = Task { [weak self, read, device, queue] in
                var texture: (any MTLTexture)?
                if let file = await read(tile), !Task.isCancelled { texture = try? await SurfaceMapStore.read(file, device: device, queue: queue) }
                self?.finish(tile, texture)
            }
            entries[tile] = entry
            free -= 1
        }
    }

    private func finish(_ tile: SkyTile, _ texture: (any MTLTexture)?) {
        let wasCancelled = entries[tile]?.loading?.isCancelled ?? true
        entries[tile]?.loading = nil
        entries[tile]?.texture = texture
        if texture == nil, !wasCancelled { entries[tile]?.retry = .now + Self.secondsUntilRetry }
        // Also after a failure, so that the next in line gets its turn.
        changed()
    }

    /// Drops what has not been on screen for longest.
    private func forget() {
        let idle = entries.filter { $0.value.lastUse < frame && $0.value.loading == nil }.sorted { $0.value.lastUse < $1.value.lastUse }
        for (tile, _) in idle.prefix(max(0, entries.count - Self.keptTiles)) { entries[tile] = nil }
        if grids.count > 600 { for (tile, grid) in grids where grid.lastUse < frame { grids[tile] = nil } }
    }

    /// Directions on ICRS axes across a tile, row by row from the top left of its image.
    private func corners(of tile: SkyTile) -> (any MTLBuffer)? {
        if let known = grids[tile] {
            grids[tile]?.lastUse = frame
            return known.corners
        }
        let side = SkyScene.gridSquares
        let values = (0...side).flatMap { row in (0...side).map { SIMD3<Float>(tile.direction(u: Double($0) / Double(side), v: Double(row) / Double(side))) } }
        guard let buffer = device.makeBuffer(bytes: values, length: MemoryLayout<SIMD3<Float>>.stride * values.count) else { return nil }
        grids[tile] = (buffer, frame)
        return buffer
    }

    /// Stops everything, for a view that closes.
    public func cancel() { for entry in entries.values { entry.loading?.cancel() } }

    /// Lets everything that failed be asked for again at once.
    public func retry() { for tile in entries.keys { entries[tile]?.retry = .distantPast } }

    /// Waits for everything that is being loaded. For tests.
    public func finishLoading() async {
        while let task = entries.values.lazy.compactMap(\.loading).first { await task.value }
    }

    /// Bytes held on the graphics chip.
    public var memory: Int { entries.values.reduce(0) { $0 + ($1.texture?.allocatedSize ?? 0) } }
    /// The finest order that is loaded.
    public var finestOrder: Int? { entries.filter { $0.value.texture != nil }.keys.map(\.order).max() }
}
