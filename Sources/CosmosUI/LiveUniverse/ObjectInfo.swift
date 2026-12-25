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
                              visibility: Self.visibility(altitude: position.horizontal?.refractedAltitude, sunAltitude: sunAltitude, magnitude: position.magnitude, isSun: body == .sun),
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
                              visibility: Self.visibility(altitude: position.horizontal?.refractedAltitude, sunAltitude: sunAltitude, magnitude: star.magnitude, isSun: false),
                              warning: star.hasApproximatePosition ? "Hipparcos found no reliable solution for this star, so its position is approximate." : nil,
                              rows: rows(position.apparent, position.astrometric, position.horizontal) + details,
                              classification: .catalogueMeasurement, source: "Hipparcos (ESA); position calculated for the time shown")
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
                              visibility: Self.visibility(of: object, altitude: position.horizontal?.refractedAltitude, sunAltitude: sunAltitude), warning: nil,
                              rows: rows(position.apparent, position.astrometric, position.horizontal) + details, classification: .catalogueMeasurement,
                              source: "OpenNGC\(object.kind == .globularCluster && object.distance != nil ? " and Harris 1996 (2010 edition)" : "")\(picture(of: .deepSky(index)) == nil ? ". The outline is a symbol, not an image" : "")")
        case .constellation(let index):
            guard let constellations, let direction = direction(of: object, in: snapshot) else { throw EphemerisError.outsideCoverage }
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
                              visibility: Self.visibility(ofMiddleAt: horizontal?.refractedAltitude, sunAltitude: sunAltitude), warning: nil, rows: details,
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

    /// Geometry and daylight only. Weather, light pollution and glare from the Moon are not considered.
    nonisolated static func visibility(altitude: Double?, sunAltitude: Double?, magnitude: Double?, isSun: Bool) -> String {
        guard let altitude, let sunAltitude else { return "Set a location to see whether it is up." }
        guard altitude > 0 else { return "Below the horizon" }
        if isSun { return "Above the horizon" }
        guard sunAltitude < 0 else { return "Above the horizon, in daylight" }
        let aid = switch magnitude ?? 0 {
        case ..<6: "visible to the naked eye under a dark sky"
        case ..<9.5: "needs binoculars"
        default: "needs a telescope"
        }
        // Astronomical twilight ends when the Sun is 18° down.
        return "Above the horizon\(sunAltitude > -18 ? ", in twilight" : ""), \(aid)"
    }

    /// What the picture leaves out at this moment, or nil when it is a fair view of a clear, dark sky.
    func caveat(at date: Date) -> String? {
        guard place != nil else { return "Showing the whole sky as seen from Earth’s centre, without a horizon." }
        guard let sun = try? engine.positions(of: [.sun], at: engine.time(at: date), from: place).first?.horizontal?.refractedAltitude else { return nil }
        if sun > 0 { return "The Sun is up. COSMOS does not draw daylight, which would hide these stars." }
        if sun > -18 { return "Twilight. COSMOS does not draw it, but it hides the fainter stars." }
        return nil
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
