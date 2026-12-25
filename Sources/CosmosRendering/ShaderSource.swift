import Foundation

/// The text of the shaders, put together from the files in one folder.
public enum ShaderSource: String, Sendable, CaseIterable {
    case selfTest, sky, solarSystem, science

    private var files: [String] {
        switch self {
        case .selfTest: ["SelfTest"]
        case .sky: ["Bodies", "Sky"]
        case .solarSystem: ["Bodies", "SolarSystem"]
        case .science: ["Science", "ScienceStars"]
        }
    }

    /// `locate` finds a file by its name without extension.
    public func text(_ locate: (String) throws -> URL) throws -> String {
        try files.map { try String(contentsOf: locate($0), encoding: .utf8) }.joined(separator: "\n")
    }

    public func text(in folder: URL) throws -> String { try text { folder.appending(path: "\($0).metal") } }
}
