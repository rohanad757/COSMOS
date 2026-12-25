import CosmosAstronomy
import CosmosCore
import Foundation

/// A spacecraft beyond Earth's neighbourhood that COSMOS follows. Facts are from JPL Horizons' description of each spacecraft,
/// read on 25 December 2026.
public struct Probe: Identifiable, Sendable, Equatable {
    public struct Milestone: Sendable, Equatable {
        /// Year, month and day; the day is 0 where only the month is given.
        public var year: Int, month: Int, day: Int
        public var text: String
        init(_ year: Int, _ month: Int, _ day: Int, _ text: String) { (self.year, self.month, self.day, self.text) = (year, month, day, text) }
    }

    /// JPL's number for the spacecraft.
    public var id: Int
    public var name: String, agency: String
    /// What the Deep Space Network calls it.
    public var signalNames: Set<String>
    public var purpose: String
    /// The first is the launch.
    public var milestones: [Milestone]
    /// What it circles, if not only the Sun.
    public var orbits: SolarSystemBody?
    /// The first day of the path that is shown, or how many days before today it begins.
    var pathStart: (year: Int, month: Int, day: Int)?, daysBefore = 0, daysAfter: Int
    /// Hours between two rows of the path.
    var step: Int
    public var website: URL

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }

    public static let all: [Probe] = [
        Probe(id: -31, name: "Voyager 1", agency: "NASA", signalNames: ["VGR1"],
              purpose: "Flew past Jupiter and Saturn. Now the most distant thing people have made, travelling between the stars.",
              milestones: [.init(1977, 9, 6, "Launch"), .init(1979, 3, 5, "Closest to Jupiter"), .init(1980, 11, 12, "Flew past Saturn"), .init(1990, 2, 14, "Took its last picture"), .init(2012, 8, 25, "Left the Sun’s bubble of particles")],
              pathStart: (1977, 9, 10), daysAfter: 730, step: 480, website: "https://science.nasa.gov/mission/voyager/"),
        Probe(id: -32, name: "Voyager 2", agency: "NASA", signalNames: ["VGR2"],
              purpose: "The only spacecraft that has visited Uranus and Neptune.",
              milestones: [.init(1977, 8, 20, "Launch"), .init(1981, 8, 25, "Flew past Saturn"), .init(1986, 1, 24, "Flew past Uranus"), .init(1989, 8, 25, "Flew past Neptune")],
              pathStart: (1977, 8, 25), daysAfter: 730, step: 480, website: "https://science.nasa.gov/mission/voyager/"),
        Probe(id: -98, name: "New Horizons", agency: "NASA", signalNames: ["NHPC"],
              purpose: "Gave us the first close look at Pluto. Now crossing the region of icy bodies beyond Neptune.",
              milestones: [.init(2006, 1, 19, "Launch"), .init(2015, 7, 14, "Flew past Pluto"), .init(2019, 1, 1, "Flew past Arrokoth")],
              pathStart: (2006, 1, 25), daysAfter: 730, step: 240, website: "https://science.nasa.gov/mission/new-horizons/"),
        Probe(id: -61, name: "Juno", agency: "NASA", signalNames: ["JNO"],
              purpose: "Studies Jupiter’s origin, interior, air and magnetism from an orbit over its poles.",
              milestones: [.init(2011, 8, 5, "Launch"), .init(2016, 7, 5, "Arrived at Jupiter"), .init(2021, 6, 7, "Flew past Ganymede")],
              orbits: .jupiter, daysBefore: 40, daysAfter: 40, step: 1, website: "https://science.nasa.gov/mission/juno/"),
        Probe(id: -159, name: "Europa Clipper", agency: "NASA", signalNames: ["EURC"],
              purpose: "On its way to Jupiter’s icy moon Europa, to find out whether the ocean below the ice could support life.",
              milestones: [.init(2024, 10, 14, "Launch"), .init(2025, 3, 1, "Swung past Mars"), .init(2026, 12, 3, "Swung past Earth"), .init(2030, 4, 11, "Arrival at Jupiter")],
              pathStart: (2024, 10, 20), daysAfter: 1_100, step: 72, website: "https://science.nasa.gov/mission/europa-clipper/"),
        Probe(id: -28, name: "JUICE", agency: "ESA", signalNames: ["JUIC", "JUICE"],
              purpose: "On its way to Jupiter’s moons Ganymede, Callisto and Europa, which may hide oceans. It will finally circle Ganymede.",
              milestones: [.init(2023, 4, 14, "Launch"), .init(2031, 7, 0, "Arrival at Jupiter"), .init(2034, 12, 0, "Enters orbit around Ganymede")],
              pathStart: (2023, 4, 20), daysAfter: 1_100, step: 72, website: "https://www.esa.int/Science_Exploration/Space_Science/Juice"),
        Probe(id: -255, name: "Psyche", agency: "NASA", signalNames: ["PSYC"],
              purpose: "On its way to the metal-rich asteroid 16 Psyche.",
              milestones: [.init(2023, 10, 13, "Launch"), .init(2026, 5, 15, "Swung past Mars (planned date)"), .init(2029, 7, 0, "Enters orbit around Psyche")],
              pathStart: (2023, 10, 20), daysAfter: 900, step: 72, website: "https://science.nasa.gov/mission/psyche/"),
        Probe(id: -49, name: "Lucy", agency: "NASA", signalNames: ["LUCY"],
              purpose: "Will be the first to visit the Trojans, asteroids that share Jupiter’s orbit.",
              milestones: [.init(2021, 10, 16, "Launch"), .init(2023, 11, 1, "Flew past asteroid Dinkinesh"), .init(2025, 4, 20, "Flew past asteroid Donaldjohanson"), .init(2027, 8, 11, "Flies past Eurybates"), .init(2027, 9, 15, "Flies past Polymele")],
              pathStart: (2021, 10, 22), daysAfter: 900, step: 72, website: "https://science.nasa.gov/mission/lucy/"),
        Probe(id: -64, name: "OSIRIS-APEX", agency: "NASA", signalNames: ["ORX", "APEX"],
              purpose: "Brought a sample of asteroid Bennu to Earth as OSIRIS-REx. Now on its way to asteroid Apophis.",
              milestones: [.init(2016, 9, 8, "Launch"), .init(2020, 10, 20, "Took a sample of Bennu"), .init(2023, 9, 24, "Sample landed on Earth"), .init(2029, 0, 0, "Meets Apophis")],
              daysBefore: 365, daysAfter: 365, step: 24, website: "https://science.nasa.gov/mission/osiris-apex/"),
        Probe(id: -121, name: "BepiColombo", agency: "ESA and JAXA", signalNames: ["BEPI"],
              purpose: "Studies Mercury with two orbiters. Shown is ESA’s; Japan’s, called Mio, separated on 9 December 2026.",
              milestones: [.init(2018, 10, 20, "Launch"), .init(2021, 10, 1, "First flew past Mercury"), .init(2026, 11, 0, "Entered orbit around Mercury"), .init(2028, 4, 0, "End of the main mission")],
              orbits: .mercury, daysBefore: 60, daysAfter: 60, step: 6, website: "https://www.esa.int/Science_Exploration/Space_Science/BepiColombo"),
        Probe(id: -144, name: "Solar Orbiter", agency: "ESA and NASA", signalNames: ["SOLO"],
              purpose: "Takes close pictures of the Sun and climbs out of the planets’ plane to see its poles.",
              milestones: [.init(2020, 2, 10, "Launch"), .init(2025, 2, 18, "Swung past Venus"), .init(2026, 12, 24, "Swung past Venus")],
              daysBefore: 170, daysAfter: 170, step: 12, website: "https://www.esa.int/Science_Exploration/Space_Science/Solar_Orbiter"),
        Probe(id: -96, name: "Parker Solar Probe", agency: "NASA", signalNames: ["SPP"],
              purpose: "Flies through the Sun’s outer atmosphere, closer to the Sun and faster than anything before it.",
              milestones: [.init(2018, 8, 12, "Launch"), .init(2018, 11, 6, "First close pass of the Sun"), .init(2024, 11, 6, "Last swing past Venus")],
              daysBefore: 60, daysAfter: 60, step: 3, website: "https://science.nasa.gov/mission/parker-solar-probe/"),
        Probe(id: -91, name: "Hera", agency: "ESA", signalNames: ["HERA"],
              purpose: "Studies the asteroid moon Dimorphos, which NASA’s DART hit in 2022 to test how to push an asteroid off its course.",
              milestones: [.init(2024, 10, 7, "Launch"), .init(2025, 3, 0, "Swung past Mars"), .init(2026, 11, 4, "Arrival at Didymos and Dimorphos")],
              pathStart: (2024, 10, 14), daysAfter: 365, step: 48, website: "https://www.esa.int/Space_Safety/Hera"),
        Probe(id: -170, name: "James Webb Space Telescope", agency: "NASA, ESA and CSA", signalNames: ["JWST"],
              purpose: "Looks at the first galaxies and at planets of other stars in infrared light, 1.5 million kilometres from Earth.",
              milestones: [.init(2021, 12, 25, "Launch")],
              daysBefore: 180, daysAfter: 180, step: 24, website: "https://science.nasa.gov/mission/webb/"),
        Probe(id: -21, name: "SOHO", agency: "ESA and NASA", signalNames: ["SOHO"],
              purpose: "Watches the Sun without pause from a place between Earth and the Sun.",
              milestones: [.init(1995, 12, 2, "Launch")],
              daysBefore: 60, daysAfter: 60, step: 24, website: "https://www.esa.int/Science_Exploration/Space_Science/SOHO_overview2"),
        Probe(id: -234, name: "STEREO-A", agency: "NASA", signalNames: ["STA"],
              purpose: "Sees the Sun from another side than Earth does, to follow its eruptions through space.",
              milestones: [.init(2006, 10, 26, "Launch")],
              daysBefore: 180, daysAfter: 180, step: 24, website: "https://science.nasa.gov/mission/stereo/"),
    ]

    private init(id: Int, name: String, agency: String, signalNames: Set<String>, purpose: String, milestones: [Milestone], orbits: SolarSystemBody? = nil,
                 pathStart: (Int, Int, Int)? = nil, daysBefore: Int = 0, daysAfter: Int, step: Int, website: String) {
        self.id = id
        self.name = name
        self.agency = agency
        self.signalNames = signalNames
        self.purpose = purpose
        self.milestones = milestones
        self.orbits = orbits
        self.pathStart = pathStart
        self.daysBefore = daysBefore
        self.daysAfter = daysAfter
        self.step = step
        self.website = URL(string: website)!
    }

    /// Kept for a week: trajectories change little, and each one is a sizeable calculation for JPL.
    /// `end` replaces the usual last day where the trajectory stops earlier.
    public func request(on day: Date, end: Date? = nil) -> DownloadRequest {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let today = calendar.startOfDay(for: day)
        let start = pathStart.flatMap { calendar.date(from: DateComponents(year: $0.year, month: $0.month, day: $0.day)) } ?? today - Double(daysBefore) * 86_400
        let stop = end ?? today + Double(daysAfter) * 86_400
        func text(_ date: Date) -> String { date.formatted(.iso8601.year().month().day()) }
        var address = URLComponents(string: "https://ssd.jpl.nasa.gov/api/horizons.api")!
        address.queryItems = [
            ("format", "text"), ("COMMAND", "'\(id)'"), ("OBJ_DATA", "'NO'"), ("EPHEM_TYPE", "'VECTORS'"), ("CENTER", "'500@10'"), ("START_TIME", "'\(text(start))'"),
            ("STOP_TIME", "'\(text(stop))'"), ("STEP_SIZE", "'\(step)h'"), ("REF_SYSTEM", "'ICRF'"), ("REF_PLANE", "'FRAME'"), ("CSV_FORMAT", "'YES'"), ("VEC_TABLE", "'2'"),
        ].map { URLQueryItem(name: $0, value: $1) }
        return DownloadRequest(provider: .horizons, key: "horizons \(id)" + (end == nil ? "" : " to its end"), url: address.url!, interval: 7 * 86_400, limit: 3_000_000) {
            // This answer is not a failure: it says how far the trajectory reaches, and the next request keeps to it.
            do { _ = try Trajectory($0) } catch Trajectory.ReadError.endsBefore where end == nil {}
        }
    }
}
