import Foundation

public enum EphemerisError: Error, Equatable, Sendable {
    case invalidKernel(String)
    case missingBody(Int)
    /// The date is outside the kernel's coverage.
    case outsideCoverage
}

/// Reads planetary positions from a JPL SPK kernel: little-endian DAF file, type 2 (Chebyshev position) segments.
///
/// Format: NAIF "DAF Required Reading" and "SPK Required Reading". The file is memory-mapped, so only used pages load.
public final class SPKKernel: Sendable {
    private struct Segment: Sendable {
        let target: Int, center: Int
        let coverage: ClosedRange<Double>
        let firstRecord: Int      // byte offset
        let start: Double, interval: Double
        let recordLength: Int     // in doubles
        let recordCount: Int
    }

    private let data: Data
    private let segments: [Int: [Segment]]

    /// The dates every segment covers, in TDB seconds since J2000.
    let coverage: ClosedRange<Double>

    public init(contentsOf url: URL) throws {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        guard data.count >= 1_024, data.prefix(8) == Data("DAF/SPK ".utf8), data[88..<96] == Data("LTL-IEEE".utf8) else {
            throw EphemerisError.invalidKernel("not a little-endian SPK file")
        }
        guard try data.int32(at: 8) == 2, try data.int32(at: 12) == 6 else {
            throw EphemerisError.invalidKernel("unexpected summary layout")
        }

        var segments: [Segment] = []
        var record = try data.int32(at: 76)
        var visited: Set<Int> = []
        while record != 0 {
            guard record > 0, visited.insert(record).inserted else { throw EphemerisError.invalidKernel("bad summary chain") }
            let base = (record - 1) * 1_024
            let count = try data.double(at: base + 16)
            guard (0...25).contains(count) else { throw EphemerisError.invalidKernel("bad summary count") }
            for index in 0..<Int(count) {
                segments.append(try Self.segment(in: data, at: base + 24 + index * 40))
            }
            guard let next = Int(exactly: try data.double(at: base)) else { throw EphemerisError.invalidKernel("bad summary link") }
            record = next
        }

        guard let start = segments.map(\.coverage.lowerBound).max(), let end = segments.map(\.coverage.upperBound).min(), start < end else {
            throw EphemerisError.invalidKernel("no usable segments")
        }
        coverage = start...end
        self.segments = Dictionary(grouping: segments, by: \.target)
        self.data = data
    }

    private static func segment(in data: Data, at offset: Int) throws -> Segment {
        let start = try data.double(at: offset), end = try data.double(at: offset + 8)
        let integers = try (0..<6).map { try data.int32(at: offset + 16 + $0 * 4) }
        // Frame 1 is J2000/ICRF. Type 2 stores position only.
        guard start < end, integers[2] == 1, integers[3] == 2 else { throw EphemerisError.invalidKernel("unsupported segment") }
        let first = (integers[4] - 1) * 8, last = (integers[5] - 1) * 8
        let trailer = try (0..<4).map { try data.double(at: last - 24 + $0 * 8) }
        guard let length = Int(exactly: trailer[2]), let count = Int(exactly: trailer[3]),
              length >= 5, (length - 2) % 3 == 0, count > 0, trailer[1] > 0,
              first >= 1_024, first + (length * count + 4) * 8 == last + 8 else {
            throw EphemerisError.invalidKernel("inconsistent segment")
        }
        return Segment(target: integers[0], center: integers[1], coverage: start...end, firstRecord: first,
                       start: trailer[0], interval: trailer[1], recordLength: length, recordCount: count)
    }

    /// Position (km) and velocity (km/s) relative to the solar system barycentre, on ICRF axes.
    func state(of body: Int, at seconds: Double) throws -> StateVector {
        var total = StateVector(position: .zero, velocity: .zero)
        var current = body
        while current != 0 {
            guard let candidates = segments[current] else { throw EphemerisError.missingBody(current) }
            guard let segment = candidates.first(where: { $0.coverage.contains(seconds) }) else { throw EphemerisError.outsideCoverage }
            let state = try evaluate(segment, at: seconds)
            total.position += state.position
            total.velocity += state.velocity
            current = segment.center
        }
        return total
    }

    private func evaluate(_ segment: Segment, at seconds: Double) throws -> StateVector {
        let index = min(max(Int((seconds - segment.start) / segment.interval), 0), segment.recordCount - 1)
        let base = segment.firstRecord + index * segment.recordLength * 8
        let middle = try data.double(at: base), radius = try data.double(at: base + 8)
        let x = (seconds - middle) / radius
        let terms = (segment.recordLength - 2) / 3

        var state = StateVector(position: .zero, velocity: .zero)
        // Chebyshev polynomials T and their derivatives, by recurrence.
        var t = (previous: 1.0, current: x), d = (previous: 0.0, current: 1.0)
        for term in 0..<terms {
            let value = term == 0 ? 1 : t.current, slope = term == 0 ? 0 : d.current
            for axis in 0..<3 {
                let coefficient = try data.double(at: base + 16 + (axis * terms + term) * 8)
                state.position[axis] += coefficient * value
                state.velocity[axis] += coefficient * slope / radius
            }
            if term > 0 {
                (t, d) = ((t.current, 2 * x * t.current - t.previous), (d.current, 2 * t.current + 2 * x * d.current - d.previous))
            }
        }
        return state
    }
}

struct StateVector: Equatable, Sendable {
    var position: SIMD3<Double>
    var velocity: SIMD3<Double>
}

private extension Data {
    func double(at offset: Int) throws -> Double { Double(bitPattern: try load(at: offset, as: UInt64.self).littleEndian) }
    func int32(at offset: Int) throws -> Int { Int(Int32(littleEndian: try load(at: offset, as: Int32.self))) }

    private func load<T: BitwiseCopyable>(at offset: Int, as type: T.Type) throws -> T {
        guard offset >= 0, offset + MemoryLayout<T>.size <= count else { throw EphemerisError.invalidKernel("read past the end") }
        return withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: type) }
    }
}
