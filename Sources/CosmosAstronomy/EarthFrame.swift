import CERFA
import Foundation
import simd

/// How Earth is turned at one instant, for everything that flies around it.
///
/// Positions are kilometres from Earth's centre. "Fixed" axes turn with Earth: x through the prime meridian on the equator,
/// z through the north pole (ITRS, the same as WGS 84 to a few centimetres).
public struct EarthFrame: Sendable {
    /// From ICRS axes to fixed ones.
    public let toFixed: simd_double3x3
    /// From the axes that SGP4 uses, of the true equator and mean equinox of date, to fixed ones.
    public let fromTEME: simd_double3x3
    /// Kilometres to the Sun's centre, on fixed axes.
    public let sun: SIMD3<Double>
}

extension AstronomyEngine {
    public func earthFrame(at time: AstronomicalTime) throws -> EarthFrame {
        let toFixed = earthRotation(at: time), seconds = time.tdb.secondsSinceJ2000
        let sun = try kernel.state(of: SolarSystemBody.sun.naifID, at: seconds).position - kernel.state(of: 399, at: seconds).position
        return EarthFrame(toFixed: toFixed, fromTEME: Self.fromTEME(at: time), sun: toFixed * sun)
    }

    /// Much faster than the whole frame. TEME is reached from fixed axes by the 1982 sidereal time alone, as SGP4 defines it.
    public static func fromTEME(at time: AstronomicalTime) -> simd_double3x3 {
        let angle = eraGmst82(time.ut1.day, time.ut1.fraction)
        let turn = simd_double3x3(rows: [SIMD3(cos(angle), sin(angle), 0), SIMD3(-sin(angle), cos(angle), 0), SIMD3(0, 0, 1)])
        // Small angles: polar motion is below an arcsecond, 20 m on the ground.
        let x = time.orientation.poleX * .pi / 648_000, y = time.orientation.poleY * .pi / 648_000
        return simd_double3x3(rows: [SIMD3(1, 0, x), SIMD3(0, 1, -y), SIMD3(-x, y, 1)]) * turn
    }

    /// Greenwich mean sidereal time of 1982, in degrees.
    public static func siderealDegrees(at time: AstronomicalTime) -> Double { eraGmst82(time.ut1.day, time.ut1.fraction) * 180 / .pi }
}
