import CERFA
@testable import CosmosAstronomy
import CosmosCore
import Foundation
import Testing

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let catalogue = Result { try StarCatalogue(contentsOf: root.appending(path: "Resources/Stars/hipparcos.stars")) }
private let engine = Result {
    AstronomyEngine(kernel: try SPKKernel(contentsOf: root.appending(path: "Resources/Ephemeris/de440s.bsp")),
                    earthOrientation: try EarthOrientationTable(contentsOf: root.appending(path: "Resources/EarthOrientation/finals2000A.all")))
}

private func star(_ id: Int) throws -> CatalogueStar { try #require(try catalogue.get().stars.first { $0.id == id }) }

/// Angle between two directions in arcseconds.
private func separation(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
    2 * asin((a / a.length - b / b.length).length / 2) * 180 / .pi * 3_600
}
private func vector(_ ra: Double, _ dec: Double) -> SIMD3<Double> {
    let (a, d) = (ra * .pi / 180, dec * .pi / 180)
    return SIMD3(cos(d) * cos(a), cos(d) * sin(a), sin(d))
}

@Suite struct StarCatalogueTests {
    @Test func containsEveryStarWithABrightness() throws {
        let stars = try catalogue.get().stars
        #expect(stars.count == 118_217)
        #expect(Set(stars.map(\.id)).count == stars.count)
        #expect(stars.count(where: \.hasApproximatePosition) == 262)
        #expect(zip(stars, stars.dropFirst()).allSatisfy { $0.magnitude <= $1.magnitude })
        #expect(stars.first?.id == 32_349) // Sirius
    }

    /// Values read from the source files: brightness and type from the original, the rest from the 2007 reduction.
    @Test func siriusMatchesTheSourceFiles() throws {
        let sirius = try star(32_349)
        #expect(sirius.magnitude == -1.44)
        #expect(sirius.colourIndex == 0.009)
        #expect(sirius.spectralType == "A0m...")
        #expect(sirius.parallax == 379.21)
        #expect(sirius.properMotionDec == -1_223.07)
        #expect(sirius.rightAscension == 101.288541052066)
        #expect(abs(try #require(sirius.distance) - 8.60) < 0.01)
    }

    @Test func unreliableDistancesAreWithheld() throws {
        let xiUrsaeMajoris = try star(55_203) // naked-eye double star without a Hipparcos solution
        #expect(xiUrsaeMajoris.hasApproximatePosition)
        #expect(xiUrsaeMajoris.distance == nil)
        for star in try catalogue.get().stars where star.distance != nil {
            #expect(star.parallaxError! / star.parallax! < 0.2)
        }
    }

    @Test func brightnessLimitIsExact() throws {
        let catalogue = try catalogue.get()
        #expect(catalogue.stars(brighterThan: 6.5).count == catalogue.stars.count { $0.magnitude < 6.5 })
        #expect(catalogue.stars(brighterThan: -5).isEmpty)
        #expect(catalogue.stars(brighterThan: 99).count == catalogue.stars.count)
    }

    @Test func damagedFilesAreRefused() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "cosmos-\(UUID().uuidString).stars")
        defer { try? FileManager.default.removeItem(at: url) }
        let original = try Data(contentsOf: root.appending(path: "Resources/Stars/hipparcos.stars"))
        for damaged in [Data(), Data("COSMSTAR".utf8), original.dropLast(1), original.dropFirst(1)] {
            try Data(damaged).write(to: url)
            #expect(throws: StarCatalogue.LoadError.invalidFile) { try StarCatalogue(contentsOf: url) }
        }
    }
}

@Suite struct StarPositionTests {
    /// Moves Hipparcos stars forward 24.75 years and compares them with where Gaia, a different mission, found them.
    @Test func predictedPositionsMatchGaia() throws {
        let text = try String(contentsOf: root.appending(path: "Tests/CosmosAstronomyTests/Fixtures/gaia-dr3-sample.csv"), encoding: .utf8)
        let rows = text.split(separator: "\n").filter { !$0.hasPrefix("#") }.map { $0.split(separator: ",").compactMap { Double($0) } }
        #expect(rows.count == 264)
        let stars = Dictionary(uniqueKeysWithValues: try catalogue.get().stars.map { ($0.id, $0) })
        let epoch = Epoch<TDB>(day: 2_457_389, fraction: 0) // J2016.0
        var errors: [Double] = [], unmoved: [Double] = []
        for row in rows {
            let star = try #require(stars[Int(row[0])]), measured = vector(row[1], row[2])
            let error = separation(star.direction(at: epoch, from: .zero), measured)
            if star.id == 53_947 {
                // Hipparcos flags this faint star as a close pair and gives its parallax as 28 ± 25 mas.
                #expect(try #require(star.parallaxError) > 20)
                continue
            }
            errors.append(error)
            unmoved.append(separation(vector(star.rightAscension, star.declination), measured))
        }
        errors.sort(); unmoved.sort()
        print(String(format: "GAIA median %.4f\"  95%% %.4f\"  max %.4f\"  | without motion: median %.4f\"  max %.2f\"",
                     errors[131], errors[249], errors[262], unmoved[131], unmoved[262]))
        #expect(errors.count == 263)
        #expect(errors[131] < 0.05)
        #expect(errors[249] < 0.25)
        #expect(errors[262] < 2)
        #expect(unmoved[131] > 5 * errors[131]) // the motion really is being applied
    }

    /// ERFA's all-in-one routine uses its own Earth ephemeris and epoch handling, so it checks our chain independently.
    @Test func apparentPlacesMatchERFA() throws {
        let place = try #require(GeographicLocation(latitude: -24.6272, longitude: -70.4045, elevation: 2_635))
        var worst = 0.0
        for (iso, id) in [("1995-03-01T04:00:00Z", 32_349), ("2026-12-24T17:47:28Z", 11_767), ("2026-06-01T03:00:00Z", 87_937),
                          ("2040-09-10T21:30:00Z", 71_683), ("2026-12-24T17:47:28Z", 91_262)] {
            let star = try star(id), time = try engine.get().time(at: Date(iso, strategy: .iso8601))
            let ours = try #require(engine.get().positions(of: [star], at: time, from: place).first)
            let r = Double.pi / 180, perYear = r / 3_600_000
            var ra = 0.0, dec = 0.0, pmRA = 0.0, pmDec = 0.0, px = 0.0, rv = 0.0
            eraPmsafe(star.rightAscension * r, star.declination * r, star.properMotionRA * perYear / cos(star.declination * r),
                      star.properMotionDec * perYear, star.parallax! / 1_000, 0, 2_448_349.0625, 0, 2_451_545, 0, &ra, &dec, &pmRA, &pmDec, &px, &rv)
            var azimuth = 0.0, zenith = 0.0, hour = 0.0, observedDec = 0.0, observedRA = 0.0, origins = 0.0
            #expect(eraAtco13(ra, dec, pmRA, pmDec, px, rv, time.utc.day, time.utc.fraction, time.orientation.ut1MinusUTC, place.longitude * r, place.latitude * r,
                              place.elevation, time.orientation.poleX * r / 3_600, time.orientation.poleY * r / 3_600, 0, 0, 0, 0.55, &azimuth, &zenith, &hour, &observedDec, &observedRA, &origins) >= 0)
            let horizontal = try #require(ours.horizontal)
            worst = max(worst, separation(vector(horizontal.azimuth, horizontal.altitude), vector(azimuth / r, 90 - zenith / r)))
        }
        print(String(format: "ERFA star alt/az worst %.6f\"", worst))
        #expect(worst < 0.01)
    }

    @Test func nakedEyeSkyIsFastEnoughToAnimate() throws {
        let stars = try catalogue.get().stars(brighterThan: 6.5), engine = try engine.get()
        let place = GeographicLocation(latitude: 51.4779, longitude: 0)
        let time = try ContinuousClock().measure { _ = try engine.positions(of: stars, at: engine.time(at: .now), from: place) }
        print("SPEED \(stars.count) stars in \(time)")
        #expect(time < .seconds(1)) // generous: this is an unoptimised build
    }
}
