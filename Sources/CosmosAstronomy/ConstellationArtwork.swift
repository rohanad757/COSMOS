import Foundation
import simd

/// Drawings of the constellation figures, each held in place by three stars.
public struct ConstellationArtwork: Sendable {
    public enum LoadError: Error, Equatable, Sendable { case invalidFile }

    public struct Drawing: Sendable, Decodable, Equatable {
        public struct Anchor: Sendable, Decodable, Equatable {
            /// Hipparcos number.
            public let star: Int
            /// From the top left, 0 to 1.
            public let x: Double, y: Double
        }
        /// Its abbreviation, such as "Ori". Three constellations have no drawing of their own.
        public let constellation: String
        public let file: String
        public let anchors: [Anchor]

        /// Turns (x, y, 1) on the drawing into a direction, not of unit length. The three stars end up exactly where they belong.
        public func placement(stars: [SIMD3<Double>]) -> simd_double3x3 {
            simd_double3x3(columns: (stars[0], stars[1], stars[2]))
                * simd_double3x3(columns: (SIMD3(anchors[0].x, anchors[0].y, 1), SIMD3(anchors[1].x, anchors[1].y, 1), SIMD3(anchors[2].x, anchors[2].y, 1))).inverse
        }
    }

    public let drawings: [Drawing]

    public init(contentsOf url: URL) throws {
        struct File: Decodable { let artwork: [Drawing] }
        drawings = try JSONDecoder().decode(File.self, from: Data(contentsOf: url)).artwork
        guard !drawings.isEmpty, drawings.allSatisfy({ drawing in
            let a = drawing.anchors
            // Three stars on one line would not hold a drawing.
            return a.count == 3 && !drawing.file.isEmpty && drawing.file.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
                && abs((a[1].x - a[0].x) * (a[2].y - a[0].y) - (a[2].x - a[0].x) * (a[1].y - a[0].y)) > 1e-3
        }) else { throw LoadError.invalidFile }
    }
}
