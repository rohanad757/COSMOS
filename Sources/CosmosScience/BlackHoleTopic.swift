import Foundation

/// A real black hole with its published mass and distance.
public struct KnownBlackHole: Identifiable, Hashable, Sendable {
    public let name: String
    /// In Suns.
    public let mass: Double
    /// In parsecs.
    public let distance: Double
    public let massText: String
    public let reference: Reference

    public var id: String { name }
    public var hole: BlackHole { BlackHole(mass: mass) }

    public static let sagittariusA = KnownBlackHole(name: "Sagittarius A*", mass: 4.30e6, distance: 8_277, massText: "4.30 million Suns", reference: .gravity2022)
    public static let m87 = KnownBlackHole(name: "M87*", mass: 6.5e9, distance: 16.8e6, massText: "6.5 ± 0.7 billion Suns", reference: .eht2019mass)
    public static let gaiaBH3 = KnownBlackHole(name: "Gaia BH3", mass: 32.70, distance: 590, massText: "32.70 ± 0.82 Suns", reference: .gaiaBH3)
    public static let cygnusX1 = KnownBlackHole(name: "Cygnus X-1", mass: 21.2, distance: 2_220, massText: "21.2 ± 2.2 Suns", reference: .cygnusX1)
    public static let gaiaBH1 = KnownBlackHole(name: "Gaia BH1", mass: 9.62, distance: 480, massText: "9.62 ± 0.18 Suns", reference: .gaiaBH1)
    public static let all = [sagittariusA, m87, gaiaBH3, cygnusX1, gaiaBH1]
}

extension Reference {
    static let eht2019 = arXiv("1906.11238", "Event Horizon Telescope Collaboration", 2019, "First M87 Event Horizon Telescope Results. I. The Shadow of the Supermassive Black Hole")
    static let eht2019mass = arXiv("1906.11243", "Event Horizon Telescope Collaboration", 2019, "First M87 Event Horizon Telescope Results. VI. The Shadow and Mass of the Central Black Hole")
    static let ehtSagittarius = arXiv("2311.08680", "Event Horizon Telescope Collaboration", 2022, "First Sagittarius A* Event Horizon Telescope Results. I. The Shadow of the Supermassive Black Hole in the Center of the Milky Way")
    static let gravity2018 = arXiv("1807.09409", "GRAVITY Collaboration", 2018, "Detection of the gravitational redshift in the orbit of the star S2 near the Galactic centre massive black hole")
    static let gravity2020 = arXiv("2004.07187", "GRAVITY Collaboration", 2020, "Detection of the Schwarzschild precession in the orbit of the star S2 near the Galactic centre massive black hole")
    static let gravity2022 = arXiv("2112.07478", "GRAVITY Collaboration", 2022, "The mass distribution in the Galactic Centre from interferometric astrometry of multiple stellar orbits")
    static let ligo2016 = arXiv("1602.03837", "LIGO and Virgo Collaborations", 2016, "Observation of Gravitational Waves from a Binary Black Hole Merger")
    static let gaiaBH1 = arXiv("2209.06833", "El-Badry et al.", 2022, "A Sun-like star orbiting a black hole")
    static let gaiaBH3 = arXiv("2404.10486", "Gaia Collaboration, Panuzzo et al.", 2024, "Discovery of a dormant 33 solar-mass black hole in pre-release Gaia astrometry")
    static let cygnusX1 = arXiv("2102.09091", "Miller-Jones et al.", 2021, "Cygnus X-1 contains a 21-solar mass black hole – implications for massive star winds")
    static let penrose1965 = doi("10.1103/physrevlett.14.57", "Penrose", 1965, "Gravitational Collapse and Space-Time Singularities")
    static let synge1966 = doi("10.1093/mnras/131.3.463", "Synge", 1966, "The Escape of Photons from Gravitationally Intense Stars")
    static let pageThorne1974 = doi("10.1086/152990", "Page and Thorne", 1974, "Disk-Accretion onto a Black Hole. Time-Averaged Structure of Accretion Disk")
    static let luminet1979 = Reference(id: "https://ui.adsabs.harvard.edu/abs/1979A%26A....75..228L", authors: "Luminet", year: 1979, title: "Image of a spherical black hole with thin accretion disk")
}

extension TopicContent {
    static let blackHoles: TopicContent = {
        func number(_ value: Double, _ digits: Int = 0) -> String { value.formatted(.number.precision(.fractionLength(digits))) }
        let sizes = KnownBlackHole.all.map { known in
            let radius = known.hole.horizonRadius / 1_000
            return Measurement(name: "\(known.name), horizon radius without spin", value: radius > 1e9 ? "\(number(radius / 149_597_870.7)) AU" : radius > 1e6 ? "\(number(radius / 1e6, 1)) million km" : "\(number(radius)) km",
                               kind: .calculated, references: [known.reference])
        }
        return TopicContent(
            explanation: [
                Passage(title: "What a black hole is", text: "A black hole is a region where gravity is so strong that nothing gets out again, not even light. Its border is called the event horizon. The horizon is not a surface: someone falling through it would meet nothing solid there. Its size depends on the mass. A black hole of one solar mass that does not spin has a horizon radius of about 3 km, and twice the mass makes it twice as large."),
                Passage(title: "How they form", text: "When a very heavy star has used up its fuel, its core can collapse, and no known force stops it. This makes black holes of a few to some tens of solar masses. The centres of large galaxies hold black holes of millions to billions of solar masses. How those grew so large so early is still being researched."),
                Passage(title: "Why there is a dark disc", text: "Light that passes too close is caught, so the black hole looks like a dark disc in front of whatever glows behind it. The disc is about 2.6 times as wide as the horizon, because light is caught well outside it. At 1.5 times the horizon radius light can even circle the hole, which makes the thin bright ring at the edge.", references: [.synge1966]),
                Passage(title: "Why the disc of gas looks bent", text: "Gas that falls towards a black hole often forms a flat, hot disc. In the simulation its far side seems to stand up behind the hole. It does not: light from there is bent over the top and under the bottom towards you. One side is brighter because its gas moves towards you at a large part of the speed of light.", references: [.luminet1979]),
                Passage(title: "What is not known", text: "General relativity says that everything inside ends in a singularity, where the theory itself stops working. What really happens there needs a theory of quantum gravity, which does not exist yet. Hawking’s prediction that black holes slowly evaporate has never been observed.", references: [.penrose1965]),
            ],
            pictures: [
                SciencePicture(id: "eso1907a", title: "The black hole in the galaxy M87",
                               text: "Observed in 2017 and published in 2019: the first picture of a black hole. The dark middle is its shadow. The ring is glowing gas whose light was bent around it.",
                               making: "Calculated from radio waves 1.3 mm long, recorded by eight telescopes around the world. The colours stand for brightness. It looks blurred because these are the finest details the telescopes could resolve.",
                               description: "A blurred orange ring, brighter at the bottom, around a dark centre.",
                               credit: "EHT Collaboration", change: "Made smaller for COSMOS", page: URL(string: "https://www.eso.org/public/images/eso1907a/")!, shape: 4_000.0 / 2_330),
                SciencePicture(id: "eso2208-eht-mwa", title: "Sagittarius A*, in the centre of the Milky Way",
                               text: "Also observed in 2017, and published in 2022. This black hole is about 1,500 times lighter than the one in M87 but much closer, so both look about equally large from Earth.",
                               making: "The average of many pictures that were calculated from the same radio waves. The ring is certain, but where its bright spots lie is not. The colours stand for brightness.",
                               description: "A blurred orange ring with three brighter spots around a dark centre.",
                               credit: "EHT Collaboration", change: "Made smaller for COSMOS", page: URL(string: "https://www.eso.org/public/images/eso2208-eht-mwa/")!, shape: 1),
            ],
            simulationLimits: "The black hole does not spin, though real ones do, which shifts and squashes the dark disc somewhat. You hover at a fixed place. The gas is a perfectly flat, thin disc; its extent, temperature and brightness are chosen so that you can see it, but its bending, colour shift and brightening are calculated. The stars behind are the real ones seen from Earth.",
            observations: [
                Passage(title: "Two pictures of the dark disc", text: "In 2019 the Event Horizon Telescope, radio telescopes around the world working as one, showed a bright ring 42 ± 3 millionths of an arcsecond across around the black hole in the galaxy M87. In 2022 it did the same for Sagittarius A* in the centre of the Milky Way, with a ring of 51.8 ± 2.3. Both have the size that relativity predicts for their masses.", references: [.eht2019, .ehtSagittarius]),
                Passage(title: "A star that dives past", text: "The star S2 circles Sagittarius A* every 16 years. In May 2018 it passed at 120 times the distance from Earth to the Sun, at 7,650 km/s. Its light was reddened by the black hole’s gravity, and its orbit turned a little, 12 arcminutes per round, both as relativity predicts.", references: [.gravity2018, .gravity2020]),
                Passage(title: "Two black holes merging", text: "On 14 September 2015 the LIGO detectors recorded gravitational waves from black holes of about 36 and 29 solar masses that became one of 62. About three solar masses were turned into gravitational waves.", references: [.ligo2016]),
                Passage(title: "Quiet black holes nearby", text: "Most black holes do not glow at all. Gaia found several by the wobble of a star that circles something heavy and unseen. Gaia BH1, about 1,570 light-years away, has a Sun-like star that goes around it every 185.6 days.", references: [.gaiaBH1, .gaiaBH3]),
            ],
            measurements: KnownBlackHole.all.map { Measurement(name: "\($0.name), mass", value: $0.massText, kind: .measured, references: [$0.reference]) } + sizes + [
                Measurement(name: "M87*, ring seen from Earth", value: "42 ± 3 millionths of an arcsecond", kind: .measured, references: [.eht2019]),
                Measurement(name: "M87*, dark disc without spin", value: "\(number(KnownBlackHole.m87.hole.shadowDiameter(from: KnownBlackHole.m87.distance), 1)) millionths of an arcsecond", kind: .calculated, references: [.eht2019mass, .synge1966]),
                Measurement(name: "Sagittarius A*, ring seen from Earth", value: "51.8 ± 2.3 millionths of an arcsecond", kind: .measured, references: [.ehtSagittarius]),
                Measurement(name: "Sagittarius A*, dark disc without spin", value: "\(number(KnownBlackHole.sagittariusA.hole.shadowDiameter(from: KnownBlackHole.sagittariusA.distance), 1)) millionths of an arcsecond", kind: .calculated, references: [.gravity2022, .synge1966]),
            ],
            methods: [.synge1966, .pageThorne1974, .luminet1979])
    }()
}
