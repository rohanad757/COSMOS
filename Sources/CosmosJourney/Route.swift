import CosmosAstronomy
import simd

/// A way through space in straight lines, bent only where a body would be in the way.
public struct Route: Equatable, Sendable {
    /// Kilometres on ICRS axes.
    public let points: [SIMD3<Double>]
    public let length: Double

    /// Something to stay clear of: the route passes `clearance` from its centre.
    public struct Obstacle: Sendable {
        let centre: SIMD3<Double>, clearance: Double
        public init(centre: SIMD3<Double>, clearance: Double) {
            self.centre = centre
            self.clearance = clearance
        }
    }

    public init(from start: SIMD3<Double>, to end: SIMD3<Double>, avoiding obstacles: [Obstacle]) {
        var points = [start, end]
        for obstacle in obstacles {
            for index in points.indices.dropLast() {
                let a = points[index], line = points[index + 1] - a, square = simd_length_squared(line)
                guard square > 0 else { continue }
                let share = simd_dot(obstacle.centre - a, line) / square, direction = line / square.squareRoot()
                guard share > 0, share < 1 else { continue }
                // Seen from the nearer end, because over light-years the other one is too coarse.
                let near = (share < 0.5 ? a : points[index + 1]) - obstacle.centre
                let away = near - direction * simd_dot(near, direction), distance = simd_length(away)
                guard distance < obstacle.clearance else { continue }
                // Straight through the centre: any side will do.
                let side = distance > obstacle.clearance * 1e-9 ? away / distance : Self.across(line)
                points.insert(obstacle.centre + side * obstacle.clearance, at: index + 1)
                break
            }
        }
        self.points = points
        length = zip(points, points.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
    }

    private static func across(_ line: SIMD3<Double>) -> SIMD3<Double> {
        simd_normalize(simd_cross(line, abs(line.x) < abs(line.z) ? SIMD3(1, 0, 0) : SIMD3(0, 0, 1)))
    }

    /// The point after `distance` kilometres.
    public func point(at distance: Double) -> SIMD3<Double> {
        var left = max(0, distance)
        for (a, b) in zip(points, points.dropFirst()) {
            let part = simd_distance(a, b)
            if left < part { return a + (b - a) * (left / part) }
            left -= part
        }
        return points[points.count - 1]
    }

    /// The point `distance` kilometres before the end. Unlike `point(at:)` it stays exact there after a way of light-years.
    public func point(beforeEnd distance: Double) -> SIMD3<Double> {
        var left = max(0, distance)
        for (a, b) in zip(points, points.dropFirst()).reversed() {
            let part = simd_distance(a, b)
            if left < part { return b + (a - b) * (left / part) }
            left -= part
        }
        return points[0]
    }

    /// The bodies a journey could run into: the Sun, those around the start and those around the destination.
    static func obstacles(from start: Landmark, in departure: SolarSystemState,
                          to end: Landmark, in arrival: SolarSystemState) -> [Obstacle] {
        func family(_ landmark: Landmark) -> [Landmark] {
            landmark == .sun ? [] : landmark == .earth || landmark == .moon ? [.earth, .moon] : [landmark]
        }
        func obstacle(_ landmark: Landmark, _ state: SolarSystemState) -> Obstacle? {
            landmark.radius.map { .init(centre: state.position(of: landmark), clearance: 3 * $0) }
        }
        var result = family(start).compactMap { obstacle($0, departure) } + [obstacle(.sun, arrival)].compactMap(\.self)
        if family(start) != family(end) { result += family(end).compactMap { obstacle($0, arrival) } }
        return result
    }
}
