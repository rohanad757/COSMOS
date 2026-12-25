import CosmosAstronomy

extension SolarSystemBody {
    /// Approximate overall colours, chosen by eye. They are not measurements.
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
}
