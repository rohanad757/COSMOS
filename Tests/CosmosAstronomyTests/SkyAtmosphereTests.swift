@testable import CosmosAstronomy
import CosmosCore
import Foundation
import simd
import Testing

private let atmosphere = SkyAtmosphere.shared

private func conditions(sun: Double, moon: Double = -40, moonShare: Double = 0, sunShare: Double = 1, darkness: SkyDarkness = .pristine) -> SkyConditions {
    func direction(_ altitude: Double) -> SIMD3<Double> { SIMD3(cos(altitude * .pi / 180), 0, sin(altitude * .pi / 180)) }
    return SkyConditions(atmosphere: atmosphere, sun: direction(sun), moon: direction(moon), sunShare: sunShare, moonShare: moonShare, darkness: darkness)
}

@Suite struct SkyAtmosphereTests {
    /// Sun and sky together against the US Naval Observatory's formula, which rests on measurements.
    @Test(arguments: [70.0, 45, 30, 15, 8]) func daylightHasTheMeasuredStrength(altitude: Double) {
        let c = conditions(sun: altitude), total = SkyAtmosphere.brightness(c.illuminance + c.directIlluminance)
        #expect(abs(total / SkyAtmosphere.measuredIlluminance(sunAltitude: altitude) - 1) < 0.25, "\(altitude)° \(total) lx")
    }

    @Test(arguments: [-2.0, -6, -9, -12, -15]) func twilightHasTheMeasuredStrength(altitude: Double) {
        let ground = SkyAtmosphere.brightness(atmosphere.skyIlluminance(sunAltitude: altitude))
        #expect(abs(ground / SkyAtmosphere.measuredIlluminance(sunAltitude: altitude) - 1) < 0.1, "\(ground) lx")
    }

    /// The calculation has to be close by itself until deep twilight, where the simple treatment of repeated scattering fails.
    @Test func correctionsAreModestWhileTheSkyIsBright() {
        for (slice, correction) in atmosphere.corrections.enumerated() {
            let sun = SkyAtmosphere.sunAltitude(ofSlice: Double(slice))
            if sun > -6 { #expect((0.4...2.5).contains(correction), "\(sun)°") }
        }
    }

    /// A clear day sky is blue overhead, paler at the horizon, and red where the Sun has just set.
    @Test func coloursAreThoseOfARealSky() {
        let noon = atmosphere.luminance(sunAltitude: 50, altitude: 80, azimuth: 180), low = atmosphere.luminance(sunAltitude: 50, altitude: 1, azimuth: 180)
        #expect(noon.z > noon.x * 2.2 && noon.z / noon.x > low.z / low.x * 1.3)
        #expect((1_000...12_000).contains(SkyAtmosphere.brightness(noon)))
        let sunset = atmosphere.luminance(sunAltitude: -2, altitude: 4, azimuth: 0), above = atmosphere.luminance(sunAltitude: -2, altitude: 85, azimuth: 0)
        #expect(sunset.x > sunset.z * 1.5 && above.z > above.x)
        #expect(SkyAtmosphere.brightness(sunset) > SkyAtmosphere.brightness(above) * 3)
    }

    /// Green light at the zenith loses about 0.2 magnitudes in clean air near sea level, and far more, above all blue, at the horizon.
    @Test func starsFadeAndReddenTowardsTheHorizon() {
        let night = conditions(sun: -40), high = night.extinction(altitude: 90), low = night.extinction(altitude: 5)
        #expect((0.18...0.30).contains(high) && (1.5...3).contains(low))
        let t = atmosphere.transmittance(altitude: 3)
        #expect(t.x > t.y && t.y > t.z)
        #expect(abs(night.extinction(altitude: 30) / high - 2) < 0.05) // twice as much air
    }

    @Test func theEyesLimitFollowsTheSky() {
        let up = SIMD3(0.0, 0, 1)
        let dark = conditions(sun: -40).faintestMagnitude(toward: up), city = conditions(sun: -40, darkness: .city).faintestMagnitude(toward: up)
        #expect((6.2...6.8).contains(dark) && (3.6...4.6).contains(city))
        let fullMoon = conditions(sun: -40, moon: 50, moonShare: pow(10, -0.4 * (26.74 - 12.7))).faintestMagnitude(toward: up)
        #expect(fullMoon < dark - 1 && fullMoon > 3.5)
        let noon = conditions(sun: 50).faintestMagnitude(toward: SIMD3(-0.5, 0, 0.866))
        #expect((-5 ... -3).contains(noon)) // Venus at its best, and nothing else
        #expect(conditions(sun: -6).faintestMagnitude(toward: up) < 4)
    }

    /// Real skies: 22 magnitudes per square arcsecond without the Moon, about 18 to 19 with a high full Moon.
    @Test func aFullMoonBrightensTheSkyAsMeasured() {
        let sky = conditions(sun: -40, moon: 50, moonShare: pow(10, -0.4 * (26.74 - 12.7))).luminance(toward: SIMD3(-0.5, 0, 0.866))
        let magnitudes = -2.5 * log10(SkyAtmosphere.brightness(sky) / 10.8e4)
        #expect((17.8...19.3).contains(magnitudes), "\(magnitudes)")
    }

    @Test func thePictureAdaptsWithoutLosingTheOrder() {
        let steps = [conditions(sun: -40), conditions(sun: -12), conditions(sun: -6), conditions(sun: 0), conditions(sun: 50)]
        for (a, b) in zip(steps, steps.dropFirst()) { #expect(a.meanLuminance < b.meanLuminance && a.screenBrightness < b.screenBrightness) }
        #expect(steps[0].starlight == 1 && steps[4].starlight == 0 && conditions(sun: 50, sunShare: 0).meanLuminance < steps[4].meanLuminance / 1_000)
    }
}
