import CERFA
import Foundation
import simd

/// One of the 88 constellations of the International Astronomical Union.
public struct Constellation: Identifiable, Equatable, Sendable {
    /// The IAU abbreviation, for example "Ori".
    public let id: String
    public let name: String
    /// What the Latin name stands for, or nil where it is a proper name.
    public let meaning: String?
    /// Pairs of Hipparcos numbers to join with a line. The pattern is a convention, not part of the IAU's definition.
    public let figure: [SIMD2<Int>]
    /// Square degrees inside the borders.
    public let area: Double
}

/// The constellations with their borders, and the approved star names. Scripts/build-constellations.py writes the file.
public struct ConstellationCatalogue: Sendable {
    public enum LoadError: Error, Equatable, Sendable { case invalidFile }

    public let constellations: [Constellation]
    /// Approved names by Hipparcos number.
    public let starNames: [Int: String]
    /// The borders as short pieces on ICRS axes: every two unit vectors are the ends of one piece.
    public let borders: [SIMD3<Double>]

    /// The parts of the borders that run along a parallel of declination. They alone decide which side a point is on.
    private let parallels: [Parallel]
    private let indexByID: [String: Int]

    private struct Parallel {
        let start: Double, end: Double // right ascension in radians, 0 to 2π
        let declination: Double
        let between: (Int, Int)
    }

    private struct File: Decodable {
        struct Entry: Decodable { let id: String, name: String, meaning: String?, lines: [[Int]] }
        struct Border: Decodable { let between: [String], from: [Int], to: [Int] }
        let constellations: [Entry], borders: [Border], starNames: [String: String]
    }

    public init(contentsOf url: URL) throws {
        let file = try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
        let index = Dictionary(file.constellations.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        guard index.count == 88, file.constellations.count == 88, let northern = index["UMi"], let southern = index["Oct"] else { throw LoadError.invalidFile }

        var parallels: [Parallel] = [], borders: [SIMD3<Double>] = []
        for border in file.borders {
            guard border.between.count == 2, border.from.count == 2, border.to.count == 2,
                  let a = index[border.between[0]], let b = index[border.between[1]] else { throw LoadError.invalidFile }
            // Seconds of time and minutes of arc.
            let start = SIMD2(Double(border.from[0]) / 43_200, Double(border.from[1]) / 10_800) * .pi
            var end = SIMD2(Double(border.to[0]) / 43_200, Double(border.to[1]) / 10_800) * .pi
            if start.y == end.y {
                if end.x < start.x {
                    // Passes 0h. Two parts that meet there exactly leave no gap for rounding errors.
                    parallels.append(Parallel(start: start.x, end: 2 * .pi, declination: start.y, between: (a, b)))
                    if end.x > 0 { parallels.append(Parallel(start: 0, end: end.x, declination: start.y, between: (a, b))) }
                    end.x += 2 * .pi
                } else {
                    parallels.append(Parallel(start: start.x, end: end.x, declination: start.y, between: (a, b)))
                }
            } else if start.x != end.x {
                throw LoadError.invalidFile
            }
            // Half a degree at most, and shorter near the poles, so that straight pieces stay within 3″ of the curved parallels.
            let turn = abs(end.x - start.x), length = max(abs(end.y - start.y), turn * cos(start.y))
            let count = max(1, Int((length / (0.5 * .pi / 180)).rounded(.up)), Int((turn * sqrt(cos(start.y) * abs(sin(start.y)) / 1.2e-4)).rounded(.up)))
            let points = (0...count).map { step -> SIMD3<Double> in
                let point = start + (end - start) * Double(step) / Double(count)
                return Self.toB1875.transpose * SIMD3(cos(point.y) * cos(point.x), cos(point.y) * sin(point.x), sin(point.y))
            }
            for (from, to) in zip(points, points.dropFirst()) { borders += [from, to] }
        }

        let sides = parallels
        func area(of constellation: Int) -> Double {
            // The strip from each lower border to the one above it. The two polar constellations end at the pole.
            var area = constellation == northern || constellation == southern ? 2 * Double.pi : 0
            for parallel in sides where parallel.between.0 == constellation || parallel.between.1 == constellation {
                let isAbove = Self.index(rightAscension: (parallel.start + parallel.end) / 2, declination: parallel.declination + 1e-6, parallels: sides, northern: northern) == constellation
                area += (parallel.end - parallel.start) * sin(parallel.declination) * (isAbove ? -1 : 1)
            }
            return area * pow(180 / .pi, 2)
        }
        constellations = file.constellations.enumerated().map { number, entry in
            var seen = Set<SIMD2<Int>>()
            let pairs = entry.lines.flatMap { zip($0, $0.dropFirst()).map { SIMD2(min($0, $1), max($0, $1)) } }
            return Constellation(id: entry.id, name: entry.name, meaning: entry.meaning, figure: pairs.filter { $0.x != $0.y && seen.insert($0).inserted }, area: area(of: number))
        }
        starNames = Dictionary(uniqueKeysWithValues: file.starNames.compactMap { key, name in Int(key).map { ($0, name) } })
        self.parallels = parallels
        self.borders = borders
        indexByID = index
    }

    /// The constellation in this ICRS direction. Every direction belongs to exactly one.
    public func constellation(at direction: SIMD3<Double>) -> Constellation {
        let place = Self.toB1875 * direction
        var longitude = atan2(place.y, place.x)
        if longitude < 0 { longitude += 2 * .pi }
        if longitude >= 2 * .pi { longitude = 0 } // rounding just below 0h
        return constellations[Self.index(rightAscension: longitude, declination: atan2(place.z, hypot(place.x, place.y)),
                                         parallels: parallels, northern: indexByID["UMi"]!)]
    }

    public func constellation(at coordinates: EquatorialCoordinates) -> Constellation {
        let (ra, dec) = (coordinates.rightAscension * .pi / 180, coordinates.declination * .pi / 180)
        return constellation(at: SIMD3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec)))
    }

    /// Walks from the point to the north pole. Each border crossed leads out of one constellation into its neighbour,
    /// so the one crossed an odd number of times holds the point; Ursa Minor, at the pole, an even number.
    private static func index(rightAscension: Double, declination: Double, parallels: [Parallel], northern: Int) -> Int {
        var crossed: Set<Int> = [northern]
        for parallel in parallels where parallel.declination > declination && (parallel.start..<parallel.end).contains(rightAscension) {
            crossed.formSymmetricDifference([parallel.between.0, parallel.between.1])
        }
        return crossed.first ?? northern
    }

    /// The borders were drawn for the equator and equinox of B1875.0. Turns ICRS directions into that frame.
    private static let toB1875: simd_double3x3 = {
        var base = 0.0, day = 0.0
        eraEpb2jd(1_875, &base, &day)
        var m = [(Double, Double, Double)](repeating: (0, 0, 0), count: 3)
        eraPmat76(base, day, &m)
        return simd_double3x3(rows: [SIMD3(m[0].0, m[0].1, m[0].2), SIMD3(m[1].0, m[1].1, m[1].2), SIMD3(m[2].0, m[2].1, m[2].2)])
    }()
}
