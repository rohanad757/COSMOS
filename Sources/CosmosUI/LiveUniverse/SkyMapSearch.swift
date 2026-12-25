import CosmosAstronomy
import Foundation

extension SkyMapModel {
    func name(of object: SkyObject) -> String {
        switch object {
        case .body(let body): body.name
        case .star(let index): catalogue.stars[index].displayName
        case .constellation(let index): constellations?.constellations[index].name ?? ""
        case .deepSky(let index): deepSky?.objects[index].displayName ?? ""
        case .deepStar(let index): scenery.deepStars?.star(index).designation ?? ""
        }
    }

    /// Solar system bodies, constellations and named stars by any part of the name, other stars by Hipparcos number.
    /// Constellations also by meaning ("Great Bear") and abbreviation ("UMa"). Galaxies, nebulae and clusters by name or by
    /// catalogue number, such as "M31" or "NGC 224".
    func search(_ text: String) -> [SkyObject] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        let bodies = SolarSystemBody.seenFromEarth.filter { $0.name.localizedStandardContains(text) }.map(SkyObject.body)
        let groups = (constellations?.constellations ?? []).enumerated().filter { _, constellation in
            constellation.name.localizedStandardContains(text) || constellation.id.lowercased() == text.lowercased()
                || constellation.meaning?.localizedStandardContains(text) == true
        }.map { SkyObject.constellation($0.offset) }
        let stars = namedStars.filter { catalogue.stars[$0].name?.localizedStandardContains(text) == true }.map(SkyObject.star)
        let deep = namedDeepSky.filter { index in
            deepSky?.objects[index].names.contains { $0.localizedStandardContains(text) } == true
        }.map(SkyObject.deepSky)
        if let index = deepSky?.index(ofNumber: text) { return [.deepSky(index)] }
        if let star = scenery.deepStars?.star(named: text) { return [.deepStar(star.index)] }
        let digits = text.uppercased().hasPrefix("HIP") ? text.dropFirst(3).trimmingCharacters(in: .whitespaces) : text
        let numbered = Int(digits).flatMap { indexByNumber[$0] }.map { [SkyObject.star($0)] } ?? []
        // Names starting with the text come first.
        let named = bodies + groups + stars + deep, first = named.filter { name(of: $0).range(of: text, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }
        return first + named.filter { !first.contains($0) } + numbered.filter { !stars.contains($0) }
    }
}
