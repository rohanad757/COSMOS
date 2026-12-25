import CosmosOrbits
import Foundation
import simd
import Testing

func fixture(_ name: String) throws -> String {
    try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/\(name)"), encoding: .utf8)
}

struct SGP4Tests {
    /// Every case and result published with "Revisiting Spacetrack Report #3".
    @Test func matchesThePublishedResults() throws {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withColonSeparatorInTime, .withDashSeparatorInDate]
        var satellite: SGP4?, number = "", compared = 0, worst = 0.0, failed: Set<String> = []
        for line in try fixture("sgp4-verification.csv").split(separator: "\n") where !line.hasPrefix("#") {
            let p = line.split(separator: ",").map(String.init)
            if p[0] == "S" {
                number = p[1]
                let whole = try #require(formatter.date(from: String(p[2].prefix(19))))
                let micro = Double("0" + String(p[2].suffix(7)))!, v = p[3...].compactMap(Double.init)
                satellite = try SGP4(MeanElements(name: number, designator: "", catalogueNumber: Int(number)!, epoch: whole.addingTimeInterval(micro),
                                                  meanMotion: v[0], eccentricity: v[1], inclination: v[2], ascendingNode: v[3], argumentOfPerigee: v[4], meanAnomaly: v[5], drag: v[6]))
                continue
            }
            let v = p.compactMap(Double.init)
            guard let state = try? satellite?.state(minutes: v[0]) else { failed.insert(number); continue }
            worst = max(worst, simd_distance(state.position, SIMD3(v[1], v[2], v[3])))
            #expect(simd_distance(state.velocity, SIMD3(v[4], v[5], v[6])) < 1e-8)
            compared += 1
        }
        #expect(compared == 666)
        #expect(worst < 1e-7) // a tenth of a millimetre; the published values are rounded to a hundredth
        #expect(failed == ["33334"]) // made to fail: its orbit becomes impossible at once
    }

    @Test func unusableElementsAreRefused() {
        let good = MeanElements(name: "", designator: "", catalogueNumber: 1, epoch: .now, meanMotion: 15.5, eccentricity: 0.001, inclination: 51.6,
                                ascendingNode: 0, argumentOfPerigee: 0, meanAnomaly: 0, drag: 0)
        for change in [{ $0.meanMotion = 0 }, { $0.eccentricity = 1.2 }, { $0.meanMotion = 40 }, { $0.drag = .nan }, { $0.inclination = 200 }] as [(inout MeanElements) -> Void] {
            var bad = good
            change(&bad)
            #expect(throws: SGP4.Failure.self) { try SGP4(bad).state(minutes: 0) }
        }
    }
}

struct ElementsFileTests {
    static let header = "OBJECT_NAME,OBJECT_ID,EPOCH,MEAN_MOTION,ECCENTRICITY,INCLINATION,RA_OF_ASC_NODE,ARG_OF_PERICENTER,MEAN_ANOMALY,EPHEMERIS_TYPE,CLASSIFICATION_TYPE,NORAD_CAT_ID,ELEMENT_SET_NO,REV_AT_EPOCH,BSTAR,MEAN_MOTION_DOT,MEAN_MOTION_DDOT"
    static let station = "ISS (ZARYA),1998-067A,2026-12-24T17:39:05.014944,15.49982212,.00066492,51.6325,76.9731,163.5751,196.5455,0,U,25544,999,60129,.12130604E-3,.6471E-4,0"

    @Test func readsCelesTraksFormat() throws {
        let (elements, skipped) = try ElementsFile.read(Data((Self.header + "\r\n" + Self.station + "\r\n").utf8))
        let station = try #require(elements.first)
        #expect(skipped == 0 && station.name == "ISS (ZARYA)" && station.designator == "1998-067A" && station.catalogueNumber == 25_544)
        #expect(abs(station.epoch.timeIntervalSince1970 - 1_798_133_945.014944) < 1e-6)
        #expect(station.drag == 0.00012130604 && station.eccentricity == 0.00066492 && station.orbitClass == .low)
    }

    @Test func damagedRowsAreLeftOut() throws {
        let bad = [Self.station.replacingOccurrences(of: "15.49982212", with: "nan"), Self.station.replacingOccurrences(of: "2026-12-24T", with: "2026-13-24T"),
                   Self.station.replacingOccurrences(of: ",0,U,", with: ",4,U,"), "short,row", Self.station]
        // The same number twice, and six digits, which the old format cannot hold.
        let good = [Self.station, Self.station.replacingOccurrences(of: "25544", with: "101782").replacingOccurrences(of: "ISS (ZARYA)", with: "\"A, B\"")]
        let result = try ElementsFile.read(Data(([Self.header] + good + bad).joined(separator: "\n").utf8))
        #expect(result.elements.map(\.catalogueNumber) == [25_544, 101_782] && result.elements[1].name == "A, B" && result.skipped == 5)
    }

    @Test func answersThatAreNotAListAreRefused() {
        #expect(throws: ElementsFile.ReadError.self) { try ElementsFile.read(Data("No GP data found".utf8)) }
        #expect(throws: ElementsFile.ReadError.empty) { try ElementsFile.read(Data(Self.header.utf8)) }
        #expect(throws: ElementsFile.ReadError.empty) { try ElementsFile.read(Data()) }
    }
}
