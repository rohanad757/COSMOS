/// What stands on the horizon of the sky map. None of them is the user's real surroundings.
public enum Landscape: String, CaseIterable, Sendable {
    case hilltop, desert, plain

    public var title: String {
        switch self {
        case .hilltop: "Rocky Hilltop"
        case .desert: "Desert Valley"
        case .plain: "Plain Ground"
        }
    }

    /// Where the photo was taken.
    public var place: String? {
        switch self {
        case .hilltop: "Syferfontein, South Africa"
        case .desert: "Goegap, South Africa"
        case .plain: nil
        }
    }
}
