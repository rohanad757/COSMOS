import CosmosCore
import Foundation
import simd

/// A telescope picture and its exact place on the sky, measured from the stars in it.
public struct TelescopePicture: Identifiable, Equatable, Sendable, Decodable {
    /// The observatory's name for it, which is also the name of the file.
    public let id: String
    public let title: String
    /// Catalogue numbers of what it shows, the main one first.
    public let objects: [String]
    /// The wording the observatory asks for. Never shorten it.
    public let credit: String
    public let page: URL
    public let telescope: String
    /// The kinds of light that were recorded.
    public let light: String
    /// Typical distance between a star in the picture and in the catalogue, in arcseconds.
    public let error: Double

    /// Where the plane of the picture touches the sky, in degrees.
    private let ra: Double, dec: Double
    /// Degrees east and north on that plane, as polynomials of u and v: 1, u, v, u², uv, v², ...
    private let east: [Double], north: [Double]

    /// Unit vector on ICRS axes. `u` runs from -1 at the left edge to 1 at the right, `v` from -1 at the top to 1 at the bottom.
    public func direction(u: Double, v: Double) -> SIMD3<Double> {
        func value(_ terms: [Double]) -> Double {
            var sum = 0.0, index = 0, degree = 0
            while index < terms.count {
                for k in 0...degree { sum += terms[index + k] * pow(u, Double(degree - k)) * pow(v, Double(k)) }
                index += degree + 1
                degree += 1
            }
            return sum * .pi / 180
        }
        let (a, d) = (ra * .pi / 180, dec * .pi / 180)
        let middle = SIMD3(cos(d) * cos(a), cos(d) * sin(a), sin(d)), toEast = SIMD3(-sin(a), cos(a), 0)
        return simd_normalize(middle + toEast * value(east) + simd_cross(middle, toEast) * value(north))
    }

    /// Degrees across the middle.
    public var width: Double { Self.angle(direction(u: -1, v: 0), direction(u: 1, v: 0)) }
    public var height: Double { Self.angle(direction(u: 0, v: -1), direction(u: 0, v: 1)) }

    private static func angle(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { 2 * asin(min(1, simd_length(a - b) / 2)) * 180 / .pi }

    var isValid: Bool {
        !id.isEmpty && !title.isEmpty && !objects.isEmpty && !credit.isEmpty && page.scheme == "https" && east.count == north.count
            && [3, 6, 10].contains(east.count) && width > 0 && width < 20
    }
}

/// The bundled telescope pictures. Scripts/prepare-pictures.py writes the file.
public struct PictureCatalogue: Sendable {
    public enum LoadError: Error, Equatable, Sendable { case invalidFile }

    /// Widest first, so that a close-up is drawn on top of a wide view.
    public let pictures: [TelescopePicture]

    public init(contentsOf url: URL) throws {
        pictures = try JSONDecoder().decode([TelescopePicture].self, from: Data(contentsOf: url)).sorted { $0.width > $1.width }
        guard !pictures.isEmpty, pictures.allSatisfy(\.isValid) else { throw LoadError.invalidFile }
    }
}
