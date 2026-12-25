import CosmosAstronomy
import CosmosCore
import CosmosRendering
import Foundation
import simd

/// Unit vectors on ICRS axes as seen from the observer, all for the same moment.
struct SkyDirections: Sendable {
    /// In the catalogue's order.
    var stars: [SIMD3<Float>] = []
    /// Every two are the ends of one short piece of line.
    var figures: [SIMD3<Float>] = []
    var borders: [SIMD3<Float>] = []
    /// Where the name of each constellation goes.
    var constellations: [SIMD3<Double>] = []
    /// In the catalogue's order.
    var deepSky: [SIMD3<Float>] = []
    /// The corners of every picture's squares, as `SkyRenderer.setPictureGrids` wants them, and the same for the constellation drawings.
    var pictures: [SIMD3<Float>] = []
    var artwork: [SIMD3<Float>] = []

    @concurrent static func calculate(_ engine: AstronomyEngine, _ catalogue: StarCatalogue, _ constellations: ConstellationCatalogue?,
                                               _ deepSky: DeepSkyCatalogue?, _ pictures: PictureCatalogue?, _ artwork: ConstellationArtwork?, _ date: Date,
                                               _ place: GeographicLocation?) async -> Result<SkyDirections, any Error> {
        Result {
            let time = engine.time(at: date)
            var result = SkyDirections(stars: try engine.directions(of: catalogue.stars, at: time, from: place))
            if let deepSky { result.deepSky = try engine.directions(of: deepSky.objects.map(\.direction), at: time, from: place) }
            if let pictures { result.pictures = try engine.directions(of: pictures.pictures.flatMap { corners(at: $0.direction) }, at: time, from: place) }
            if let artwork {
                let index = Dictionary(uniqueKeysWithValues: catalogue.stars.enumerated().map { ($1.id, $0) })
                result.artwork = artwork.drawings.flatMap { drawing -> [SIMD3<Float>] in
                    let stars = drawing.anchors.compactMap { index[$0.star] }.map { SIMD3<Double>(result.stars[$0]) }
                    // An empty place keeps the others in order.
                    guard stars.count == 3 else { return Array(repeating: SIMD3(0, 0, 1), count: (SkyScene.pictureSquares + 1) * (SkyScene.pictureSquares + 1)) }
                    let toSky = drawing.placement(stars: stars)
                    return corners(at: { u, v in simd_normalize(toSky * SIMD3((u + 1) / 2, (v + 1) / 2, 1)) }).map { SIMD3<Float>($0) }
                }
            }
            guard let constellations else { return result }
            result.borders = try engine.directions(of: constellations.borders, at: time, from: place)
            let needed = Set(constellations.constellations.flatMap { $0.figure.flatMap { [$0.x, $0.y] } })
            let starAt = Dictionary(uniqueKeysWithValues: catalogue.stars.enumerated().filter { needed.contains($1.id) }.map { ($1.id, SIMD3<Double>(result.stars[$0])) })
            for constellation in constellations.constellations {
                for pair in constellation.figure {
                    if let from = starAt[pair.x], let to = starAt[pair.y] { result.figures += Self.pieces(from, to) }
                }
                let stars = Set(constellation.figure.flatMap { [$0.x, $0.y] }).sorted().compactMap { starAt[$0] }
                result.constellations.append(Self.labelPlace(for: constellation, among: stars, in: constellations))
            }
            return result
        }
    }

    /// Row by row from the top left. `u` and `v` run from -1 to 1.
    static func corners(at direction: (_ u: Double, _ v: Double) -> SIMD3<Double>) -> [SIMD3<Double>] {
        let side = SkyScene.pictureSquares
        return (0...side).flatMap { row in (0...side).map { direction(Double($0) / Double(side) * 2 - 1, Double(row) / Double(side) * 2 - 1) } }
    }

    /// Follows the shortest path across the sky in steps of at most 2°.
    static func pieces(_ from: SIMD3<Double>, _ to: SIMD3<Double>) -> [SIMD3<Float>] {
        let angle = 2 * asin(min(1, simd_length(from - to) / 2))
        let count = max(1, Int((angle * 90 / .pi).rounded(.up)))
        guard count > 1 else { return [SIMD3<Float>(from), SIMD3<Float>(to)] }
        let points = (0...count).map { step -> SIMD3<Float> in
            let t = Double(step) / Double(count)
            return SIMD3<Float>((from * sin((1 - t) * angle) + to * sin(t * angle)) / sin(angle))
        }
        return zip(points, points.dropFirst()).flatMap { [$0, $1] }
    }

    /// The middle of the figure, or its star nearest to there if the middle lies in a neighbour. Serpens is in two parts.
    private static func labelPlace(for constellation: Constellation, among stars: [SIMD3<Double>], in all: ConstellationCatalogue) -> SIMD3<Double> {
        let middle = simd_normalize(stars.reduce(.zero, +))
        func isInside(_ direction: SIMD3<Double>) -> Bool { all.constellation(at: direction).id == constellation.id }
        if isInside(middle) { return middle }
        return stars.filter(isInside).max { simd_dot($0, middle) < simd_dot($1, middle) } ?? middle
    }
}
