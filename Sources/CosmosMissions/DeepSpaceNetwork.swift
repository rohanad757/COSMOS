import CosmosCore
import Foundation

/// What NASA's large antennas are doing, from the feed behind the page "DSN Now". Signals are real and minutes old at most.
public struct DeepSpaceNetworkStatus: Sendable, Equatable {
    public struct Signal: Sendable, Equatable, Hashable {
        /// The network's short name of the spacecraft, such as VGR1.
        public var spacecraft: String
        /// Whether the antenna receives; otherwise it sends.
        public var isDownlink: Bool
        /// Data, or only a carrier wave to follow the spacecraft by.
        public var carriesData: Bool
        /// Bits per second. Zero when not stated.
        public var dataRate: Double
        /// The radio band, such as X.
        public var band: String
    }

    public struct Dish: Sendable, Equatable, Identifiable {
        /// Such as DSS63.
        public var name: String
        public var station: String
        /// Degrees.
        public var azimuth: Double?, altitude: Double?
        public var signals: [Signal]
        public var id: String { name }
    }

    public var dishes: [Dish]
    /// When NASA put the status together.
    public var date: Date?

    public static let request = DownloadRequest(provider: .deepSpaceNetwork, key: "dsn", url: URL(string: "https://eyes.nasa.gov/dsn/data/dsn.xml")!,
                                                interval: 60, limit: 500_000) { _ = try DeepSpaceNetworkStatus($0) }

    public enum ReadError: Error, Sendable { case invalid }

    public init(_ data: Data) throws {
        let reader = Reader(), parser = XMLParser(data: data)
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        guard parser.parse(), !reader.dishes.isEmpty else { throw ReadError.invalid }
        dishes = reader.dishes
        date = reader.date
    }

    /// The antennas in contact with a spacecraft.
    public func contacts(with names: Set<String>) -> [(dish: Dish, signals: [Signal])] {
        dishes.compactMap { dish in
            let signals = dish.signals.filter { names.contains($0.spacecraft) }
            return signals.isEmpty ? nil : (dish, signals)
        }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var dishes: [Dish] = [], date: Date?
        private var station = "", text = "", isTimestamp = false

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
            isTimestamp = element == "timestamp"
            text = ""
            switch element {
            case "station": station = (attributes["friendlyName"] ?? "").trimmed(40)
            case "dish":
                guard dishes.count < 50 else { return }
                // The feed gives 0 and 90 for an antenna that points straight up at rest.
                dishes.append(Dish(name: (attributes["name"] ?? "").trimmed(20), station: station, azimuth: attributes["azimuthAngle"].flatMap(Double.init),
                                   altitude: attributes["elevationAngle"].flatMap(Double.init), signals: []))
            case "upSignal", "downSignal":
                guard attributes["active"] == "true", let name = attributes["spacecraft"]?.trimmed(20).uppercased(), !name.isEmpty,
                      !["DSN", "TEST", "CASS", "GBRA", "RFC", "GSSR", "ATOT", "EGS", "HCRA", "VLBI", "RSTS", "SGP"].contains(name), !dishes.isEmpty, dishes[dishes.count - 1].signals.count < 20 else { return }
                let signal = Signal(spacecraft: name, isDownlink: element == "downSignal", carriesData: attributes["signalType"] == "data",
                                    dataRate: attributes["dataRate"].flatMap(Double.init).map { $0.isFinite ? max(0, $0) : 0 } ?? 0, band: (attributes["band"] ?? "").trimmed(4))
                dishes[dishes.count - 1].signals.append(signal)
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { if isTimestamp, text.count < 40 { text += string } }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            if element == "timestamp", let milliseconds = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) { date = Date(timeIntervalSince1970: milliseconds / 1_000) }
            isTimestamp = false
        }
    }

    /// Names from NASA's own list. Others are shown as the short name.
    public static func fullName(of spacecraft: String) -> String { names[spacecraft] ?? spacecraft }

    private static let names = [
        "ACE": "Advanced Composition Explorer", "BEPI": "BepiColombo", "CAPS": "CAPSTONE", "CGO": "Carruthers Geocorona Observatory", "CH2O": "Chandrayaan-2 Orbiter",
        "CHDR": "Chandra", "DSCO": "DSCOVR", "EMM": "Emirates Mars Mission (Hope)", "ESCB": "ESCAPADE Blue", "ESCG": "ESCAPADE Gold", "EURC": "Europa Clipper", "HYB2": "Hayabusa2",
        "IMAP": "IMAP", "JNO": "Juno", "JWST": "James Webb Space Telescope", "KPLO": "Korea Pathfinder Lunar Orbiter", "LRO": "Lunar Reconnaissance Orbiter", "LUCY": "Lucy",
        "M01O": "Mars Odyssey", "M01S": "Mars Odyssey", "M20": "Perseverance", "MEX": "Mars Express", "MMS1": "MMS 1", "MMS2": "MMS 2", "MMS3": "MMS 3", "MMS4": "MMS 4", "MMX": "MMX",
        "MRO": "Mars Reconnaissance Orbiter", "MROS": "Mars Reconnaissance Orbiter", "MSL": "Curiosity", "MVN": "MAVEN", "NHPC": "New Horizons", "ORX": "OSIRIS-APEX", "PSYC": "Psyche",
        "RST": "Roman Space Telescope", "SOHO": "SOHO", "SPP": "Parker Solar Probe", "STA": "STEREO-A", "SWFO": "SWFO-L1", "TESS": "TESS", "TGO": "Trace Gas Orbiter",
        "THB": "THEMIS B", "THC": "THEMIS C", "VGR1": "Voyager 1", "VGR2": "Voyager 2", "WIND": "WIND", "XMM": "XMM-Newton",
    ]
}
