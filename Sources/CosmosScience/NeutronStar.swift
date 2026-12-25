import Foundation
import simd

/// A neutron star that turns slowly enough for Schwarzschild's solution to describe the space around it.
public struct NeutronStar: Equatable, Sendable {
    /// Sizes that the simulation allows. Inside 1.5 times the radius of a black hole of the same mass light could circle the star.
    public static let masses = 1.0...2.1, radii = 10.0...15.0

    /// In Suns.
    public var mass: Double
    /// In kilometres.
    public var radius: Double

    public init(mass: Double, radius: Double) { (self.mass, self.radius) = (mass, radius) }

    /// The radius of a black hole of this mass, divided by the star's radius.
    public var compactness: Double { BlackHole(mass: mass).horizonRadius / (radius * 1_000) }

    /// How fast a clock on the surface runs compared with one far away.
    public var clockRate: Double { (1 - compactness).squareRoot() }

    /// How large the radius looks from far away, in kilometres.
    public var apparentRadius: Double { radius / clockRate }

    /// Felt on the surface, in m/s².
    public var surfaceGravity: Double { mass * Physics.sunGM / pow(radius * 1_000, 2) / clockRate }

    /// As a part of the speed of light.
    public var escapeSpeed: Double { compactness.squareRoot() }

    /// Average, in kg/m³: mass divided by the volume of a plain ball.
    public var density: Double { mass * Physics.sunGM / Physics.gravitationalConstant / (4 / 3 * .pi * pow(radius * 1_000, 3)) }

    /// Light leaves the surface at `angle` from straight up. The result is the angle around the star, from that place to the one that
    /// lies exactly below a distant observer who receives it. Without gravity both are equal.
    public func angleAround(emittedAt angle: Double) -> Double {
        // dψ = b dr / (r² √(1 - b²/r² (1 - rs/r))), with x = R/r and x = 1 - t².
        let u = compactness, s = sin(angle), grazing = cos(angle) * cos(angle), steps = 200
        // Near the surface the root is almost √(grazing + k t²), which changes too fast to add up for a grazing start. That part is
        // known exactly, so only the smooth difference is added up.
        let k = s * s * (2 - 3 * u) / (1 - u)
        guard k > 0 else { return 0 }
        func difference(_ t: Double) -> Double {
            guard t > 0 else { return 0 }
            let gap = t * t, x = 1 - gap
            // 1 - s² x² (1 - u x)/(1 - u), written so that nothing cancels.
            let rest = grazing + s * s * gap * (1 + x - u * (1 + x + x * x)) / (1 - u)
            return 2 * t / rest.squareRoot() - 2 * t / (grazing + k * gap).squareRoot()
        }
        var sum = difference(0) + difference(1)
        for i in 1..<steps { sum += difference(Double(i) / Double(steps)) * (i % 2 == 1 ? 4 : 2) }
        let exact = 2 * ((grazing + k).squareRoot() - grazing.squareRoot()) / k
        return (sum / Double(3 * steps) + exact) * s / (1 - u).squareRoot()
    }

    /// `angleAround` for angles from 0 to 90° in equal steps, for the picture and the light curve.
    public func anglesAround(count: Int = 257) -> [Double] { (0..<count).map { angleAround(emittedAt: .pi / 2 * Double($0) / Double(count - 1)) } }

    /// The part of the surface that a distant observer sees at one moment.
    public var visibleShare: Double { (1 - cos(min(.pi, angleAround(emittedAt: .pi / 2)))) / 2 }

    /// The light received from two opposite hot spots during one turn, in arbitrary units. It adds up the same picture that the simulation
    /// draws, so it includes light that comes around the star. `spot` is the radius of a spot in radians.
    public func lightCurve(of spin: SpinGeometry, spot: Double, bendsLight: Bool = true, count: Int = 90) -> [Double] {
        let soft = 0.035, inner = cos(spot + soft), outer = cos(spot - soft), samples = 12_000
        let table = anglesAround()
        // Spread evenly over the picture, each turned by the golden angle from the one before, so that no pattern shows in the sum.
        let places = (0..<samples).map { sample -> SIMD3<Double> in
            let angle = asin(((Double(sample) + 0.5) / Double(samples)).squareRoot()), at = angle / (.pi / 2) * Double(table.count - 1), entry = min(Int(at), table.count - 2)
            let around = bendsLight ? table[entry] + (table[entry + 1] - table[entry]) * (at - Double(entry)) : angle, turn = Double(sample) * .pi * (3 - 5.0.squareRoot())
            return SIMD3(sin(around) * cos(turn), sin(around) * sin(turn), cos(around))
        }
        return (0..<count).map { index in
            let pole = spin.pole(at: Double(index) / Double(count))
            return places.reduce(0) { sum, place in
                let x = min(1, max(0, (abs(simd_dot(place, pole)) - inner) / (outer - inner)))
                return sum + x * x * (3 - 2 * x)
            } / Double(places.count)
        }
    }
}

/// A turning star with a magnetic axis that is tilted against its spin axis. x is right, y up and z towards the observer.
public struct SpinGeometry: Equatable, Sendable {
    /// Degrees between the spin axis and the magnetic axis.
    public var tilt: Double
    /// Degrees between the spin axis and the direction to the observer.
    public var view: Double

    public init(tilt: Double, view: Double) { (self.tilt, self.view) = (tilt, view) }

    public var axis: SIMD3<Double> { SIMD3(0, sin(view * .pi / 180), cos(view * .pi / 180)) }

    /// The direction on the star's equator of the magnetic pole's meridian, after `turn` turns. At 0 it is nearest to the observer.
    public func meridian(at turn: Double) -> SIMD3<Double> {
        let v = view * .pi / 180, a = turn * 2 * .pi
        return cos(a) * SIMD3(0, -cos(v), sin(v)) + sin(a) * SIMD3(1, 0, 0)
    }

    public func pole(at turn: Double) -> SIMD3<Double> { cos(tilt * .pi / 180) * axis + sin(tilt * .pi / 180) * meridian(at: turn) }

    /// At a right angle to the magnetic pole, in the plane of both axes.
    public func side(at turn: Double) -> SIMD3<Double> { cos(tilt * .pi / 180) * meridian(at: turn) - sin(tilt * .pi / 180) * axis }

    /// Radians between the magnetic axis and the direction to the observer.
    public func angleToObserver(at turn: Double) -> Double {
        let pole = pole(at: turn)
        return atan2((pole.x * pole.x + pole.y * pole.y).squareRoot(), pole.z)
    }
}

/// A beam of radio waves along the magnetic axis, and its opposite.
public struct PulsarBeam: Equatable, Sendable {
    public var spin: SpinGeometry
    /// Degrees from the middle of the beam to where a tenth of its brightness is left.
    public var radius: Double

    public init(spin: SpinGeometry, radius: Double) { (self.spin, self.radius) = (spin, radius) }

    /// 1 in the middle of a beam.
    public func brightness(at turn: Double) -> Double {
        let towards = cos(spin.angleToObserver(at: turn)), sharpness = log(10) / (1 - cos(radius * .pi / 180))
        return exp(-sharpness * (1 - towards)) + exp(-sharpness * (1 + towards))
    }

    /// The part of a turn during which each of the two beams points at the observer: 0 is never, 1 always.
    public var durations: (near: Double, far: Double) {
        func duration(_ view: Double) -> Double {
            let t = spin.tilt * .pi / 180, v = view * .pi / 180, across = sin(t) * sin(v), need = cos(radius * .pi / 180) - cos(t) * cos(v)
            if need >= across { return 0 }
            return need <= -across ? 1 : acos(need / across) / .pi
        }
        return (duration(spin.view), duration(180 - spin.view))
    }
}

/// What the measured period and its slow growth say about a pulsar, by the usual formulas of the ATNF catalogue. They assume a magnet that
/// turns in empty space, a star that began turning much faster, and a moment of inertia of 10³⁸ kg m².
public struct Pulsar: Hashable, Sendable {
    /// Seconds.
    public let period: Double
    /// Seconds per second. Nil if it is not known.
    public let slowdown: Double?

    public init(period: Double, slowdown: Double?) { (self.period, self.slowdown) = (period, slowdown) }

    /// Years.
    public var age: Double? { slowdown.map { period / (2 * $0) / 31_557_600 } }
    /// At the surface, in tesla.
    public var magneticField: Double? { slowdown.map { 3.2e15 * (period * $0).squareRoot() } }
    /// The energy that the slowing down sets free, in watts.
    public var power: Double? { slowdown.map { 4 * .pi * .pi * 1e38 * $0 / pow(period, 3) } }
    /// At this distance from the axis, in kilometres, something turning with the star would move at the speed of light.
    public var lightCylinder: Double { Physics.lightSpeed * period / (2 * .pi) / 1_000 }
    /// km/s, for a star of this radius in kilometres.
    public func equatorSpeed(radius: Double) -> Double { 2 * .pi * radius / period }
}
