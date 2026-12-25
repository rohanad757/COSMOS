import CoreGraphics
import Metal
import simd

/// Draws a `SkyScene` with Metal. The GPU places every star; everything else arrives ready to draw.
@MainActor public final class SkyRenderer {
    public static let pixelFormat = MTLPixelFormat.bgra8Unorm_srgb

    // Mirrors `Uniforms` in Sky.metal.
    private struct Uniforms {
        var fromICRS: simd_float4x4, toView: simd_float4x4, toEquatorial: simd_float4x4
        var viewport: SIMD4<Float>, sky: SIMD4<Float>, grid: SIMD4<Float>
    }
    private struct MarkData { var place: SIMD4<Float>, style: SIMD4<Float>, colour: SIMD4<Float> }
    private struct SpriteData { var centre: SIMD4<Float>, colour: SIMD4<Float>, light: SIMD4<Float> }

    private let context: MetalContext
    private let background, ground, stars, lines, marks, sprites, text, pictures: any MTLRenderPipelineState
    private let magnitudes: [Float]
    private let appearance: any MTLBuffer
    private var directions: (any MTLBuffer)?
    private var figures: (any MTLBuffer)?, borders: (any MTLBuffer)?

    private static let figureColour = SIMD4<Float>(0.10, 0.17, 0.24, 0.85), borderColour = SIMD4<Float>(0.15, 0.075, 0.04, 0.8)
    private let labels: LabelTextures
    private let pictureStore: SurfaceMapStore?
    private let pictureTriangles: any MTLBuffer
    private var pictureGrids: (any MTLBuffer)?

    public var device: any MTLDevice { context.device }

    /// `stars` holds linear RGB and the magnitude of each star, brightest first. Without `pictures`, none are drawn.
    public init(context: MetalContext, stars appearance: [SIMD4<Float>], pictures pictureStore: SurfaceMapStore? = nil) throws {
        func pipeline(_ vertex: String, _ fragment: String, over: Bool) throws -> any MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = try context.function(vertex)
            descriptor.fragmentFunction = try context.function(fragment)
            let colour = descriptor.colorAttachments[0]!
            colour.pixelFormat = Self.pixelFormat
            colour.isBlendingEnabled = true
            // Everything uses premultiplied colour, except the ground.
            colour.sourceRGBBlendFactor = over ? .sourceAlpha : .one
            colour.destinationRGBBlendFactor = .oneMinusSourceAlpha
            colour.sourceAlphaBlendFactor = .one
            colour.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try context.device.makeRenderPipelineState(descriptor: descriptor)
        }
        background = try pipeline("fullScreenVertex", "backgroundFragment", over: false)
        ground = try pipeline("fullScreenVertex", "groundFragment", over: true)
        stars = try pipeline("starVertex", "starFragment", over: false)
        lines = try pipeline("lineVertex", "lineFragment", over: false)
        marks = try pipeline("markVertex", "markFragment", over: false)
        sprites = try pipeline("spriteVertex", "spriteFragment", over: false)
        text = try pipeline("labelVertex", "labelFragment", over: false)
        pictures = try pipeline("pictureVertex", "pictureFragment", over: false)
        let side = SkyScene.pictureSquares
        let triangles = (0..<side * side).flatMap { square -> [UInt16] in
            let first = square / side * (side + 1) + square % side
            return [first, first + 1, first + side + 1, first + 1, first + side + 2, first + side + 1].map(UInt16.init)
        }
        guard let triangleBuffer = context.device.makeBuffer(bytes: triangles, length: MemoryLayout<UInt16>.stride * triangles.count) else {
            throw MetalContextError.commandFailed("picture buffer")
        }
        pictureTriangles = triangleBuffer
        self.pictureStore = pictureStore
        guard let buffer = context.device.makeBuffer(bytes: appearance, length: MemoryLayout<SIMD4<Float>>.stride * appearance.count) else {
            throw MetalContextError.commandFailed("star buffer")
        }
        self.appearance = buffer
        self.context = context
        magnitudes = appearance.map(\.w)
        labels = LabelTextures(device: context.device)
    }

    /// Unit vectors on ICRS axes, in the same order as the stars given at the start.
    public func setDirections(_ values: [SIMD3<Float>]) {
        precondition(values.count == magnitudes.count)
        // A new buffer each time, because the GPU may still be reading the old one.
        directions = context.device.makeBuffer(bytes: values, length: MemoryLayout<SIMD3<Float>>.stride * values.count)
    }

    /// Constellation lines and borders. Every two unit vectors on ICRS axes are the ends of one short piece.
    public func setLines(figures: [SIMD3<Float>], borders: [SIMD3<Float>]) {
        func buffer(_ ends: [SIMD3<Float>]) -> (any MTLBuffer)? {
            ends.isEmpty ? nil : context.device.makeBuffer(bytes: ends, length: MemoryLayout<SIMD3<Float>>.stride * (ends.count / 2 * 2))
        }
        self.figures = buffer(figures)
        self.borders = buffer(borders)
    }

    /// Unit vectors on ICRS axes for the corners of each picture's squares: row by row from the top left, one picture after another.
    public func setPictureGrids(_ corners: [SIMD3<Float>]) {
        pictureGrids = corners.isEmpty ? nil : context.device.makeBuffer(bytes: corners, length: MemoryLayout<SIMD3<Float>>.stride * corners.count)
    }

    /// `size` is in points, `scale` in pixels per point.
    public func draw(_ scene: SkyScene, size: CGSize, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) {
        guard size.width > 0, size.height > 0, let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms = Uniforms(
            fromICRS: float4x4(scene.fromICRS), toView: float4x4(scene.camera.toView), toEquatorial: float4x4(scene.toEquatorial),
            viewport: SIMD4(Float(size.width * scale), Float(size.height * scale), Float(2 * scene.camera.focalLength(in: size) * scale), Float(scale)),
            sky: SIMD4(Float(scene.faintestMagnitude), scene.isHorizontal ? 1 : 0, scene.showsGround ? 1 : 0, 0),
            grid: SIMD4(Float(scene.frameGridStep ?? 0), Float(scene.equatorialGridStep ?? 0), scene.showsGround ? 0.94 : 0, scene.isHorizontal ? 1 : 0))
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)

        encoder.setRenderPipelineState(background)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        drawPictures(scene.pictures, scale: scale, with: encoder)
        if scene.showsBorders { drawLines(borders, colour: Self.borderColour, with: encoder) }
        if scene.showsFigures { drawLines(figures, colour: Self.figureColour, with: encoder) }

        drawMarks(scene.marks, scale: scale, with: encoder)

        let count = starCount(brighterThan: Float(scene.faintestMagnitude))
        if let directions, count > 0 {
            encoder.setRenderPipelineState(stars)
            encoder.setVertexBuffer(directions, offset: 0, index: 1)
            encoder.setVertexBuffer(appearance, offset: 0, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }

        encoder.setRenderPipelineState(sprites)
        draw(scene.sprites.filter { $0.kind != .ring }, scale: scale, with: encoder)
        if scene.isHorizontal {
            encoder.setRenderPipelineState(ground)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        encoder.setRenderPipelineState(sprites)
        draw(scene.sprites.filter { $0.kind == .ring }, scale: scale, with: encoder)
        drawLabels(scene.labels, size: size, scale: scale, with: encoder)
        encoder.endEncoding()
    }

    private func drawPictures(_ scene: [SkyScene.Picture], scale: Double, with encoder: any MTLRenderCommandEncoder) {
        guard let pictureStore else { return }
        pictureStore.keepFull(only: Set(scene.map(\.name)))
        guard let pictureGrids, !scene.isEmpty else { return }
        let corners = (SkyScene.pictureSquares + 1) * (SkyScene.pictureSquares + 1)
        encoder.setRenderPipelineState(pictures)
        for picture in scene {
            let start = picture.grid * corners * MemoryLayout<SIMD3<Float>>.stride
            guard start + corners * MemoryLayout<SIMD3<Float>>.stride <= pictureGrids.length,
                  let texture = pictureStore.texture(picture.name, pixels: picture.length * scale) else { continue }
            var opacity = SIMD4<Float>(picture.opacity, 0, 0, 0)
            encoder.setVertexBuffer(pictureGrids, offset: start, index: 1)
            encoder.setFragmentBytes(&opacity, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: SkyScene.pictureSquares * SkyScene.pictureSquares * 6, indexType: .uint16,
                                          indexBuffer: pictureTriangles, indexBufferOffset: 0)
        }
    }

    private func drawLines(_ ends: (any MTLBuffer)?, colour: SIMD4<Float>, with encoder: any MTLRenderCommandEncoder) {
        guard let ends else { return }
        var colour = colour
        encoder.setRenderPipelineState(lines)
        encoder.setVertexBuffer(ends, offset: 0, index: 1)
        encoder.setVertexBytes(&colour, length: MemoryLayout<SIMD4<Float>>.stride, index: 2)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: ends.length / MemoryLayout<SIMD3<Float>>.stride / 2)
    }

    private func drawMarks(_ scene: [SkyScene.Mark], scale: Double, with encoder: any MTLRenderCommandEncoder) {
        let data = scene.map { mark in
            MarkData(place: SIMD4(Float(mark.centre.x * scale), Float(mark.centre.y * scale), Float(mark.semiMajor * scale), Float(mark.semiMinor * scale)),
                     style: SIMD4(Float(mark.angle), Float(mark.style.rawValue), 0, 0), colour: SIMD4(mark.colour, 1))
        }
        guard !data.isEmpty, let buffer = context.device.makeBuffer(bytes: data, length: MemoryLayout<MarkData>.stride * data.count) else { return }
        encoder.setRenderPipelineState(marks)
        encoder.setVertexBuffer(buffer, offset: 0, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: data.count)
    }

    private func draw(_ sprites: [SkyScene.Sprite], scale: Double, with encoder: any MTLRenderCommandEncoder) {
        for sprite in sprites {
            var data = SpriteData(centre: SIMD4(Float(sprite.centre.x * scale), Float(sprite.centre.y * scale), Float(sprite.radius * scale), Float(sprite.kind.rawValue)),
                                  colour: SIMD4(sprite.colour, 1), light: SIMD4(sprite.light, 0))
            encoder.setVertexBytes(&data, length: MemoryLayout<SpriteData>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    private func drawLabels(_ scene: [SkyScene.Label], size: CGSize, scale: Double, with encoder: any MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(text)
        labels.draw(scene, size: size, scale: scale, with: encoder)
    }

    public func makeCommandBuffer() -> (any MTLCommandBuffer)? { context.queue.makeCommandBuffer() }

    private func starCount(brighterThan limit: Float) -> Int {
        var low = 0, high = magnitudes.count
        while low < high {
            let middle = (low + high) / 2
            if magnitudes[middle] < limit { low = middle + 1 } else { high = middle }
        }
        return low
    }

    /// Draws off screen and returns BGRA bytes row by row, with the time the GPU took. For tests.
    public func render(_ scene: SkyScene, size: CGSize, scale: Double) throws -> (pixels: [UInt8], gpuTime: Double) {
        try context.renderOffScreen(size: size, scale: scale, format: Self.pixelFormat, depthFormat: nil) { pass, commands in
            draw(scene, size: size, scale: scale, into: pass, commands: commands)
        }
    }
}

extension float4x4 {
    init(_ m: simd_double3x3) {
        self.init(SIMD4(SIMD3<Float>(m.columns.0), 0), SIMD4(SIMD3<Float>(m.columns.1), 0), SIMD4(SIMD3<Float>(m.columns.2), 0), SIMD4(0, 0, 0, 1))
    }
}
