import Foundation

/// Constants in SI units. The Sun's GM and the speed of light are far better known than G or the Sun's mass alone.
public enum Physics {
    public static let lightSpeed = 299_792_458.0
    /// GM of the Sun, IAU 2015 nominal value, m³/s².
    public static let sunGM = 1.327_124_4e20
    /// IAU 2015 nominal radius of the Sun, metres.
    public static let sunRadius = 6.957e8
    /// IAU 2015 nominal light of the Sun, watts.
    public static let sunPower = 3.828e26
    public static let parsec = 3.085_677_581_491_367e16
    /// CODATA 2018, m³/(kg s²).
    public static let gravitationalConstant = 6.674_30e-11
    public static let radiansToArcseconds = 648_000 / Double.pi
}

/// A black hole that does not spin (Schwarzschild's solution). Lengths called "radii" without a unit are in GM/c², so they hold
/// for every mass; the horizon is at 2.
public struct BlackHole: Equatable, Sendable {
    /// In Suns.
    public let mass: Double

    public init(mass: Double) { self.mass = mass }

    /// GM/c² in metres, the unit of every other length here.
    public var unit: Double { mass * Physics.sunGM / (Physics.lightSpeed * Physics.lightSpeed) }

    public static let horizon = 2.0
    /// Where light can circle the hole.
    public static let photonSphere = 3.0
    /// The smallest stable circular orbit of matter.
    public static let innermostOrbit = 6.0
    /// The smallest distance at which light that comes from far away can pass and escape, measured as if it went straight: √27.
    public static let shadow = 27.0.squareRoot()

    /// Metres.
    public var horizonRadius: Double { Self.horizon * unit }

    /// Seconds for one circular orbit, seen from far away.
    public func orbitalPeriod(at radius: Double) -> Double { 2 * .pi * pow(radius, 1.5) * unit / Physics.lightSpeed }

    /// How large the dark disc looks from Earth, in microarcseconds. `distance` is in parsecs.
    public func shadowDiameter(from distance: Double) -> Double {
        2 * Self.shadow * unit / (distance * Physics.parsec) * Physics.radiansToArcseconds * 1e6
    }

    /// Half the angle that the dark disc covers for someone hovering at `radius`, in radians (Synge 1966).
    public static func shadowAngle(from radius: Double) -> Double {
        let sine = min(1, shadow / radius * (1 - 2 / radius).squareRoot())
        return radius >= photonSphere ? asin(sine) : .pi - asin(sine)
    }

    /// How fast a clock hovering at `radius` runs compared with one far away.
    public static func clockRate(at radius: Double) -> Double { (1 - 2 / radius).squareRoot() }

    /// The difference of gravity between the head and feet of someone 2 m tall falling through the horizon, in m/s².
    public var stretchAtHorizon: Double {
        let c = Physics.lightSpeed
        return 2 * (c * c * unit) / pow(horizonRadius, 3) * 2
    }

    /// The energy each part of a thin disc of gas gives off, in arbitrary units (Page & Thorne 1974, as written by Luminet 1979).
    public static func discFlux(at radius: Double) -> Double {
        guard radius > innermostOrbit else { return 0 }
        let r = radius.squareRoot(), a = 3.0.squareRoot(), b = 6.0.squareRoot()
        return (r - b + a / 2 * log((r + a) * (b - a) / ((r - a) * (b + a)))) / ((radius - 3) * pow(radius, 2.5))
    }
}

/// The path of light in the plane through the hole, the observer and the line of sight. `u` is 1/radius, and the equation is
/// u″ = 3u² - u. This is the reference that the GPU's version is tested against.
public struct LightPath: Equatable, Sendable {
    public enum End: Equatable, Sendable {
        case captured
        /// The direction in which it leaves, as the angle from the starting point around the hole.
        case escaped(angle: Double)
    }

    public let end: End
    /// Radii at which it passes the requested angles.
    public let radii: [Double]

    /// Follows a line of sight from someone hovering at `radius`. `angle` is between the line of sight and the direction away
    /// from the hole, so π looks straight at it.
    public init(from radius: Double, angle: Double, passing angles: [Double] = [], step: Double = 1e-3) {
        var u = 1 / radius, slope = -u * (1 - 2 / radius).squareRoot() / tan(angle), phi = 0.0, radii: [Double] = []
        func force(_ u: Double) -> Double { 3 * u * u - u }
        while true {
            if u >= 1 / BlackHole.horizon { end = .captured; break }
            if slope < 0, u + step * slope <= 0 {
                end = .escaped(angle: phi + atan2(u, -slope))
                break
            }
            if phi > 40 { end = .captured; break }
            let k1 = force(u), k2 = force(u + step / 2 * slope), k3 = force(u + step / 2 * slope + step * step / 4 * k1)
            let k4 = force(u + step * slope + step * step / 2 * k2)
            let next = u + step * slope + step * step / 6 * (k1 + k2 + k3)
            for wanted in angles where wanted > phi && wanted <= phi + step { radii.append(1 / (u + (next - u) * (wanted - phi) / step)) }
            slope += step / 6 * (k1 + 2 * k2 + 2 * k3 + k4)
            u = next
            phi += step
        }
        self.radii = radii
    }

    /// How far light is turned that passes from far away to far away, in radians. `impact` is the distance by which it would miss
    /// the centre if it went straight. Nil if it is captured.
    public static func bending(impact: Double) -> Double? {
        guard impact > BlackHole.shadow else { return nil }
        // From the closest point outwards, twice. The cubic r³ - b²r + 2b² = 0 gives the closest point.
        let closest = 2 * impact / 3.0.squareRoot() * cos(acos(-BlackHole.shadow / impact) / 3)
        // Substituting u = (1 - t²)/closest removes the infinite slope at the closest point.
        let q = 1 / closest, steps = 2_000
        func value(_ t: Double) -> Double {
            // 1/b² - u² + 2u³ divided by (q - u), which is exact because q is a root.
            let u = q * (1 - t * t), rest = u + q - 2 * (u * u + u * q + q * q)
            return 2 * q.squareRoot() / rest.squareRoot()
        }
        var sum = value(0) + value(1)
        for i in 1..<steps { sum += value(Double(i) / Double(steps)) * (i % 2 == 1 ? 4 : 2) }
        return 2 * sum / Double(3 * steps) - .pi
    }
}
