/// A picture of a whole surface, in equal steps of longitude and latitude, with north up and east to the right.
public struct SurfaceMap: Equatable, Sendable {
    /// File name in Resources/Maps, without the extension.
    public let name: String
    /// Longitude in the middle of the picture: degrees east, in the IAU's system for the body.
    public let centreLongitude: Double
    /// Whether latitude is measured from the direction of "up", as on maps of Earth, or from the centre of the body.
    /// The two differ only for flattened bodies.
    public let isPlanetographic: Bool
    /// Holds only differences from the planet's mean, to which the planet's measured colour is applied.
    public var isRelative = false
    /// Who took the pictures, when, and what to keep in mind.
    public let description: String
}

extension SolarSystemBody {
    /// Nil where no suitable map was found. The middle longitude of each was checked against known landmarks.
    public var surfaceMap: SurfaceMap? {
        switch self {
        case .earth:
            SurfaceMap(name: "earth", centreLongitude: 0, isPlanetographic: true, description: """
                NASA Blue Marble, from satellite pictures of August 2004. Clouds are not shown, and the snow does not change with the season. \
                The blue haze is a simple approximation of the air.
                """)
        case .moon:
            SurfaceMap(name: "moon", centreLongitude: 0, isPlanetographic: false, description: """
                Pictures by NASA’s Lunar Reconnaissance Orbiter. Mountains and craters cast no shadows here.
                """)
        case .mars:
            SurfaceMap(name: "mars", centreLongitude: 0, isPlanetographic: false, description: """
                Pictures by NASA’s Viking orbiters, assembled by USGS and NASA Ames. The colours are approximate, and dust and ice have changed since.
                """)
        case .jupiter:
            SurfaceMap(name: "jupiter", centreLongitude: 180, isPlanetographic: true, isRelative: true, description: """
                Pictures by the Hubble Space Telescope, 11 and 12 December 2025 (OPAL). The clouds have moved since then, and so has the \
                Great Red Spot. The plain areas at the poles were not seen. The mean colour is measured; differences are a little exaggerated.
                """)
        case .saturn:
            SurfaceMap(name: "saturn", centreLongitude: 180, isPlanetographic: true, isRelative: true, description: """
                Bright and dark bands from pictures by the Hubble Space Telescope, 14 and 15 September 2026 (OPAL), in the planet’s measured \
                mean colour. The rings hid a strip at the equator, and the north pole was not seen; both are filled in smoothly. \
                Rings: a scan in natural colour by NASA’s Cassini, 26 November 2008. How much light they let through is one typical value for each ring.
                """)
        case .uranus:
            SurfaceMap(name: "uranus", centreLongitude: 180, isPlanetographic: true, isRelative: true, description: """
                How brightness changes with latitude, from pictures by the Hubble Space Telescope, 23 and 24 October 2025 (OPAL), in the planet’s \
                measured mean colour. The south was not seen and is left plain.
                """)
        case .neptune:
            SurfaceMap(name: "neptune", centreLongitude: 180, isPlanetographic: true, isRelative: true, description: """
                Bright and dark clouds from pictures by the Hubble Space Telescope, 31 August and 1 September 2026 (OPAL), in the planet’s \
                measured mean colour. They change within days. The far north was not seen and is left plain.
                """)
        case .pluto:
            SurfaceMap(name: "pluto", centreLongitude: 180, isPlanetographic: false, description: """
                Pictures by NASA’s New Horizons, July 2015. The flat grey area in the south has never been photographed. \
                The blurred side was seen only from a distance. The colours are approximate.
                """)
        default: nil
        }
    }
}
