import Foundation

/// Right ascension and declination in degrees. The property holding it states the reference frame.
public struct EquatorialCoordinates: Equatable, Sendable {
    /// 0 ..< 360
    public let rightAscension: Double
    public let declination: Double

    /// Degrees.
    public init(rightAscension: Double, declination: Double) {
        self.rightAscension = rightAscension
        self.declination = declination
    }
}

/// Degrees. Azimuth runs from north through east.
public struct HorizontalCoordinates: Equatable, Sendable {
    public let azimuth: Double
    /// The geometric altitude, as if Earth had no atmosphere.
    public let altitude: Double

    /// Altitude as seen through a standard atmosphere (1010 hPa, 10 °C).
    ///
    /// Sæmundsson's formula (Meeus, Astronomical Algorithms, 16.4). Real refraction near the horizon varies with the
    /// weather, so treat values below about 10° as approximate. Below -1° nothing can be seen; there the correction fades
    /// to zero at -5°, only so that a map moves smoothly.
    public var refractedAltitude: Double {
        let visible = max(altitude, -1)
        let argument = (visible + 10.3 / (visible + 5.11)) * .pi / 180
        let fade = min(1, max(0, (altitude + 5) / 4))
        return altitude + max(0, 1.02 / tan(argument)) / 60 * fade
    }
}

public enum SolarSystemBody: String, CaseIterable, Identifiable, Sendable {
    case sun, moon, mercury, venus, earth, mars, jupiter, saturn, uranus, neptune, pluto

    public var id: Self { self }
    public var name: String { rawValue.capitalized }

    /// The NAIF identifier in DE440s.
    ///
    /// From Mars outwards the kernel holds the centre of mass of the planet and its moons. Seen from Earth, that is
    /// within about 0.1 arcsecond of the planet itself.
    /// (Horizons places Uranus up to 0.6 arcseconds away; docs/ACCURACY.md explains why.)
    var naifID: Int {
        switch self {
        case .sun: 10
        case .moon: 301
        case .mercury: 199
        case .venus: 299
        case .earth: 399
        case .mars: 4
        case .jupiter: 5
        case .saturn: 6
        case .uranus: 7
        case .neptune: 8
        case .pluto: 9
        }
    }
}

/// Where a body appears at one instant. All values are calculated, none observed.
public struct BodyPosition: Equatable, Sendable {
    public let body: SolarSystemBody
    /// ICRS direction corrected for light time only. Use it to compare with star catalogues.
    public let astrometric: EquatorialCoordinates
    /// True equator and equinox of date, including light deflection, aberration, precession and nutation.
    public let apparent: EquatorialCoordinates
    /// Nil when no observing location is set.
    public let horizontal: HorizontalCoordinates?
    /// Kilometres from the observer to where the body was when its light left.
    public let distance: Double
    /// Unit vector on ICRS axes, with light deflection and aberration. `SkyFrame` turns it into the visible sky.
    public let direction: SIMD3<Double>
    /// Unit vector from the body to the Sun on ICRS axes; zero for the Sun itself.
    public let toSun: SIMD3<Double>
    /// Kilometres from the Sun; zero for the Sun itself.
    public let sunDistance: Double
    /// The angle Sun - body - observer in degrees. 0 means fully lit.
    public let phaseAngle: Double

    public var distanceInAU: Double { distance / AstronomyEngine.kilometresPerAU }
    public var lightTime: TimeInterval { distance / AstronomyEngine.speedOfLight }
}
