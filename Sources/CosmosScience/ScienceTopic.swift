import Foundation

/// The subjects of Cosmic Science, in reading order.
public enum ScienceTopic: String, CaseIterable, Identifiable, Sendable {
    case blackHoles, gravitationalLensing, neutronStars, pulsars, supernovae, stellarEvolution, exoplanets, galaxyFormation, darkMatter, expansion

    public var id: Self { self }

    public var title: String {
        switch self {
        case .blackHoles: "Black Holes"
        case .gravitationalLensing: "Gravitational Lensing"
        case .neutronStars: "Neutron Stars"
        case .pulsars: "Pulsars"
        case .supernovae: "Supernovae"
        case .stellarEvolution: "Stellar Evolution"
        case .exoplanets: "Exoplanets"
        case .galaxyFormation: "Galaxy Formation"
        case .darkMatter: "Dark Matter"
        case .expansion: "Expansion of the Universe"
        }
    }

    public var summary: String {
        switch self {
        case .blackHoles: "Places that light can enter but never leave."
        case .gravitationalLensing: "How mass bends light, and what that reveals."
        case .neutronStars: "What is left when a heavy star collapses."
        case .pulsars: "Spinning neutron stars that sweep us with radio waves."
        case .supernovae: "Stars that end in an explosion."
        case .stellarEvolution: "How stars are born, shine and die."
        case .exoplanets: "Planets of other stars."
        case .galaxyFormation: "How galaxies came to be."
        case .darkMatter: "Mass that is known only from its gravity."
        case .expansion: "Why distant galaxies move apart."
        }
    }

    public var symbolName: String {
        switch self {
        case .blackHoles: "circle.circle.fill"
        case .gravitationalLensing: "circle.dashed"
        case .neutronStars: "smallcircle.filled.circle"
        case .pulsars: "dot.radiowaves.left.and.right"
        case .supernovae: "burst"
        case .stellarEvolution: "sun.max"
        case .exoplanets: "globe"
        case .galaxyFormation: "hurricane"
        case .darkMatter: "circle.dotted"
        case .expansion: "arrow.up.left.and.arrow.down.right"
        }
    }

    /// Nil while the topic is not written yet.
    public var content: TopicContent? {
        switch self {
        case .blackHoles: .blackHoles
        case .gravitationalLensing: .gravitationalLensing
        case .neutronStars: .neutronStars
        case .pulsars: .pulsars
        default: nil
        }
    }
}

/// Everything on a topic's page apart from its simulation.
public struct TopicContent: Sendable {
    public struct Passage: Identifiable, Sendable {
        public let title, text: String
        public var references: [Reference] = []
        public var id: String { title }
    }

    public struct Measurement: Identifiable, Sendable {
        public let name, value: String
        public let kind: Kind
        public let references: [Reference]
        public var id: String { name }

        public enum Kind: String, Sendable { case measured = "Measured", calculated = "Calculated by COSMOS" }
    }

    public let explanation: [Passage]
    public let pictures: [SciencePicture]
    /// What the simulation leaves out or simplifies.
    public let simulationLimits: String
    public let observations: [Passage]
    public let measurements: [Measurement]
    /// Works behind the simulation's formulas.
    public let methods: [Reference]

    /// Everything cited, each once, in order of appearance.
    public var references: [Reference] {
        var seen = Set<String>()
        return (explanation.flatMap(\.references) + observations.flatMap(\.references) + measurements.flatMap(\.references) + methods)
            .filter { seen.insert($0.id).inserted }
    }
}

/// A real picture from a telescope, in Resources/Science. CC BY 4.0 requires the credit, the link and the note of changes.
public struct SciencePicture: Identifiable, Sendable {
    /// Also the file's name.
    public let id: String
    public let title, text: String
    /// What the picture was made from and what its colours mean.
    public let making: String
    /// For people who cannot see it.
    public let description: String
    public let credit: String
    /// What was done to the original.
    public let change: String
    public let page: URL
    /// Width divided by height.
    public let shape: Double

    public static let licence = URL(string: "https://creativecommons.org/licenses/by/4.0/")!
}

public struct Reference: Identifiable, Hashable, Sendable {
    /// Its address.
    public let id: String
    public let authors: String
    public let year: Int
    public let title: String

    /// "GRAVITY Collaboration 2022".
    public var short: String { "\(authors) \(String(year))" }
    public var link: URL { URL(string: id)! }

    static func arXiv(_ number: String, _ authors: String, _ year: Int, _ title: String) -> Reference {
        Reference(id: "https://arxiv.org/abs/\(number)", authors: authors, year: year, title: title)
    }
    static func doi(_ number: String, _ authors: String, _ year: Int, _ title: String) -> Reference {
        Reference(id: "https://doi.org/\(number)", authors: authors, year: year, title: title)
    }
}
