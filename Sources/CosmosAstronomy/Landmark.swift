import Foundation
import simd

/// A place outside the solar system that the ship can fly to. Every number comes from the publication named in `source`.
public enum DistantPlace: String, CaseIterable, Identifiable, Sendable {
    case proximaCentauri, sagittariusA, milkyWay, andromeda
    public var id: Self { self }

    public static let kilometresPerLightYear = 9.460_730_472_580_8e12
    public static let kilometresPerParsec = 3.085_677_581_491_367e13

    public var name: String {
        switch self {
        case .proximaCentauri: "Proxima Centauri"
        case .sagittariusA: "Sagittarius A*"
        case .milkyWay: "Milky Way"
        case .andromeda: "Andromeda Galaxy"
        }
    }

    public var kind: String {
        switch self {
        case .proximaCentauri: "Star, the nearest one to the Sun"
        case .sagittariusA: "Black hole at the centre of the Milky Way"
        case .milkyWay: "The galaxy that contains the Sun"
        case .andromeda: "Spiral galaxy"
        }
    }

    /// Measured direction, distance and motion.
    struct Astrometry {
        /// Degrees, ICRS, at `epoch`.
        let rightAscension: Double, declination: Double
        /// Julian year.
        let epoch: Double
        let parsecs: Double
        /// Milliarcseconds per year; the first along the sky (with cos δ).
        var motion = (rightAscension: 0.0, declination: 0.0)
        /// Kilometres per second away from the Sun. Zero where it would not change anything within centuries.
        var radialVelocity = 0.0
    }

    var astrometry: Astrometry {
        switch self {
        case .proximaCentauri:
            // Gaia DR3, source 5853498713190525696.
            Astrometry(rightAscension: 217.392_321_472_008_83, declination: -62.676_075_116_766_66, epoch: 2016, parsecs: 1_000 / 768.066_539_187_357_3,
                       motion: (-3_781.741_008_265_163, 769.465_014_647_862_3), radialVelocity: -21.942_726)
        case .sagittariusA, .milkyWay:
            // Reid & Brunthaler 2004 and 2020 for direction and motion; GRAVITY Collaboration 2022 for the distance.
            Astrometry(rightAscension: (17 + 45 / 60.0 + 40.040_9 / 3_600) * 15, declination: -(29 + 0 / 60.0 + 28.118 / 3_600), epoch: 2000,
                       parsecs: 8_277, motion: (-3.156, -5.585))
        case .andromeda:
            // OpenNGC for the direction; Li et al. 2021 for the distance, 761 ± 11 kpc.
            Astrometry(rightAscension: 10.684_792, declination: 41.269_056, epoch: 2000, parsecs: 761_000)
        }
    }

    /// Light-years.
    public var distance: Double { astrometry.parsecs * Self.kilometresPerParsec / Self.kilometresPerLightYear }

    /// Kilometres from the Sun on ICRS axes, moving evenly in a straight line. For one instant everywhere, like the planets:
    /// where the place is in the Sun's calendar now, not where its old light shows it.
    func position(yearsSinceJ2000 years: Double) -> SIMD3<Double> {
        let a = astrometry, (ra, dec) = (a.rightAscension * .pi / 180, a.declination * .pi / 180)
        let direction = SIMD3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec))
        let east = SIMD3(-sin(ra), cos(ra), 0), north = SIMD3(-sin(dec) * cos(ra), -sin(dec) * sin(ra), cos(dec))
        let distance = a.parsecs * Self.kilometresPerParsec, perYear = Double.pi / 648_000_000
        let velocity = (east * a.motion.rightAscension + north * a.motion.declination) * perYear * distance
            + direction * a.radialVelocity * 31_557_600
        return direction * distance + velocity * (years - (a.epoch - 2000))
    }

    /// The radius of something that a ship cannot enter, in kilometres. Galaxies have none.
    public var radius: Double? {
        switch self {
        // Measured with interferometry at the VLT: 1.02 ± 0.08 mas across.
        case .proximaCentauri: 1.02 / 2 / 648_000_000 * .pi * astrometry.parsecs * Self.kilometresPerParsec
        case .sagittariusA: Self.shadowRadius
        case .milkyWay, .andromeda: nil
        }
    }

    /// Of Sagittarius A*, from its mass of 4.30 million Suns (GRAVITY Collaboration 2022): 2GM/c².
    public static let horizonRadius = 2 * 1.327_124_4e11 * 4.30e6 / (299_792.458 * 299_792.458)
    /// The dark disc that a black hole without spin shows is larger than its horizon, because it bends light: √27 GM/c².
    public static let shadowRadius = horizonRadius * 27.0.squareRoot() / 2

    public var source: String {
        switch self {
        case .proximaCentauri: "Position, motion and distance: Gaia DR3 (ESA). Size: Very Large Telescope Interferometer, to about 8%; newer estimates are up to a sixth larger."
        case .sagittariusA: "Direction and motion: Reid & Brunthaler 2020. Mass and distance: GRAVITY Collaboration 2022."
        case .milkyWay: "Spiral arms: Reid et al. 2019. Bar and disc: Bland-Hawthorn & Gerhard 2016. Distance of the centre: GRAVITY Collaboration 2022."
        case .andromeda: "Direction and tilt: OpenNGC and Braun et al. 2009. Distance: Li et al. 2021, 761 ± 11 kiloparsecs. Disc and bulge: Courteau et al. 2011."
        }
    }
}

/// Anything the ship can fly to or keep up with, from the Moon to another galaxy.
public enum Landmark: Hashable, Identifiable, Sendable {
    case body(SolarSystemBody)
    case distant(DistantPlace)

    public var id: Self { self }
    public static let allCases = SolarSystemBody.allCases.map(Self.body) + DistantPlace.allCases.map(Self.distant)

    public static let sun = Self.body(.sun), earth = Self.body(.earth), moon = Self.body(.moon), mars = Self.body(.mars)
    public static let proximaCentauri = Self.distant(.proximaCentauri), sagittariusA = Self.distant(.sagittariusA)
    public static let milkyWay = Self.distant(.milkyWay), andromeda = Self.distant(.andromeda)

    public var name: String {
        switch self {
        case .body(let body): body.name
        case .distant(let place): place.name
        }
    }

    /// Nil outside the solar system.
    public var body: SolarSystemBody? { if case .body(let body) = self { body } else { nil } }

    /// Of the surface, in kilometres. Nil for galaxies, which a ship can fly through.
    public var radius: Double? {
        switch self {
        case .body(let body): body.radius
        case .distant(let place): place.radius
        }
    }

    /// Within this many kilometres a ship keeps up with it instead of the Sun. Nil for the Sun itself, the reference for all the rest.
    public var reach: Double? {
        switch self {
        case .body(.sun): nil
        case .body(let body): 100 * body.radius
        case .distant(.proximaCentauri): 0.1 * DistantPlace.kilometresPerLightYear
        case .distant(.sagittariusA): 10 * DistantPlace.kilometresPerLightYear
        // Only from outside: within its disc the ship stays at rest relative to the Sun.
        case .distant(.milkyWay): nil
        case .distant(.andromeda): 300_000 * DistantPlace.kilometresPerLightYear
        }
    }
}
