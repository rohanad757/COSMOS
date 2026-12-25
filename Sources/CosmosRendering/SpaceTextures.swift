import CoreGraphics
import Foundation
import ImageIO
import Metal

/// Reads the two special pictures of the 3D view.
public enum SpaceTextures {
    /// The sky in ASTC blocks of 4 x 4 pixels: one file after the other, each half as wide as the one before. The GPU reads
    /// this format directly, so the sky needs a quarter of the usual memory and no decoding.
    @concurrent public static func milkyWay(contentsOf url: URL, device: any MTLDevice) async throws -> any MTLTexture {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        var levels: [(width: Int, height: Int, start: Int)] = [], place = 0
        while place < data.count {
            guard data.count - place > 16 else { throw CocoaError(.fileReadCorruptFile) }
            let header = [UInt8](data[place..<place + 16])
            func size(_ at: Int) -> Int { Int(header[at]) | Int(header[at + 1]) << 8 | Int(header[at + 2]) << 16 }
            let width = size(7), height = size(10), length = width * height // 16 bytes for 16 pixels
            guard header.prefix(7) == [0x13, 0xAB, 0xA1, 0x5C, 4, 4, 1], size(13) == 1, width % 4 == 0, height % 4 == 0, length > 0,
                  width <= 16_384, height <= 16_384, data.count - place - 16 >= length,
                  levels.last.map({ width == $0.width / 2 && height == $0.height / 2 }) ?? true else { throw CocoaError(.fileReadCorruptFile) }
            levels.append((width, height, place + 16))
            place += 16 + length
        }
        guard let first = levels.first else { throw CocoaError(.fileReadCorruptFile) }
        let descriptor = MTLTextureDescriptor()
        descriptor.pixelFormat = .astc_4x4_srgb
        descriptor.width = first.width
        descriptor.height = first.height
        descriptor.mipmapLevelCount = levels.count
        descriptor.usage = .shaderRead
        guard device.supportsFamily(.apple2), let texture = device.makeTexture(descriptor: descriptor) else { throw MetalContextError.commandFailed("sky texture") }
        data.withUnsafeBytes { bytes in
            for (index, level) in levels.enumerated() {
                texture.replace(region: MTLRegionMake2D(0, 0, level.width, level.height), mipmapLevel: index,
                                withBytes: bytes.baseAddress! + level.start, bytesPerRow: level.width / 4 * 16)
            }
        }
        return texture
    }

    /// One row of pixels: the colour of the rings from the inside out, and in the last channel how much of the ring is there.
    @MainActor public static func ringScan(contentsOf url: URL, context: MetalContext) throws -> any MTLTexture {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.height == 1, image.bitsPerPixel == 32, image.alphaInfo == .last, let data = image.dataProvider?.data as Data?, data.count >= image.width * 4 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: image.width, height: 1, mipmapped: true)
        guard let texture = context.device.makeTexture(descriptor: descriptor), let commands = context.queue.makeCommandBuffer(),
              let encoder = commands.makeBlitCommandEncoder() else { throw MetalContextError.commandFailed("ring texture") }
        data.withUnsafeBytes { texture.replace(region: MTLRegionMake2D(0, 0, image.width, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: image.width * 4) }
        encoder.generateMipmaps(for: texture)
        encoder.endEncoding()
        commands.commit()
        return texture
    }
}
