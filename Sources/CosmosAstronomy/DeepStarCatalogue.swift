import Foundation
import simd

/// A star of the Tycho-2 catalogue that Hipparcos does not have.
public struct DeepStar: Equatable, Sendable {
    /// Position in the file. Stays the same for one version of the file.
    public let index: Int
    /// Region, number and component, as in "TYC 1-13-1".
    public let designation: String
    /// Degrees on ICRS axes at J2000.
    public let rightAscension: Double, declination: Double
    /// Milliarcseconds per year; the right-ascension part includes cos δ.
    public let properMotionRA: Double, properMotionDec: Double
    /// Johnson V, converted from Tycho's bands.
    public let magnitude: Double
    /// B − V, converted. Nil when one band is missing.
    public let colourIndex: Double?
}

/// 2.4 million fainter stars for close views, read from the file only where they are needed.
///
/// Positions leave out parallax, which is unknown for most and at most a few tenths of an arcsecond.
public struct DeepStarCatalogue: Sendable {
    public enum LoadError: Error, Equatable, Sendable { case invalidFile }

    /// A part of the sky about 7.5° wide.
    public struct Cell: Sendable {
        public let stars: Range<Int>
        public let centre: SIMD3<Double>
        /// Radians from the centre to the furthest corner.
        public let radius: Double
    }

    private static let bands = 24, record = 20
    private let data: Data
    private let first: Int
    public let cells: [Cell]
    public let count: Int

    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        let parts = (0..<Self.bands).map { max(1, Int((48 * cos((-90 + 7.5 * (Double($0) + 0.5)) * .pi / 180)).rounded())) }
        let cellCount = parts.reduce(0, +)
        first = 24 + 4 * (cellCount + 1)
        guard data.count >= first, data.prefix(8).elementsEqual("COSMDEEP".utf8) else { throw LoadError.invalidFile }
        func integer(_ offset: Int) -> Int { data.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)) } }
        guard integer(8) == 1, integer(16) == cellCount, data.count == first + integer(12) * Self.record else { throw LoadError.invalidFile }
        count = integer(12)
        let starts = (0...cellCount).map { integer(24 + 4 * $0) }
        guard starts.first == 0, starts.last == count, zip(starts, starts.dropFirst()).allSatisfy({ $0 <= $1 }) else { throw LoadError.invalidFile }
        var cells: [Cell] = []
        for (band, part) in parts.enumerated() {
            let south = -90 + 7.5 * Double(band), width = 360 / Double(part)
            for number in 0..<part {
                let west = Double(number) * width
                func corner(_ x: Double, _ y: Double) -> SIMD3<Double> { Self.direction(west + x * width, south + y * 7.5) }
                let centre = corner(0.5, 0.5)
                let radius = [0.0, 0.5, 1].flatMap { x in [corner(x, 0), corner(x, 1)] }.map { acos(min(1, simd_dot($0, centre))) }.max()!
                cells.append(Cell(stars: starts[cells.count]..<starts[cells.count + 1], centre: centre, radius: part == 1 ? .pi : radius))
            }
        }
        self.cells = cells
        self.data = data
    }

    private static func direction(_ rightAscension: Double, _ declination: Double) -> SIMD3<Double> {
        let a = rightAscension * .pi / 180, d = declination * .pi / 180
        return SIMD3(cos(d) * cos(a), cos(d) * sin(a), sin(d))
    }

    /// Cells that a circle on the sky touches. The radius is in radians.
    public func cells(around centre: SIMD3<Double>, radius: Double) -> [Int] {
        cells.indices.filter { acos(min(1, max(-1, simd_dot(cells[$0].centre, centre)))) < radius + cells[$0].radius }
    }

    public func star(_ index: Int) -> DeepStar {
        data.withUnsafeBytes { bytes in
            let r = Record(bytes, first + index * Self.record), number = r.designation
            return DeepStar(index: index, designation: "TYC \(number >> 16)-\(number >> 2 & 0x3FFF)-\(number & 3 + 1)", rightAscension: r.rightAscension, declination: r.declination,
                            properMotionRA: Double(r.motionRA), properMotionDec: Double(r.motionDec), magnitude: Double(r.magnitude) / 1_000,
                            colourIndex: r.colour == .min ? nil : Double(r.colour) / 1_000)
        }
    }

    /// Direction on ICRS axes with the star's motion, magnitude and B − V of a cell's stars, brightest first. B − V is NaN when unknown.
    public func stars(inCell cell: Int, yearsSinceJ2000 years: Double) -> [(direction: SIMD3<Float>, magnitude: Float, colourIndex: Float)] {
        data.withUnsafeBytes { bytes in
            cells[cell].stars.map { index in
                let r = Record(bytes, first + index * Self.record)
                return (SIMD3<Float>(r.direction(after: years)), Float(r.magnitude) / 1_000, r.colour == .min ? .nan : Float(r.colour) / 1_000)
            }
        }
    }

    public func direction(of star: DeepStar, yearsSinceJ2000 years: Double) -> SIMD3<Double> {
        data.withUnsafeBytes { Record($0, first + star.index * Self.record).direction(after: years) }
    }

    /// Finds "TYC 1-13-1", with or without the letters.
    public func star(named text: String) -> DeepStar? {
        let digits = text.uppercased().hasPrefix("TYC") ? text.dropFirst(3) : text[...]
        let parts = digits.trimmingCharacters(in: .whitespaces).split(separator: "-", omittingEmptySubsequences: false).map { UInt32($0) }
        guard parts.count == 3, let region = parts[0], let number = parts[1], let component = parts[2], region < 1 << 14, number < 1 << 14, (1...4).contains(component) else { return nil }
        let wanted = region << 16 | number << 2 | (component - 1)
        return data.withUnsafeBytes { bytes in
            (0..<count).first { bytes.loadUnaligned(fromByteOffset: first + $0 * Self.record + 16, as: UInt32.self) == wanted }
        }.map(star)
    }

    private struct Record {
        let rightAscension: Double, declination: Double, motionRA: Int16, motionDec: Int16, magnitude: UInt16, colour: Int16, designation: UInt32

        init(_ bytes: UnsafeRawBufferPointer, _ start: Int) {
            rightAscension = Double(bytes.loadUnaligned(fromByteOffset: start, as: UInt32.self)) / 4_294_967_296 * 360
            declination = Double(bytes.loadUnaligned(fromByteOffset: start + 4, as: Int32.self)) / 2_147_483_647 * 90
            motionRA = bytes.loadUnaligned(fromByteOffset: start + 8, as: Int16.self)
            motionDec = bytes.loadUnaligned(fromByteOffset: start + 10, as: Int16.self)
            magnitude = bytes.loadUnaligned(fromByteOffset: start + 12, as: UInt16.self)
            colour = bytes.loadUnaligned(fromByteOffset: start + 14, as: Int16.self)
            designation = bytes.loadUnaligned(fromByteOffset: start + 16, as: UInt32.self)
        }

        func direction(after years: Double) -> SIMD3<Double> {
            let a = rightAscension * .pi / 180, d = declination * .pi / 180, turn = years * .pi / 648_000_000
            let start = SIMD3(cos(d) * cos(a), cos(d) * sin(a), sin(d)), east = SIMD3(-sin(a), cos(a), 0), north = SIMD3(-sin(d) * cos(a), -sin(d) * sin(a), cos(d))
            return simd_normalize(start + east * (Double(motionRA) * turn) + north * (Double(motionDec) * turn))
        }
    }
}
