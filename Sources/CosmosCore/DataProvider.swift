import Foundation

/// An external source COSMOS is designed to use, with the terms that bind it. Details: docs/DATA_SOURCES.md.
public struct DataProvider: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let purpose: String
    public let classification: DataClassification
    public let terms: String
    /// The only host contacted for this provider, or nil when its data ships with the app.
    public let host: String?
    /// The shortest allowed gap between requests for the same data.
    public let minimumRefreshInterval: TimeInterval?
    public let sections: Set<AppSection>
    /// Whether this build already uses the source.
    public var isInUse = false
}

public extension DataProvider {
    static let all: [DataProvider] = [
        DataProvider(id: "de440s", name: "JPL DE440s", purpose: "Sun, Moon and planet positions",
                     classification: .calculatedPosition, terms: "NASA/JPL NAIF; unmodified copies may be shared",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.overview, .liveUniverse, .cosmicJourney, .celestialEvents], isInUse: true),
        DataProvider(id: "iers-finals", name: "IERS finals2000A", purpose: "Earth’s measured and predicted rotation",
                     classification: .directObservation, terms: "US Naval Observatory; distribution unlimited",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.overview, .liveUniverse, .cosmicJourney], isInUse: true),
        DataProvider(id: "iau-rotation", name: "IAU cartographic report, 2015", purpose: "Size, tilt and rotation of the Sun, planets and Moon",
                     classification: .calculatedPosition, terms: "IAU working group, as published by NASA/JPL NAIF",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.cosmicJourney], isInUse: true),
        DataProvider(id: "nssdc-rings", name: "NASA Saturnian Rings Fact Sheet", purpose: "Edges and typical density of Saturn’s rings",
                     classification: .scientificReconstruction, terms: "NASA/NSSDCA; public domain",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.cosmicJourney], isInUse: true),
        DataProvider(id: "nasa-maps", name: "NASA surface maps", purpose: "Pictures of Earth, the Moon and Pluto; scan of Saturn’s rings",
                     classification: .directObservation,
                     terms: "NASA; Goddard Scientific Visualization Studio; NASA/JPL/Space Science Institute; NASA/JHUAPL/SwRI. Free to use with credit",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.cosmicJourney], isInUse: true),
        DataProvider(id: "hubble-opal", name: "Hubble OPAL", purpose: "Clouds of Jupiter, Saturn, Uranus and Neptune",
                     classification: .directObservation,
                     terms: "NASA/ESA Hubble, OPAL programme (PI: Simon, GO13937), STScI, doi 10.17909/T9G593; CC BY 4.0, changed",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.cosmicJourney], isInUse: true),
        DataProvider(id: "nasa-star-map", name: "NASA Deep Star Maps 2020", purpose: "Light of the Milky Way",
                     classification: .catalogueMeasurement,
                     terms: "NASA/Goddard Scientific Visualization Studio; Gaia DR2: ESA/Gaia/DPAC. Free to use with credit",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.cosmicJourney], isInUse: true),
        DataProvider(id: "usgs-mars", name: "USGS Viking map of Mars", purpose: "Pictures of Mars",
                     classification: .directObservation, terms: "USGS Astrogeology, NASA Ames; public domain",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.cosmicJourney], isInUse: true),
        DataProvider(id: "hipparcos", name: "Hipparcos", purpose: "Star positions, motions, distances and brightness",
                     classification: .catalogueMeasurement, terms: "ESA; CC BY-NC 3.0 IGO (non-commercial)",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.overview, .liveUniverse, .cosmicJourney, .cosmicScience], isInUse: true),
        DataProvider(id: "stellarium", name: "Stellarium, Modern (IAU)", purpose: "Constellation lines, borders and names; star names",
                     classification: .catalogueMeasurement, terms: "Stellarium’s team; CC BY-SA 4.0. Borders and names are set by the IAU",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.overview, .liveUniverse], isInUse: true),
        DataProvider(id: "gaia-dr3", name: "Gaia DR3", purpose: "Position, distance and motion of Proxima Centauri",
                     classification: .catalogueMeasurement, terms: "ESA/Gaia/DPAC; CC BY-NC 3.0 IGO (non-commercial)",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.cosmicJourney], isInUse: true),
        DataProvider(id: "galaxy-measurements", name: "Published galaxy measurements", purpose: "Shapes of the Milky Way and Andromeda; the black hole Sagittarius A*",
                     classification: .scientificReconstruction,
                     terms: "Numbers from Reid et al. 2019, GRAVITY 2022, Li et al. 2021 and others; all listed in docs/DATA_SOURCES.md",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.cosmicJourney], isInUse: true),
        DataProvider(id: "science-papers", name: "Published research", purpose: "Measurements and formulas in Cosmic Science",
                     classification: .catalogueMeasurement, terms: "Single numbers from scientific papers; each page links to its papers",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.cosmicScience], isInUse: true),
        DataProvider(id: "openngc", name: "OpenNGC", purpose: "Galaxies, nebulae and star clusters",
                     classification: .catalogueMeasurement, terms: "Mattia Verga and contributors; CC BY-SA 4.0",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.liveUniverse], isInUse: true),
        DataProvider(id: "harris", name: "Harris 1996 (2010 edition)", purpose: "Distance and brightness of globular clusters",
                     classification: .catalogueMeasurement, terms: "W. E. Harris, McMaster University; free of charge, naming the source",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.liveUniverse], isInUse: true),
        DataProvider(id: "eso-pictures", name: "ESO", purpose: "Telescope pictures of galaxies, nebulae, clusters and black holes",
                     classification: .directObservation, terms: "European Southern Observatory; CC BY 4.0. The full credit is shown with each picture",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.liveUniverse, .cosmicScience], isInUse: true),
        DataProvider(id: "esa-webb-pictures", name: "ESA/Webb", purpose: "Picture of an Einstein ring",
                     classification: .directObservation, terms: "ESA/Webb, NASA and CSA; CC BY 4.0. The full credit is shown with the picture",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.cosmicScience], isInUse: true),
        DataProvider(id: "esa-hubble-pictures", name: "ESA/Hubble", purpose: "Pictures from the Hubble Space Telescope",
                     classification: .directObservation, terms: "ESA/Hubble and NASA; CC BY 4.0. The full credit is shown with each picture",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.liveUniverse], isInUse: true),
        DataProvider(id: "noirlab-pictures", name: "NOIRLab", purpose: "Pictures from telescopes on Kitt Peak",
                     classification: .directObservation, terms: "NOIRLab/NSF/AURA; CC BY 4.0. The full credit is shown with each picture",
                     host: nil, minimumRefreshInterval: nil,
                     sections: [.liveUniverse], isInUse: true),
        DataProvider(id: "celestrak", name: "CelesTrak", purpose: "Satellite orbital elements",
                     classification: .predictedTrajectory, terms: "Usage policy: at most one request every 2 hours",
                     host: "celestrak.org", minimumRefreshInterval: 7_200,
                     sections: [.spaceMissions]),
        DataProvider(id: "launch-library", name: "Launch Library 2", purpose: "Launch schedule",
                     classification: .predictedTrajectory, terms: "Free tier: 15 requests per hour",
                     host: "ll.thespacedevs.com", minimumRefreshInterval: 900,
                     sections: [.spaceMissions]),
        DataProvider(id: "open-meteo", name: "Open-Meteo", purpose: "Cloud cover and observing weather",
                     classification: .predictedTrajectory, terms: "CC BY 4.0; free for non-commercial use",
                     host: "api.open-meteo.com", minimumRefreshInterval: 900,
                     sections: [.celestialEvents]),
    ]

    static func providers(for section: AppSection) -> [DataProvider] {
        all.filter { $0.sections.contains(section) }
    }
}
