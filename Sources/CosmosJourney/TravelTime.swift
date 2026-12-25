/// Speeds in kilometres per second, and how long distances take at them.
public enum TravelTime {
    public static let lightSpeed = 299_792.458

    /// How fast a scientific flight can go. Always slower than light.
    public struct Speed: Hashable, Sendable {
        public let title: String
        public let kilometresPerSecond: Double
    }

    public static let speeds = [
        Speed(title: "Fastest Spacecraft (192 km/s)", kilometresPerSecond: 192),
        Speed(title: "1% of Light Speed", kilometresPerSecond: 0.01 * lightSpeed),
        Speed(title: "10% of Light Speed", kilometresPerSecond: 0.1 * lightSpeed),
        Speed(title: "50% of Light Speed", kilometresPerSecond: 0.5 * lightSpeed),
        Speed(title: "99% of Light Speed", kilometresPerSecond: 0.99 * lightSpeed),
    ]

    /// Real things to compare with.
    public static let references = [
        Speed(title: "Light", kilometresPerSecond: lightSpeed),
        Speed(title: "Parker Solar Probe’s record", kilometresPerSecond: 192),
        Speed(title: "Voyager 1", kilometresPerSecond: 17),
    ]

    /// Seconds that pass on board while `seconds` pass outside, from special relativity.
    public static func onBoard(_ seconds: Double, at speed: Double) -> Double {
        let share = speed / lightSpeed
        return seconds * max(0, 1 - share * share).squareRoot()
    }
}
