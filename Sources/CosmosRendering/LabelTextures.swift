import CoreGraphics
import CoreText
import Foundation
import Metal

/// Text drawn once with Core Text and kept as a texture.
@MainActor final class LabelTextures {
    private struct Key: Hashable { let text: String, size: Double, scale: Double, spacing: Double, isBold: Bool }

    private let device: any MTLDevice
    private var cache: [Key: any MTLTexture] = [:]

    init(device: any MTLDevice) { self.device = device }

    /// The texture holds coverage only. The colour is applied while drawing.
    func texture(for text: String, size: Double, scale: Double, spacing: Double = 0, isBold: Bool = false) -> (any MTLTexture)? {
        let key = Key(text: text, size: size, scale: scale, spacing: spacing, isBold: isBold)
        if let texture = cache[key] { return texture }
        // Zooming through star numbers creates many labels. Starting again is simpler than tracking their age.
        if cache.count > 1_000 { cache.removeAll() }

        let font = CTFontCreateUIFontForLanguage(isBold ? .emphasizedSystem : .system, size * scale, nil) ?? CTFontCreateWithName("Helvetica" as CFString, size * scale, nil)
        let attributes = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(gray: 1, alpha: 1), kCTKernAttributeName: spacing * size * scale as CFNumber] as CFDictionary
        guard let string = CFAttributedStringCreate(nil, text as CFString, attributes) else { return nil }
        let line = CTLineCreateWithAttributedString(string)
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = Int(CTLineGetTypographicBounds(line, &ascent, &descent, nil).rounded(.up)) + 4, height = Int((ascent + descent).rounded(.up)) + 4
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.textPosition = CGPoint(x: 2, y: descent + 2)
        CTLineDraw(line, context)

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width, height: height, mipmapped: false)
        guard let pixels = context.data, let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: pixels, bytesPerRow: context.bytesPerRow)
        cache[key] = texture
        return texture
    }

    /// Places labels in order and leaves out those that would cover an earlier one. The label pipeline must be set.
    func draw(_ labels: [SkyScene.Label], size: CGSize, scale: Double, with encoder: any MTLRenderCommandEncoder) {
        var used: [CGRect] = []
        for label in labels {
            guard let texture = texture(for: label.text, size: label.size, scale: scale, spacing: label.spacing, isBold: label.isBold) else { continue }
            let extent = CGSize(width: Double(texture.width) / scale, height: Double(texture.height) / scale)
            var origin = CGPoint(x: label.anchor.x, y: label.anchor.y - extent.height / 2)
            switch label.placement {
            case .centred, .near: origin.x -= extent.width / 2
            case .rightOf(let gap): origin.x += gap
            }
            var shifts = [0.0]
            if case .near = label.placement { shifts += [1, -1, 2, -2].map { $0 * extent.height } }
            let frames = shifts.map { CGRect(origin: origin, size: extent).offsetBy(dx: 0, dy: $0) }
            guard let frame = frames.first(where: { frame in !used.contains { $0.intersects(frame) } }),
                  frame.intersects(CGRect(origin: .zero, size: size)) else { continue }
            origin = frame.origin
            used.append(frame)
            // Whole pixels keep the text sharp.
            var data = [SIMD4(Float((origin.x * scale).rounded()), Float((origin.y * scale).rounded()), Float(texture.width), Float(texture.height)),
                        SIMD4(label.colour.x * label.colour.w, label.colour.y * label.colour.w, label.colour.z * label.colour.w, label.colour.w)]
            encoder.setVertexBytes(&data, length: MemoryLayout<SIMD4<Float>>.stride * 2, index: 1)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }
}
