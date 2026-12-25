import CosmosCore
import Foundation
import simd

/// A galaxy, nebula or star cluster. Its position is for J2000 on ICRS axes and does not change noticeably.
public struct DeepSkyObject: Identifiable, Equatable, Sendable {
    public enum Kind: String, Decodable, Sendable {
        case galaxy = "G", galaxyPair = "GPair", galaxyTriplet = "GTrpl", galaxyGroup = "GGroup"
        case openCluster = "OCl", globularCluster = "GCl", clusterWithNebula = "Cl+N", association = "*Ass"
        case planetaryNebula = "PN", ionisedRegion = "HII", emissionNebula = "EmN", reflectionNebula = "RfN", nebula = "Neb"
        case supernovaRemnant = "SNR", darkNebula = "DrkN"
        /// Only Messier 73: a few stars that look like a group.
        case asterism = "Other"
    }

    public enum Magnitude: Equatable, Sendable {
        case visual(Double)
        /// Measured in blue light (B), where most objects look fainter than to the eye.
        case blue(Double)
        /// The catalogue's values contradict each other.
        case doubtful
        case unknown
    }

    public enum DistanceMethod: String, Decodable, Sendable {
        case harris = "h", parallax = "p", redshift = "z"
    }

    /// For example "NGC 224".
    public let id: String
    public let kind: Kind
    /// Degrees.
    public let rightAscension: Double
    public let declination: Double
    public let magnitude: Magnitude
    /// Arcminutes. The minor axis is nil when only one size is known.
    public let majorAxis: Double?
    public let minorAxis: Double?
    /// The direction of the major axis, in degrees from north through east. Nil when unknown.
    public let positionAngle: Double?
    /// Light-years.
    public let distance: Double?
    public let distanceMethod: DistanceMethod?
    public let messier: Int?
    /// Hubble type, for galaxies.
    public let morphology: String?
    /// Common names, the best known first.
    public let names: [String]
    /// Other catalogue numbers of the same object.
    public let otherNumbers: [String]

    /// The common name, or the Messier number, or the catalogue number.
    public var displayName: String { names.first ?? messier.map { "M \($0)" } ?? id }

    /// Unit vector on ICRS axes.
    public var direction: SIMD3<Double> {
        let (ra, dec) = (rightAscension * .pi / 180, declination * .pi / 180)
        return SIMD3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec))
    }
}

/// The bundled galaxies, nebulae and star clusters. Scripts/build-deep-sky.py writes the file.
public struct DeepSkyCatalogue: Sendable {
    public enum LoadError: Error, Equatable, Sendable { case invalidFile }

    public let objects: [DeepSkyObject]
    private let indexByNumber: [String: Int]

    private struct Entry: Decodable {
        let id: String, kind: DeepSkyObject.Kind, ra: Double, dec: Double, mag: Double?, band: String?
        let size: [Double]?, angle: Double?, distance: Double?, method: DeepSkyObject.DistanceMethod?
        let messier: Int?, `class`: String?, names: [String]?, also: [String]?
    }

    public init(contentsOf url: URL) throws {
        objects = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: url)).map { entry in
            guard (0..<360).contains(entry.ra), (-90...90).contains(entry.dec), (entry.distance == nil) == (entry.method == nil),
                  entry.size.map({ (1...2).contains($0.count) && $0.allSatisfy { $0 > 0 } }) ?? true else { throw LoadError.invalidFile }
            let magnitude: DeepSkyObject.Magnitude = switch (entry.mag, entry.band) {
            case (let value?, nil): .visual(value)
            case (let value?, "B"): .blue(value)
            case (nil, "?"): .doubtful
            case (nil, nil): .unknown
            default: throw LoadError.invalidFile
            }
            return DeepSkyObject(id: entry.id, kind: entry.kind, rightAscension: entry.ra, declination: entry.dec, magnitude: magnitude,
                                 majorAxis: entry.size?.first, minorAxis: entry.size.flatMap { $0.count == 2 ? $0[1] : nil }, positionAngle: entry.angle,
                                 distance: entry.distance, distanceMethod: entry.method, messier: entry.messier, morphology: entry.class,
                                 names: entry.names ?? [], otherNumbers: entry.also ?? [])
        }
        guard !objects.isEmpty else { throw LoadError.invalidFile }
        var numbers: [String: Int] = [:]
        for (index, object) in objects.enumerated() {
            for number in object.otherNumbers where numbers[Self.normalised(number)] == nil { numbers[Self.normalised(number)] = index }
        }
        // An object's own number wins over a mention in another entry.
        for (index, object) in objects.enumerated() {
            numbers[Self.normalised(object.id)] = index
            if let messier = object.messier { numbers["M\(messier)"] = index }
        }
        indexByNumber = numbers
    }

    /// Finds "M31", "Messier 31", "ngc224" or "IC 434".
    public func index(ofNumber text: String) -> Int? {
        let text = Self.normalised(text)
        return indexByNumber[text] ?? (text.hasPrefix("MESSIER") ? indexByNumber["M" + text.dropFirst(7)] : nil)
    }

    private static func normalised(_ text: String) -> String { text.uppercased().filter { !$0.isWhitespace } }
}

/// Where a deep-sky object appears at one instant.
public struct DeepSkyPosition: Equatable, Sendable {
    /// ICRS direction, J2000.
    public let astrometric: EquatorialCoordinates
    /// True equator and equinox of date.
    public let apparent: EquatorialCoordinates
    public let horizontal: HorizontalCoordinates?
}

extension AstronomyEngine {
    /// A faint star, after its own motion. Its parallax is unknown.
    public func position(of star: DeepStar, in catalogue: DeepStarCatalogue, at time: AstronomicalTime, from location: GeographicLocation?) throws -> DeepSkyPosition {
        let place = catalogue.direction(of: star, yearsSinceJ2000: time.tdb.secondsSinceJ2000 / 31_557_600).equatorial
        return try position(ofFixed: place, at: time, from: location)
    }

    /// Treats the object as fixed. The nearest one in the catalogue, the Hyades, moves about 0.1″ a year.
    public func position(of object: DeepSkyObject, at time: AstronomicalTime, from location: GeographicLocation?) throws -> DeepSkyPosition {
        try position(ofFixed: EquatorialCoordinates(rightAscension: object.rightAscension, declination: object.declination), at: time, from: location)
    }

    private func position(ofFixed place: EquatorialCoordinates, at time: AstronomicalTime, from location: GeographicLocation?) throws -> DeepSkyPosition {
        let fixed = CatalogueStar(id: 0, rightAscension: place.rightAscension, declination: place.declination, properMotionRA: 0, properMotionDec: 0,
                                  parallax: nil, parallaxError: nil, magnitude: 0, colourIndex: nil, spectralType: "", hasApproximatePosition: false)
        guard let position = try positions(of: [fixed], at: time, from: location).first else { throw EphemerisError.outsideCoverage }
        return DeepSkyPosition(astrometric: position.astrometric, apparent: position.apparent, horizontal: position.horizontal)
    }
}
