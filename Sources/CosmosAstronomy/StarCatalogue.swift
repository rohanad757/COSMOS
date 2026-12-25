import CERFA
import Foundation

/// A star as measured by Hipparcos, on ICRS axes at epoch J1991.25.
public struct CatalogueStar: Equatable, Identifiable, Sendable {
    /// Hipparcos number, for example 32349 for Sirius.
    public let id: Int
    /// Degrees.
    public let rightAscension: Double
    public let declination: Double
    /// Milliarcseconds per year. The right-ascension part is measured along the sky (it includes cos δ).
    public let properMotionRA: Double
    public let properMotionDec: Double
    /// Milliarcseconds. Nil when Hipparcos found no solution. Can be zero or negative for remote stars.
    public let parallax: Double?
    public let parallaxError: Double?
    /// Johnson V. Smaller is brighter.
    public let magnitude: Double
    /// B - V, in magnitudes.
    public let colourIndex: Double?
    /// As printed in the catalogue; empty when unknown.
    public let spectralType: String
    /// True where the catalogue marks a companion ("comp"). The type may then belong to the companion: Capella, a yellow
    /// giant, is listed as "M1: comp".
    public var hasUncertainSpectralType: Bool { spectralType.contains("comp") }
    /// True for the 262 stars without a reliable solution. Their motion is unknown, so the
    /// position can be off by many arcseconds.
    public let hasApproximatePosition: Bool
    /// Approved by the International Astronomical Union. Few stars have one.
    public internal(set) var name: String?
    /// The approved name, or the catalogue number.
    public var displayName: String { name ?? "HIP \(id)" }

    /// Light-years, or nil unless the parallax is known to better than 20 %. Beyond that, 1/parallax is misleading.
    public var distance: Double? {
        guard let parallax, let parallaxError, parallax > 0, parallaxError / parallax < 0.2 else { return nil }
        return 1_000 / parallax * 3.261_563_777
    }

    /// Direction from a point in the solar system (AU from its barycentre), after the star's own motion.
    /// The Hipparcos epoch, J1991.25, is JD 2448349.0625.
    func direction(at time: Epoch<TDB>, from observer: SIMD3<Double>) -> SIMD3<Double> {
        let years = ((time.day - 2_448_349.0625) + time.fraction) / 365.25
        let radians = Double.pi / 180, perYear = radians / 3_600_000
        var position = observer.array, result = [0.0, 0, 0]
        // Radial velocity is not in the catalogue. Leaving it out costs about 6″ per century for Barnard's Star, the
        // worst case, and about 1″ for naked-eye stars such as 61 Cygni.
        eraPmpx(rightAscension * radians, declination * radians,
                properMotionRA * perYear / cos(declination * radians), properMotionDec * perYear,
                max(0, parallax ?? 0) / 1_000, 0, years, &position, &result)
        return SIMD3(result)
    }
}

/// The bundled Hipparcos stars, brightest first. Scripts/build-star-catalogue.py writes the file.
public struct StarCatalogue: Sendable {
    public enum LoadError: Error, Equatable, Sendable { case invalidFile }

    public private(set) var stars: [CatalogueStar]

    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        stars = try data.withUnsafeBytes { bytes in
            let header = 16, stride = 64
            guard bytes.count >= header, bytes.prefix(8).elementsEqual("COSMSTAR".utf8),
                  bytes.loadUnaligned(fromByteOffset: 8, as: UInt32.self) == 1 else { throw LoadError.invalidFile }
            let count = Int(bytes.loadUnaligned(fromByteOffset: 12, as: UInt32.self))
            guard bytes.count == header + count * stride else { throw LoadError.invalidFile }

            return (0..<count).map { index in
                let base = header + index * stride
                func double(_ offset: Int) -> Double { bytes.loadUnaligned(fromByteOffset: base + offset, as: Double.self) }
                // Through text, so that a stored 3.79 reads back as 3.79 and not 3.78999996.
                func float(_ offset: Int) -> Double? {
                    let value = bytes.loadUnaligned(fromByteOffset: base + offset, as: Float.self)
                    return value.isNaN ? nil : Double(value.description)
                }
                func integer(_ offset: Int) -> UInt32 { bytes.loadUnaligned(fromByteOffset: base + offset, as: UInt32.self) }
                let spectralType = UnsafeRawBufferPointer(rebasing: bytes[(base + 48)..<(base + 60)]).prefix { $0 != 0 }
                return CatalogueStar(
                    id: Int(integer(40)), rightAscension: double(0), declination: double(8),
                    properMotionRA: float(16) ?? 0, properMotionDec: float(20) ?? 0, parallax: float(24), parallaxError: float(28),
                    magnitude: float(32) ?? .infinity, colourIndex: float(36),
                    spectralType: String(decoding: spectralType, as: UTF8.self), hasApproximatePosition: integer(44) & 1 != 0)
            }
        }
    }

    /// Adds names by Hipparcos number. Numbers that are not in the catalogue are ignored.
    public func named(_ names: [Int: String]) -> StarCatalogue {
        var copy = self
        for index in copy.stars.indices { copy.stars[index].name = names[copy.stars[index].id] }
        return copy
    }

    /// Stars of at least the given brightness. Smaller magnitudes are brighter.
    public func stars(brighterThan magnitude: Double) -> ArraySlice<CatalogueStar> {
        // The list is sorted, so find the end by bisection.
        var low = 0, high = stars.count
        while low < high {
            let middle = (low + high) / 2
            if stars[middle].magnitude < magnitude { low = middle + 1 } else { high = middle }
        }
        return stars[..<low]
    }
}

/// Where a star appears at one instant. Calculated from catalogue measurements.
public struct StarPosition: Equatable, Sendable {
    public let star: CatalogueStar
    /// ICRS direction from the observer, including the star's motion and parallax.
    public let astrometric: EquatorialCoordinates
    /// True equator and equinox of date.
    public let apparent: EquatorialCoordinates
    public let horizontal: HorizontalCoordinates?
}
