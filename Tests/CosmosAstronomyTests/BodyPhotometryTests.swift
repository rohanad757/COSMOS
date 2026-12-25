import CosmosAstronomy
import Foundation
import Testing

@Suite struct BodyPhotometryTests {
    /// Magnitudes at one astronomical unit from the Sun and the observer, fully lit: Mallama et al. (2017), table 3, which
    /// comes from photometry and not from the albedos used here.
    @Test(arguments: [(SolarSystemBody.mercury, -0.69), (.venus, -4.38), (.earth, -3.99), (.mars, -1.60), (.jupiter, -9.40), (.saturn, -8.91),
                      (.uranus, -7.11), (.neptune, -6.94)])
    func brightnessMatchesPhotometry(body: SolarSystemBody, expected: Double) {
        let unit = 149_597_870.7, here = SIMD3(unit, 0, 0)
        let calculated = body.visualMagnitude(toSun: here, toObserver: here)
        #expect(abs(calculated - expected) < 0.12, "\(body) \(calculated)")
    }

    @Test func distanceAndPhaseChangeTheBrightness() {
        let unit = 149_597_870.7
        func moon(_ observer: SIMD3<Double>) -> Double { SolarSystemBody.moon.visualMagnitude(toSun: SIMD3(unit, 0, 0), toObserver: observer) }
        #expect(abs(moon(SIMD3(384_400, 0, 0)) + 12.7) < 0.15) // the full Moon
        #expect(abs(moon(SIMD3(768_800, 0, 0)) - moon(SIMD3(384_400, 0, 0)) - 1.505) < 0.001) // twice as far, a quarter of the light
        #expect(abs(moon(SIMD3(0, 384_400, 0)) - moon(SIMD3(384_400, 0, 0)) - 1.243) < 0.001) // half lit: 1 / π
        #expect(moon(SIMD3(-384_400, 0, 0)).isFinite)
        #expect(abs(SolarSystemBody.sun.visualMagnitude(toSun: .zero, toObserver: SIMD3(0, unit, 0)) + 26.75) < 1e-9)
    }
}
