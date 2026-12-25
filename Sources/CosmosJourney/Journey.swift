import CosmosAstronomy
import CosmosCore
import Foundation
import simd

/// Where a journey ends: at rest beside a body.
public struct Destination: Equatable, Sendable {
    public let landmark: Landmark
    /// From its centre, in kilometres on ICRS axes.
    public let offset: SIMD3<Double>

    public init(_ landmark: Landmark, offset: SIMD3<Double>) {
        self.landmark = landmark
        self.offset = offset
    }

    public func position(in state: SolarSystemState) -> SIMD3<Double> { state.position(of: landmark) + offset }
}

public enum JourneyError: Error, Equatable {
    /// The ship would arrive after the last date for which positions are known.
    case arrivesTooLate
}

/// A flight at a constant speed below that of light, along the way that meets the moving destination.
///
/// Everything happens in simulated time, so distance, speed and time always fit together. Gravity is left out, and so
/// is the time a real ship would need to gather speed and to brake.
public struct ScientificJourney: Equatable, Sendable {
    public let start: ShipPlace, destination: Destination
    /// Kilometres per second relative to the Sun.
    public let speed: Double
    public let departure: Date, arrival: Date
    /// Fixed relative to the Sun, unlike the planets.
    public let route: Route

    public var duration: TimeInterval { route.length / speed }

    public init(from start: ShipPlace, to destination: Destination, speed: Double, at departure: Date,
                latest: Date, state: (Date) throws -> SolarSystemState) throws {
        let first = try state(departure), origin = start.position(in: first)
        func way(_ last: SolarSystemState) -> Route {
            Route(from: origin, to: destination.position(in: last), avoiding: Route.obstacles(from: start.reference, in: first, to: destination.landmark, in: last))
        }
        // How far the ship still is from the destination's place after some seconds. The first zero is the meeting.
        func plan(_ seconds: Double) throws -> (route: Route, missing: Double) {
            guard departure.addingTimeInterval(seconds) <= latest else { throw JourneyError.arrivesTooLate }
            let route = try way(state(departure.addingTimeInterval(seconds)))
            return (route, route.length - speed * seconds)
        }
        var seconds = 0.0, best = (route: way(first), missing: way(first).length), before: (seconds: Double, missing: Double)?
        for _ in 0..<20_000 where best.missing > 1e-6 * max(1, best.route.length * 1e-6) {
            // No body moves faster than 60 km/s, so a step this long always stays before the meeting.
            let safe = best.missing / (speed + 60)
            // A step along the trend gets there much sooner. It counts only if it does not go too far.
            let trend = before.map { best.missing * (seconds - $0.seconds) / max($0.missing - best.missing, 1e-12) }
            before = (seconds, best.missing)
            if let trend, trend > safe, let ahead = try? plan(seconds + trend), ahead.missing >= 0 {
                (seconds, best) = (seconds + trend, ahead)
            } else {
                (seconds, best) = (seconds + safe, try plan(seconds + safe))
            }
        }
        self.start = start
        self.destination = destination
        self.speed = speed
        self.departure = departure
        self.route = best.route
        arrival = departure.addingTimeInterval(best.route.length / speed)
    }

    /// The distance covered at a moment, in kilometres.
    public func travelled(at date: Date) -> Double {
        min(route.length, max(0, date.timeIntervalSince(departure) * speed))
    }

    public func place(at date: Date, in state: SolarSystemState) -> ShipPlace {
        if date <= departure { return start }
        if date >= arrival { return ShipPlace(reference: destination.landmark, offset: destination.offset) }
        return ShipPlace(position: route.point(at: travelled(at: date)), in: state)
    }
}

/// A flight for the eye, which takes seconds however far it goes. Distances stay true; the speed is far beyond that of light.
///
/// It speeds up and slows down in proportion to the distance from either end, so planets shrink and grow evenly.
public struct CinematicJourney: Equatable, Sendable {
    public let start: ShipPlace, destination: Destination
    /// Seconds of watching.
    public let duration: Double
    private let steps: (start: Double, end: Double)
    /// The share of the way at which speeding up turns into slowing down.
    private let turn: Double

    /// `pace` 2 is twice as fast.
    public init(from start: ShipPlace, to destination: Destination, in state: SolarSystemState, pace: Double = 1) {
        self.start = start
        self.destination = destination
        // The distance from each end that sets the scale: speed grows with it.
        let heights = (start.reference == .sun ? start.nearest(in: state).height : simd_length(start.offset), simd_length(destination.offset))
        let length = max(2, simd_distance(start.position(in: state), destination.position(in: state)))
        let near = (start: min(length / 2, start.reference == .sun ? min(length * 0.01, max(heights.0, 1)) : heights.0), end: min(length / 2, heights.1))
        // Chosen so that the speed is the same on both sides of it.
        turn = (length + near.end - near.start) / (2 * length)
        steps = (log(length * turn / near.start + 1), log(length * (1 - turn) / near.end + 1))
        duration = (4 + 0.85 * (steps.start + steps.end)) / pace
    }

    public static func == (a: Self, b: Self) -> Bool { a.start == b.start && a.destination == b.destination && a.duration == b.duration }

    public func route(in state: SolarSystemState) -> Route {
        Route(from: start.position(in: state), to: destination.position(in: state),
              avoiding: Route.obstacles(from: start.reference, in: state, to: destination.landmark, in: state))
    }

    /// The share of the way covered after some seconds, 0 to 1.
    public func share(after seconds: Double) -> Double { shares(after: seconds).covered }

    /// Both are exact when small, which their sum of 1 would not allow over light-years.
    private func shares(after seconds: Double) -> (covered: Double, left: Double) {
        let time = min(1, max(0, seconds / duration)), ramp = 0.2
        // Gently off and gently to a stop, evenly in between.
        let even = time < ramp ? time * time / (2 * ramp) : time > 1 - ramp ? 1 - ramp - (1 - time) * (1 - time) / (2 * ramp) : time - ramp / 2
        let total = steps.start + steps.end, step = even / (1 - ramp) * total
        if step < steps.start {
            let covered = turn * expm1(step) / expm1(steps.start)
            return (covered, 1 - covered)
        }
        let left = (1 - turn) * expm1(total - step) / expm1(steps.end)
        return (1 - left, left)
    }

    public func place(after seconds: Double, in state: SolarSystemState) -> ShipPlace {
        if seconds <= 0 { return start }
        if seconds >= duration { return ShipPlace(reference: destination.landmark, offset: destination.offset) }
        let shares = shares(after: seconds), route = route(in: state)
        return ShipPlace(position: shares.covered < 0.5 ? route.point(at: shares.covered * route.length) : route.point(beforeEnd: shares.left * route.length), in: state)
    }
}
