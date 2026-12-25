import Foundation

/// What a key can do in the spaceship.
public enum FlightAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case forward, backward, left, right, up, down, boost
    public var id: Self { self }
    public var label: String {
        switch self {
        case .forward: "Forward"
        case .backward: "Backward"
        case .left: "Left"
        case .right: "Right"
        case .up: "Up"
        case .down: "Down"
        case .boost: "Faster"
        }
    }
}

/// A key: "shift", "control", "option", or the lowercase character it types.
public struct FlightKey: Hashable, Codable, Sendable {
    public let name: String
    public static let shift = FlightKey(name: "shift"), control = FlightKey(name: "control"), option = FlightKey(name: "option")

    private init(name: String) { self.name = name }

    /// Nil for keys with another purpose: Escape opens the ship's menu.
    public init?(character: String) {
        let name = character.lowercased()
        guard name.count == 1, name != "\u{1B}" else { return nil }
        self.name = name
    }

    public init(from decoder: Decoder) throws {
        let name = try decoder.singleValueContainer().decode(String.self)
        guard let key = [Self.shift, .control, .option].first(where: { $0.name == name }) ?? Self(character: name) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a key: \(name)"))
        }
        self = key
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(name)
    }

    public var label: String {
        switch name {
        case "shift": "⇧ Shift"
        case "control": "⌃ Control"
        case "option": "⌥ Option"
        case " ": "Space"
        case "\r": "Return"
        case "\t": "Tab"
        case "\u{7F}": "Delete"
        case "\u{F700}": "↑"
        case "\u{F701}": "↓"
        case "\u{F702}": "←"
        case "\u{F703}": "→"
        default: name.uppercased()
        }
    }
}

/// Which key does what in the spaceship. Every action always has exactly one key of its own.
public struct FlightControls: Equatable, Sendable {
    private var keys: [FlightAction: FlightKey]

    public static let standard = FlightControls(keys: [
        .forward: FlightKey(character: "w")!, .backward: FlightKey(character: "s")!, .left: FlightKey(character: "a")!,
        .right: FlightKey(character: "d")!, .up: FlightKey(character: " ")!, .down: .control, .boost: .shift,
    ])

    public subscript(_ action: FlightAction) -> FlightKey { keys[action]! }
    public func action(for key: FlightKey) -> FlightAction? { keys.first { $0.value == key }?.key }

    /// If another action already uses the key, the two swap.
    public mutating func assign(_ key: FlightKey, to action: FlightAction) {
        if let other = self.action(for: key) { keys[other] = keys[action] }
        keys[action] = key
    }

    private init(keys: [FlightAction: FlightKey]) { self.keys = keys }

    /// For saving. Nil if the text is not complete or uses a key twice.
    public init?(storedText: String) {
        guard let raw = try? JSONDecoder().decode([String: FlightKey].self, from: Data(storedText.utf8)) else { return nil }
        let keys = Dictionary(raw.compactMap { name, key in FlightAction(rawValue: name).map { ($0, key) } }, uniquingKeysWith: { a, _ in a })
        guard keys.count == FlightAction.allCases.count, Set(keys.values).count == keys.count else { return nil }
        self.keys = keys
    }

    public var storedText: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return (try? encoder.encode(Dictionary(uniqueKeysWithValues: keys.map { ($0.rawValue, $1) }))).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}
