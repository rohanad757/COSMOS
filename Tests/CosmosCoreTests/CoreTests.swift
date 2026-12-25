import CosmosCore
import Foundation
import Testing

@Suite struct JulianDateTests {
    // Expected values: the J2000 epoch, the Unix epoch and the MJD zero point (JD 2400000.5) by definition;
    // 1957-10-04.81 = 2436116.31 is example 7.a in Meeus, Astronomical Algorithms.
    @Test(arguments: [
        ("2000-01-01T12:00:00Z", 2_451_545.0),
        ("1970-01-01T00:00:00Z", 2_440_587.5),
        ("1858-11-17T00:00:00Z", 2_400_000.5),
        ("1957-10-04T19:26:24Z", 2_436_116.31),
    ])
    func matchesPublishedValues(iso: String, expected: Double) throws {
        let date = try Date(iso, strategy: .iso8601)
        #expect(abs(JulianDateUTC(date).value - expected) < 1e-8)
    }
}

@Suite struct NetworkPolicyTests {
    let policy = NetworkPolicy.standard

    @Test func allowsDocumentedHostsOverHTTPS() throws {
        try policy.validate(#require(URL(string: "https://celestrak.org/NORAD/elements/gp.php?FORMAT=csv")))
        try policy.validate(#require(URL(string: "https://CelesTrak.org:443/")))
    }

    @Test(arguments: [
        ("http://celestrak.org/", NetworkPolicy.Violation.notHTTPS),
        ("file:///etc/passwd", .notHTTPS),
        ("https://celestrak.org.example.com/", .hostNotAllowed("celestrak.org.example.com")),
        ("https://sub.celestrak.org/", .hostNotAllowed("sub.celestrak.org")),
        ("https://celestrak.org@example.com/", .embeddedCredentials),
        ("https://celestrak.org:8443/", .nonStandardPort(8443)),
    ])
    func rejectsEverythingElse(address: String, violation: NetworkPolicy.Violation) throws {
        let url = try #require(URL(string: address))
        #expect(throws: violation) { try policy.validate(url) }
    }
}

@Suite struct DataProviderTests {
    @Test func identifiersAreUnique() {
        #expect(Set(DataProvider.all.map(\.id)).count == DataProvider.all.count)
    }

    @Test func onlineProvidersDeclareARefreshLimit() {
        for provider in DataProvider.all where provider.host != nil {
            #expect((provider.minimumRefreshInterval ?? 0) > 0, "\(provider.name)")
        }
    }

    @Test func celestrakRespectsTheTwoHourRule() throws {
        let provider = try #require(DataProvider.all.first { $0.id == "celestrak" })
        #expect(try #require(provider.minimumRefreshInterval) >= 7_200)
    }
}

@Test func unfinishedSectionsPointToALaterPhase() {
    for section in AppSection.allCases {
        if let phase = section.plannedPhase { #expect(phase.status != .done, "\(section.title)") }
    }
}

@Suite struct FlightControlsTests {
    @Test func startsWithTheKeysOfTheBrief() {
        let controls = FlightControls.standard
        #expect(FlightAction.allCases.map { controls[$0].label } == ["W", "S", "A", "D", "Space", "⌃ Control", "⇧ Shift"])
    }

    @Test func aKeyInUseIsSwapped() throws {
        var controls = FlightControls.standard
        controls.assign(try #require(FlightKey(character: "W")), to: .up)
        #expect(controls[.up].label == "W" && controls[.forward].label == "Space")
        #expect(controls.action(for: try #require(FlightKey(character: " "))) == .forward)
        #expect(Set(FlightAction.allCases.map { controls[$0] }).count == 7)
    }

    @Test func survivesSavingAndRefusesDamage() throws {
        var controls = FlightControls.standard
        controls.assign(.option, to: .left)
        controls.assign(try #require(FlightKey(character: "\u{F700}")), to: .forward)
        #expect(FlightControls(storedText: controls.storedText) == controls)
        for text in ["", "{}", "{\"forward\":\"w\"}", controls.storedText.replacing("option", with: "shift"), controls.storedText.replacing("option", with: "wrong")] {
            #expect(FlightControls(storedText: text) == nil)
        }
        #expect(FlightKey(character: "\u{1B}") == nil)
    }
}
