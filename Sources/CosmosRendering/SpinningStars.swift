import CoreGraphics
import Foundation
import Metal
import simd

/// Turns something at a steady, visible rate. The same clock moves the picture and the marker on its curve.
public struct SpinClock: Equatable, Sendable {
    /// Slow enough that nothing flashes more than once in two seconds.
    public static let secondsPerTurn = 4.0

    /// Turns, from 0 to 1, at the moment it was started or while it stands still.
    private var offset: Double
    private var started: Date?

    public init(offset: Double = 0, started: Date? = nil) { (self.offset, self.started) = (offset, started) }

    public var isRunning: Bool { started != nil }

    public func turn(at now: Date) -> Double {
        let turns = offset + (started.map { now.timeIntervalSince($0) / Self.secondsPerTurn } ?? 0)
        return turns - turns.rounded(.down)
    }

    public mutating func run(_ runs: Bool, at now: Date) {
        guard runs != isRunning else { return }
        self = SpinClock(offset: turn(at: now), started: runs ? now : nil)
    }

    public mutating func set(turn: Double) { self = SpinClock(offset: turn - turn.rounded(.down)) }
}

/// One moment of a neutron star seen from far away. Lengths are in kilometres; x is right, y up and z towards the observer.
public struct NeutronStarPicture: Sendable {
    /// Kilometres from the top to the bottom of the picture.
    public static let height = 44.0

    public var axis, meridian, pole: SIMD3<Double>
    public var radius, apparentRadius: Double
    /// How far around the star the light comes from, for light that leaves the surface at 0 to 90° from straight up, in equal steps.
    public var anglesAround: [Double]
    /// Radians.
    public var spot = 0.25
    public var marksHidden = true
    public var showsSpots = true
    public var showsTrueSize = false

    public init(axis: SIMD3<Double>, meridian: SIMD3<Double>, pole: SIMD3<Double>, radius: Double, apparentRadius: Double, anglesAround: [Double]) {
        (self.axis, self.meridian, self.pole) = (axis, meridian, pole)
        (self.radius, self.apparentRadius, self.anglesAround) = (radius, apparentRadius, anglesAround)
    }
}

/// One moment of a pulsar. Lengths are in radii of the star.
public struct PulsarPicture: Sendable {
    /// From the observer to the star, and from the top to the bottom of the picture at the star.
    public static let distance = 18.0, height = 9.0

    /// `side` is at a right angle to the magnetic pole.
    public var axis, meridian, pole, side: SIMD3<Double>
    /// Radians.
    public var beamRadius: Double
    /// Of the beam at the observer, up to 1.
    public var brightness: Double
    public var showsBeams = true
    public var showsField = true
    public var showsAxis = true

    public init(axis: SIMD3<Double>, meridian: SIMD3<Double>, pole: SIMD3<Double>, side: SIMD3<Double>, beamRadius: Double, brightness: Double) {
        (self.axis, self.meridian, self.pole, self.side) = (axis, meridian, pole, side)
        (self.beamRadius, self.brightness) = (beamRadius, brightness)
    }
}

/// Draws neutron stars and pulsars.
@MainActor public final class SpinningStarRenderer {
    public static let pixelFormat = ScienceRenderer.pixelFormat

    // These mirror ScienceStars.metal.
    private struct NeutronUniforms { var viewport, star, axis, meridian, pole, options: SIMD4<Float> }
    private struct PulsarUniforms { var viewport, axis, meridian, pole, side, options: SIMD4<Float> }

    private let context: MetalContext
    private let neutron, pulsar, field: any MTLRenderPipelineState

    public var device: any MTLDevice { context.device }

    public init(context: MetalContext) throws {
        func pipeline(_ vertex: String, _ fragment: String, adds: Bool = false) throws -> any MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = try context.function(vertex)
            descriptor.fragmentFunction = try context.function(fragment)
            let colour = descriptor.colorAttachments[0]!
            colour.pixelFormat = Self.pixelFormat
            if adds {
                colour.isBlendingEnabled = true
                (colour.sourceRGBBlendFactor, colour.destinationRGBBlendFactor) = (.one, .one)
                (colour.sourceAlphaBlendFactor, colour.destinationAlphaBlendFactor) = (.zero, .one)
            }
            return try context.device.makeRenderPipelineState(descriptor: descriptor)
        }
        neutron = try pipeline("scienceVertex", "neutronFragment")
        pulsar = try pipeline("scienceVertex", "pulsarFragment")
        field = try pipeline("fieldVertex", "fieldFragment", adds: true)
        self.context = context
    }

    public func makeCommandBuffer() -> (any MTLCommandBuffer)? { context.queue.makeCommandBuffer() }

    private func vector(_ v: SIMD3<Double>, _ w: Double = 0) -> SIMD4<Float> { SIMD4(SIMD3<Float>(v), Float(w)) }
    private func flag(_ value: Bool) -> Float { value ? 1 : 0 }

    public func draw(_ picture: NeutronStarPicture, size: CGSize, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) {
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms = NeutronUniforms(
            viewport: SIMD4(Float(size.width * scale), Float(size.height * scale), Float(size.height * scale / NeutronStarPicture.height), 4),
            star: SIMD4(Float(picture.apparentRadius), Float(picture.radius), Float(scale), Float(picture.anglesAround.count - 1)),
            axis: vector(picture.axis), meridian: vector(picture.meridian), pole: vector(picture.pole, picture.spot),
            options: SIMD4(flag(picture.marksHidden), flag(picture.showsSpots), flag(picture.showsTrueSize), 0))
        let angles = picture.anglesAround.map(Float.init)
        encoder.setRenderPipelineState(neutron)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<NeutronUniforms>.stride, index: 0)
        encoder.setFragmentBytes(angles, length: angles.count * MemoryLayout<Float>.stride, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    public func draw(_ picture: PulsarPicture, size: CGSize, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) {
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        var uniforms = PulsarUniforms(
            viewport: SIMD4(Float(size.width * scale), Float(size.height * scale), Float(size.height * scale * PulsarPicture.distance / PulsarPicture.height), Float(scale)),
            axis: vector(picture.axis), meridian: vector(picture.meridian), pole: vector(picture.pole, picture.beamRadius), side: vector(picture.side, picture.brightness),
            options: SIMD4(Float(PulsarPicture.distance), flag(picture.showsBeams), flag(picture.showsField), flag(picture.showsAxis)))
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<PulsarUniforms>.stride, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<PulsarUniforms>.stride, index: 0)
        encoder.setRenderPipelineState(pulsar)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setRenderPipelineState(field)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 26 * 48 * 6)
        encoder.endEncoding()
    }

    /// Draw off screen and return BGRA bytes row by row, with the time the GPU took. For tests.
    public func render(_ picture: NeutronStarPicture, size: CGSize, scale: Double) throws -> (pixels: [UInt8], gpuTime: Double) {
        try context.renderOffScreen(size: size, scale: scale, format: Self.pixelFormat, depthFormat: nil) { draw(picture, size: size, scale: scale, into: $0, commands: $1) }
    }
    public func render(_ picture: PulsarPicture, size: CGSize, scale: Double) throws -> (pixels: [UInt8], gpuTime: Double) {
        try context.renderOffScreen(size: size, scale: scale, format: Self.pixelFormat, depthFormat: nil) { draw(picture, size: size, scale: scale, into: $0, commands: $1) }
    }
}
