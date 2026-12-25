import CosmosAstronomy
import CosmosCore
import Foundation
import simd

/// The spaceship: where it is, where it looks and how it moves. Knows nothing about keys, windows or drawing.
public struct Flight: Sendable {
    public enum Style: String, CaseIterable, Identifiable, Sendable {
        /// Below the speed of light, in simulated time.
        case scientific = "Scientific"
        /// As fast as it takes to be watched. Distances stay true.
        case cinematic = "Cinematic"
        public var id: Self { self }
    }

    public enum Journey: Sendable {
        case scientific(ScientificJourney)
        case cinematic(CinematicJourney, elapsed: Double)

        public var destination: Destination {
            switch self {
            case .scientific(let journey): journey.destination
            case .cinematic(let journey, _): journey.destination
            }
        }
    }

    public enum Event: Equatable, Sendable {
        case arrived(Landmark)
        /// Time ran backwards past the departure.
        case backAtTheStart
        case stoppedAt(Landmark)
    }

    public private(set) var place: ShipPlace
    /// Where the pilot looks, in degrees of ecliptic longitude and latitude. The ship never rolls.
    public private(set) var longitude: Double, latitude: Double
    public private(set) var journey: Journey?
    public var isPaused = false
    public var style = Style.scientific
    /// Of scientific flights, in kilometres per second.
    public var speed = 0.1 * TravelTime.lightSpeed
    /// Of cinematic ones; 1 is normal.
    public var pace = 1.0
    /// The body kept in the middle of the picture.
    public var follows: Landmark? { didSet { if follows != oldValue { isLocked = false } } }
    /// What the keys ask for: right, up and forward.
    public var thrust = SIMD3<Double>.zero
    public var isBoosting = false
    /// Kilometres per second, relative to `place.reference`; per second of watching if cinematic.
    public private(set) var velocity = SIMD3<Double>.zero
    /// The speed of the last movement, in the same units.
    public private(set) var currentSpeed = 0.0
    /// Whether the view has finished turning to what it follows.
    private var isLocked = false

    public init(at position: SIMD3<Double>, longitude: Double, latitude: Double, in state: SolarSystemState) {
        place = ShipPlace(position: position, in: state)
        self.longitude = longitude
        self.latitude = latitude
    }

    // MARK: Control

    public mutating func launch(_ journey: Journey) {
        self.journey = journey
        velocity = .zero
        isPaused = false
        follows = journey.destination.landmark
    }

    /// Ends a journey where the ship is now.
    public mutating func stop() {
        journey = nil
        velocity = .zero
        currentSpeed = 0
    }

    public mutating func look(longitude: Double, latitude: Double) {
        follows = nil
        self.longitude = longitude.remainder(dividingBy: 360)
        self.latitude = min(89, max(-89, latitude))
    }

    /// Whether the next picture will differ although no time passes for the planets.
    public func isMoving(timeRuns: Bool) -> Bool {
        if follows != nil, !isLocked { return true }
        guard !isPaused else { return false }
        return style == .cinematic || timeRuns ? journey != nil || velocity != .zero || thrust != .zero : false
    }

    // MARK: Movement

    /// Moves the ship on by `seconds` of watching, during which `simulated` seconds pass for the planets.
    /// `state` and `date` are those after the step.
    public mutating func advance(seconds: Double, simulated: Double, date: Date, state: SolarSystemState) -> Event? {
        var event: Event?
        if isPaused {
            currentSpeed = 0
        } else if let journey {
            event = follow(journey, seconds: seconds, date: date, state: state)
        } else {
            event = fly(seconds: seconds, simulated: simulated, state: state)
        }
        place.follow(state)
        turn(seconds: seconds, state: state)
        return event
    }

    private mutating func follow(_ journey: Journey, seconds: Double, date: Date, state: SolarSystemState) -> Event? {
        switch journey {
        case .scientific(let journey):
            place = journey.place(at: date, in: state)
            currentSpeed = journey.speed
            if date < journey.departure { stop(); return .backAtTheStart }
            if date >= journey.arrival { stop(); return .arrived(journey.destination.landmark) }
        case .cinematic(let journey, let before):
            let elapsed = before + seconds
            place = journey.place(after: elapsed, in: state)
            if seconds > 0 { currentSpeed = (journey.share(after: elapsed) - journey.share(after: before)) * journey.route(in: state).length / seconds }
            self.journey = .cinematic(journey, elapsed: elapsed)
            if elapsed >= journey.duration { stop(); return .arrived(journey.destination.landmark) }
        }
        return nil
    }

    private mutating func fly(seconds: Double, simulated: Double, state: SolarSystemState) -> Event? {
        // Speed is reached and lost within a moment, not at once. The engine that could do this does not exist.
        let wanted = thrust == .zero ? .zero : fromView * simd_normalize(thrust) * topSpeed(in: state)
        velocity += (wanted - velocity) * (1 - exp(-seconds / 0.25))
        if thrust == .zero, simd_length(velocity) < topSpeed(in: state) * 1e-3 { velocity = .zero }
        currentSpeed = simd_length(velocity)
        // While time runs backwards or not at all, a scientific ship stays where it is.
        let step = velocity * (style == .cinematic ? seconds : max(0, simulated))
        guard let body = place.move(by: step, in: state) else { return nil }
        velocity = .zero
        return .stoppedAt(body)
    }

    /// In free flight. Cinematic speed follows the height above the nearest surface, so that every place can be explored.
    public func topSpeed(in state: SolarSystemState) -> Double {
        let boost = isBoosting ? 5.0 : 1
        guard style == .cinematic else { return min(0.99 * TravelTime.lightSpeed, speed * boost) }
        let (landmark, height) = place.nearest(in: state)
        // Through the middle of a galaxy at 1,000 light-years a second.
        return max(height, landmark.radius.map { $0 * 0.03 } ?? 1_000 * DistantPlace.kilometresPerLightYear) * 0.6 * pace * boost
    }

    // MARK: View

    private mutating func turn(seconds: Double, state: SolarSystemState) {
        guard let follows else { return }
        let direction = AstronomyEngine.toEcliptic * (follows == place.reference ? -place.offset : state.position(of: follows) - place.position(in: state))
        let wanted = (longitude: atan2(direction.y, direction.x) * 180 / .pi, latitude: atan2(direction.z, hypot(direction.x, direction.y)) * 180 / .pi)
        let left = ((wanted.longitude - longitude).remainder(dividingBy: 360), wanted.latitude - latitude)
        let share = isLocked ? 1 : 1 - exp(-seconds / 0.35)
        longitude = (longitude + left.0 * share).remainder(dividingBy: 360)
        latitude = min(89, max(-89, latitude + left.1 * share))
        if hypot(left.0 * cos(latitude * .pi / 180), left.1) < 0.02 { isLocked = true }
    }

    /// Rows: right, up and forward, on ecliptic axes.
    public var toView: simd_double3x3 {
        let (l, b) = (longitude * .pi / 180, latitude * .pi / 180)
        return simd_double3x3(rows: [SIMD3(sin(l), -cos(l), 0), SIMD3(-sin(b) * cos(l), -sin(b) * sin(l), cos(b)),
                                     SIMD3(cos(b) * cos(l), cos(b) * sin(l), sin(b))])
    }

    /// From view axes to ICRS ones.
    private var fromView: simd_double3x3 { (toView * AstronomyEngine.toEcliptic).transpose }

    // MARK: Progress

    /// Kilometres covered and in all, along the way of the journey under way.
    public func progress(at date: Date, in state: SolarSystemState) -> (covered: Double, total: Double)? {
        switch journey {
        case nil: nil
        case .scientific(let journey): (journey.travelled(at: date), journey.route.length)
        case .cinematic(let journey, let elapsed):
            { ($0 * journey.share(after: elapsed), $0) }(journey.route(in: state).length)
        }
    }
}
