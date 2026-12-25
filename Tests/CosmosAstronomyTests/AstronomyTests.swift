import CERFASelfTest
@testable import CosmosAstronomy
import CosmosCore
import CryptoKit
import Foundation
import simd
import Testing

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let kernelURL = root.appending(path: "Resources/Ephemeris/de440s.bsp")
private let orientationURL = root.appending(path: "Resources/EarthOrientation/finals2000A.all")
private let table = Result { try EarthOrientationTable(contentsOf: orientationURL) }
private let engine = Result { AstronomyEngine(kernel: try SPKKernel(contentsOf: kernelURL), earthOrientation: try table.get()) }

/// One row of Fixtures/horizons.csv.
struct HorizonsRow: Sendable {
    static let sites = ["greenwich": GeographicLocation(latitude: 51.4779, longitude: 0, elevation: 46),
                        "paranal": GeographicLocation(latitude: -24.6272, longitude: -70.4045, elevation: 2_635)]
    static let all: [HorizonsRow] = {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/horizons.csv")
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").filter { !$0.hasPrefix("#") }.compactMap { HorizonsRow($0.split(separator: ",").map(String.init)) }
    }()

    let site: GeographicLocation, body: SolarSystemBody, julianDate: Double
    let astrometric: EquatorialCoordinates, apparent: EquatorialCoordinates, horizontal: HorizontalCoordinates
    let distanceInAU: Double, tdbMinusUT: Double

    init?(_ fields: [String]) {
        let numbers = fields.dropFirst(2).compactMap(Double.init)
        guard fields.count == 11, numbers.count == 9, let site = Self.sites[fields[0]] ?? nil, let body = SolarSystemBody(rawValue: fields[1]) else { return nil }
        self.site = site
        self.body = body
        julianDate = numbers[0]
        astrometric = EquatorialCoordinates(rightAscension: numbers[1], declination: numbers[2])
        apparent = EquatorialCoordinates(rightAscension: numbers[3], declination: numbers[4])
        horizontal = HorizontalCoordinates(azimuth: numbers[5], altitude: numbers[6])
        distanceInAU = numbers[7]
        tdbMinusUT = numbers[8]
    }

    var date: Date { Date(timeIntervalSince1970: (julianDate - 2_440_587.5) * 86_400) }
    /// The civil time, on COSMOS's own time scales.
    var civil: AstronomicalTime { AstronomicalTime(date, orientation: .assumed) }
    /// The same moment using Horizons' value of TDB - UT, to test positions separately from the time model.
    var aligned: AstronomicalTime { AstronomicalTime(utc: civil.utc, ttMinusUTC: tdbMinusUT, orientation: .assumed) }
}

/// Angle between two directions given as (longitude, latitude) in degrees, in arcseconds.
private func separation(_ a: (Double, Double), _ b: (Double, Double)) -> Double {
    func vector(_ p: (Double, Double)) -> SIMD3<Double> {
        let (l, t) = (p.0 * .pi / 180, p.1 * .pi / 180)
        return SIMD3(cos(t) * cos(l), cos(t) * sin(l), sin(t))
    }
    return 2 * asin((vector(a) - vector(b)).length / 2) * 180 / .pi * 3_600
}
private func separation(_ a: EquatorialCoordinates, _ b: EquatorialCoordinates) -> Double {
    separation((a.rightAscension, a.declination), (b.rightAscension, b.declination))
}

@Suite struct HorizonsValidation {
    @Test func referenceSetIsComplete() {
        #expect(HorizonsRow.all.count == 260)
    }

    @Test(arguments: SolarSystemBody.seenFromEarth)
    func matchesHorizons(body: SolarSystemBody) throws {
        let engine = try engine.get()
        var worst = (astrometric: 0.0, apparent: 0.0, horizontal: 0.0, covered: 0.0, distance: 0.0, civil: 0.0)
        for row in HorizonsRow.all where row.body == body {
            let aligned = try #require(engine.positions(of: [body], at: row.aligned, from: row.site).first)
            worst.astrometric = max(worst.astrometric, separation(aligned.astrometric, row.astrometric))
            worst.apparent = max(worst.apparent, separation(aligned.apparent, row.apparent))
            worst.distance = max(worst.distance, abs(aligned.distanceInAU / row.distanceInAU - 1))

            let time = engine.time(at: row.date)
            let civil = try #require(engine.positions(of: [body], at: time, from: row.site).first)
            let horizontal = try #require(civil.horizontal)
            let error = separation((horizontal.azimuth, horizontal.altitude), (row.horizontal.azimuth, row.horizontal.altitude))
            if time.orientation.basis == .assumed { worst.horizontal = max(worst.horizontal, error) } else { worst.covered = max(worst.covered, error) }
            if row.julianDate >= 2_415_020 { worst.civil = max(worst.civil, separation(civil.astrometric, row.astrometric)) }
        }
        print(String(format: "HORIZONS %-8@ astrometric %.4f\"  apparent %.4f\"  civil-time astrometric %.4f\"  alt/az %.3f\" with data, %.2f\" without  distance %.1e",
                     body.rawValue as NSString, worst.astrometric, worst.apparent, worst.civil, worst.covered, worst.horizontal, worst.distance))
        #expect(worst.astrometric < 1)
        #expect(worst.apparent < 1)
        #expect(worst.civil < 1)          // phase 2 criterion: 1 arcsecond, 1900 to 2100
        #expect(worst.covered < 1)
        #expect(worst.horizontal < 60)    // phase 3 criterion: 1 arcminute
        #expect(worst.distance < 1e-5)
    }
}

@Suite struct TimeTests {
    // TT - UTC = 32.184 s + leap seconds (IERS): 32 from 1999, 37 from 2017.
    @Test(arguments: [("2000-01-01T12:00:00Z", 64.184), ("2016-12-31T23:59:59Z", 68.184), ("2017-01-01T00:00:00Z", 69.184), ("2026-12-24T00:00:00Z", 69.184)])
    func leapSeconds(iso: String, expected: Double) throws {
        #expect(abs(AstronomicalTime(try Date(iso, strategy: .iso8601), orientation: .assumed).ttMinusUTC - expected) < 1e-6)
    }

    @Test func timeModelStaysCloseToHorizons() {
        for row in HorizonsRow.all { #expect(abs(row.civil.ttMinusUTC - row.tdbMinusUT) < 5, "JD \(row.julianDate)") }
    }
}

@Suite struct KernelTests {
    @Test func fileIsTheOneNASAPublished() throws {
        let digest = Insecure.MD5.hash(data: try Data(contentsOf: kernelURL)).map { String(format: "%02x", $0) }.joined()
        #expect(digest == "3917ee56769db332790c751e2168843d") // aa_checksums.txt at NAIF
    }

    @Test func datesOutsideCoverageAreRefused() throws {
        let time = try engine.get().time(at: Date("2200-01-01T00:00:00Z", strategy: .iso8601))
        #expect(throws: EphemerisError.outsideCoverage) { try engine.get().positions(at: time, from: nil) }
    }

    @Test func damagedFilesAreRefused() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "cosmos-\(UUID().uuidString).bsp")
        defer { try? FileManager.default.removeItem(at: url) }
        let original = try FileHandle(forReadingFrom: kernelURL).read(upToCount: 200_000) ?? Data()
        for damaged in [Data(), Data("not a kernel".utf8), original] {
            try damaged.write(to: url)
            #expect(throws: EphemerisError.self) { try SPKKernel(contentsOf: url) }
        }
    }

    /// Velocity is the derivative of position, checked numerically.
    @Test func velocityMatchesPositionChange() throws {
        let kernel = try SPKKernel(contentsOf: kernelURL)
        for body in SolarSystemBody.seenFromEarth {
            let t = 8.0e8, step = 60.0
            let change = try (kernel.state(of: body.naifID, at: t + step).position - kernel.state(of: body.naifID, at: t - step).position) / (2 * step)
            #expect(try (kernel.state(of: body.naifID, at: t).velocity - change).length < 1e-5)
        }
    }
}

@Suite struct EngineTests {
    @Test func erfaReproducesItsOwnReferenceValues() {
        #expect(erfa_self_test(0, nil) == 0)
    }

    @Test func noLocationMeansNoAltitude() throws {
        let positions = try engine.get().positions(at: engine.get().time(at: Date(timeIntervalSince1970: 1_798_000_000)), from: nil)
        #expect(positions.count == SolarSystemBody.seenFromEarth.count)
        #expect(positions.allSatisfy { $0.horizontal == nil })
    }

    /// Published mean values: about 29' at the horizon and 5.4' at 10° (Meeus, chapter 16).
    @Test func refractionIsRealistic() {
        func lift(_ altitude: Double) -> Double { (HorizontalCoordinates(azimuth: 0, altitude: altitude).refractedAltitude - altitude) * 60 }
        #expect(abs(lift(0) - 29) < 0.5)
        #expect(abs(lift(10) - 5.4) < 0.1)
        #expect(lift(90) < 0.01)
        #expect(lift(-5) == 0)
    }

    @Test func locationsOutsideEarthAreRejected() {
        #expect(GeographicLocation(latitude: 91, longitude: 0) == nil)
        #expect(GeographicLocation(latitude: 0, longitude: 181) == nil)
        #expect(GeographicLocation(latitude: .nan, longitude: 0) == nil)
        #expect(GeographicLocation(latitude: -90, longitude: 180) != nil)
    }
}

@Suite struct EarthOrientationTests {
    private func orientation(_ iso: String) throws -> EarthOrientation {
        try table.get().orientation(at: Date(iso, strategy: .iso8601))
    }

    /// Values as printed in the file for these midnights.
    @Test func midnightsMatchTheFile() throws {
        let measured = try orientation("2026-12-20T00:00:00Z")
        #expect(measured.basis == .measured)
        #expect(abs(measured.ut1MinusUTC - -0.1110073) < 1e-9)
        #expect(abs(measured.poleX - 0.084710) < 1e-9 && abs(measured.poleY - 0.348956) < 1e-9)
        #expect(try orientation("2026-12-26T00:00:00Z").basis == .predicted)
        #expect(try abs(orientation("1973-01-02T00:00:00Z").ut1MinusUTC - 0.8084178) < 1e-9)
    }

    /// UTC gained a second at the end of 2016. UT1 itself must run on smoothly through it.
    @Test func leapSecondsAreNotSmearedOverADay() throws {
        let before = try orientation("2016-12-31T23:59:59Z").ut1MinusUTC, after = try orientation("2017-01-01T00:00:00Z").ut1MinusUTC
        #expect(before < -0.4 && after > 0.5)
        #expect(abs(after - before - 1) < 1e-6)
    }

    @Test func datesOutsideTheTableAreMarkedAsAssumed() throws {
        for iso in ["1973-01-01T23:59:59Z", "2027-12-31T00:00:00Z", "2050-01-01T00:00:00Z"] {
            #expect(try orientation(iso) == .assumed)
        }
        #expect(try orientation("2027-12-30T23:59:59Z").basis == .predicted)
    }

    @Test func damagedFilesAreRefused() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "cosmos-\(UUID().uuidString).all")
        defer { try? FileManager.default.removeItem(at: url) }
        let lines = try String(contentsOf: orientationURL, encoding: .utf8).split(separator: "\n").prefix(10).map(String.init)
        let missingDay = lines[..<4] + lines[5...]
        let garbled = lines.map { $0.replacing("0.8", with: "x.8") }
        for damaged in ["", "not a table", missingDay.joined(separator: "\n"), garbled.joined(separator: "\n")] {
            try Data(damaged.utf8).write(to: url)
            #expect(throws: EarthOrientationTable.LoadError.invalidFile) { try EarthOrientationTable(contentsOf: url) }
        }
    }
}

@Suite struct SkyFrameTests {
    /// The matrices used for drawing must agree with the validated step-by-step calculation.
    @Test func drawingMatricesMatchThePositions() throws {
        let engine = try engine.get()
        var worst = (horizontal: 0.0, equatorial: 0.0)
        for row in HorizonsRow.all {
            let time = engine.time(at: row.date)
            let snapshot = try engine.snapshot(at: time, from: row.site)
            let toHorizontal = try #require(snapshot.frame.toHorizontal)
            for body in snapshot.bodies {
                let h = HorizontalCoordinates(direction: toHorizontal * body.direction), expected = try #require(body.horizontal)
                worst.horizontal = max(worst.horizontal, separation((h.azimuth, h.altitude), (expected.azimuth, expected.altitude)))
                worst.equatorial = max(worst.equatorial, separation((snapshot.frame.toEquatorial * body.direction).equatorial, body.apparent))
            }
        }
        #expect(worst.horizontal < 1e-6)
        #expect(worst.equatorial < 1e-6)
        #expect(try engine.snapshot(at: engine.time(at: .now), from: nil).frame.toHorizontal == nil)
    }

    @Test func refractionIsContinuousBelowTheHorizon() {
        func seen(_ altitude: Double) -> Double { HorizontalCoordinates(azimuth: 0, altitude: altitude).refractedAltitude }
        for altitude in stride(from: -7.0, to: 3, by: 0.01) {
            let step = seen(altitude + 0.01) - seen(altitude)
            #expect(step > 0 && step < 0.02)
        }
    }
}

@Suite struct BodyAppearanceTests {
    /// Magnitude, size and phase against Horizons, seen from Earth's centre.
    @Test(arguments: SolarSystemBody.seenFromEarth)
    func matchesHorizons(body: SolarSystemBody) throws {
        let engine = try engine.get()
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/brightness.csv")
        let rows = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
            .map { $0.split(separator: ",", omittingEmptySubsequences: false).map(String.init) }.filter { $0[0] == body.rawValue }
        #expect(rows.count == 8)
        var worst = (magnitude: 0.0, size: 0.0, phase: 0.0)
        for row in rows {
            let date = Date(timeIntervalSince1970: (try #require(Double(row[1])) - 2_440_587.5) * 86_400)
            let seen = try #require(engine.positions(of: [body], at: engine.time(at: date), from: nil).first)
            if let magnitude = Double(row[2]), let ours = seen.magnitude { worst.magnitude = max(worst.magnitude, abs(ours - magnitude)) }
            if let size = Double(row[3]) { worst.size = max(worst.size, abs(seen.angularDiameter * 3_600 / size - 1)) }
            if let phase = Double(row[4]) { worst.phase = max(worst.phase, abs(seen.phaseAngle - phase)) }
        }
        print(String(format: "BRIGHTNESS %-8@ magnitude %.3f  size %.5f  phase %.4f", body.rawValue as NSString, worst.magnitude, worst.size, worst.phase))
        #expect(worst.magnitude < 0.3)
        #expect(worst.size < 0.002)
        #expect(worst.phase < 0.02)
    }
}
