/// What the sky map and the 3D solar system show besides the stars and planets themselves. Saved as a number, so never renumber the options.
public struct SkyOptions: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    public static let ground = SkyOptions(rawValue: 1 << 0)
    public static let cardinalPoints = SkyOptions(rawValue: 1 << 1)
    public static let planetLabels = SkyOptions(rawValue: 1 << 2)
    public static let starNames = SkyOptions(rawValue: 1 << 3)
    public static let equatorialGrid = SkyOptions(rawValue: 1 << 4)
    public static let horizontalGrid = SkyOptions(rawValue: 1 << 5)
    public static let frameRate = SkyOptions(rawValue: 1 << 6)
    public static let constellationLines = SkyOptions(rawValue: 1 << 7)
    public static let constellationNames = SkyOptions(rawValue: 1 << 8)
    public static let constellationBorders = SkyOptions(rawValue: 1 << 9)
    public static let deepSky = SkyOptions(rawValue: 1 << 10)
    /// In the 3D solar system.
    public static let orbits = SkyOptions(rawValue: 1 << 11)
    /// Latitude and longitude on planets in the 3D solar system.
    public static let surfaceGrid = SkyOptions(rawValue: 1 << 12)
    // 1 << 13 was for single telescope pictures, which the survey has replaced.

    /// Stars fainter than an eye can see, in the 3D solar system.
    public static let longExposure = SkyOptions(rawValue: 1 << 14)

    /// The glow of the Milky Way.
    public static let milkyWay = SkyOptions(rawValue: 1 << 15)

    /// Daylight, twilight and moonlight in the air.
    public static let atmosphere = SkyOptions(rawValue: 1 << 16)
    /// Drawings of all constellations. That of a selected one shows without it.
    public static let artwork = SkyOptions(rawValue: 1 << 17)
    public static let twinkling = SkyOptions(rawValue: 1 << 18)
    /// Everything in red, to keep eyes adapted to the dark.
    public static let redLight = SkyOptions(rawValue: 1 << 19)

    /// The real sky with its nebulae and galaxies, from the Digitized Sky Survey.
    public static let skySurvey = SkyOptions(rawValue: 1 << 20)

    /// Space stations and bright satellites in the sky map.
    public static let satellites = SkyOptions(rawValue: 1 << 21)

    /// Every option this version has. Saved with the settings, so that a later version can tell "switched off" from "did not exist".
    public static let all = SkyOptions(rawValue: (1 << 22) - 1)

    public static let standard: SkyOptions = [.ground, .cardinalPoints, .planetLabels, .starNames, .constellationLines, .constellationNames,
                                            .deepSky, .orbits, .skySurvey, .longExposure, .milkyWay, .atmosphere, .twinkling, .satellites]
}
