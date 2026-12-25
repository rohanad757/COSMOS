import CosmosAstronomy
import CosmosCore
import CosmosRendering
import Foundation
import simd

/// The facts shown about a selected object at one moment.
struct ObjectInfo: Equatable {
    struct Row: Equatable, Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    var name: String
    var kind: String
    var visibility: String
    /// Above the horizon. Nil without a location.
    var isUp: Bool?
    /// The few that matter most.
    var facts: [Row] = []
    var warning: String?
    var rows: [Row]
    var classification: DataClassification
    var source: String
}

extension SkyMapModel {
    /// Recalculated from the full position chain, not read off the picture.
    func info(on object: SkyObject, at date: Date) throws -> ObjectInfo {
        let time = engine.time(at: date), snapshot = try engine.snapshot(at: time, from: place)
        let sunAltitude = snapshot.bodies.first { $0.body == .sun }?.horizontal?.refractedAltitude
        let conditions = try conditions(for: snapshot, at: time)

        /// The catalogue magnitude of the faintest star that an eye could see at this place in the sky.
        func limit(_ horizontal: HorizontalCoordinates?) -> Double? {
            guard let conditions, let horizontal else { return nil }
            return conditions.faintestMagnitude(toward: SkyCamera.direction(longitude: -horizontal.azimuth, latitude: horizontal.refractedAltitude))
        }
        func positionRow(_ horizontal: HorizontalCoordinates?) -> ObjectInfo.Row {
            .init(label: "Position", value: horizontal.map { "\(Int($0.refractedAltitude.rounded()))° \($0.refractedAltitude < 0 ? "below" : "up"), \(CompassText.short($0.azimuth))".replacingOccurrences(of: "-", with: "") } ?? "Needs a location")
        }
        func isUp(_ horizontal: HorizontalCoordinates?) -> Bool? { horizontal.map { $0.refractedAltitude > 0 } }

        func rows(_ apparent: EquatorialCoordinates, _ astrometric: EquatorialCoordinates, _ horizontal: HorizontalCoordinates?) -> [ObjectInfo.Row] {
            [.init(label: "Altitude", value: horizontal.map { PositionText.altitude($0.refractedAltitude) } ?? "Needs a location"),
             .init(label: "Azimuth", value: horizontal.map { PositionText.azimuth($0.azimuth) } ?? "Needs a location"),
             .init(label: "Right ascension", value: PositionText.rightAscension(apparent.rightAscension)),
             .init(label: "Declination", value: PositionText.declination(apparent.declination)),
             .init(label: "RA, J2000 (ICRS)", value: PositionText.rightAscension(astrometric.rightAscension)),
             .init(label: "Dec, J2000 (ICRS)", value: PositionText.declination(astrometric.declination))]
        }
        func magnitude(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1))) }

        switch object {
        case .body(let body):
            guard let position = snapshot.bodies.first(where: { $0.body == body }) else { throw EphemerisError.outsideCoverage }
            var details = constellationRow(position.astrometric) + [ObjectInfo.Row(label: "Distance from Earth", value: PositionText.distance(position)),
                           .init(label: "Light travel time", value: PositionText.duration(position.lightTime)),
                           .init(label: "Magnitude", value: position.magnitude.map { "\(magnitude($0)) (calculated)" } ?? "Not calculated this close to the Sun"),
                           .init(label: "Apparent size", value: PositionText.angularSize(position.angularDiameter))]
            if body != .sun { details.append(.init(label: "Sunlit part", value: position.illuminatedFraction.formatted(.percent.precision(.fractionLength(0))))) }
            return ObjectInfo(name: body.name, kind: body.kind,
                              visibility: Self.visibility(altitude: position.horizontal?.refractedAltitude, sunAltitude: sunAltitude, magnitude: position.magnitude, isSun: body == .sun, limit: limit(position.horizontal)),
                              isUp: isUp(position.horizontal),
                              facts: [positionRow(position.horizontal), .init(label: body == .sun ? "Apparent size" : "Sunlit part", value: body == .sun ? PositionText.angularSize(position.angularDiameter) : position.illuminatedFraction.formatted(.percent.precision(.fractionLength(0)))),
                                      .init(label: "Magnitude", value: position.magnitude.map(magnitude) ?? "–"), .init(label: "Distance", value: PositionText.distance(position))],
                              warning: body == .sun ? "Never look at the Sun without a certified solar filter." : nil,
                              rows: rows(position.apparent, position.astrometric, position.horizontal) + details,
                              classification: .calculatedPosition, source: "JPL DE440s")
        case .star(let index):
            guard let position = try engine.positions(of: [catalogue.stars[index]], at: time, from: place).first else { throw EphemerisError.outsideCoverage }
            let star = position.star
            var details = constellationRow(position.astrometric) + [ObjectInfo.Row(label: "Distance", value: PositionText.distance(star)),
                           .init(label: "Magnitude", value: star.magnitude.formatted(.number.precision(.fractionLength(2)))),
                           .init(label: "Spectral type", value: PositionText.spectralType(star)),
                           .init(label: "Colour (B−V)", value: star.colourIndex.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "Unknown")]
            details.append(.init(label: "Catalogue number", value: "HIP \(star.id)"))
            return ObjectInfo(name: star.displayName, kind: "Star",
                              visibility: Self.visibility(altitude: position.horizontal?.refractedAltitude, sunAltitude: sunAltitude, magnitude: star.magnitude, isSun: false, limit: limit(position.horizontal)),
                              isUp: isUp(position.horizontal),
                              facts: [positionRow(position.horizontal), .init(label: "Magnitude", value: star.magnitude.formatted(.number.precision(.fractionLength(2)))),
                                      .init(label: "Distance", value: PositionText.distance(star)), .init(label: "Spectral type", value: PositionText.spectralType(star))],
                              warning: star.hasApproximatePosition ? "Hipparcos found no reliable solution for this star, so its position is approximate." : nil,
                              rows: rows(position.apparent, position.astrometric, position.horizontal) + details,
                              classification: .catalogueMeasurement, source: "Hipparcos (ESA); position calculated for the time shown")
        case .deepStar(let index):
            guard let star = scenery.deepStars?.star(index) else { throw EphemerisError.outsideCoverage }
            let position = try engine.position(of: star, in: scenery.deepStars!, at: time, from: place)
            let brightness = star.magnitude.formatted(.number.precision(.fractionLength(1))), colour = star.colourIndex.map { $0.formatted(.number.precision(.fractionLength(1))) } ?? "Unknown"
            return ObjectInfo(name: star.designation, kind: "Star",
                              visibility: Self.visibility(altitude: position.horizontal?.refractedAltitude, sunAltitude: sunAltitude, magnitude: star.magnitude, isSun: false, limit: limit(position.horizontal)),
                              isUp: isUp(position.horizontal),
                              facts: [positionRow(position.horizontal), .init(label: "Magnitude", value: brightness), .init(label: "Colour (B−V)", value: colour), .init(label: "Distance", value: "Not measured here")],
                              warning: nil,
                              rows: rows(position.apparent, position.astrometric, position.horizontal) + constellationRow(position.astrometric)
                                  + [.init(label: "Magnitude", value: "\(brightness), converted from Tycho’s bands"), .init(label: "Colour (B−V)", value: colour)],
                              classification: .catalogueMeasurement, source: "Tycho-2 (ESA and Copenhagen University Observatory); position calculated for the time shown")
        case .deepSky(let index):
            guard let object = deepSky?.objects[index] else { throw EphemerisError.outsideCoverage }
            let position = try engine.position(of: object, at: time, from: place)
            var details = constellationRow(position.astrometric)
            details += [.init(label: "Distance", value: PositionText.distance(object)),
                        .init(label: "Magnitude", value: PositionText.magnitude(object)),
                        .init(label: "Apparent size", value: PositionText.size(object))]
            if let morphology = object.morphology { details.append(.init(label: "Hubble type", value: morphology)) }
            let numbers = (object.messier.map { ["M \($0)"] } ?? []) + [object.id] + object.otherNumbers
            details.append(.init(label: "Catalogue number", value: numbers.joined(separator: ", ")))
            if object.names.count > 1 { details.append(.init(label: "Other names", value: object.names.dropFirst().joined(separator: ", "))) }
            return ObjectInfo(name: object.displayName, kind: object.kind.title,
                              visibility: Self.visibility(of: object, altitude: position.horizontal?.refractedAltitude, sunAltitude: sunAltitude), isUp: isUp(position.horizontal),
                              facts: [positionRow(position.horizontal), .init(label: "Magnitude", value: PositionText.magnitude(object)),
                                      .init(label: "Apparent size", value: PositionText.size(object)), .init(label: "Distance", value: PositionText.distance(object))], warning: nil,
                              rows: rows(position.apparent, position.astrometric, position.horizontal) + details, classification: .catalogueMeasurement,
                              source: "OpenNGC\(object.kind == .globularCluster && object.distance != nil ? " and Harris 1996 (2010 edition)" : ""). An outline on the map is a symbol, not an image")
        case .satellite(let number): return try satelliteInfo(number, at: date, snapshot: snapshot, sunAltitude: sunAltitude)
        case .constellation(let index):
            guard let constellations, let direction = direction(of: object, in: snapshot, at: date) else { throw EphemerisError.outsideCoverage }
            let constellation = constellations.constellations[index], equatorial = SkyCamera.angles(snapshot.frame.toEquatorial * direction)
            let horizontal = snapshot.frame.toHorizontal.map { HorizontalCoordinates(direction: $0 * direction) }
            let brightest = catalogue.stars.first { constellations.constellation(at: EquatorialCoordinates(rightAscension: $0.rightAscension, declination: $0.declination)).id == constellation.id }
            var details = [ObjectInfo.Row(label: "Abbreviation", value: constellation.id)]
            if let meaning = constellation.meaning { details.insert(.init(label: "Meaning", value: meaning), at: 0) }
            details += [.init(label: "Altitude of middle", value: horizontal.map { PositionText.altitude($0.refractedAltitude) } ?? "Needs a location"),
                        .init(label: "Azimuth of middle", value: horizontal.map { PositionText.azimuth($0.azimuth) } ?? "Needs a location"),
                        // To the nearest minute and degree: the middle of a figure is not an exact place.
                        .init(label: "Right ascension", value: "About \(PositionText.shortRightAscension((equatorial.longitude * 4).rounded() / 4))"),
                        .init(label: "Declination", value: "About \(PositionText.shortDeclination(equatorial.latitude.rounded()))"),
                        .init(label: "Area", value: "\(constellation.area.formatted(.number.precision(.fractionLength(1)))) square degrees"),
                        .init(label: "Brightest star", value: brightest.map { "\($0.displayName), magnitude \($0.magnitude.formatted(.number.precision(.fractionLength(1))))" } ?? "Unknown")]
            return ObjectInfo(name: constellation.name, kind: "Constellation",
                              visibility: Self.visibility(ofMiddleAt: horizontal?.refractedAltitude, sunAltitude: sunAltitude), isUp: isUp(horizontal),
                              facts: [positionRow(horizontal), .init(label: "Meaning", value: constellation.meaning ?? "–"),
                                      .init(label: "Brightest star", value: brightest?.displayName ?? "Unknown"), .init(label: "Area", value: "\(constellation.area.formatted(.number.precision(.fractionLength(0)))) sq. degrees")],
                              warning: nil, rows: details,
                              classification: .calculatedPosition,
                              source: "Borders and names: IAU, from Stellarium. The lines are a tradition, not part of the definition")
        }
    }

    private func constellationRow(_ place: EquatorialCoordinates) -> [ObjectInfo.Row] {
        constellations.map { [.init(label: "Constellation", value: $0.constellation(at: place).name)] } ?? []
    }

    nonisolated static func visibility(ofMiddleAt altitude: Double?, sunAltitude: Double?) -> String {
        guard let altitude, let sunAltitude else { return "Set a location to see whether it is up." }
        guard altitude > 0 else { return "Its middle is below the horizon" }
        return "Its middle is above the horizon" + (sunAltitude > 0 ? ", in daylight" : sunAltitude > -18 ? ", in twilight" : "")
    }

    /// Extended objects look fainter than a star of the same magnitude, because their light is spread out.
    nonisolated static func visibility(of object: DeepSkyObject, altitude: Double?, sunAltitude: Double?) -> String {
        guard let altitude, let sunAltitude else { return "Set a location to see whether it is up." }
        guard altitude > 0 else { return "Below the horizon" }
        guard sunAltitude < 0 else { return "Above the horizon, in daylight" }
        let up = "Above the horizon" + (sunAltitude > -18 ? ", in twilight" : "")
        if object.kind == .darkNebula { return up + ". A dark cloud, seen only against the light behind it" }
        return switch object.magnitude {
        case .visual(..<4.5), .blue(..<4.5): up + ", may be visible to the naked eye under a dark sky"
        case .visual(..<8), .blue(..<8): up + ", needs binoculars or a telescope"
        case .visual, .blue: up + ", needs a telescope"
        case .doubtful, .unknown: up
        }
    }

    /// Whether it can be seen from here, for clear weather. `limit` is the faintest magnitude an eye sees at that place in the sky.
    nonisolated static func visibility(altitude: Double?, sunAltitude: Double?, magnitude: Double?, isSun: Bool, limit: Double? = nil) -> String {
        guard let altitude, let sunAltitude else { return "Set a location to see whether it is up." }
        guard altitude > 0 else { return "Below the horizon" }
        if isSun { return "Above the horizon" }
        let magnitude = magnitude ?? 0, light = sunAltitude > -0.8 ? "in daylight" : sunAltitude > -18 ? "in twilight" : "on a dark sky"
        // Binoculars add about 4 magnitudes and a small telescope about 7.
        guard let limit else { return "Above the horizon, \(light)" }
        return switch magnitude - limit {
        case ..<(-1): "Visible to the naked eye now, \(light)"
        case ..<0: "Just visible to the naked eye now, \(light)"
        case _ where sunAltitude > -6: "Above the horizon, hidden by \(sunAltitude > -0.8 ? "daylight" : "bright twilight")"
        case ..<4: "Above the horizon \(light), needs binoculars"
        default: "Above the horizon \(light), needs a telescope"
        }
    }
}

extension DeepSkyObject.Kind {
    var title: String {
        switch self {
        case .galaxy: "Galaxy"
        case .galaxyPair: "Pair of galaxies"
        case .galaxyTriplet: "Triplet of galaxies"
        case .galaxyGroup: "Group of galaxies"
        case .openCluster: "Open star cluster"
        case .globularCluster: "Globular star cluster"
        case .clusterWithNebula: "Star cluster with nebula"
        case .association: "Association of stars"
        case .planetaryNebula: "Planetary nebula, the shell of a dying star"
        case .ionisedRegion: "Nebula of glowing hydrogen"
        case .emissionNebula: "Emission nebula"
        case .reflectionNebula: "Reflection nebula"
        case .nebula: "Nebula"
        case .supernovaRemnant: "Supernova remnant"
        case .darkNebula: "Dark nebula"
        case .asterism: "Chance group of stars"
        }
    }
}

extension SolarSystemBody {
    var kind: String {
        switch self {
        case .sun: "Star, the centre of the solar system"
        case .moon: "Earth’s natural satellite"
        case .pluto: "Dwarf planet"
        default: "Planet"
        }
    }
}
