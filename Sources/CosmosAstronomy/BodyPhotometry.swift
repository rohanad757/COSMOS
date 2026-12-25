import Foundation

/// How bright the planets are, and in which colour they reflect sunlight.
extension SolarSystemBody {
    /// The share of light reflected straight back in blue (B), green (V) and red (Rc) light, compared with a white disc.
    ///
    /// Planets: Mallama, Krobusek & Pavlov (2017), Icarus 282, 19, table 7. The Moon's 0.12 and
    /// Pluto's 0.52 in V are from NASA's fact sheets. Their blue and red values are estimates for slightly reddish grounds,
    /// not measurements. Nil for the Sun.
    public var geometricAlbedo: (blue: Double, visual: Double, red: Double)? {
        switch self {
        case .sun: nil
        case .mercury: (0.105, 0.142, 0.158)
        case .venus: (0.658, 0.689, 0.658)
        case .earth: (0.512, 0.434, 0.392)
        case .mars: (0.088, 0.170, 0.250)
        case .jupiter: (0.443, 0.538, 0.513)
        case .saturn: (0.339, 0.499, 0.646)
        case .uranus: (0.561, 0.488, 0.264)
        case .neptune: (0.562, 0.442, 0.226)
        case .moon: (0.092, 0.12, 0.137)
        case .pluto: (0.43, 0.52, 0.57)
        }
    }

    /// Visual magnitude seen from anywhere. Smaller is brighter. `toSun` and `toObserver` are in kilometres from the body.
    ///
    /// Treats the body as an evenly bright matt ball. Real planets differ by a few tenths of a magnitude when seen from the
    /// side, the Moon by more, and Saturn's rings, which can add a magnitude, are left out.
    public func visualMagnitude(toSun: SIMD3<Double>, toObserver: SIMD3<Double>) -> Double {
        let astronomicalUnit = 149_597_870.7, sunAtOneUnit = -26.75 // the Sun's magnitude in the paper above
        let away = length(toObserver)
        guard let albedo = geometricAlbedo?.visual else { return sunAtOneUnit + 5 * log10(away / astronomicalUnit) }
        let sun = length(toSun)
        let cosine = min(1, max(-1, (toSun * toObserver).sum() / (sun * away))), angle = acos(cosine)
        let phase = (sin(angle) + (.pi - angle) * cosine) / .pi
        let share = albedo * max(phase, 1e-9) * pow(radius / away, 2) / pow(sun / astronomicalUnit, 2)
        return sunAtOneUnit - 2.5 * log10(share)
    }

    /// How the light falls off towards the edge of the disc: the exponent in Minnaert's law, 1 for a matt ball.
    ///
    /// Measured in green light (502 or 547 nm) by Hubble's OPAL programme in 2025 and 2026. Red and blue differ, but
    /// using them separately would colour the edges, where this simple law does not hold.
    public var limbDarkening: Double {
        switch self {
        case .jupiter: 0.95
        case .saturn: 0.65
        case .uranus, .neptune: 0.80
        default: 1
        }
    }

    /// Bare, dusty ground looks almost equally bright all over the disc when it is full, as the full Moon does.
    public var isDustyAndAirless: Bool { self == .moon || self == .mercury }

    private func length(_ v: SIMD3<Double>) -> Double { (v * v).sum().squareRoot() }
}
