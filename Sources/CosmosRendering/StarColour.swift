import Foundation

/// The colour a star's light would have, from its measured B - V.
public enum StarColour {
    /// Kelvin. Ballesteros (2012), Europhysics Letters 97, 34008.
    public static func temperature(colourIndex: Double) -> Double {
        4_600 * (1 / (0.92 * colourIndex + 1.7) + 1 / (0.92 * colourIndex + 0.62))
    }

    /// Linear RGB with the largest component at 1. White when the colour is unknown.
    ///
    /// The temperature-to-colour step is a fit to black-body colours by Tanner Helland. Real stars are not perfect black bodies.
    public static func linearRGB(colourIndex: Double?) -> SIMD3<Float> {
        guard let colourIndex else { return SIMD3(1, 1, 1) }
        return linearRGB(temperature: temperature(colourIndex: min(2.5, max(-0.4, colourIndex))))
    }

    /// The colour of a body glowing at a temperature in kelvin, with the largest component at 1.
    public static func linearRGB(temperature: Double) -> SIMD3<Float> {
        let t = min(400, max(10, temperature / 100))
        let red = t <= 66 ? 255 : 329.698727446 * pow(t - 60, -0.1332047592)
        let green = t <= 66 ? 99.4708025861 * log(t) - 161.1195681661 : 288.1221695283 * pow(t - 60, -0.0755148492)
        let blue = t >= 66 ? 255 : t <= 19 ? 0 : 138.5177312231 * log(t - 10) - 305.0447927307
        let linear = SIMD3(red, green, blue).map { pow(min(255, max(0, $0)) / 255, 2.2) }
        return SIMD3<Float>(linear / linear.max())
    }
}

private extension SIMD3<Double> {
    func map(_ transform: (Double) -> Double) -> Self { SIMD3(transform(x), transform(y), transform(z)) }
}
