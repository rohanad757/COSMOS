import Foundation

/// A real pulsar with its period and how fast that grows, from the ATNF Pulsar Catalogue 2.6.0 (read on 25 December 2026).
public struct KnownPulsar: Identifiable, Hashable, Sendable {
    public let name: String
    public let pulsar: Pulsar

    public var id: String { name }

    public static let crab = KnownPulsar(name: "Crab pulsar", pulsar: Pulsar(period: 0.033_392_4123, slowdown: 4.209_72e-13))
    public static let vela = KnownPulsar(name: "Vela pulsar", pulsar: Pulsar(period: 0.089_328_385_024, slowdown: 1.250_08e-13))
    public static let first = KnownPulsar(name: "B1919+21, the first one found", pulsar: Pulsar(period: 1.337_302_160_1895, slowdown: 1.348_207e-15))
    public static let fastest = KnownPulsar(name: "J1748−2446ad, the fastest known", pulsar: Pulsar(period: 0.001_395_954_82, slowdown: nil))
    public static let hulseTaylor = KnownPulsar(name: "B1913+16, in a pair", pulsar: Pulsar(period: 0.059_030_003_217_813, slowdown: 8.6183e-18))
    public static let magnetar = KnownPulsar(name: "SGR 1806−20, a magnetar", pulsar: Pulsar(period: 7.555_92, slowdown: 5.49e-10))
    public static let all = [crab, vela, first, fastest, hulseTaylor, magnetar]
}

extension Reference {
    static let hewish1968 = doi("10.1038/217709a0", "Hewish, Bell et al.", 1968, "Observation of a Rapidly Pulsating Radio Source")
    static let pacini1967 = doi("10.1038/216567a0", "Pacini", 1967, "Energy Emission from a Neutron Star")
    static let gold1968 = doi("10.1038/218731a0", "Gold", 1968, "Rotating Neutron Stars as the Origin of the Pulsating Radio Sources")
    static let hulseTaylor1975 = doi("10.1086/181708", "Hulse and Taylor", 1975, "Discovery of a pulsar in a binary system")
    static let weisberg2016 = arXiv("1606.02744", "Weisberg and Huang", 2016, "Relativistic Measurements from Timing the Binary Pulsar PSR B1913+16")
    static let wolszczan1992 = doi("10.1038/355145a0", "Wolszczan and Frail", 1992, "A planetary system around the millisecond pulsar PSR1257 + 12")
    static let wolszczan1994 = doi("10.1126/science.264.5158.538", "Wolszczan", 1994, "Confirmation of Earth-Mass Planets Orbiting the Millisecond Pulsar PSR B1257 + 12")
    static let lyne2015 = arXiv("1410.0886", "Lyne et al.", 2015, "45 Years of Rotation of the Crab Pulsar")
    static let hessels2006 = arXiv("astro-ph/0601337", "Hessels et al.", 2006, "A Radio Pulsar Spinning at 716 Hz")
    static let nanograv2023 = arXiv("2306.16213", "NANOGrav Collaboration", 2023, "The NANOGrav 15-year Data Set: Evidence for a Gravitational-Wave Background")
    static let atnf2005 = arXiv("astro-ph/0412641", "Manchester et al.", 2005, "The ATNF Pulsar Catalogue")
    static let magnetars2014 = arXiv("1309.4167", "Olausen and Kaspi", 2014, "The McGill Magnetar Catalog")
    static let kaspiKramer2016 = arXiv("1602.07738", "Kaspi and Kramer", 2016, "Radio Pulsars: The Neutron Star Population & Fundamental Physics")
    static let eso1999 = Reference(id: "https://www.eso.org/public/news/eso9948/", authors: "European Southern Observatory", year: 1999, title: "First observations with FORS2, among them the Crab Nebula and its pulsar")
}

extension TopicContent {
    static let pulsars: TopicContent = {
        func number(_ value: Double) -> String { value.formatted(.number.precision(.significantDigits(1...2))) }
        func period(_ seconds: Double) -> String { seconds < 1 ? "\((seconds * 1_000).formatted(.number.precision(.significantDigits(4)))) thousandths of a second" : "\(seconds.formatted(.number.precision(.significantDigits(4)))) seconds" }
        func field(_ tesla: Double) -> String { tesla >= 1e9 ? "about \(number(tesla / 1e9)) billion tesla" : "about \(number(tesla / 1e6)) million tesla" }
        let slowing = KnownPulsar.all.compactMap { known in known.pulsar.magneticField.map { Measurement(name: "\(known.name): magnetic field", value: field($0), kind: .calculated, references: [.atnf2005]) } }
        return TopicContent(
            explanation: [
                Passage(title: "A lighthouse in space", text: "A pulsar is a neutron star that sends out beams of radio waves along its magnetic axis. That axis is tilted against the axis on which the star spins, so the beams sweep around like those of a lighthouse. Each time one passes over the Earth, a radio telescope records a pulse. If the beams miss us, we notice nothing.", references: [.gold1968]),
                Passage(title: "Why they spin so fast", text: "A star’s core turns slowly, but as it shrinks to a ball 25 km across it speeds up, as skaters do when they pull in their arms. The fastest pulsars were sped up later: gas from a companion star fell onto them and spun them up to hundreds of turns per second.", references: [.kaspiKramer2016, .hessels2006]),
                Passage(title: "Why they slow down", text: "A spinning magnet loses energy, so a pulsar slows down a little all the time. From the period and how fast it grows follow a rough age and the strength of the magnetic field. The Crab pulsar shows how rough the age is: this gives about 1,300 years, but its supernova was seen in 1054, not quite a thousand years ago.", references: [.pacini1967, .atnf2005, .eso1999]),
                Passage(title: "Clocks in the sky", text: "Fast pulsars turn so steadily that they serve as clocks. If a pulse arrives early or late, something has moved the pulsar or the Earth, or has changed the space between them. In this way pulsars have revealed planets and the effects of gravitational waves.", references: [.kaspiKramer2016]),
                Passage(title: "What is not known", text: "How exactly the radio beams arise is still not understood, more than half a century after the discovery. The beams of real pulsars are patchier than the smooth ones shown here."),
            ],
            pictures: [],
            simulationLimits: "The beams are smooth cones whose width and brightness are chosen; radio waves are invisible, and there is no gas that would make a beam glow from the side. The magnetic field is that of a simple bar magnet and turns rigidly with the star. Gravity does not bend light here, and the star is slowed down or sped up to one turn in four seconds. When a pulse arrives and how long it lasts are calculated from the angles.",
            observations: [
                Passage(title: "The first pulsar", text: "In 1967 Jocelyn Bell, a student in Cambridge, noticed a radio signal that repeated every 1.337 seconds. Thomas Gold soon explained such signals as spinning neutron stars. This one is now called B1919+21.", references: [.hewish1968, .gold1968, .atnf2005]),
                Passage(title: "The pulsar in the Crab Nebula", text: "This one was left by the supernova of 1054 and turns 30 times per second. Since 1968 it has slowed by about half a turn per second. It also jumps to a slightly faster spin now and then: 24 such glitches had been seen by 2014.", references: [.lyne2015, .eso1999]),
                Passage(title: "Gravitational waves, seen indirectly", text: "The pulsar B1913+16 circles another neutron star. Their orbit is shrinking, because gravitational waves carry energy away. After 35 years of timing the shrinking agrees with general relativity to about 0.2%. Russell Hulse and Joseph Taylor, who discovered the pair, received the Nobel Prize in 1993.", references: [.hulseTaylor1975, .weisberg2016]),
                Passage(title: "Planets around a dead star", text: "In 1992 the timing of the pulsar B1257+12 revealed planets of about the Earth’s mass. They were the first confirmed planets outside the Solar System.", references: [.wolszczan1992, .wolszczan1994]),
                Passage(title: "A detector as large as the Galaxy", text: "In 2023 the NANOGrav project reported signs of very slow gravitational waves from all directions. They showed up as matching shifts in the timing of 67 pulsars over 15 years. The likely source is pairs of giant black holes in distant galaxies.", references: [.nanograv2023]),
            ],
            measurements: KnownPulsar.all.map { Measurement(name: "\($0.name): one turn", value: period($0.pulsar.period), kind: .measured, references: [.atnf2005]) } + slowing + [
                Measurement(name: "Crab pulsar: age from slowing", value: "about \(((KnownPulsar.crab.pulsar.age! / 100).rounded() * 100).formatted(.number.precision(.fractionLength(0)))) years", kind: .calculated, references: [.atnf2005]),
                Measurement(name: "Vela pulsar: age from slowing", value: "about \(((KnownPulsar.vela.pulsar.age! / 1_000).rounded() * 1_000).formatted(.number.precision(.fractionLength(0)))) years", kind: .calculated, references: [.atnf2005]),
                Measurement(name: "B1913+16: shrinking of the orbit, compared with relativity", value: "0.9983 ± 0.0016", kind: .measured, references: [.weisberg2016]),
            ],
            methods: [.atnf2005, .magnetars2014])
    }()
}
