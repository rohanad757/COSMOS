import CosmosAstronomy
import simd

/// Where the ship is: an offset in kilometres on ICRS axes from a body that it keeps up with.
///
/// Planets move at up to 59 km/s. Near one of them the ship travels along with it, and only far from all of them is it at
/// rest relative to the Sun. Small offsets also stay exact however far the body is from the Sun.
public struct ShipPlace: Equatable, Sendable {
    public private(set) var reference: Landmark
    public var offset: SIMD3<Double>

    /// It lets go a little further out than it takes hold, so that the ship does not switch back and forth at the border.
    static let release = 1.15
    /// The ship never gets closer to a body's centre than this many radii.
    public static let closest = 1.02

    public init(reference: Landmark, offset: SIMD3<Double>) {
        self.reference = reference
        self.offset = offset
    }

    /// At a point in kilometres from the Sun, kept up with by whatever is near.
    public init(position: SIMD3<Double>, in state: SolarSystemState) {
        self.init(reference: .sun, offset: position)
        follow(state)
    }

    /// Kilometres from the Sun.
    public func position(in state: SolarSystemState) -> SIMD3<Double> { state.position(of: reference) + offset }

    /// Changes the body the ship keeps up with, if another one is near. The ship does not move by this.
    public mutating func follow(_ state: SolarSystemState) {
        let position = position(in: state)
        // The Moon is within Earth's reach, so the smallest share of the reach wins.
        var near = Landmark.sun, smallest = 1.0
        for landmark in Landmark.allCases {
            guard let reach = landmark.reach else { continue }
            let share = simd_distance(position, state.position(of: landmark)) / reach / (landmark == reference ? Self.release : 1)
            if share < smallest { (near, smallest) = (landmark, share) }
        }
        guard near != reference else { return }
        reference = near
        offset = position - state.position(of: near)
    }

    /// The nearest surface and the height above it in kilometres. For a galaxy, the distance from its centre.
    public func nearest(in state: SolarSystemState) -> (landmark: Landmark, height: Double) {
        let position = position(in: state)
        return Landmark.allCases.map { ($0, simd_distance(position, state.position(of: $0)) - ($0.radius ?? 0)) }.min { $0.1 < $1.1 }!
    }

    /// Moves the ship in a straight line and stops it in front of a body in the way. Returns that body.
    @discardableResult
    public mutating func move(by step: SIMD3<Double>, in state: SolarSystemState) -> Landmark? {
        let start = position(in: state), length = simd_length(step)
        guard length > 0 else { return nil }
        let direction = step / length
        var travelled = length, hit: Landmark?
        for other in Landmark.allCases {
            guard let radius = other.radius else { continue }
            // Exact for what the ship is near, however far from the Sun.
            let toBody = other == reference ? -offset : state.position(of: other) - start
            let along = simd_dot(toBody, direction), limit = radius * Self.closest
            let past = simd_length_squared(toBody) - along * along
            guard along > 0, past < limit * limit else { continue }
            let entry = max(0, along - (limit * limit - past).squareRoot())
            if entry < travelled { (travelled, hit) = (entry, other) }
        }
        offset += direction * travelled
        follow(state)
        return hit
    }
}
