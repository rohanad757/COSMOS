import CosmosAstronomy
import CosmosRendering

extension SolarSystemBody {
    /// Approximate overall colours, chosen by eye so that they can be told apart. For orbits and for the sky map's dots.
    var displayColour: SIMD3<Float> {
        switch self {
        case .sun: SIMD3(1, 0.93, 0.78)
        case .moon: SIMD3(0.88, 0.86, 0.82)
        case .mercury: SIMD3(0.75, 0.70, 0.64)
        case .venus: SIMD3(1, 0.95, 0.80)
        case .earth: SIMD3(0.42, 0.60, 0.92)
        case .mars: SIMD3(1, 0.45, 0.22)
        case .jupiter: SIMD3(0.95, 0.82, 0.65)
        case .saturn: SIMD3(0.95, 0.83, 0.55)
        case .uranus: SIMD3(0.60, 0.88, 0.92)
        case .neptune: SIMD3(0.50, 0.72, 0.98)
        case .pluto: SIMD3(0.80, 0.70, 0.58)
        }
    }

    /// The colour from measurements, as linear RGB with the largest component at 1: sunlight, reflected in three wide bands.
    /// Three bands are not a full spectrum, so this is close to what an eye would see but not exact.
    var measuredColour: SIMD3<Float> {
        guard let albedo = geometricAlbedo else { return Self.sunlight }
        // The bands compare with sunlight, so a grey body would have the colour of the Sun, which looks white in space.
        let colour = SIMD3(Float(albedo.red), Float(albedo.visual), Float(albedo.blue))
        return colour / colour.max()
    }

    /// The Sun's surface at 5,772 K. In space it is white; it looks yellow only through air.
    static let sunlight = StarColour.linearRGB(temperature: 5_772)
}
