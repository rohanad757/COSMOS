import CosmosAstronomy
import CosmosCore
import CosmosRendering
import Foundation

/// A photo of a horizon, measured by Scripts/prepare-sky-scenery.swift.
struct LandscapePhoto: Decodable, Sendable {
    /// Degrees above the horizon of the upper and lower edge.
    let highest: Double, lowest: Double
    /// Degrees up to which the ground reaches, for each degree from the left edge.
    let skyline: [Double]
    /// Mean colour of the ground as linear light.
    let mean: [Double]

    init(contentsOf url: URL) throws {
        self = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard skyline.count == 360, mean.count == 3, mean.allSatisfy({ $0 > 0 }), highest > lowest, lowest < 0 else { throw CocoaError(.fileReadCorruptFile) }
    }

    /// Rock and dry ground return about an eighth of the light. The photo itself was exposed to look good.
    var reflection: Double { 0.125 / SkyAtmosphere.brightness(SIMD3(mean[0], mean[1], mean[2])) }
}

/// Parts of the sky map that it can do without.
struct SkyScenery: Sendable {
    var deepStars: DeepStarCatalogue?
    var artwork: ConstellationArtwork?
    var landscapes: [Landscape: LandscapePhoto] = [:]

    /// Reads what is there. `report` hears about files that are missing or damaged.
    @concurrent static func load(_ files: AppEnvironment) async -> (scenery: SkyScenery, problem: String?) {
        var result = SkyScenery(), problems: [String] = []
        func read<Value>(_ what: String, _ action: () throws -> Value) -> Value? {
            do { return try action() } catch {
                problems.append("\(what) could not be opened. \(error)")
                return nil
            }
        }
        result.deepStars = read("The catalogue of faint stars") { try DeepStarCatalogue(contentsOf: files.deepStars()) }
        result.artwork = read("The constellation drawings") { try ConstellationArtwork(contentsOf: files.artwork("artwork.json")) }
        for landscape in Landscape.allCases where landscape.place != nil {
            result.landscapes[landscape] = read("The landscape “\(landscape.title)”") { try LandscapePhoto(contentsOf: files.landscape("\(landscape.rawValue).json")) }
        }
        return (result, problems.isEmpty ? nil : problems.joined(separator: " "))
    }
}
