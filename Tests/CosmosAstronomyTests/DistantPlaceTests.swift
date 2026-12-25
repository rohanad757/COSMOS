@testable import CosmosAstronomy
import Foundation
import simd
import Testing

private let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")
private func angle(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { atan2(simd_length(simd_cross(a, b)), simd_dot(a, b)) * 180 / .pi }

@Suite struct DistantPlaceTests {
    @Test func distancesAreThePublishedOnes() {
        #expect(abs(DistantPlace.proximaCentauri.distance - 4.2465) < 0.0002)
        #expect(abs(DistantPlace.sagittariusA.distance - 26_996) < 2)
        #expect(abs(DistantPlace.andromeda.distance - 2.482e6) < 1e3)
    }

    /// Gaia and Hipparcos measured Proxima 25 years apart, independently.
    @Test func proximaIsWhereHipparcosSawIt() throws {
        let star = try #require(StarCatalogue(contentsOf: resources.appending(path: "Stars/hipparcos.stars")).stars.first { $0.id == 70_890 })
        let (ra, dec) = (star.rightAscension * .pi / 180, star.declination * .pi / 180)
        let there = DistantPlace.proximaCentauri.position(yearsSinceJ2000: 1991.25 - 2000)
        #expect(angle(there, SIMD3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec))) * 3_600 < 0.1)
        // Without its motion it would be 97 arcseconds away.
        #expect(angle(there, DistantPlace.proximaCentauri.position(yearsSinceJ2000: 16)) * 3_600 > 90)
        // Through space: 32 km/s relative to the Sun.
        let speed = simd_distance(there, DistantPlace.proximaCentauri.position(yearsSinceJ2000: -7.75)) / 31_557_600
        #expect(abs(speed - 32.4) < 0.3)
    }

    @Test func andromedaIsWhereTheDeepSkyCatalogueHasIt() throws {
        let galaxy = try #require(DeepSkyCatalogue(contentsOf: resources.appending(path: "DeepSky/deep-sky.json")).objects.first { $0.id == "NGC 224" })
        #expect(angle(galaxy.direction, DistantPlace.andromeda.position(yearsSinceJ2000: 0)) * 3_600 < 1)
    }

    /// The Event Horizon Telescope measured a ring 51.8 ± 2.3 microarcseconds across, which is not where these numbers come from.
    @Test func theBlackHoleIsAsLargeAsItWasSeen() {
        #expect(abs(DistantPlace.horizonRadius - 12.7e6) < 0.05e6)
        let distance = DistantPlace.sagittariusA.distance * DistantPlace.kilometresPerLightYear
        let across = 2 * DistantPlace.shadowRadius / distance * 180 / .pi * 3.6e9
        #expect(abs(across - 51.8) < 2.3, "\(across)")
    }
}

@Suite struct GalaxyModelTests {
    private let kiloparsec = 1_000 * DistantPlace.kilometresPerParsec

    @Test func theSunIsOnTheRightSideOfTheMilkyWay() {
        let model = GalaxyModel.milkyWay, sun = model.toDisc * -DistantPlace.milkyWay.position(yearsSinceJ2000: 0) / kiloparsec
        #expect(abs(sun.x + 8.277) < 0.001 && abs(sun.y) < 0.02 && abs(sun.z) < 0.02)
        #expect(abs(model.toDisc.determinant - 1) < 1e-9)
        // Deneb, in the direction in which the Sun moves (longitude 84°), and the galactic pole in Coma Berenices.
        let deneb = SIMD3(cos(45.28 * .pi / 180) * cos(310.36 * .pi / 180), cos(45.28 * .pi / 180) * sin(310.36 * .pi / 180), sin(45.28 * .pi / 180))
        let there = model.toDisc * deneb
        #expect(abs(atan2(there.y, there.x) * 180 / .pi - 84.3) < 0.1 && abs(asin(there.z) * 180 / .pi - 2.0) < 0.1)
    }

    /// Where the line from the centre through the Sun crosses the arms, compared with the figures in Reid et al. 2019.
    @Test func theArmsLieWhereTheyWereMeasured() throws {
        func radius(_ name: String, _ azimuth: Double) throws -> Double { try #require(GalaxyModel.arms.first { $0.name == name }).radius(at: azimuth) }
        #expect(try abs(radius("Perseus", 40) - 8.87) < 1e-9 && abs(radius("Outer", 18) - 12.24) < 1e-9)
        // Towards the Sun: Sagittarius 1.1 to 1.5 kpc inside its orbit, Perseus about 2 kpc outside.
        #expect(try (6.6...7.1).contains(radius("Sagittarius–Carina", 0)) && (9.7...10.4).contains(radius("Perseus", 0)))
        // The arms trail: against the rotation they lead outwards.
        for arm in GalaxyModel.arms where arm.name != "Norma" { #expect(arm.radius(at: arm.measured.lowerBound) > arm.radius(at: arm.measured.upperBound)) }
        // The map is brighter in young stars on the Perseus arm than beside it.
        func young(_ r: Double, _ azimuth: Double) -> Double { let a = azimuth * .pi / 180; return GalaxyModel.milkyWay.light(x: -r * cos(a), y: r * sin(a)).young }
        #expect(try young(radius("Perseus", 60), 60) > 3 * young(radius("Perseus", 60) + 1.3, 60))
        #expect(GalaxyModel.milkyWay.light(x: 18.1, y: 0) == .init(old: 0, young: 0, dust: 0))
    }

    /// Projected on the sky, the disc must look like Andromeda's outline: long axis at 35°, north-western side nearer.
    @Test func andromedasDiscIsTiltedAsWeSeeIt() {
        let model = GalaxyModel.andromeda, centre = DistantPlace.andromeda.position(yearsSinceJ2000: 0), sight = simd_normalize(centre)
        let east = simd_normalize(simd_cross(SIMD3(0, 0, 1), sight)), north = simd_cross(sight, east)
        #expect(abs(model.toDisc.determinant - 1) < 1e-9)
        #expect(abs(acos(abs(simd_dot(model.toDisc.transpose * SIMD3(0, 0, 1), sight))) * 180 / .pi - 78) < 1e-6)
        var longest = (0.0, 0.0), northWest = 0.0
        for degree in 0..<360 {
            let a = Double(degree) * .pi / 180, point = model.toDisc.transpose * SIMD3(cos(a), sin(a), 0)
            let x = simd_dot(point, east), y = simd_dot(point, north), angle = atan2(x, y) * 180 / .pi
            if hypot(x, y) > longest.0 + 1e-9 { longest = (hypot(x, y), angle) }
            if abs((angle - 305).remainder(dividingBy: 360)) < 5 { northWest = simd_dot(point, sight) }
        }
        #expect(abs((longest.1 - 35).remainder(dividingBy: 180)) < 1)
        #expect(northWest < -0.9)
    }
}
