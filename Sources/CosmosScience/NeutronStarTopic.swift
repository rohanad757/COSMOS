import Foundation

/// A real neutron star whose mass and radius were both measured.
public struct KnownNeutronStar: Identifiable, Sendable {
    public let name, shortName: String
    public let star: NeutronStar
    public let massText, radiusText: String
    public let reference: Reference

    public var id: String { name }

    public static let j0740 = KnownNeutronStar(name: "PSR J0740+6620", shortName: "J0740+6620", star: NeutronStar(mass: 2.073, radius: 12.49),
                                               massText: "2.073 ± 0.069 Suns", radiusText: "12.5 km (11.6–13.8)", reference: .salmi2024)
    public static let j0437 = KnownNeutronStar(name: "PSR J0437−4715", shortName: "J0437−4715", star: NeutronStar(mass: 1.418, radius: 11.36),
                                               massText: "1.418 ± 0.037 Suns", radiusText: "11.4 km (10.7–12.3)", reference: .choudhury2024)
    public static let j0030 = KnownNeutronStar(name: "PSR J0030+0451", shortName: "J0030+0451", star: NeutronStar(mass: 1.44, radius: 13.02),
                                               massText: "1.44 Suns (1.30–1.59)", radiusText: "13.0 km (12.0–14.3)", reference: .miller2019)
    public static let measured = [j0740, j0437, j0030]
}

extension Reference {
    static let baadeZwicky1934 = doi("10.1073/pnas.20.5.259", "Baade and Zwicky", 1934, "Cosmic Rays from Super-Novae")
    static let lattimerPrakash2004 = arXiv("astro-ph/0405262", "Lattimer and Prakash", 2004, "The Physics of Neutron Stars")
    static let beloborodov2002 = arXiv("astro-ph/0201117", "Beloborodov", 2002, "Gravitational Bending of Light Near Compact Objects")
    static let fonseca2021 = arXiv("2104.00880", "Fonseca et al.", 2021, "Refined Mass and Geometric Measurements of the High-Mass PSR J0740+6620")
    static let salmi2024 = arXiv("2406.14466", "Salmi et al.", 2024, "The Radius of the High-mass Pulsar PSR J0740+6620 with 3.6 yr of NICER Data")
    static let choudhury2024 = arXiv("2407.06789", "Choudhury et al.", 2024, "A NICER View of the Nearest and Brightest Millisecond Pulsar: PSR J0437–4715")
    static let miller2019 = arXiv("1912.05705", "Miller et al.", 2019, "PSR J0030+0451 Mass and Radius from NICER Data and Implications for the Properties of Neutron Star Matter")
    static let romani2022 = arXiv("2207.05124", "Romani et al.", 2022, "PSR J0952-0607: The Fastest and Heaviest Known Galactic Neutron Star")
    static let ligo2017 = arXiv("1710.05832", "LIGO and Virgo Collaborations", 2017, "GW170817: Observation of Gravitational Waves from a Binary Neutron Star Inspiral")
    static let ligo2018radii = arXiv("1805.11581", "LIGO and Virgo Collaborations", 2018, "GW170817: Measurements of Neutron Star Radii and Equation of State")
    static let mereghetti2005 = arXiv("astro-ph/0502577", "Mereghetti et al.", 2005, "The first giant flare from SGR 1806-20: observations with the INTEGRAL SPI Anti-Coincidence Shield")
}

extension TopicContent {
    static let neutronStars: TopicContent = {
        func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
        func gravity(_ star: NeutronStar) -> String { "\(Int((star.surfaceGravity / 9.80665 / 1e9).rounded())) billion times Earth’s" }
        let known = KnownNeutronStar.measured
        return TopicContent(
            explanation: [
                Passage(title: "What a neutron star is", text: "A neutron star packs more mass than the Sun into a ball about 25 km across, the size of a city. Its matter is squeezed so hard that most of it is neutrons, packed about as densely as in the core of an atom. A teaspoon of it would weigh a few billion tonnes on Earth.", references: [.lattimerPrakash2004]),
                Passage(title: "How they form", text: "When a heavy star has used up its fuel, its core collapses under its own weight until the neutrons resist. The outer layers are thrown off as a supernova. Walter Baade and Fritz Zwicky proposed this in 1934, long before anyone had seen a neutron star. If too much mass falls in, the core becomes a black hole instead.", references: [.baadeZwicky1934]),
                Passage(title: "Why you can see part of the back", text: "Gravity is so strong that light leaving the star curves around it. From far away you see more than the half that faces you: about three quarters of a star whose radius is three times that of a black hole of the same mass. The star also looks larger than it is, and its light arrives redder.", references: [.beloborodov2002]),
                Passage(title: "How a radius is measured", text: "Some neutron stars have hot spots that shine in X-rays. As the star turns, the spots brighten and fade. How much they fade depends on how strongly the light is bent, and that depends on the mass and the radius. The simulation shows this effect.", references: [.miller2019]),
                Passage(title: "What is not known", text: "Nobody knows what matter is like in the middle, where it is denser than in any atom. It may be neutrons, or something stranger such as free quarks. Each possibility allows other sizes and masses, so measured radii narrow the choice. The greatest mass a neutron star can have is also uncertain. It is at least about 2.1 Suns.", references: [.lattimerPrakash2004, .romani2022]),
            ],
            pictures: [],
            simulationLimits: "Colours, grid and brightness are chosen so that you can see the effect; you could not see hot spots like this. The star is a perfect ball without an atmosphere, its two spots lie exactly opposite each other, and it turns slowly. Real ones turn fast enough to flatten a little and to shift the colour and brightness of the spots, which real measurements include. The bending of light itself is calculated exactly.",
            observations: [
                Passage(title: "Sizes from the space station", text: "The X-ray telescope NICER on the International Space Station times the glow of hot spots. It found a radius of about 12.5 km for the heavy pulsar J0740+6620 and about 11.4 km for J0437−4715, the nearest and brightest pulsar of its kind. The spots of J0437−4715 are not opposite each other, so its magnetic field is not that of a simple bar magnet.", references: [.salmi2024, .choudhury2024]),
                Passage(title: "The heaviest ones", text: "J0740+6620 has 2.08 ± 0.07 solar masses. This was measured by the delay of its radio pulses in the gravity of its companion star. J0952−0607 seems to be heavier still, with 2.35 ± 0.17, but that value depends on a model of how it heats its companion.", references: [.fonseca2021, .romani2022]),
                Passage(title: "Two neutron stars merging", text: "On 17 August 2017 the LIGO and Virgo detectors recorded gravitational waves from two neutron stars that spiralled together, about 130 million light-years away. A burst of gamma rays arrived 1.7 seconds later, and telescopes then found the afterglow. The waves also gave a radius of about 11 km for both stars.", references: [.ligo2017, .ligo2018radii]),
                Passage(title: "A flare that echoed off the Moon", text: "Neutron stars with extremely strong magnetic fields are called magnetars. On 27 December 2004 one of them, SGR 1806−20, gave off a flare so strong that it saturated detectors in space. Its reflection from the Moon was detected 2.8 seconds later. The fading glow pulsed every 7.56 seconds, once per turn of the star.", references: [.mereghetti2005]),
            ],
            measurements: known.flatMap { [
                Measurement(name: "\($0.name), mass", value: $0.massText, kind: .measured, references: [$0.reference]),
                Measurement(name: "\($0.name), radius", value: $0.radiusText, kind: .measured, references: [$0.reference]),
            ] } + [
                Measurement(name: "PSR J0952−0607, mass", value: "2.35 ± 0.17 Suns", kind: .measured, references: [.romani2022]),
                Measurement(name: "Merger of 2017, both stars together", value: "2.74 Suns (2.73–2.78)", kind: .measured, references: [.ligo2017]),
            ] + known.map { Measurement(name: "\($0.name), surface seen at once", value: percent($0.star.visibleShare), kind: .calculated, references: [$0.reference, .beloborodov2002]) }
              + known.map { Measurement(name: "\($0.name), gravity on the surface", value: gravity($0.star), kind: .calculated, references: [$0.reference]) },
            methods: [.beloborodov2002, .synge1966])
    }()
}
