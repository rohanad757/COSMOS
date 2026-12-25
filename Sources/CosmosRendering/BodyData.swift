import Metal
import simd

/// `Uniforms` in Bodies.metal.
struct SpaceUniforms { var toView: simd_float4x4, viewport: SIMD4<Float>, sky: SIMD4<Float>, ship: SIMD4<Float> }

/// `Body` in Bodies.metal.
struct BodyData {
    var toFixed: simd_float4x4
    var bounds: SIMD4<Float>, centre: SIMD4<Float>, colour: SIMD4<Float>, light: SIMD4<Float>, caster: SIMD4<Float>, shape: SIMD4<Float>, surface: SIMD4<Float>, scatter: SIMD4<Float>, scan: SIMD4<Float>

    /// `bounds` in pixels; `depth` is the distance along the direction of view.
    init(_ body: SolarSystemScene.Body, bounds: SIMD4<Float>, solarRadius: Double, gridStepOrExposure: Double, depth: Double, hasMap: Bool, hasScan: Bool) {
        let isSun = body.toSun == .zero, sunDistance = simd_length(body.toSun)
        toFixed = float4x4(body.toFixed)
        self.bounds = bounds
        centre = SIMD4(SIMD3<Float>(body.centre), Float(body.radius))
        colour = SIMD4(body.colour, isSun ? 1 : 0)
        light = isSun ? .zero : SIMD4(SIMD3<Float>(body.toSun / sunDistance), Float(solarRadius / sunDistance))
        // Lengths in units of the radius from here on.
        caster = body.shadowCaster.map { SIMD4(SIMD3<Float>($0.centre / body.radius), Float($0.radius / body.radius)) } ?? .zero
        shape = SIMD4(Float(body.polarRadius / body.radius), Float(gridStepOrExposure), Float(body.rings.count), Float(depth))
        surface = SIMD4(hasMap ? 1 : 0, Float((body.surface?.centreLongitude ?? 0) / 360), body.surface?.isPlanetographic == true ? 1 : 0,
                        body.surface?.hasBlueAir == true ? 1 : 0)
        scatter = SIMD4(Float(body.limbDarkening), body.isDusty ? 1 : 0, body.surface?.isRelative == true ? 1 : 0, Float(body.nightLight))
        scan = body.ringScan.map { SIMD4(Float($0.lowerBound), Float($0.upperBound), hasScan ? 1 : 0, 0) } ?? .zero
    }

    static func set(rings: [SolarSystemScene.Ring], on encoder: any MTLRenderCommandEncoder) {
        var data = rings.map { SIMD4(Float($0.inner), Float($0.outer), Float($0.opticalDepth), 0) }
        if data.isEmpty { data = [.zero] }
        encoder.setFragmentBytes(&data, length: MemoryLayout<SIMD4<Float>>.stride * data.count, index: 2)
    }
}
