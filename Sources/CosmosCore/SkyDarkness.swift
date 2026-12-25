/// How much artificial light brightens the night sky. Nobody can calculate this from a position alone, so the user chooses it.
public enum SkyDarkness: String, Codable, CaseIterable, Sendable {
    case pristine, countryside, suburb, city

    public var title: String {
        switch self {
        case .pristine: "Remote Dark Site"
        case .countryside: "Countryside"
        case .suburb: "Suburb"
        case .city: "City"
        }
    }

    /// Typical brightness of the sky overhead on a moonless night, in magnitudes per square arcsecond. 22 is a sky without any artificial light.
    public var zenithBrightness: Double {
        switch self {
        case .pristine: 21.9
        case .countryside: 21.3
        case .suburb: 19.6
        case .city: 18.0
        }
    }
}
