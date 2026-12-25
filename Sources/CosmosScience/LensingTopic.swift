import Foundation

extension Reference {
    static let lemos2019 = arXiv("1912.05587", "Lemos", 2019, "Shadow of the Moon and general relativity: Einstein, Dyson, Eddington and the 1919 light deflection")
    static let shapiro2004 = doi("10.1103/PhysRevLett.92.121101", "Shapiro et al.", 2004, "Measurement of the Solar Gravitational Deflection of Radio Waves using Geodetic Very-Long-Baseline Interferometry Data, 1979–1999")
    static let bertotti2003 = doi("10.1038/nature01997", "Bertotti, Iess and Tortora", 2003, "A test of general relativity using radio links with the Cassini spacecraft")
    static let walsh1979 = doi("10.1038/279381a0", "Walsh, Carswell and Weymann", 1979, "0957 + 561 A, B: twin quasistellar objects or gravitational lens?")
    static let kundic1997 = arXiv("astro-ph/9610162", "Kundić et al.", 1997, "A Robust Determination of the Time Delay in 0957+561A,B and a Measurement of the Global Value of Hubble’s Constant")
    static let euclid2025 = arXiv("2502.06505", "O’Riordan et al.", 2025, "Euclid: A complete Einstein ring in NGC 6505")
    static let beaulieu2006 = arXiv("astro-ph/0601563", "Beaulieu et al.", 2006, "Discovery of a Cool Planet of 5.5 Earth Masses Through Gravitational Microlensing")
    static let sahu2022 = arXiv("2201.13296", "Sahu et al.", 2022, "An Isolated Stellar-Mass Black Hole Detected Through Astrometric Microlensing")
    static let clowe2006 = arXiv("astro-ph/0608407", "Clowe et al.", 2006, "A direct empirical proof of the existence of dark matter")
    static let welch2022 = arXiv("2209.14866", "Welch et al.", 2022, "A Highly Magnified Star at Redshift 6.2")
    static let wong2020 = arXiv("1907.04869", "Wong et al.", 2020, "H0LiCOW XIII. A 2.4% measurement of H₀ from lensed quasars")
    static let planck2018 = arXiv("1807.06209", "Planck Collaboration", 2020, "Planck 2018 results. VI. Cosmological parameters")
    static let kormann1994 = Reference(id: "https://ui.adsabs.harvard.edu/abs/1994A%26A...284..285K", authors: "Kormann, Schneider and Bartelmann", year: 1994, title: "Isothermal elliptical gravitational lens models")
}

extension TopicContent {
    static let gravitationalLensing: TopicContent = {
        func number(_ value: Double, _ digits: Int = 0) -> String { value.formatted(.number.precision(.fractionLength(digits))) }
        let ring = GravitationalLens.einsteinRadius(speed: 303, lensRedshift: 0.042, sourceRedshift: 0.406)
        let mass = GravitationalLens.mass(insideRadius: 2.5, lensRedshift: 0.042, sourceRedshift: 0.406)
        return TopicContent(
            explanation: [
                Passage(title: "Mass bends light", text: "Mass curves space and time, and light follows the curves. A ray that just grazes the Sun is turned by 1.75 arcseconds, about a thousandth of the Moon’s apparent width. A galaxy or a cluster of galaxies turns light enough to change how everything behind it looks."),
                Passage(title: "Rings, arcs and double images", text: "If a distant galaxy lies exactly behind a round lens, its light reaches us from all around the lens and forms an Einstein ring. If it is a little to the side, the ring breaks into arcs or separate images. A lens that is longer than wide can show four images of the same object, called an Einstein cross.", references: [.kormann1994]),
                Passage(title: "A natural telescope", text: "Lensing also magnifies. The surface stays equally bright, but it appears larger, so more light arrives. That lets astronomers study galaxies, and sometimes single stars, that would otherwise be too faint.", references: [.welch2022]),
                Passage(title: "Weighing the invisible", text: "The bending depends on all mass, whether it shines or not. The size of a ring therefore weighs the lens directly, including its dark matter. Where the bending is too weak for arcs, the slightly stretched shapes of thousands of background galaxies still map the mass."),
                Passage(title: "Microlensing", text: "When one star passes in front of another, the two images are too close together to see apart, but the background star brightens for days or months. A planet beside the lens adds a short extra signal. This also finds objects that give off no light at all.", references: [.beaulieu2006, .sahu2022]),
            ],
            pictures: [
                SciencePicture(id: "potm2503a", title: "An Einstein ring seen by Webb and Hubble",
                               text: "The bright oval in the middle is an elliptical galaxy in the cluster SMACSJ0028.2-7537. The ring around it is a spiral galaxy much farther away, whose light the first galaxy bends around itself.",
                               making: "Near-infrared light from the Webb telescope and visible light from Hubble. Colours were assigned to filters and are not what the eye would see. The picture is 0.2 arcminutes wide, about 1/150 of the Moon’s width.",
                               description: "A pale oval galaxy wrapped in a bright, warped ring with thin blue and orange streaks, on a black background with a few small stars and galaxies.",
                               credit: "ESA/Webb, NASA & CSA, G. Mahler. Acknowledgement: M. A. McDonald", change: "Saved again for COSMOS", page: URL(string: "https://esawebb.org/images/potm2503a/")!, shape: 1),
            ],
            simulationLimits: "The background galaxy is invented and is not a telescope picture. The lens is either one point or a smooth galaxy with a simple, widely used mass model; real lenses are lumpier and have neighbours. All light has the same colour before and after bending, as in nature. Sizes are relative to the Einstein radius, so the picture holds for any lens.",
            observations: [
                Passage(title: "The eclipse of 1919", text: "During the total solar eclipse of 29 May 1919, British expeditions to Sobral in Brazil and the island of Príncipe measured how far stars near the Sun seemed to have moved: 1.98 ± 0.12 and 1.61 ± 0.30 arcseconds at the Sun’s edge. Relativity predicts 1.75. Modern radio measurements confirm it far more precisely.", references: [.lemos2019, .shapiro2004]),
                Passage(title: "The first lens", text: "In 1979 astronomers found two quasars 0957+561 A and B that were too alike to be different objects. They are one quasar seen twice. Changes in brightness reach us by one path 417 ± 3 days later than by the other.", references: [.walsh1979, .kundic1997]),
                Passage(title: "A complete ring close by", text: "In 2025 the Euclid team reported a complete ring around the centre of the nearby galaxy NGC 6505. The ring’s radius is 2.5 arcseconds, and its light comes from a galaxy much farther away.", references: [.euclid2025]),
                Passage(title: "Colliding clusters", text: "In the Bullet Cluster most of the ordinary matter is hot gas, but lensing shows that most of the mass is elsewhere, near the galaxies. This is strong evidence that dark matter exists.", references: [.clowe2006]),
                Passage(title: "A black hole on its own", text: "The Hubble Space Telescope followed a star whose light was bent by an unseen object for months. The team measured a mass of 7.1 ± 1.3 Suns and concluded that it is a single black hole, about 5,150 light-years away.", references: [.sahu2022]),
            ],
            measurements: [
                Measurement(name: "Bending at the Sun’s edge", value: "\(number(GravitationalLens.deflection(mass: 1, passingAt: Physics.sunRadius), 2))″", kind: .calculated, references: []),
                Measurement(name: "Measured in 1919, Sobral", value: "1.98 ± 0.12″", kind: .measured, references: [.lemos2019]),
                Measurement(name: "Measured in 1919, Príncipe", value: "1.61 ± 0.30″", kind: .measured, references: [.lemos2019]),
                Measurement(name: "Agreement with relativity, Cassini’s radio signals passing the Sun", value: "within about 2 parts in 100,000", kind: .measured, references: [.bertotti2003]),
                Measurement(name: "Delay between the images of 0957+561", value: "417 ± 3 days", kind: .measured, references: [.kundic1997]),
                Measurement(name: "NGC 6505, radius of the ring", value: "2.5″, or about 6,800 light-years", kind: .measured, references: [.euclid2025]),
                Measurement(name: "NGC 6505, radius from its stars’ speeds of 303 km/s", value: "\(number(ring, 1))″", kind: .calculated, references: [.euclid2025, .planck2018]),
                Measurement(name: "NGC 6505, mass inside the ring", value: "about \(number(mass / 1e9, 0)) billion Suns", kind: .calculated, references: [.euclid2025, .planck2018]),
                Measurement(name: "Planet OGLE-2005-BLG-390Lb, found by microlensing", value: "5.5 (+5.5/−2.7) Earth masses", kind: .measured, references: [.beaulieu2006]),
                Measurement(name: "Expansion rate from six delayed quasars", value: "73.3 (+1.7/−1.8) km/s per megaparsec", kind: .measured, references: [.wong2020]),
            ],
            methods: [.kormann1994, .planck2018])
    }()
}
