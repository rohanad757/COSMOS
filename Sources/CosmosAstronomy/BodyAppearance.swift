import Foundation
import simd

extension SolarSystemBody {
    /// Equatorial radius in kilometres (IAU Working Group on Cartographic Coordinates, 2015; nominal solar radius for the Sun).
    public var radius: Double {
        switch self {
        case .sun: 695_700
        case .moon: 1_737.4
        case .mercury: 2_440.53
        case .venus: 6_051.8
        case .earth: 6_378.1366
        case .mars: 3_396.19
        case .jupiter: 71_492
        case .saturn: 60_268
        case .uranus: 25_559
        case .neptune: 24_764
        case .pluto: 1_188.3
        }
    }
}

extension BodyPosition {
    /// Apparent diameter in degrees, from the equatorial radius.
    public var angularDiameter: Double { 2 * asin(body.radius / distance) * 180 / .pi }

    /// The part of the disc that is lit, 0 to 1. The Sun is always 1.
    public var illuminatedFraction: Double { body == .sun ? 1 : (1 + cos(phaseAngle * .pi / 180)) / 2 }

    /// Calculated V magnitude. Smaller is brighter.
    ///
    /// Planets: Mallama and Hilton (2018), Astronomy and Computing 25, 10, without the small terms for the rotation and
    /// seasons of Mars and the tilt of Uranus. Moon: Allen's formula, which leaves out the surge near full Moon and eclipses.
    /// Nil where the formulas do not hold: a thin crescent Moon or Mercury close to the Sun, and for Earth itself.
    public var magnitude: Double? {
        let a = phaseAngle, au = AstronomyEngine.kilometresPerAU
        let spread = 5 * log10(max(sunDistance / au * distance / au, .leastNonzeroMagnitude))
        func series(_ terms: Double...) -> Double { terms.reversed().reduce(0) { $0 * a + $1 } }
        switch body {
        case .sun: return -26.74 + 5 * log10(distance / au)
        case .moon:
            return a < 150 ? spread + 0.23 + 0.026 * a + 4e-9 * pow(a, 4) : nil
        case .mercury:
            return a < 170 ? spread + series(-0.613, 6.328e-2, -1.6336e-3, 3.3644e-5, -3.4265e-7, 1.6893e-9, -3.0334e-12) : nil
        case .venus:
            return spread + (a < 163.7 ? series(-4.384, -1.044e-3, 3.687e-4, -2.814e-6, 8.938e-9) : series(236.05828, -2.81914, 8.39034e-3))
        case .earth: return nil
        case .mars: return spread + series(-1.601, 2.267e-2, -1.302e-4)
        case .jupiter: return spread + series(-9.395, -3.7e-4, 6.16e-4)
        case .saturn:
            // The rings make Saturn brighter as they open. They count only when Earth and Sun see the same side.
            let pole = SIMD3(cos(83.537 * .pi / 180) * cos(40.589 * .pi / 180), cos(83.537 * .pi / 180) * sin(40.589 * .pi / 180), sin(83.537 * .pi / 180))
            let toEarth = -simd_dot(direction, pole), toSun = simd_dot(self.toSun, pole)
            let opening = toEarth * toSun > 0 ? (toEarth * toSun).squareRoot() : 0
            return spread - 8.914 - 1.825 * opening + 0.026 * a - 0.378 * opening * exp(-2.25 * a)
        case .uranus: return spread + series(-7.110, 6.587e-3, 1.045e-4)
        case .neptune: return spread - 7.00
        case .pluto: return spread - 1.01 + 0.041 * a
        }
    }
}
