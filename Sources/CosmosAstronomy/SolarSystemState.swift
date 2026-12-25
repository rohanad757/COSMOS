import CERFA
import Foundation
import simd

/// Where a body is and how it is turned at one instant. Nothing is corrected for the time light takes.
public struct BodyState: Equatable, Sendable {
    public let body: SolarSystemBody
    /// Kilometres from the Sun's centre, on ICRS axes. From Mars outwards this is the centre of mass of the planet and its
    /// moons, which lies inside the planet, except for Pluto: there it is about 2,100 km from Pluto's centre.
    public let position: SIMD3<Double>
    /// Kilometres per second relative to the Sun.
    public let velocity: SIMD3<Double>
    /// Turns vectors on ICRS axes into the body's own axes: x through the prime meridian, z through the north pole.
    public let toFixed: simd_double3x3
}

/// The whole solar system at one instant.
public struct SolarSystemState: Equatable, Sendable {
    /// In the order of `SolarSystemBody.allCases`.
    public let bodies: [BodyState]
    /// Kilometres from the Sun, in the order of `DistantPlace.allCases`.
    let distant: [SIMD3<Double>]

    public subscript(_ body: SolarSystemBody) -> BodyState { bodies[SolarSystemBody.allCases.firstIndex(of: body)!] }

    /// Kilometres from the Sun on ICRS axes.
    public func position(of landmark: Landmark) -> SIMD3<Double> {
        switch landmark {
        case .body(let body): self[body].position
        case .distant(let place): distant[DistantPlace.allCases.firstIndex(of: place)!]
        }
    }

    /// Kilometres between the centres of two bodies.
    public func distance(_ a: SolarSystemBody, _ b: SolarSystemBody) -> Double { simd_distance(self[a].position, self[b].position) }

    /// Speed along the orbit in km/s, relative to what the body travels around. Nil for the Sun.
    public func speed(of body: SolarSystemBody) -> Double? {
        body.parent.map { simd_distance(self[body].velocity, self[$0].velocity) }
    }

    /// The angle between the axis of rotation and that of the orbit, in degrees. More than 90° means the body turns backwards.
    public func axialTilt(of body: SolarSystemBody) -> Double? {
        guard let parent = body.parent else { return nil }
        let normal = simd_cross(self[body].position - self[parent].position, self[body].velocity - self[parent].velocity)
        let axis = self[body].toFixed.transpose * SIMD3(0, 0, body.rotationPeriod < 0 ? -1 : 1)
        return acos(min(1, max(-1, simd_dot(axis, simd_normalize(normal))))) * 180 / .pi
    }
}

/// The path of a body over one orbit, relative to what it travels around.
public struct OrbitPath: Sendable {
    public let body: SolarSystemBody
    /// TDB seconds since J2000.
    let times: [Double]
    /// Kilometres on ICRS axes.
    public let points: [SIMD3<Double>]

    /// The path with the position at `time` inserted, so that the line runs exactly through the body.
    /// `age` is 0 at the body and grows to 1 going back along the orbit to just in front of it.
    public func points(through state: SolarSystemState, at time: AstronomicalTime) -> [(point: SIMD3<Double>, age: Double)] {
        guard let parent = body.parent, let first = times.first, let last = times.last else { return [] }
        let now = time.tdb.secondsSinceJ2000, period = last - first
        func age(_ seconds: Double) -> Double {
            let share = (now - seconds) / period
            return share - share.rounded(.down)
        }
        var result = zip(points, times).map { (point: $0, age: age($1)) }
        let index = times.firstIndex { $0 >= now } ?? times.count
        let here = state[body].position - state[parent].position
        // Twice, because the line is brightest behind the body and faintest in front of it.
        result.insert(contentsOf: [(here, 0), (here, 1)], at: index)
        return result
    }

    /// Whether the path still suits this moment. It drifts slowly, because planets pull on each other.
    public func covers(_ time: AstronomicalTime) -> Bool {
        guard let first = times.first, let last = times.last else { return false }
        let now = time.tdb.secondsSinceJ2000, margin = (last - first) * 0.4
        // At the ends of the ephemeris the path cannot be centred on the moment, so nothing better can be had.
        return now >= first && now <= last && (now - first > margin || startsAtLimit) && (last - now > margin || endsAtLimit)
    }

    let startsAtLimit: Bool, endsAtLimit: Bool
}

extension SolarSystemBody {
    /// Everything that can be seen in Earth's sky.
    public static let seenFromEarth = allCases.filter { $0 != .earth }
}

extension AstronomyEngine {
    /// Turns vectors on ICRS axes into ecliptic ones: x towards the equinox, z to the ecliptic's north, both of J2000.
    public static let toEcliptic: simd_double3x3 = {
        let e = 84_381.406 / 3_600 * .pi / 180 // IAU 2006
        return simd_double3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, cos(e), sin(e)), SIMD3(0, -sin(e), cos(e))])
    }()

    /// True positions at the same instant everywhere, unlike `positions`, which gives what an observer sees.
    /// Without `rotation`, which takes most of the time, `toFixed` is the identity.
    public func solarSystem(at time: AstronomicalTime, rotation: Bool = true) throws -> SolarSystemState {
        let seconds = time.tdb.secondsSinceJ2000
        let sun = try kernel.state(of: SolarSystemBody.sun.naifID, at: seconds)
        return SolarSystemState(bodies: try SolarSystemBody.allCases.map { body in
            let state = try kernel.state(of: body.naifID, at: seconds)
            return BodyState(body: body, position: state.position - sun.position, velocity: state.velocity - sun.velocity,
                             toFixed: rotation ? body.rotation?.toFixed(at: time.tdb) ?? earthRotation(at: time) : matrix_identity_double3x3)
        }, distant: DistantPlace.allCases.map { $0.position(yearsSinceJ2000: seconds / 31_557_600) })
    }

    func earthRotation(at time: AstronomicalTime) -> simd_double3x3 {
        var m = [(Double, Double, Double)](repeating: (0, 0, 0), count: 3)
        eraC2t06a(time.tt.day, time.tt.fraction, time.ut1.day, time.ut1.fraction,
                  time.orientation.poleX * .pi / 648_000, time.orientation.poleY * .pi / 648_000, &m)
        return simd_double3x3(rows: m.map { SIMD3($0.0, $0.1, $0.2) })
    }

    /// The real path over one orbital period around `time`, from the ephemeris and not an idealised ellipse. Because the
    /// planets disturb each other, its ends do not meet exactly. Nil for the Sun.
    public func orbit(of body: SolarSystemBody, around time: AstronomicalTime, samples: Int = 720) throws -> OrbitPath? {
        guard let parent = body.parent, let days = body.orbitalPeriod else { return nil }
        let period = days * 86_400, limits = kernel.coverage, now = time.tdb.secondsSinceJ2000
        let start = max(limits.lowerBound, min(limits.upperBound - period, now - period / 2))
        let times = (0...samples).map { min(limits.upperBound, start + period * Double($0) / Double(samples)) }
        let points = try times.map { try kernel.state(of: body.naifID, at: $0).position - kernel.state(of: parent.naifID, at: $0).position }
        return OrbitPath(body: body, times: times, points: points,
                         startsAtLimit: start == limits.lowerBound, endsAtLimit: start == limits.upperBound - period)
    }

    /// Unit vectors on ICRS axes to the stars, seen from the Sun, for a sky around the solar system.
    /// The planets are so close to it that no star would visibly shift.
    public func directions(ofStarsAround stars: some Sequence<CatalogueStar>, at time: AstronomicalTime) -> [SIMD3<Float>] {
        stars.map { SIMD3<Float>($0.direction(at: time.tdb, from: .zero)) }
    }
}

extension AstronomyEngine {
    /// Kilometres from the Sun's centre on ICRS axes, at a Julian date in Barycentric Dynamical Time. Nil outside the ephemeris.
    public func position(of body: SolarSystemBody, julianDate: Double) -> SIMD3<Double>? {
        let seconds = (julianDate - 2_451_545) * 86_400
        guard kernel.coverage.contains(seconds), let place = try? kernel.state(of: body.naifID, at: seconds).position,
              let sun = try? kernel.state(of: SolarSystemBody.sun.naifID, at: seconds).position else { return nil }
        return place - sun
    }
}
