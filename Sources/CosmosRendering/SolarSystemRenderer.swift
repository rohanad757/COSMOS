import CoreGraphics
import Metal
import simd

/// Draws a `SolarSystemScene`. Planets are not meshes: the GPU works out for every pixel where the line of sight meets the
/// body, so outlines are exact at any size, and rings and shadows follow from the same geometry.
@MainActor public final class SolarSystemRenderer {
    public static let pixelFormat = MTLPixelFormat.bgra8Unorm_srgb
    public static let depthFormat = MTLPixelFormat.depth32Float
    /// Bodies are never drawn smaller than this, in points, so that they can be found. Such dots are not to scale.
    public nonisolated static let dotRadius = 2.5

    // These mirror SolarSystem.metal.
    private struct Uniforms { var toView: simd_float4x4, viewport: SIMD4<Float>, sky: SIMD4<Float>, ship: SIMD4<Float> }
    private struct GalaxyData { var toDisc: simd_float4x4, camera: SIMD4<Float>, bulge: SIMD4<Float>, heights: SIMD4<Float>, turn: SIMD4<Float> }
    private struct BodyData {
        var toFixed: simd_float4x4
        var bounds: SIMD4<Float>, centre: SIMD4<Float>, colour: SIMD4<Float>, light: SIMD4<Float>, caster: SIMD4<Float>, shape: SIMD4<Float>, surface: SIMD4<Float>
    }

    private let context: MetalContext
    private let stars, bodies, dots, lines, rings, text, blackHoles, galaxies, galaxyLight: any MTLRenderPipelineState
    private let writesDepth, testsDepth, ignoresDepth: any MTLDepthStencilState
    private let labels: LabelTextures
    private let maps: SurfaceMapStore?
    /// Bound where a body has no map, because Metal wants something there.
    private let blank: any MTLTexture
    private let appearance, distances: any MTLBuffer
    private let shapes: [(shape: GalaxyShape, map: any MTLTexture)]
    /// The galaxies of this picture, small.
    private var galaxyPicture: (any MTLTexture)?
    private var directions: (any MTLBuffer)?
    private let starCount: Int

    public var device: any MTLDevice { context.device }

    /// `stars` holds linear RGB and the magnitude of each star, brightest first.
    /// `distances` are their light-years from the Sun, 0 where unknown; without them all count as endlessly far.
    /// Without `maps`, all bodies are plain.
    public init(context: MetalContext, stars appearance: [SIMD4<Float>], distances: [Float]? = nil, maps: SurfaceMapStore? = nil,
                galaxies shapes: [GalaxyShape] = []) throws {
        precondition(distances.map { $0.count == appearance.count } ?? true)
        func pipeline(_ name: String, vertex: String? = nil, format: MTLPixelFormat = SolarSystemRenderer.pixelFormat, hasDepth: Bool = true) throws -> any MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = try context.function("\(vertex ?? name)Vertex")
            descriptor.fragmentFunction = try context.function("\(name)Fragment")
            if hasDepth { descriptor.depthAttachmentPixelFormat = Self.depthFormat }
            let colour = descriptor.colorAttachments[0]!
            colour.pixelFormat = format
            colour.isBlendingEnabled = true // premultiplied colour
            colour.sourceRGBBlendFactor = .one
            colour.destinationRGBBlendFactor = .oneMinusSourceAlpha
            colour.sourceAlphaBlendFactor = .one
            colour.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try context.device.makeRenderPipelineState(descriptor: descriptor)
        }
        /// Depth is 1 km / distance: larger is nearer. Float32 then keeps the same relative precision at every distance.
        func depth(_ compare: MTLCompareFunction, writes: Bool) throws -> any MTLDepthStencilState {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.depthCompareFunction = compare
            descriptor.isDepthWriteEnabled = writes
            guard let state = context.device.makeDepthStencilState(descriptor: descriptor) else { throw MetalContextError.commandFailed("depth state") }
            return state
        }
        stars = try pipeline("backgroundStar")
        bodies = try pipeline("body")
        dots = try pipeline("dot", vertex: "body")
        lines = try pipeline("path")
        rings = try pipeline("selection")
        text = try pipeline("label")
        blackHoles = try pipeline("blackHole", vertex: "body")
        galaxies = try pipeline("galaxy", format: .rgba16Float, hasDepth: false)
        galaxyLight = try pipeline("galaxyLight", vertex: "galaxy")
        writesDepth = try depth(.greaterEqual, writes: true)
        testsDepth = try depth(.greaterEqual, writes: false)
        ignoresDepth = try depth(.always, writes: false)
        guard let buffer = context.device.makeBuffer(bytes: appearance, length: MemoryLayout<SIMD4<Float>>.stride * appearance.count),
              let away = context.device.makeBuffer(bytes: distances ?? Array(repeating: 0, count: appearance.count), length: MemoryLayout<Float>.stride * appearance.count) else {
            throw MetalContextError.commandFailed("star buffer")
        }
        self.distances = away
        self.shapes = try shapes.map { shape in
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba32Float, width: shape.side, height: shape.side, mipmapped: false)
            // Half precision would do, but Swift has no simple way to write it. Only formats with 16 bits can be smoothed everywhere.
            guard context.device.supports32BitFloatFiltering, let map = context.device.makeTexture(descriptor: descriptor) else { throw MetalContextError.commandFailed("galaxy map") }
            map.replace(region: MTLRegionMake2D(0, 0, shape.side, shape.side), mipmapLevel: 0, withBytes: shape.map, bytesPerRow: shape.side * MemoryLayout<SIMD4<Float>>.stride)
            return (shape, map)
        }
        let one = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: 1, height: 1, mipmapped: false)
        guard let blank = context.device.makeTexture(descriptor: one) else { throw MetalContextError.commandFailed("blank map") }
        self.blank = blank
        self.maps = maps
        self.appearance = buffer
        starCount = appearance.count
        self.context = context
        labels = LabelTextures(device: context.device)
    }

    /// Unit vectors on ICRS axes, in the same order as the stars given at the start.
    public func setDirections(_ values: [SIMD3<Float>]) {
        precondition(values.count == starCount)
        directions = context.device.makeBuffer(bytes: values, length: MemoryLayout<SIMD3<Float>>.stride * values.count)
    }

    public func makeCommandBuffer() -> (any MTLCommandBuffer)? { context.queue.makeCommandBuffer() }

    /// `size` is in points, `scale` in pixels per point. The pass needs a depth attachment.
    public func draw(_ scene: SolarSystemScene, size: CGSize, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) {
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.0016, green: 0.0025, blue: 0.0062, alpha: 1)
        pass.colorAttachments[0].loadAction = .clear
        pass.depthAttachment.clearDepth = 0
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        guard size.width > 0, size.height > 0 else { return }
        let focal = OrbitCamera.focalLength(in: size)
        var uniforms = Uniforms(toView: float4x4(scene.toView),
                                viewport: SIMD4(Float(size.width * scale), Float(size.height * scale), Float(focal * scale), Float(scale)),
                                sky: SIMD4(Float(scene.faintestStar), 0, 0, 0), ship: SIMD4(SIMD3<Float>(scene.fromSun), Float(scene.unplacedStars)))
        let galaxies = drawGalaxies(of: scene, uniforms: uniforms, commands: commands)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)

        if let directions {
            encoder.setDepthStencilState(ignoresDepth)
            encoder.setRenderPipelineState(stars)
            encoder.setVertexBuffer(directions, offset: 0, index: 1)
            encoder.setVertexBuffer(appearance, offset: 0, index: 2)
            encoder.setVertexBuffer(distances, offset: 0, index: 3)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: starCount)
        }
        if let galaxies {
            encoder.setDepthStencilState(ignoresDepth)
            encoder.setRenderPipelineState(galaxyLight)
            encoder.setFragmentTexture(galaxies, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        encoder.setDepthStencilState(writesDepth)
        // Furthest first, because soft edges blend with what is behind them.
        for body in scene.bodies.sorted(by: { simd_length_squared($0.centre) > simd_length_squared($1.centre) }) {
            draw(body, in: scene, size: size, scale: scale, focal: focal, with: encoder)
        }
        encoder.setDepthStencilState(testsDepth)
        encoder.setRenderPipelineState(lines)
        for path in scene.paths where path.points.count > 1 {
            guard let buffer = context.device.makeBuffer(bytes: path.points, length: MemoryLayout<SIMD4<Float>>.stride * path.points.count) else { continue }
            var colour = SIMD4(path.colour, 1)
            encoder.setVertexBuffer(buffer, offset: 0, index: 1)
            encoder.setVertexBytes(&colour, length: MemoryLayout<SIMD4<Float>>.stride, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: path.points.count - 1)
        }
        encoder.setDepthStencilState(ignoresDepth)
        if let selection = scene.selection {
            var ring = SIMD4(Float(selection.centre.x * scale), Float(selection.centre.y * scale), Float(selection.radius * scale), 0)
            encoder.setRenderPipelineState(rings)
            encoder.setVertexBytes(&ring, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        encoder.setRenderPipelineState(text)
        labels.draw(scene.labels, size: size, scale: scale, with: encoder)
        encoder.endEncoding()
    }

    /// Into a picture of a quarter of the size, which is enough for something without sharp edges.
    private func drawGalaxies(of scene: SolarSystemScene, uniforms: Uniforms, commands: any MTLCommandBuffer) -> (any MTLTexture)? {
        guard !scene.galaxies.isEmpty else {
            galaxyPicture = nil
            return nil
        }
        let width = max(1, Int(uniforms.viewport.x) / 4), height = max(1, Int(uniforms.viewport.y) / 4)
        if galaxyPicture?.width != width || galaxyPicture?.height != height {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            galaxyPicture = context.device.makeTexture(descriptor: descriptor)
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = galaxyPicture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard galaxyPicture != nil, let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(galaxies)
        var uniforms = uniforms
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        for galaxy in scene.galaxies where shapes.indices.contains(galaxy.shape) {
            let (shape, map) = shapes[galaxy.shape], angle = shape.bulge.angle * .pi / 180
            var data = GalaxyData(toDisc: float4x4(galaxy.toDisc), camera: SIMD4(SIMD3<Float>(galaxy.camera), Float(shape.radius)),
                                  bulge: SIMD4(SIMD3<Float>(shape.bulge.scale), Float(shape.bulge.brightness)),
                                  heights: SIMD4(SIMD3<Float>(shape.heights), Float(galaxy.opacity)), turn: SIMD4(Float(cos(angle)), Float(sin(angle)), Float(galaxy.exposure), 0))
            encoder.setFragmentBytes(&data, length: MemoryLayout<GalaxyData>.stride, index: 1)
            encoder.setFragmentTexture(map, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        encoder.endEncoding()
        return galaxyPicture
    }

    private func draw(_ body: SolarSystemScene.Body, in scene: SolarSystemScene, size: CGSize, scale: Double, focal: Double,
                      with encoder: any MTLRenderCommandEncoder) {
        let view = scene.toView * body.centre, isSun = body.toSun == .zero
        // Close to the camera's plane a body has no useful size, so use the straight distance.
        let drawn = body.radius / max(simd_length(body.centre), body.radius) * focal
        let isDot = drawn < Self.dotRadius
        if isDot, body.isBlackHole { return } // there is nothing to see from afar
        // Also for bodies out of sight, so that turning the camera does not show them without a map.
        let map = isDot ? nil : body.surface.flatMap { maps?.texture($0.name, pixels: 2 * .pi * drawn * scale) }
        let reach = isDot ? body.radius : body.radius * max(isSun || body.isBlackHole ? 3 : 1, body.rings.map(\.outer).max() ?? 1)
        guard view.z > 0 || !isDot, let area = OrbitCamera.bounds(ofBallAt: view, radius: reach, in: size) else { return }
        var bounds = area.insetBy(dx: -2, dy: -2)
        if isDot { bounds = CGRect(x: area.midX, y: area.midY, width: 0, height: 0).insetBy(dx: -Self.dotRadius * 6, dy: -Self.dotRadius * 6) }

        let sunDistance = simd_length(body.toSun)
        let toSun = isSun ? SIMD3<Double>.zero : body.toSun / sunDistance
        let caster = body.shadowCaster
        var data = BodyData(
            toFixed: float4x4(body.toFixed),
            bounds: SIMD4(Float(bounds.minX), Float(bounds.minY), Float(bounds.maxX), Float(bounds.maxY)) * Float(scale),
            centre: SIMD4(SIMD3<Float>(body.centre), Float(body.radius)), colour: SIMD4(body.colour, isSun ? 1 : 0),
            light: SIMD4(SIMD3<Float>(toSun), isSun ? 0 : Float(scene.solarRadius / sunDistance)),
            // Lengths in units of the radius from here on.
            caster: caster.map { SIMD4(SIMD3<Float>($0.centre / body.radius), Float($0.radius / body.radius)) } ?? .zero,
            shape: SIMD4(Float(body.polarRadius / body.radius), Float(body.gridStep ?? 0), Float(body.rings.count), Float(view.z)),
            surface: SIMD4(map == nil ? 0 : 1, Float((body.surface?.centreLongitude ?? 0) / 360), body.surface?.isPlanetographic == true ? 1 : 0,
                           body.surface?.hasBlueAir == true ? 1 : 0))
        encoder.setRenderPipelineState(isDot ? dots : body.isBlackHole ? blackHoles : bodies)
        encoder.setVertexBytes(&data, length: MemoryLayout<BodyData>.stride, index: 1)
        encoder.setFragmentBytes(&data, length: MemoryLayout<BodyData>.stride, index: 1)
        var rings = body.rings.map { SIMD4(Float($0.inner), Float($0.outer), Float($0.opticalDepth), 0) }
        if rings.isEmpty { rings = [.zero] }
        encoder.setFragmentTexture(map ?? blank, index: 0)
        encoder.setFragmentBytes(&rings, length: MemoryLayout<SIMD4<Float>>.stride * rings.count, index: 2)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    /// Draws off screen and returns BGRA bytes row by row, with the time the GPU took. For tests.
    public func render(_ scene: SolarSystemScene, size: CGSize, scale: Double) throws -> (pixels: [UInt8], gpuTime: Double) {
        try context.renderOffScreen(size: size, scale: scale, format: Self.pixelFormat, depthFormat: Self.depthFormat) { pass, commands in
            draw(scene, size: size, scale: scale, into: pass, commands: commands)
        }
    }
}
