import CosmosAstronomy
import CosmosCore
import CosmosOrbits
import CosmosRendering
import Foundation
import simd

extension SkyMapModel {
    /// The facts about a satellite. Nothing is said about its brightness, because the orbit data do not hold it.
    func satelliteInfo(_ number: Int, at date: Date, snapshot: SkySnapshot, sunAltitude: Double?) throws -> ObjectInfo {
        guard let satellite = satellites[number] else { throw SatelliteProblem.missing }
        let elements = satellite.elements
        var details = [ObjectInfo.Row(label: "One turn takes", value: "\(Int(elements.period.rounded())) minutes"), .init(label: "Orbit", value: elements.orbitClass.rawValue)]
        if let year = MissionText.launchYear(elements.designator) { details.append(.init(label: "Launched", value: year)) }
        details += [.init(label: "Catalogue number", value: "\(number)"), .init(label: "Magnitude", value: "Not in the orbit data")]
        func info(_ visibility: String, isUp: Bool?, facts: [ObjectInfo.Row] = [], warning: String? = nil, rows: [ObjectInfo.Row] = []) -> ObjectInfo {
            ObjectInfo(name: elements.title, kind: elements.kind, visibility: visibility, isUp: isUp, facts: facts, warning: warning, rows: rows + details,
                       classification: .predictedTrajectory,
                       source: "Calculated with SGP4 from CelesTrak orbit data for \(Self.day(elements.epoch)). A prediction, not live tracking. The data hold no brightness. \(number == 25_544 ? "The station is drawn as the very bright star that NASA compares it with" : "It is drawn like a star of magnitude 2, as are all satellites but the International Space Station"). Clouds are not considered")
        }
        guard let place else { return info("Set a location to see whether it is up.", isUp: nil) }
        guard SkySatellites.isUsable(elements, at: date) else {
            return info("Its orbit data are for \(Self.day(elements.epoch)), too far from the time shown.", isUp: nil)
        }
        guard let sighting = try satellites.watch(at: date, from: place).sighting(of: satellite) else { return info("Its position cannot be calculated for this time.", isUp: nil) }
        let horizontal = HorizontalCoordinates(direction: sighting.direction), up = horizontal.refractedAltitude, isUp = sighting.direction.z > 0
        let equatorial = SkyCamera.angles(snapshot.frame.toEquatorial * SkyView(snapshot.frame).fromICRS.transpose * sighting.direction)
        let days = abs(date.timeIntervalSince(elements.epoch)) / 86_400
        return info(Self.visibility(of: sighting, sunAltitude: sunAltitude), isUp: isUp,
                    facts: [.init(label: "Position", value: "\(Int(abs(up).rounded()))° \(up < 0 ? "below" : "up"), \(CompassText.short(horizontal.azimuth))"),
                            .init(label: "Distance", value: MissionText.kilometres(sighting.distance)),
                            .init(label: "Above the ground", value: MissionText.kilometres(sighting.height)),
                            .init(label: "Light", value: sighting.sunlight == .none ? "Earth’s shadow" : "Sunlit")],
                    warning: days > SkySatellites.freshDays ? "Its orbit data are \(MissionText.age(days * 86_400)) from the time shown, so it can come minutes earlier or later." : nil,
                    rows: [.init(label: "Altitude", value: PositionText.altitude(up)), .init(label: "Azimuth", value: PositionText.azimuth(horizontal.azimuth)),
                           .init(label: "Right ascension", value: PositionText.shortRightAscension(equatorial.longitude < 0 ? equatorial.longitude + 360 : equatorial.longitude)),
                           .init(label: "Declination", value: PositionText.shortDeclination(equatorial.latitude)),
                           .init(label: "May be off by", value: MissionText.uncertainty(of: elements, at: date))])
    }

    private static func day(_ date: Date) -> String { date.formatted(Date.FormatStyle(timeZone: .gmt).day().month(.abbreviated).year()) }

    /// Whether it can be seen from here, for clear weather.
    nonisolated static func visibility(of sighting: SatelliteSighting, sunAltitude: Double?) -> String {
        guard sighting.direction.z > 0 else { return "Below the horizon" }
        if sighting.sunlight == .none { return "Above the horizon, but dark in Earth’s shadow" }
        return switch sunAltitude ?? 0 {
        case (-0.8)...: "Above the horizon, hidden by daylight"
        case PassFinder.darkSun...: "Above the horizon, hard to see in bright twilight"
        default: "In sunlight above you: a moving point of light"
        }
    }
}

enum SatelliteProblem: Error, CustomStringConvertible {
    case missing
    var description: String { "The saved orbit data no longer hold this satellite." }
}
