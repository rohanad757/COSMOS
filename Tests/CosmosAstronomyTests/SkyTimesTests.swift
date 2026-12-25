@testable import CosmosAstronomy
import CosmosCore
import Foundation
import simd
import Testing

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let resources = root.appending(path: "Resources")
private let engine = Result {
    AstronomyEngine(kernel: try SPKKernel(contentsOf: resources.appending(path: "Ephemeris/de440s.bsp")),
                    earthOrientation: try EarthOrientationTable(contentsOf: resources.appending(path: "EarthOrientation/finals2000A.all")))
}
private let greenwich = GeographicLocation(latitude: 51.4779, longitude: 0)!, sydney = GeographicLocation(latitude: -33.8568, longitude: 151.2153)!

struct Reference: Sendable {
    let day: String, place: GeographicLocation
    /// Sunrise, noon, sunset, moonrise, Moon highest, moonset, dawn, dusk.
    let times: [String]
    init(_ day: String, _ place: GeographicLocation, _ times: String...) { (self.day, self.place, self.times) = (day, place, times) }
}

@Suite struct SkyTimesTests {
    /// Universal Time from the US Naval Observatory, https://aa.usno.navy.mil/api/rstt/oneday, read on 2026-12-25. Rounded to minutes.
    @Test(arguments: [
        Reference("2026-12-25", greenwich, "08:05", "12:00", "15:55", "17:39", "01:02", "09:39", "07:24", "16:36"),
        Reference("2026-06-21", greenwich, "03:43", "12:02", "20:21", "11:40", "17:51", "23:45", "02:55", "21:09"),
        Reference("2026-03-20", greenwich, "06:03", "12:07", "18:13", "06:16", "13:15", "20:35", "05:30", "18:46"),
        Reference("2026-12-25", sydney, "18:43", "01:55", "09:07", "10:31", "15:34", "20:43", "18:14", "09:36"),
        Reference("2026-06-21", sydney, "21:00", "01:57", "06:54", "01:25", "07:28", "13:39", "20:32", "07:22"),
        Reference("2026-03-20", sydney, "19:59", "02:03", "08:07", "22:05", "02:49", "08:34", "19:34", "08:32")
    ])
    func risingAndSettingAgreeWithTheNavalObservatory(reference: Reference) throws {
        let (day, place, times) = (reference.day, reference.place, reference.times)
        let (sunrise, noon, sunset, moonrise, moonHighest, moonset, dawn, dusk) = (times[0], times[1], times[2], times[3], times[4], times[5], times[6], times[7])
        let engine = try engine.get(), start = try Date("\(day)T00:00:00Z", strategy: .iso8601), interval = DateInterval(start: start, duration: 86_400)
        func check(_ found: Date?, _ expected: String, _ what: String, within seconds: Double) throws {
            let date = try #require(found, "\(what)"), wanted = try Date("\(day)T\(expected):00Z", strategy: .iso8601)
            #expect(abs(date.timeIntervalSince(wanted)) <= seconds, "\(day) \(what): \(date.formatted(.iso8601)) instead of \(expected)")
        }
        let sun = try engine.track(of: .body(.sun), during: interval, from: place), moon = try engine.track(of: .body(.moon), during: interval, from: place)
        try check(sun.rises.first, sunrise, "sunrise", within: 45)
        try check(sun.sets.first, sunset, "sunset", within: 45)
        try check(sun.highest.date, noon, "noon", within: 60)
        try check(moon.rises.first, moonrise, "moonrise", within: 60)
        try check(moon.sets.first, moonset, "moonset", within: 60)
        // The Moon's own motion shifts its highest point away from the meridian by up to some minutes.
        try check(moon.highest.date, moonHighest, "Moon highest", within: 600)
        let twilight = try engine.crossings(of: -6, points: sun.points, target: .body(.sun), from: place)
        try check(twilight.first { $0.isRising }?.date, dawn, "dawn", within: 45)
        try check(twilight.first { !$0.isRising }?.date, dusk, "dusk", within: 45)
    }

    /// The total eclipse of 7 September 2025, greatest at 18:12 UT; and an ordinary full Moon.
    @Test func earthsShadowDarkensTheMoonOnlyInAnEclipse() throws {
        let engine = try engine.get()
        func light(_ text: String) throws -> Double {
            let time = engine.time(at: try Date(text, strategy: .iso8601)), moon = try #require(try engine.positions(of: [.moon], at: time, from: greenwich).first)
            return engine.sunlightOnMoon(moon, fromMoonToEarth: try engine.appearance(of: moon, at: time).fromMoonToEarth)
        }
        #expect(try light("2025-09-07T18:12:00Z") == 0)
        #expect(try light("2025-09-07T14:00:00Z") == 1 && light("2025-09-07T22:30:00Z") == 1)
        #expect(try light("2026-12-24T01:28:00Z") == 1)
    }
}

@Suite struct DeepStarTests {
    private static let catalogue = Result { try DeepStarCatalogue(contentsOf: resources.appending(path: "Stars/tycho2.deep")) }

    @Test func readsTheWholeFile() throws {
        let catalogue = try Self.catalogue.get()
        #expect(catalogue.count == 2_423_092 && catalogue.cells.count == 732)
        // Every star is inside its cell, and the brightest come first.
        for (index, cell) in catalogue.cells.enumerated() where index % 20 == 0 {
            let stars = catalogue.stars(inCell: index, yearsSinceJ2000: 0)
            #expect(stars.count == cell.stars.count)
            #expect(stars.allSatisfy { acos(min(1, simd_dot(SIMD3<Double>($0.direction), cell.centre))) < cell.radius + 1e-6 })
            #expect(zip(stars, stars.dropFirst()).allSatisfy { $0.magnitude <= $1.magnitude })
        }
        #expect(throws: DeepStarCatalogue.LoadError.invalidFile) { try DeepStarCatalogue(contentsOf: resources.appending(path: "Stars/hipparcos.stars")) }
    }

    /// Stars that the much later and far more exact Gaia survey measured at J2000 in the fields of the telescope pictures.
    @Test func positionsAgreeWithGaia() throws {
        let catalogue = try Self.catalogue.get()
        let lines = try String(contentsOf: root.appending(path: "Tests/CosmosAstronomyTests/Fixtures/picture-stars.csv"), encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("#") }
        var distances: [Double] = []
        for line in lines {
            let v = line.split(separator: ",").dropFirst().compactMap { Double($0) }, a = v[0] * .pi / 180, d = v[1] * .pi / 180, place = SIMD3(cos(d) * cos(a), cos(d) * sin(a), sin(d))
            let nearest = catalogue.cells(around: place, radius: 1e-4).flatMap { catalogue.cells[$0].stars }.map { simd_length(catalogue.direction(of: catalogue.star($0), yearsSinceJ2000: 0) - place) }.min() ?? 1
            distances.append(nearest * 180 / .pi * 3_600)
        }
        let same = distances.filter { $0 < 2 }.sorted()
        print("TYCHO in Gaia sample: \(same.count) of \(distances.count), median \(same[same.count / 2])″, 90 % within \(same[same.count * 9 / 10])″")
        // Tycho-2 states errors around 0.1″ for its fainter stars; they grow with the years since its mean epoch.
        #expect(same.count > 40 && same[same.count / 2] < 0.25 && same[same.count * 9 / 10] < 0.8)
    }

    @Test func findsAStarByItsNumber() throws {
        let catalogue = try Self.catalogue.get(), star = catalogue.star(1_234_567)
        #expect(catalogue.star(named: star.designation) == star && catalogue.star(named: star.designation.replacingOccurrences(of: "TYC ", with: "")) == star)
        #expect(catalogue.star(named: "TYC 1-2") == nil && catalogue.star(named: "TYC 99999-1-1") == nil)
    }
}

@Suite struct ArtworkTests {
    /// Each drawing must meet its three stars, face the right way and not be stretched much.
    @Test func drawingsAreHeldByTheirStars() throws {
        let artwork = try ConstellationArtwork(contentsOf: resources.appending(path: "Artwork/artwork.json"))
        let stars = Dictionary(uniqueKeysWithValues: try StarCatalogue(contentsOf: resources.appending(path: "Stars/hipparcos.stars")).stars.map { ($0.id, $0) })
        let constellations = try ConstellationCatalogue(contentsOf: resources.appending(path: "Constellations/constellations.json"))
        #expect(artwork.drawings.count == 85)
        for drawing in artwork.drawings {
            #expect(FileManager.default.fileExists(atPath: resources.appending(path: "Artwork/\(drawing.file).png").path), "\(drawing.file)")
            #expect(constellations.constellations.contains { $0.id == drawing.constellation }, "\(drawing.constellation)")
            let places = try drawing.anchors.map { anchor -> SIMD3<Double> in
                let star = try #require(stars[anchor.star]), a = star.rightAscension * .pi / 180, d = star.declination * .pi / 180
                return SIMD3(cos(d) * cos(a), cos(d) * sin(a), sin(d))
            }
            let placement = drawing.placement(stars: places)
            for (anchor, place) in zip(drawing.anchors, places) { #expect(simd_length(simd_normalize(placement * SIMD3(anchor.x, anchor.y, 1)) - place) < 1e-9) }
            // Seen from inside the sky: right on the drawing x down = towards the viewer's back, so the determinant has one sign for all.
            #expect(placement.determinant > 0, "\(drawing.constellation) is mirrored")
        }
    }
}
