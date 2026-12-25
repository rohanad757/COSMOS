import CosmosCore
import CosmosMissions
import Foundation
import simd
import Testing

struct ReaderTests {
    private func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/\(name)"))
    }

    @Test func launches() throws {
        let launches = try LaunchSchedule.read(fixture("launches.json"))
        #expect(launches.count == 5)
        #expect(launches == launches.sorted { $0.time < $1.time })
        let starlink = try #require(launches.first { $0.name.contains("15-21") })
        #expect(starlink.time == Date(timeIntervalSince1970: 1_798_312_680) && starlink.precision == .minute && starlink.hasClockTime)
        #expect(starlink.rocket.hasPrefix("Falcon 9") && starlink.site == "Vandenberg SFB, CA, USA" && starlink.orbit == "Low Earth Orbit" && starlink.status == "Go for Launch")
        #expect(launches.contains { $0.precision == .month } && launches.contains { $0.precision == .vague("Quarter 1") })
    }

    @Test func oneDamagedLaunchDoesNotHideTheOthers() throws {
        let text = #"{"results":[{"id":5},{"id":"a","name":"Rocket\u0007 | Cargo","net":"2027-01-01T00:00:00Z"}]}"#
        let launches = try LaunchSchedule.read(Data(text.utf8))
        #expect(launches.count == 1 && launches[0].name == "Rocket  | Cargo" && launches[0].precision == .vague("Unknown"))
        #expect(throws: (any Error).self) { try LaunchSchedule.read(Data("<html>".utf8)) }
    }

    @Test func onlyLivingPeopleAreInSpace() throws {
        let crew = try SpaceCrew.read(fixture("crew.json"))
        #expect(crew.count == 10)
        #expect(!crew.contains { ["Laika", "Starman"].contains($0.name) } && crew.allSatisfy { $0.since != nil && !$0.agency.isEmpty })
    }

    @Test func deepSpaceNetwork() throws {
        let status = try DeepSpaceNetworkStatus(fixture("dsn.xml"))
        #expect(status.date == Date(timeIntervalSince1970: 1_798_193_194))
        #expect(status.dishes.count == 14 && Set(status.dishes.map(\.station)) == ["Goldstone", "Madrid", "Canberra"])
        let voyager = status.contacts(with: ["VGR1"])
        #expect(voyager.count == 1 && voyager[0].dish.name == "DSS63" && voyager[0].dish.station == "Madrid")
        #expect(voyager[0].signals.count == 1)
        let signal = voyager[0].signals[0]
        #expect(signal.spacecraft == "VGR1" && signal.isDownlink && signal.carriesData && signal.dataRate == 160 && signal.band == "X")
        #expect(status.contacts(with: ["JWST"]).first?.signals.count == 3 && status.contacts(with: ["KPLO"]).isEmpty)
        #expect(throws: (any Error).self) { try DeepSpaceNetworkStatus(Data("<dsn><dish".utf8)) }
    }

    @Test func trajectories() throws {
        let path = try Trajectory(fixture("voyager.txt"))
        #expect(path.times == [2_461_375.5, 2_461_395.5, 2_461_415.5] && path.solution == "Voyager_1_ST+refit2022_m")
        // JPL's own row for 25 December 2026, which lies between two rows of the table.
        let state = try #require(path.state(at: 2_461_399.5))
        #expect(simd_distance(state.position, SIMD3(-4.826717833002806e9, -2.479094124886374e10, 5.471942085877786e9)) < 1)
        #expect(simd_distance(state.velocity, SIMD3(-2.068889266961640, -16.39884936823178, 3.605553128157196)) < 1e-6)
        #expect(path.state(at: 2_461_375) == nil && path.state(at: 2_461_416) == nil)
    }

    @Test func trajectoriesThatEndEarlyAreAskedForAgain() throws {
        let refusal = try fixture("hera-refused.txt")
        #expect(throws: Trajectory.ReadError.endsBefore(Date(timeIntervalSince1970: 1_799_798_469))) { try Trajectory(refusal) }
        let probe = try #require(Probe.all.first { $0.name == "Hera" }), today = Date(timeIntervalSince1970: 1_798_200_000)
        try probe.request(on: today).check(refusal)
        let shorter = probe.request(on: today, end: Date(timeIntervalSince1970: 1_799_798_469))
        #expect(shorter.url.absoluteString.contains("STOP_TIME=\'2027-01-13\'") && shorter.key != probe.request(on: today).key)
        #expect(throws: (any Error).self) { try shorter.check(refusal) }
        #expect(throws: (any Error).self) { try Trajectory(Data("Cannot interpret date".utf8)) }
    }
}
