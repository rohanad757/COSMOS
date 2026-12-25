import CoreGraphics
import ImageIO
import Metal

/// Loads surface maps in the background, in two sizes: a small one that stays, and the full one only
/// while it is large on screen. The full surface maps together would need about 500 MB.
@MainActor public final class SurfaceMapStore {
    private struct Entry {
        var small: (any MTLTexture)?, full: (any MTLTexture)?
        var loading: Task<Void, Never>?
        var hasFailed = false
    }

    /// Pixels along the longer side of the small version.
    private let smallWidth: Int
    private let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let locate: (String) throws -> URL
    private var entries: [String: Entry] = [:]
    /// Called when a map has arrived and a new picture would look better.
    public var changed: () -> Void = {}
    public var failed: (String, any Error) -> Void = { _, _ in }

    public init(context: MetalContext, smallWidth: Int = 1_024, locate: @escaping (String) throws -> URL) {
        self.smallWidth = smallWidth
        device = context.device
        queue = context.queue
        self.locate = locate
    }

    /// The best version available now. `pixels` is how many pixels the whole equator would cover; it decides which
    /// version is wanted, and starts loading it.
    func texture(_ name: String, pixels: Double) -> (any MTLTexture)? {
        var entry = entries[name] ?? Entry()
        // The gap between the two limits prevents loading and dropping again and again at the border.
        if pixels < Double(smallWidth) * 0.7 { entry.full = nil }
        let wantsFull = pixels > Double(smallWidth) && entry.small != nil && entry.full == nil
        if entry.loading == nil, !entry.hasFailed, entry.small == nil || wantsFull {
            let width = entry.small == nil ? smallWidth : nil
            entry.loading = Task { await self.load(name, width: width) }
        }
        entries[name] = entry
        return entry.full ?? entry.small
    }

    /// Drops the full versions of everything that is not in `names`.
    func keepFull(only names: Set<String>) {
        for name in entries.keys where !names.contains(name) { entries[name]?.full = nil }
    }

    private func load(_ name: String, width: Int?) async {
        do {
            let texture = try await Self.read(locate(name), width: width, device: device, queue: queue)
            if width == nil { entries[name]?.full = texture } else { entries[name]?.small = texture }
        } catch {
            entries[name]?.hasFailed = true
            failed(name, error)
        }
        entries[name]?.loading = nil
        changed()
    }

    /// Waits for everything that is being loaded. For tests.
    public func finishLoading() async {
        while let task = entries.values.lazy.compactMap(\.loading).first { await task.value }
    }

    /// Memory held by the maps, in bytes.
    public var memory: Int { entries.values.reduce(0) { $0 + ($1.small?.allocatedSize ?? 0) + ($1.full?.allocatedSize ?? 0) } }

    @concurrent private static func read(_ url: URL, width: Int?, device: any MTLDevice, queue: any MTLCommandQueue) async throws -> any MTLTexture {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw CocoaError(.fileReadCorruptFile) }
        return try await read(source, width: width, device: device, queue: queue)
    }

    @concurrent static func read(_ file: Data, device: any MTLDevice, queue: any MTLCommandQueue) async throws -> any MTLTexture {
        guard let source = CGImageSourceCreateWithData(file as CFData, nil) else { throw CocoaError(.fileReadCorruptFile) }
        return try await read(source, width: nil, device: device, queue: queue)
    }

    nonisolated(nonsending) private static func read(_ source: CGImageSource, width: Int?, device: any MTLDevice, queue: any MTLCommandQueue) async throws -> any MTLTexture {
        let image = if let width {
            CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                            kCGImageSourceThumbnailMaxPixelSize: width] as CFDictionary)
        } else {
            CGImageSourceCreateImageAtIndex(source, 0, nil)
        }
        guard let image else { throw CocoaError(.fileReadCorruptFile) }
        // The picture is decoded straight into memory that the GPU can copy from.
        let row = image.width * 4
        guard let buffer = device.makeBuffer(length: row * image.height, options: .storageModeShared),
              let context = CGContext(data: buffer.contents(), width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: row,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else {
            throw MetalContextError.commandFailed("map buffer")
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: image.width, height: image.height, mipmapped: true)
        descriptor.storageMode = .private
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor), let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeBlitCommandEncoder() else { throw MetalContextError.commandFailed("map texture") }
        encoder.copy(from: buffer, sourceOffset: 0, sourceBytesPerRow: row, sourceBytesPerImage: row * image.height,
                     sourceSize: MTLSize(width: image.width, height: image.height, depth: 1),
                     to: texture, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        encoder.generateMipmaps(for: texture)
        encoder.endEncoding()
        commands.commit()
        await commands.completed()
        if let error = commands.error { throw MetalContextError.commandFailed(error.localizedDescription) }
        return texture
    }
}
