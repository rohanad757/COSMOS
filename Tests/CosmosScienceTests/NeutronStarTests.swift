import CosmosScience
import Foundation
import simd
import Testing

@Suite struct NeutronStarTests {
    private let heavy = NeutronStar(mass: 2.073, radius: 12.49), usual = NeutronStar(mass: 1.418, radius: 11.36)

    /// The integral against following the light step by step, which uses other equations.
    @Test(arguments: [0.2, 0.8, 1.3, 1.5, 1.565, .pi / 2])
    func lightBendsAsInTheStepByStepCalculation(angle: Double) throws {
        for star in [heavy, usual, NeutronStar(mass: 2.1, radius: 10)] {
            guard case .escaped(let around) = LightPath(from: 2 / star.compactness, angle: angle, step: 1e-4).end else { Issue.record("captured"); return }
            #expect(abs(star.angleAround(emittedAt: angle) - around) < 2e-5, "\(star), \(angle): \(star.angleAround(emittedAt: angle)), \(around)")
        }
    }

    /// Beloborodov 2002: 1 - cos α = (1 - cos ψ)(1 - u), good to about 1% for a radius of three black hole radii.
    @Test func agreesWithThePublishedApproximation() {
        let star = NeutronStar(mass: 1.4, radius: BlackHole(mass: 1.4).horizonRadius * 3 / 1_000)
        for angle in stride(from: 0.1, through: 1.5, by: 0.2) {
            let around = acos(1 - (1 - cos(angle)) / (1 - star.compactness))
            #expect(abs(star.angleAround(emittedAt: angle) / around - 1) < 0.02, "\(angle)")
        }
        print("VISIBLE R=3rs \(star.visibleShare), J0740 \(heavy.visibleShare), J0437 \(usual.visibleShare)")
        #expect(abs(star.visibleShare - 0.75) < 0.02)
    }

    @Test func weakGravityBendsHardly() {
        let sunLike = NeutronStar(mass: 1, radius: 695_700)
        #expect(abs(sunLike.visibleShare - 0.5) < 1e-4)
        #expect(abs(sunLike.surfaceGravity - 274.2) < 0.1 && abs(sunLike.density - 1_410) < 2)
        // Half of the 1.75″ by which the Sun turns light that passes it from far away to far away.
        let turned = (sunLike.angleAround(emittedAt: .pi / 2) - .pi / 2) * 206_265
        #expect(abs(turned - 0.875) < 0.002, "\(turned)")
    }

    /// A small spot's light, added up from the picture, against Beloborodov's formula for its brightness.
    @Test func lightCurveMatchesTheFormulaForASmallSpot() {
        let star = NeutronStar(mass: 1.4, radius: BlackHole(mass: 1.4).horizonRadius * 3 / 1_000), u = star.compactness, spin = SpinGeometry(tilt: 40, view: 70)
        let curve = star.lightCurve(of: spin, spot: 0.18)
        func formula(_ turn: Double) -> Double {
            let c = cos(spin.angleToObserver(at: turn))
            return [c, -c].reduce(0) { $0 + max(0, $1 * (1 - u) + u) }
        }
        for index in stride(from: 0, to: 90, by: 9) {
            #expect(abs(curve[index] / curve[0] - formula(Double(index) / 90) / formula(0)) < 0.03, "\(index): \(curve[index] / curve[0]), \(formula(Double(index) / 90) / formula(0))")
        }
    }

    /// Gravity hides less, so the brightness varies less.
    @Test func gravitySmoothsThePulses() {
        let spin = SpinGeometry(tilt: 60, view: 80)
        func leastShare(_ values: [Double]) -> Double { values.min()! / values.max()! }
        #expect(leastShare(heavy.lightCurve(of: spin, spot: 0.25)) > leastShare(heavy.lightCurve(of: spin, spot: 0.25, bendsLight: false)) + 0.2)
        // No wobble from adding up a limited number of places.
        for star in [heavy, usual] {
            let curve = star.lightCurve(of: SpinGeometry(tilt: 50, view: 70), spot: 0.25), most = curve.max()!
            var bend = 0.0
            for index in 0..<90 {
                let neighbours = curve[(index + 89) % 90] + curve[(index + 1) % 90]
                bend = max(bend, abs(neighbours - 2 * curve[index]) / most)
            }
            print("WOBBLE \(bend)")
            #expect(bend < 0.006)
        }
        for (name, star) in [("J0740", heavy), ("J0437", usual), ("J0030", NeutronStar(mass: 1.44, radius: 13.02))] {
            for (tilt, view) in [(50.0, 70.0), (60, 60), (60, 80), (70, 40)] {
                print("LEAST \(name) \(tilt) \(view): \(leastShare(star.lightCurve(of: SpinGeometry(tilt: tilt, view: view), spot: 0.25)))")
            }
        }
        let still = heavy.lightCurve(of: SpinGeometry(tilt: 0, view: 50), spot: 0.25)
        #expect((still.max()! - still.min()!) / still.max()! < 0.005)
    }
}

@Suite struct PulsarTests {
    /// Our formulas against the values printed in the ATNF catalogue, version 2.6.0.
    @Test(arguments: [("Crab", 0.0333924123, 4.20972e-13, 1.26e3, 3.79e12, 4.5e38), ("Vela", 0.089328385024, 1.25008e-13, 1.13e4, 3.38e12, 6.9e36),
                      ("B1919+21", 1.3373021601895, 1.348207e-15, 1.57e7, 1.36e12, 2.2e31), ("B1913+16", 0.059030003217813, 8.6183e-18, 1.09e8, 2.28e10, 1.7e33),
                      ("SGR 1806-20", 7.55592, 5.49e-10, 218, 2.06e15, 5.0e34)])
    func formulasMatchTheCatalogue(name: String, period: Double, slowdown: Double, age: Double, gauss: Double, ergs: Double) throws {
        let pulsar = Pulsar(period: period, slowdown: slowdown)
        #expect(abs(try #require(pulsar.age) / age - 1) < 0.005)
        #expect(abs(try #require(pulsar.magneticField) * 1e4 / gauss - 1) < 0.005)
        #expect(abs(try #require(pulsar.power) * 1e7 / ergs - 1) < 0.03) // printed with two digits
        #expect(Pulsar(period: 1, slowdown: nil).age == nil)
    }

    @Test func geometryTurnsAroundItsAxis() {
        let spin = SpinGeometry(tilt: 35, view: 60)
        for turn in [0, 0.13, 0.5, 0.77] {
            #expect(abs(simd_dot(spin.pole(at: turn), spin.axis) - cos(35 * .pi / 180)) < 1e-12)
            // The spherical law of cosines.
            let expected = cos(35 * .pi / 180) * 0.5 + sin(35 * .pi / 180) * sin(.pi / 3) * cos(2 * .pi * turn)
            #expect(abs(cos(spin.angleToObserver(at: turn)) - expected) < 1e-12)
        }
        #expect(abs(spin.angleToObserver(at: 0) - 25 * .pi / 180) < 1e-9)
        // Seen from above its north pole it turns counterclockwise, as the Earth does: the front moves to the right.
        #expect(spin.pole(at: 0.05).x > 0)
    }

    /// The stated length of a pulse against the brightness, turn by turn.
    @Test(arguments: [(45.0, 50.0, 10.0), (80, 85, 15), (10, 12, 25), (30, 80, 10)])
    func pulsesLastAsLongAsTheyShow(tilt: Double, view: Double, radius: Double) {
        let beam = PulsarBeam(spin: SpinGeometry(tilt: tilt, view: view), radius: radius), count = 100_000
        let bright = (0..<count).filter { beam.brightness(at: Double($0) / Double(count)) >= 0.1 }.count
        #expect(abs(Double(bright) / Double(count) - beam.durations.near - beam.durations.far) < 1e-3, "\(beam.durations)")
    }
}
