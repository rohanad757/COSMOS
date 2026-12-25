/// The main navigation destinations, in sidebar order.
public enum AppSection: String, CaseIterable, Identifiable, Sendable, Codable {
    case overview, liveUniverse, cosmicJourney, cosmicScience, spaceMissions, celestialEvents, observatory, settings

    public var id: Self { self }

    public var title: String {
        switch self {
        case .overview: "Overview"
        case .liveUniverse: "Live Universe"
        case .cosmicJourney: "Cosmic Journey"
        case .cosmicScience: "Cosmic Science"
        case .spaceMissions: "Space Missions"
        case .celestialEvents: "Celestial Events"
        case .observatory: "My Observatory"
        case .settings: "Settings"
        }
    }

    public var symbolName: String {
        switch self {
        case .overview: "square.grid.2x2"
        case .liveUniverse: "sparkles"
        case .cosmicJourney: "location.north.line"
        case .cosmicScience: "atom"
        case .spaceMissions: "antenna.radiowaves.left.and.right"
        case .celestialEvents: "calendar"
        case .observatory: "books.vertical"
        case .settings: "gearshape"
        }
    }

    public var summary: String {
        switch self {
        case .overview: "Where COSMOS stands and what is ready to use."
        case .liveUniverse: "The real sky above your location, calculated for any moment."
        case .cosmicJourney: "The solar system in 3D, at true sizes and distances, with a spaceship that reaches the nearest star and Andromeda."
        case .cosmicScience: "Interactive explanations of black holes, stars, galaxies and the expanding universe."
        case .spaceMissions: "Satellites above you, spacecraft across the solar system, and the next launches."
        case .celestialEvents: "Eclipses, meteor showers, conjunctions and Moon phases for your location."
        case .observatory: "Your saved objects, observing notes and photographs."
        case .settings: "Preferences, security and system checks."
        }
    }

    /// The development phase that delivers this section, or nil if it already works.
    public var plannedPhase: DevelopmentPhase? {
        switch self {
        case .overview, .liveUniverse, .cosmicJourney, .cosmicScience, .spaceMissions, .settings: nil
        case .celestialEvents: .missionsAndEvents
        case .observatory: .observatoryAndAssistant
        }
    }

    public var isAvailable: Bool { plannedPhase == nil }
}

public enum DevelopmentPhase: Int, CaseIterable, Identifiable, Comparable, Sendable {
    case foundation = 1, astronomyEngine, liveUniverse, solarSystem, cosmicJourney
    case deepSpace, missionsAndEvents, observatoryAndAssistant, release

    public enum Status: Sendable { case done, inProgress, planned }

    /// Deep space still misses six science topics, and missions and events misses the events.
    public var status: Status {
        switch self {
        case .foundation, .astronomyEngine, .liveUniverse, .solarSystem, .cosmicJourney: .done
        case .deepSpace, .missionsAndEvents: .inProgress
        case .observatoryAndAssistant, .release: .planned
        }
    }

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .foundation: "Foundation"
        case .astronomyEngine: "Astronomy engine"
        case .liveUniverse: "Live Universe"
        case .solarSystem: "3D Solar System"
        case .cosmicJourney: "Cosmic Journey"
        case .deepSpace: "Deep space and science library"
        case .missionsAndEvents: "Missions and events"
        case .observatoryAndAssistant: "Observatory and assistant"
        case .release: "Testing and release"
        }
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}
