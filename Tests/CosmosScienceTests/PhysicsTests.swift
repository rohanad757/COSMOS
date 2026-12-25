import CosmosScience
import Foundation
import simd
import Testing

@Suite struct BlackHoleTests {
    /// Calculated sizes against the rings measured by the Event Horizon Telescope, in microarcseconds.
    @Test func shadowsMatchTheEventHorizonTelescope() {
        let m87 = BlackHole(mass: 6.5e9).shadowDiameter(from: 16.8e6), sagittarius = BlackHole(mass: 4.30e6).shadowDiameter(from: 8_277)
        print("SHADOW M87* \(m87), Sgr A* \(sagittarius)")
        #expect(abs(m87 - 42) < 3 && abs(sagittarius - 51.8) < 2.3)
    }

    @Test func sizesAndTimes() {
        #expect(abs(BlackHole(mass: 1).horizonRadius - 2_953.25) < 0.1)
        #expect(abs(BlackHole(mass: 4.30e6).orbitalPeriod(at: 6) / 60 - 32.6) < 0.1)
        #expect(abs(BlackHole.clockRate(at: 8 / 3) - 0.5) < 1e-12)
        // At the photon sphere the hole fills exactly half the sky.
        #expect(abs(BlackHole.shadowAngle(from: 3) - .pi / 2) < 1e-7)
        #expect(BlackHole.shadowAngle(from: 2.01) > 2.6 && abs(BlackHole.shadowAngle(from: 1e6) * 1e6 - 27.0.squareRoot()) < 1e-4)
        // Falling into a small hole is deadly before its horizon, into a giant one it is not.
        #expect(BlackHole(mass: 10).stretchAtHorizon > 1e8 && BlackHole(mass: 6.5e9).stretchAtHorizon < 1e-6)
    }

    /// The formula against a numerical integration of Page and Thorne's general one.
    @Test func discFluxFollowsFromTheConservationLaws() {
        func energy(_ r: Double) -> Double { (1 - 2 / r) / (1 - 3 / r).squareRoot() }
        func spin(_ r: Double) -> Double { r.squareRoot() / (1 - 3 / r).squareRoot() }
        func rate(_ r: Double) -> Double { pow(r, -1.5) }
        func direct(_ radius: Double) -> Double {
            let steps = 4_000, h = (radius - 6) / Double(steps)
            let sum = (0..<steps).reduce(0.0) { sum, i in
                let r = 6 + (Double(i) + 0.5) * h
                return sum + (energy(r) - rate(r) * spin(r)) * (spin(r + 1e-4) - spin(r - 1e-4)) / 2e-4 * h
            }
            return 1.5 * pow(radius, -2.5) / pow(energy(radius) - rate(radius) * spin(radius), 2) * sum / radius
        }
        let scale = direct(10) / BlackHole.discFlux(at: 10)
        for r in [6.5, 8, 15, 30.0] { #expect(abs(direct(r) / BlackHole.discFlux(at: r) / scale - 1) < 1e-3, "\(r)") }
        #expect(BlackHole.discFlux(at: 6) == 0)
        let brightest = stride(from: 6.0, to: 20, by: 0.01).max { BlackHole.discFlux(at: $0) < BlackHole.discFlux(at: $1) }!
        #expect(abs(brightest - 9.55) < 0.05)
    }
}

@Suite struct LightPathTests {
    @Test func bendingMatchesTheKnownSeries() throws {
        for b in [1e3, 1e4, 1e6] {
            let exact = try #require(LightPath.bending(impact: b)), series = 4 / b + 15 * .pi / 4 / (b * b) + 128 / 3 / pow(b, 3)
            #expect(abs(exact / series - 1) < 1e-7, "\(b)")
        }
        #expect(LightPath.bending(impact: 5.19) == nil)
        // Close to the edge light circles the hole: known logarithmic growth (Darwin 1959).
        let b = BlackHole.shadow * (1 + 1e-5), limit = log(216 * (7 - 4 * 3.0.squareRoot())) - log(1e-5) - .pi
        #expect(abs(try #require(LightPath.bending(impact: b)) - limit) < 1e-3)
    }

    /// The step-by-step path, seen from very far away, against the integral.
    @Test(arguments: [5.3, 6, 10, 40])
    func pathsAgreeWithTheIntegral(impact: Double) throws {
        let radius = 1e5, angle = Double.pi - asin(impact / radius * (1 - 2 / radius).squareRoot())
        guard case .escaped(let end) = LightPath(from: radius, angle: angle, step: 2e-4).end else { Issue.record("captured"); return }
        // From the start at almost infinite distance: π plus the bending, less the small angle not yet travelled.
        #expect(abs(end - .pi - (try #require(LightPath.bending(impact: impact)) - impact / radius)) < 2e-4)
    }

    @Test(arguments: [4.0, 10, 30])
    func theDarkDiscEndsWhereTheFormulaSays(radius: Double) {
        let edge = BlackHole.shadowAngle(from: radius)
        #expect(LightPath(from: radius, angle: .pi - edge * 0.999).end == .captured)
        #expect(LightPath(from: radius, angle: .pi - edge * 1.001).end != .captured)
    }
}

@Suite struct LensTests {
    @Test func theSunBendsLightAsMeasured() {
        #expect(abs(GravitationalLens.deflection(mass: 1, passingAt: Physics.sunRadius) - 1.751) < 0.001)
    }

    /// Euclid measured a radius of 2.5″, or 2.1 kiloparsecs, from the stars' speeds of 303 ± 15 km/s.
    @Test func ringOfNGC6505() {
        let radius = GravitationalLens.einsteinRadius(speed: 303, lensRedshift: 0.042, sourceRedshift: 0.406)
        let least = GravitationalLens.einsteinRadius(speed: 288, lensRedshift: 0.042, sourceRedshift: 0.406)
        let most = GravitationalLens.einsteinRadius(speed: 318, lensRedshift: 0.042, sourceRedshift: 0.406)
        print("LENS NGC 6505 \(radius)″, \(least) to \(most), mass \(GravitationalLens.mass(insideRadius: 2.5, lensRedshift: 0.042, sourceRedshift: 0.406))")
        #expect(least < 2.5 && 2.5 < most)
        #expect(abs(2.5 / Physics.radiansToArcseconds * Universe.distance(from: 0, to: 0.042) * 1_000 - 2.1) < 0.1)
    }

    @Test func pointLens() {
        for offset in [0.1, 0.5, 1.5] {
            let images = GravitationalLens.pointImages(offset: offset)
            for place in [images.outer, images.inner] { #expect(abs(GravitationalLens.point.source(of: SIMD2(place, 0)).x - offset) < 1e-12) }
            let small = GravitationalLens.point.magnification(ofSourceAt: SIMD2(offset, 0), size: 0.02)
            #expect(abs(small / images.magnification - 1) < 0.03, "\(offset): \(small), \(images.magnification)")
            let disc = GravitationalLens.point.magnification(ofSourceAt: SIMD2(offset, 0), size: 0.04, source: .disc)
            #expect(abs(disc / images.magnification - 1) < 0.05, "\(offset): \(disc)")
        }
        #expect(abs(GravitationalLens.pointImages(offset: 1).magnification - 1.3416) < 1e-3)
    }

    /// The deflection must belong to a mass that is elongated upwards: its divergence is twice the surface density.
    @Test(arguments: [1.0, 0.8, 0.5])
    func galaxyDeflectionBelongsToItsMass(q: Double) {
        let lens = GravitationalLens.galaxy(roundness: q), h = 1e-5
        for place in [SIMD2(0.7, 0.4), SIMD2(-1.2, 0.1), SIMD2(0.2, -2.0)] {
            let divergence = (lens.deflection(at: place + SIMD2(h, 0)).x - lens.deflection(at: place - SIMD2(h, 0)).x
                + lens.deflection(at: place + SIMD2(0, h)).y - lens.deflection(at: place - SIMD2(0, h)).y) / (2 * h)
            let density = q.squareRoot() / (2 * (place.x * place.x + q * q * place.y * place.y).squareRoot())
            #expect(abs(divergence / 2 / density - 1) < 1e-4)
        }
    }

    @Test func distancesInTheExpandingUniverse() {
        #expect(abs(Universe.distance(from: 0, to: 1) - 1_698) < 10) // astropy's Planck18 gives about 1,696 with radiation
        #expect(Universe.distance(from: 1, to: 1) == 0)
    }
}
