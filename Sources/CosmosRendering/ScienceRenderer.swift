import CoreGraphics
import Metal
import simd

/// Draws the simulations of Cosmic Science. The GPU follows the light of every pixel backwards.
@MainActor public final class ScienceRenderer {
    public static let pixelFormat = MTLPixelFormat.bgra8Unorm_srgb

    // These mirror Science.metal.
    private struct HoleUniforms { var viewport, place, right, up, forward, options, disc: SIMD4<Float> }
    private struct LensUniforms { var viewport, lens, source, options: SIMD4<Float> }

    private let context: MetalContext
    private let hole, lens: any MTLRenderPipelineState
    private let sky, warmth: any MTLTexture

    public var device: any MTLDevice { context.device }

    /// Stars for the background of the black hole: direction, and linear RGB with the magnitude.
    public init(context: MetalContext, stars: [(direction: SIMD3<Double>, appearance: SIMD4<Float>)]) throws {
        func pipeline(_ fragment: String) throws -> any MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = try context.function("scienceVertex")
            descriptor.fragmentFunction = try context.function(fragment)
            descriptor.colorAttachments[0].pixelFormat = Self.pixelFormat
            return try context.device.makeRenderPipelineState(descriptor: descriptor)
        }
        hole = try pipeline("holeFragment")
        lens = try pipeline("lensFragment")
        sky = try stars.isEmpty ? Self.texture([SIMD4(Self.darkSky)], width: 1, on: context.device)
            : Self.texture(Self.skyPicture(stars), width: Self.skyWidth, on: context.device)
        warmth = try Self.texture((0..<256).map { SIMD4<Float16>(SIMD4(StarColour.linearRGB(temperature: 1_000 + 29_000 * Double($0) / 255), 1)) }, width: 256, on: context.device)
        self.context = context
    }

    public func makeCommandBuffer() -> (any MTLCommandBuffer)? { context.queue.makeCommandBuffer() }

    /// `samples` is 1 for speed or 4 for smooth edges.
    public func draw(_ scene: BlackHoleScene, samples: Int = 4, size: CGSize, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) {
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        let height = size.height * scale, axes = scene.axes
        func vector(_ v: SIMD3<Double>, _ w: Double = 0) -> SIMD4<Float> { SIMD4(SIMD3<Float>(v), Float(w)) }
        func flag(_ value: Bool) -> Float { value ? 1 : 0 }
        var uniforms = HoleUniforms(
            viewport: SIMD4(Float(size.width * scale), Float(height), Float(height / 2 / tan(scene.fieldOfView * .pi / 360)), Float(samples)),
            place: vector(scene.outward, scene.distance), right: vector(axes.right), up: vector(axes.up), forward: vector(axes.forward),
            options: SIMD4(flag(scene.bendsLight), flag(scene.showsDisc), flag(scene.showsShift), flag(scene.showsGrid)),
            disc: SIMD4(Float(scene.discEdges.lowerBound), Float(scene.discEdges.upperBound), Float(scene.greatestFlux), Float(scene.temperature)))
        encoder.setRenderPipelineState(hole)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<HoleUniforms>.stride, index: 0)
        encoder.setFragmentTexture(sky, index: 0)
        encoder.setFragmentTexture(warmth, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    public func draw(_ scene: LensScene, size: CGSize, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) {
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        func flag(_ value: Bool) -> Float { value ? 1 : 0 }
        var uniforms = LensUniforms(
            viewport: SIMD4(Float(size.width * scale), Float(size.height * scale), Float(size.height * scale / scene.height), Float(scale)),
            lens: SIMD4(flag(scene.isGalaxy), Float(scene.roundness), flag(scene.bendsLight), flag(scene.showsLens)),
            source: SIMD4(Float(scene.source.x), Float(scene.source.y), Float(scene.sourceSize), flag(!scene.isGalaxy)),
            options: SIMD4(flag(scene.showsRing), flag(scene.marksSource), 0, 0))
        encoder.setRenderPipelineState(lens)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<LensUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    /// Draw off screen and return BGRA bytes row by row, with the time the GPU took. For tests.
    public func render(_ scene: BlackHoleScene, samples: Int = 4, size: CGSize, scale: Double) throws -> (pixels: [UInt8], gpuTime: Double) {
        try context.renderOffScreen(size: size, scale: scale, format: Self.pixelFormat, depthFormat: nil) {
            draw(scene, samples: samples, size: size, scale: scale, into: $0, commands: $1)
        }
    }
    public func render(_ scene: LensScene, size: CGSize, scale: Double) throws -> (pixels: [UInt8], gpuTime: Double) {
        try context.renderOffScreen(size: size, scale: scale, format: Self.pixelFormat, depthFormat: nil) {
            draw(scene, size: size, scale: scale, into: $0, commands: $1)
        }
    }

    // MARK: Textures

    private static let skyWidth = 4_096
    private static let darkSky = SIMD4<Float>(0.0012, 0.0018, 0.0045, 1)

    /// The whole sky as a map: right ascension across, growing to the left, and declination down.
    private static func skyPicture(_ stars: [(direction: SIMD3<Double>, appearance: SIMD4<Float>)]) -> [SIMD4<Float16>] {
        let width = skyWidth, height = width / 2
        var pixels = [SIMD4<Float16>](repeating: SIMD4(darkSky), count: width * height)
        for star in stars where star.appearance.w < 7 {
            let place = SkyCamera.angles(star.direction)
            let x = (0.5 - place.longitude / 360) * Double(width), y = (0.5 - place.latitude / 180) * Double(height)
            let brightness = Float(min(1.6, max(0.12, 0.16 + 0.22 * (6.5 - Double(star.appearance.w))))), radius = 0.75 + 0.14 * max(0, 5 - Double(star.appearance.w))
            // The map is stretched towards the poles.
            let stretch = max(0.02, cos(place.latitude * .pi / 180)), reach = Int((3 * radius).rounded(.up)), wide = min(width / 2 - 1, Int((3 * radius / stretch).rounded(.up)))
            for row in max(0, Int(y) - reach)...min(height - 1, Int(y) + reach) {
                for column in Int(x) - wide...Int(x) + wide {
                    let dx = (Double(column) + 0.5 - x) * stretch, dy = Double(row) + 0.5 - y
                    let light = brightness * Float(exp(-(dx * dx + dy * dy) / (radius * radius)))
                    pixels[row * width + (column + width) % width] += SIMD4<Float16>(SIMD4(star.appearance.x, star.appearance.y, star.appearance.z, 0) * light)
                }
            }
        }
        return pixels
    }

    private static func texture(_ pixels: [SIMD4<Float16>], width: Int, on device: any MTLDevice) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: width, height: pixels.count / width, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw MetalContextError.commandFailed("science texture") }
        texture.replace(region: MTLRegionMake2D(0, 0, width, pixels.count / width), mipmapLevel: 0, withBytes: pixels, bytesPerRow: width * MemoryLayout<SIMD4<Float16>>.stride)
        return texture
    }
}
