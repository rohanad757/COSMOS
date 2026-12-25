import CoreGraphics
import Metal
import simd

/// Draws a `SkyScene` with Metal: first the light of the sky as floating-point numbers, then the picture for the screen with lines and
/// names over it. The GPU places every star; everything else arrives ready to draw.
@MainActor public final class SkyRenderer {
    public static let pixelFormat = MTLPixelFormat.bgra8Unorm_srgb
    private static let lightFormat = MTLPixelFormat.rgba16Float

    /// `SkyUniforms` in Sky.metal.
    private struct Uniforms {
        var fromICRS: simd_float4x4, toView: simd_float4x4, toEquatorial: simd_float4x4
        var viewport: SIMD4<Float>, sky: SIMD4<Float>, grid: SIMD4<Float>, sun: SIMD4<Float>, moon: SIMD4<Float>, air: SIMD4<Float>
        var slices: SIMD4<Float>, look: SIMD4<Float>, observer: SIMD4<Float>, ground: SIMD4<Float>, landscape: SIMD4<Float>
    }
    private struct MarkData { var place: SIMD4<Float>, style: SIMD4<Float>, colour: SIMD4<Float> }
    private struct SpriteData { var centre: SIMD4<Float>, colour: SIMD4<Float>, light: SIMD4<Float> }
    private struct GlobeData { var bounds: SIMD4<Float>, tint: SIMD4<Float>, squash: SIMD4<Float> }

    private enum Blending { case add, over, coverWithGround }

    private let context: MetalContext
    private let milkyWay, air, ground, stars, faintStars, points, globes, pictures, art: any MTLRenderPipelineState
    private let screen, lines, marks, rings, grid, text: any MTLRenderPipelineState
    private let magnitudes: [Float]
    private let appearance: any MTLBuffer
    private var directions: (any MTLBuffer)?
    private var figures: (any MTLBuffer)?, borders: (any MTLBuffer)?

    private static let figureColour = SIMD4<Float>(0.16, 0.34, 0.52, 0.62), borderColour = SIMD4<Float>(0.34, 0.17, 0.10, 0.55)
    private let labels: LabelTextures
    private let pictureStore: SurfaceMapStore?, maps: SurfaceMapStore?
    private let pictureTriangles: any MTLBuffer
    private var pictureGrids: (any MTLBuffer)?, artGrids: (any MTLBuffer)?
    private var deepStars: [Int: (buffer: any MTLBuffer, magnitudes: [Float])] = [:]
    private var light: (any MTLTexture)?
    /// Bound where something has not been loaded, because Metal wants a texture there.
    private let blank: any MTLTexture
    private var skies: any MTLTexture, passed: any MTLTexture

    /// Files that arrive later. Nil leaves their part out.
    public var skyMap: (any MTLTexture)?, landscape: (any MTLTexture)?, ringScan: (any MTLTexture)?, drawings: (any MTLTexture)?
    private var hasAir = false

    public var device: any MTLDevice { context.device }

    /// `stars` holds linear RGB and the magnitude of each star, brightest first. Without `pictures` and `maps`, no pictures are drawn and planets are plain.
    public init(context: MetalContext, stars appearance: [SIMD4<Float>], pictures pictureStore: SurfaceMapStore? = nil, maps: SurfaceMapStore? = nil) throws {
        func pipeline(_ vertex: String, _ fragment: String, _ blending: Blending, light isLight: Bool) throws -> any MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = try context.function(vertex)
            descriptor.fragmentFunction = try context.function(fragment)
            let colour = descriptor.colorAttachments[0]!
            colour.pixelFormat = isLight ? Self.lightFormat : Self.pixelFormat
            // Everything uses premultiplied colour. The light's alpha says how much ground is in front.
            colour.isBlendingEnabled = true
            colour.sourceRGBBlendFactor = .one
            colour.destinationRGBBlendFactor = blending == .add ? .one : .oneMinusSourceAlpha
            colour.sourceAlphaBlendFactor = .one
            colour.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            if isLight, blending != .coverWithGround { colour.writeMask = [.red, .green, .blue] }
            return try context.device.makeRenderPipelineState(descriptor: descriptor)
        }
        milkyWay = try pipeline("fullScreenVertex", "skyMilkyWayFragment", .add, light: true)
        air = try pipeline("fullScreenVertex", "airFragment", .add, light: true)
        ground = try pipeline("fullScreenVertex", "groundFragment", .coverWithGround, light: true)
        stars = try pipeline("skyStarVertex", "skyStarFragment", .add, light: true)
        faintStars = try pipeline("faintStarVertex", "skyStarFragment", .add, light: true)
        points = try pipeline("spriteVertex", "pointFragment", .add, light: true)
        globes = try pipeline("globeVertex", "globeFragment", .over, light: true)
        pictures = try pipeline("pictureVertex", "pictureFragment", .over, light: true)
        art = try pipeline("pictureVertex", "artFragment", .add, light: true)
        screen = try pipeline("fullScreenVertex", "screenFragment", .over, light: false)
        lines = try pipeline("lineVertex", "lineFragment", .over, light: false)
        marks = try pipeline("markVertex", "markFragment", .over, light: false)
        rings = try pipeline("spriteVertex", "ringFragment", .over, light: false)
        grid = try pipeline("fullScreenVertex", "gridFragment", .over, light: false)
        text = try pipeline("skyLabelVertex", "skyLabelFragment", .over, light: false)
        let side = SkyScene.pictureSquares
        let triangles = (0..<side * side).flatMap { square -> [UInt16] in
            let first = square / side * (side + 1) + square % side
            return [first, first + 1, first + side + 1, first + 1, first + side + 2, first + side + 1].map(UInt16.init)
        }
        guard let triangleBuffer = context.device.makeBuffer(bytes: triangles, length: MemoryLayout<UInt16>.stride * triangles.count),
              let buffer = context.device.makeBuffer(bytes: appearance, length: MemoryLayout<SIMD4<Float>>.stride * appearance.count),
              let blank = Self.texture(context.device, .type2D, (1, 1, 1), [SIMD4(0, 0, 0, 0)]),
              let skies = Self.texture(context.device, .type3D, (1, 1, 1), [SIMD4(0, 0, 0, 0)]) else {
            throw MetalContextError.commandFailed("sky buffers")
        }
        pictureTriangles = triangleBuffer
        self.appearance = buffer
        (self.blank, passed, self.skies) = (blank, blank, skies)
        self.pictureStore = pictureStore
        self.maps = maps
        self.context = context
        magnitudes = appearance.map(\.w)
        labels = LabelTextures(device: context.device)
    }

    private static func texture(_ device: any MTLDevice, _ type: MTLTextureType, _ size: (Int, Int, Int), _ values: [SIMD4<Float>]) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = type
        descriptor.pixelFormat = .rgba16Float
        (descriptor.width, descriptor.height, descriptor.depth) = size
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        let half = values.map { SIMD4<Float16>($0) }
        half.withUnsafeBytes {
            texture.replace(region: MTLRegionMake3D(0, 0, 0, size.0, size.1, size.2), mipmapLevel: 0, slice: 0, withBytes: $0.baseAddress!,
                            bytesPerRow: size.0 * 8, bytesPerImage: size.0 * size.1 * 8)
        }
        return texture
    }

    // MARK: Data

    /// The table of `SkyAtmosphere`: logarithms of luminance by angle from the Sun, altitude and altitude of the Sun, and the light that passes by altitude.
    public func setAir(logLuminance: [SIMD4<Float>], size: (azimuth: Int, altitude: Int, sun: Int), transmittance: [SIMD4<Float>]) throws {
        precondition(logLuminance.count == size.azimuth * size.altitude * size.sun && transmittance.count == size.altitude)
        guard let skies = Self.texture(device, .type3D, (size.azimuth, size.altitude, size.sun), logLuminance),
              let passed = Self.texture(device, .type2D, (size.altitude, 1, 1), transmittance) else { throw MetalContextError.commandFailed("sky table") }
        (self.skies, self.passed, hasAir) = (skies, passed, true)
    }

    /// Unit vectors on ICRS axes, in the same order as the stars given at the start.
    public func setDirections(_ values: [SIMD3<Float>]) {
        precondition(values.count == magnitudes.count)
        // A new buffer each time, because the GPU may still be reading the old one.
        directions = context.device.makeBuffer(bytes: values, length: MemoryLayout<SIMD3<Float>>.stride * values.count)
    }

    /// Two values for each star: its direction on ICRS axes and magnitude, then its colour. Brightest first. Nil removes the cell.
    public func setDeepStars(_ values: [SIMD4<Float>]?, cell: Int) {
        guard let values, !values.isEmpty, let buffer = device.makeBuffer(bytes: values, length: MemoryLayout<SIMD4<Float>>.stride * values.count) else {
            deepStars[cell] = nil
            return
        }
        deepStars[cell] = (buffer, stride(from: 0, to: values.count, by: 2).map { values[$0].w })
    }

    /// Constellation lines and borders. Every two unit vectors on ICRS axes are the ends of one short piece.
    public func setLines(figures: [SIMD3<Float>], borders: [SIMD3<Float>]) {
        self.figures = buffer(figures)
        self.borders = buffer(borders)
    }

    /// Unit vectors on ICRS axes for the corners of each picture's squares: row by row from the top left, one picture after another.
    public func setPictureGrids(_ corners: [SIMD3<Float>]) { pictureGrids = buffer(corners) }
    public func setArtGrids(_ corners: [SIMD3<Float>]) { artGrids = buffer(corners) }

    private func buffer(_ values: [SIMD3<Float>]) -> (any MTLBuffer)? {
        values.isEmpty ? nil : device.makeBuffer(bytes: values, length: MemoryLayout<SIMD3<Float>>.stride * values.count)
    }

    // MARK: Drawing

    /// `size` is in points, `scale` in pixels per point.
    public func draw(_ scene: SkyScene, size: CGSize, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) {
        guard size.width > 0, size.height > 0, let light = lightTexture(width: Int((size.width * scale).rounded()), height: Int((size.height * scale).rounded())) else { return }
        var uniforms = uniforms(scene, size: size, scale: scale)
        let first = MTLRenderPassDescriptor()
        first.colorAttachments[0].texture = light
        first.colorAttachments[0].loadAction = .clear
        first.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        first.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: first) else { return }
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        drawLight(scene, scale: scale, with: encoder, &uniforms)
        encoder.endEncoding()

        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentTexture(light, index: 0)
        encoder.setFragmentTexture(light, index: 1)
        fill(screen, with: encoder)
        if scene.frameGridStep != nil || scene.equatorialGridStep != nil || scene.showsHorizonLine { fill(grid, with: encoder) }
        drawLines(borders, colour: Self.borderColour * SIMD4(1, 1, 1, scene.borderOpacity), with: encoder)
        drawLines(figures, colour: Self.figureColour * SIMD4(1, 1, 1, scene.figureOpacity), with: encoder)
        drawMarks(scene.marks, scale: scale, with: encoder)
        encoder.setRenderPipelineState(rings)
        draw(scene.sprites.filter { $0.kind == .ring }, scale: scale, with: encoder)
        encoder.setRenderPipelineState(text)
        labels.draw(scene.labels, size: size, scale: scale, with: encoder)
        encoder.endEncoding()
    }

    private func uniforms(_ scene: SkyScene, size: CGSize, scale: Double) -> Uniforms {
        let air = hasAir ? scene.air : nil, photo = landscape == nil ? nil : scene.landscape
        return Uniforms(
            fromICRS: float4x4(scene.fromICRS), toView: float4x4(scene.camera.toView), toEquatorial: float4x4(scene.toEquatorial),
            viewport: SIMD4(Float(size.width * scale), Float(size.height * scale), Float(2 * scene.camera.focalLength(in: size) * scale), Float(scale)),
            sky: SIMD4(Float(scene.faintestMagnitude), scene.isHorizontal ? 1 : 0, scene.showsGround ? 1 : 0, Float(scene.gain)),
            grid: SIMD4(Float(scene.frameGridStep ?? 0), Float(scene.equatorialGridStep ?? 0), scene.showsHorizonLine ? 1 : 0, Float(scene.milkyWay)),
            sun: SIMD4(SIMD3<Float>(air?.sun ?? .zero), Float(air?.sunShare ?? 0)), moon: SIMD4(SIMD3<Float>(air?.moon ?? .zero), Float(air?.moonShare ?? 0)),
            air: air.map { SIMD4(1, Float($0.exposure), Float($0.naturalLight), Float($0.artificialLight)) } ?? .zero,
            slices: SIMD4(slice(air?.sunSlice), slice(air?.moonSlice), Float(air?.share ?? 1), 0),
            look: SIMD4(Float(scene.seconds), Float(scene.twinkling), scene.isRed ? 1 : 0, 0),
            observer: SIMD4(SIMD3<Float>(scene.observerVelocity), 0), ground: SIMD4(SIMD3<Float>(scene.groundLight), 0),
            landscape: photo.map { SIMD4(Float($0.highest), Float($0.lowest), Float($0.turn / 360), Float($0.reflection)) } ?? .zero)
    }

    /// From 0 ... 1 between the first and last sky to the texture's coordinate.
    private func slice(_ place: Double?) -> Float {
        guard let place else { return -1 }
        let depth = Double(skies.depth)
        return Float((place * (depth - 1) + 0.5) / depth)
    }

    private func lightTexture(width: Int, height: Int) -> (any MTLTexture)? {
        if let light, light.width == width, light.height == height { return light }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.lightFormat, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        light = device.makeTexture(descriptor: descriptor)
        return light
    }

    private func fill(_ pipeline: any MTLRenderPipelineState, with encoder: any MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(pipeline)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }

    private func drawLight(_ scene: SkyScene, scale: Double, with encoder: any MTLRenderCommandEncoder, _ uniforms: inout Uniforms) {
        if let skyMap, scene.milkyWay > 0 {
            encoder.setFragmentTexture(skyMap, index: 0)
            encoder.setFragmentTexture(passed, index: 1)
            fill(milkyWay, with: encoder)
        }
        drawArtwork(scene.artwork, isRed: scene.isRed, with: encoder)
        encoder.setVertexTexture(skies, index: 0)
        encoder.setVertexTexture(passed, index: 1)
        encoder.setRenderPipelineState(faintStars)
        for cell in scene.deepStars {
            guard let stars = deepStars[cell] else { continue }
            let count = Self.count(stars.magnitudes, brighterThan: Float(scene.faintestAnywhere))
            guard count > 0 else { continue }
            encoder.setVertexBuffer(stars.buffer, offset: 0, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        let count = Self.count(magnitudes, brighterThan: Float(scene.faintestAnywhere))
        if let directions, count > 0 {
            encoder.setRenderPipelineState(stars)
            encoder.setVertexBuffer(directions, offset: 0, index: 1)
            encoder.setVertexBuffer(appearance, offset: 0, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        drawPictures(scene.pictures, scale: scale, with: encoder)
        encoder.setRenderPipelineState(points)
        draw(scene.sprites.filter { $0.kind != .ring }, scale: scale, with: encoder)
        maps?.keepFull(only: Set(scene.globes.compactMap { $0.body.surface?.name }))
        for globe in scene.globes { draw(globe, in: scene, scale: scale, with: encoder) }
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0) // the globes used this place for their own
        if hasAir, scene.air != nil {
            encoder.setFragmentTexture(skies, index: 0)
            fill(air, with: encoder)
        }
        if scene.showsGround {
            encoder.setFragmentTexture(landscape ?? blank, index: 0)
            fill(ground, with: encoder)
        }
    }

    private func draw(_ globe: SkyScene.Globe, in scene: SkyScene, scale: Double, with encoder: any MTLRenderCommandEncoder) {
        let body = globe.body, distance = simd_length(body.centre), focal = globe.focal * scale
        let radius = body.radius / max(distance * distance - body.radius * body.radius, 1).squareRoot() * focal
        let reach = radius * max(1, body.rings.map(\.outer).max() ?? 1) + 2, x = globe.centre.x * scale, y = globe.centre.y * scale
        let map = body.surface.flatMap { maps?.texture($0.name, pixels: 2 * .pi * radius) }
        let bounds = SIMD4(Float(x - reach), Float(y - reach), Float(x + reach), Float(y + reach))
        var data = BodyData(body, bounds: bounds, solarRadius: scene.solarRadius, gridStepOrExposure: 0, depth: distance, hasMap: map != nil, hasScan: ringScan != nil)
        var camera = SpaceUniforms(toView: float4x4(globe.toView), viewport: SIMD4(Float(2 * x), Float(2 * y), Float(focal), Float(scale)), sky: .zero, ship: .zero)
        var place = GlobeData(bounds: bounds, tint: SIMD4(SIMD3<Float>(globe.tint), 1), squash: SIMD4(Float(globe.vertical.x), Float(globe.vertical.y), Float(globe.flattening), 0))
        encoder.setRenderPipelineState(globes)
        encoder.setVertexBytes(&place, length: MemoryLayout<GlobeData>.stride, index: 3)
        encoder.setFragmentBytes(&camera, length: MemoryLayout<SpaceUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&data, length: MemoryLayout<BodyData>.stride, index: 1)
        BodyData.set(rings: body.rings, on: encoder)
        encoder.setFragmentBytes(&place, length: MemoryLayout<GlobeData>.stride, index: 3)
        encoder.setFragmentTexture(map ?? blank, index: 0)
        encoder.setFragmentTexture(ringScan ?? blank, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private static let cornerBytes = (SkyScene.pictureSquares + 1) * (SkyScene.pictureSquares + 1) * MemoryLayout<SIMD3<Float>>.stride

    private func drawGrid(_ index: Int, of grids: any MTLBuffer, with encoder: any MTLRenderCommandEncoder) {
        encoder.setVertexBuffer(grids, offset: index * Self.cornerBytes, index: 1)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: SkyScene.pictureSquares * SkyScene.pictureSquares * 6, indexType: .uint16,
                                      indexBuffer: pictureTriangles, indexBufferOffset: 0)
    }

    private func drawPictures(_ scene: [SkyScene.Picture], scale: Double, with encoder: any MTLRenderCommandEncoder) {
        guard let pictureStore else { return }
        pictureStore.keepFull(only: Set(scene.map(\.name)))
        guard let pictureGrids, !scene.isEmpty else { return }
        encoder.setRenderPipelineState(pictures)
        for picture in scene {
            guard (picture.grid + 1) * Self.cornerBytes <= pictureGrids.length, let texture = pictureStore.texture(picture.name, pixels: picture.length * scale) else { continue }
            var opacity = SIMD4<Float>(picture.opacity, 0, 0, 0)
            encoder.setFragmentBytes(&opacity, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            encoder.setFragmentTexture(texture, index: 0)
            drawGrid(picture.grid, of: pictureGrids, with: encoder)
        }
    }

    private func drawArtwork(_ scene: [SkyScene.Artwork], isRed: Bool, with encoder: any MTLRenderCommandEncoder) {
        guard let drawings, let artGrids, !scene.isEmpty else { return }
        encoder.setRenderPipelineState(art)
        encoder.setFragmentTexture(drawings, index: 0)
        for drawing in scene where drawing.index < drawings.arrayLength && (drawing.index + 1) * Self.cornerBytes <= artGrids.length {
            var tint = SIMD4<Float>(0.55, 0.78, 1.10, 0) * drawing.strength, slice = UInt32(drawing.index)
            encoder.setFragmentBytes(&tint, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
            encoder.setFragmentBytes(&slice, length: 4, index: 2)
            drawGrid(drawing.index, of: artGrids, with: encoder)
        }
    }

    private func drawLines(_ ends: (any MTLBuffer)?, colour: SIMD4<Float>, with encoder: any MTLRenderCommandEncoder) {
        guard let ends, colour.w > 0 else { return }
        var colour = colour
        encoder.setRenderPipelineState(lines)
        encoder.setVertexBuffer(ends, offset: 0, index: 1)
        encoder.setVertexBytes(&colour, length: MemoryLayout<SIMD4<Float>>.stride, index: 2)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: ends.length / MemoryLayout<SIMD3<Float>>.stride / 2)
    }

    private func drawMarks(_ scene: [SkyScene.Mark], scale: Double, with encoder: any MTLRenderCommandEncoder) {
        let data = scene.map { mark in
            MarkData(place: SIMD4(Float(mark.centre.x * scale), Float(mark.centre.y * scale), Float(mark.semiMajor * scale), Float(mark.semiMinor * scale)),
                     style: SIMD4(Float(mark.angle), Float(mark.style.rawValue), 0, 0), colour: SIMD4(mark.colour, mark.opacity))
        }
        guard !data.isEmpty, let buffer = context.device.makeBuffer(bytes: data, length: MemoryLayout<MarkData>.stride * data.count) else { return }
        encoder.setRenderPipelineState(marks)
        encoder.setVertexBuffer(buffer, offset: 0, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: data.count)
    }

    private func draw(_ sprites: [SkyScene.Sprite], scale: Double, with encoder: any MTLRenderCommandEncoder) {
        for sprite in sprites {
            var data = SpriteData(centre: SIMD4(Float(sprite.centre.x * scale), Float(sprite.centre.y * scale), Float(sprite.radius * scale), Float(sprite.kind.rawValue)),
                                  colour: SIMD4(sprite.colour, sprite.kind == .glare ? Float(sprite.inner * scale) : 1), light: SIMD4(Float(sprite.strength), 0, 0, 0))
            encoder.setVertexBytes(&data, length: MemoryLayout<SpriteData>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    public func makeCommandBuffer() -> (any MTLCommandBuffer)? { context.queue.makeCommandBuffer() }

    private static func count(_ magnitudes: [Float], brighterThan limit: Float) -> Int {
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
