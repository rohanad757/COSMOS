@testable import CosmosAstronomy
import CosmosCore
import Foundation
import simd
import Testing

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let catalogue = Result { try ConstellationCatalogue(contentsOf: root.appending(path: "Resources/Constellations/constellations.json")) }
private let stars = Result { try StarCatalogue(contentsOf: root.appending(path: "Resources/Stars/hipparcos.stars")) }

@Suite struct ConstellationTests {
    /// One star of the IAU's own list, which prints the constellation. The list was not used to make our file.
    private struct NamedStar { let name: String, constellation: String, number: Int?, place: EquatorialCoordinates }

    private func officialList() throws -> [NamedStar] {
        let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/star-names-2022.csv")
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("#") }.map { line in
            let f = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            return NamedStar(name: f[0], constellation: f[1], number: Int(f[2]),
                             place: EquatorialCoordinates(rightAscension: try #require(Double(f[3])), declination: try #require(Double(f[4]))))
        }
    }

    @Test func everyStarOfTheOfficialListIsInItsConstellation() throws {
        let list = try officialList(), catalogue = try catalogue.get()
        #expect(list.count == 451)
        for star in list { #expect(catalogue.constellation(at: star.place).id == star.constellation, "\(star.name)") }
    }

    @Test func namesMatchTheOfficialList() throws {
        let names = try catalogue.get().starNames
        let different = try officialList().filter { star in star.number.map { names[$0] != star.name } ?? false }
        // Adopted on 2026-12-10 for the brighter star of the pair, which the older list calls Mesarthim.
        #expect(different.map(\.name) == ["Mesarthim"] && names[8_832] == "Ashvini")
        #expect(names.count == 618)
    }

    @Test func everyNamedOrJoinedStarIsInTheCatalogue() throws {
        let numbers = Set(try stars.get().stars.map(\.id)), catalogue = try catalogue.get()
        #expect(numbers.isSuperset(of: catalogue.starNames.keys))
        for constellation in catalogue.constellations {
            #expect(!constellation.figure.isEmpty)
            #expect(constellation.figure.allSatisfy { numbers.contains($0.x) && numbers.contains($0.y) && $0.x != $0.y })
        }
        let named = try stars.get().named(catalogue.starNames)
        #expect(named.stars[0].displayName == "Sirius")
        #expect(named.stars.count { $0.name != nil } == 618)
    }

    /// Published areas, and together exactly the whole sky.
    @Test func areasAreRight() throws {
        let all = try catalogue.get().constellations
        for (id, area) in ["Hya": 1_302.844, "Ori": 594.120, "Cru": 68.447] {
            #expect(abs(try #require(all.first { $0.id == id }).area - area) < 0.001)
        }
        let total = all.map(\.area).reduce(0, +), sphere = 4 * Double.pi * pow(180 / Double.pi, 2)
        #expect(abs(total - sphere) < 1e-6)
    }

    @Test func polesBelongToTheirConstellations() throws {
        let catalogue = try catalogue.get()
        #expect(catalogue.constellation(at: SIMD3(0, 0, 1)).id == "UMi")
        #expect(catalogue.constellation(at: SIMD3(0, 0, -1)).id == "Oct")
    }

    /// Stepping a little to either side of a border must give two different constellations.
    @Test func bordersSeparateNeighbours() throws {
        let catalogue = try catalogue.get(), borders = catalogue.borders
        #expect(borders.count % 2 == 0)
        for index in stride(from: 0, to: borders.count, by: 2) {
            let (a, b) = (borders[index], borders[index + 1])
            #expect(simd_length(a - b) < 0.0088)
            let across = simd_normalize(simd_cross(a, b)) * 1e-4, middle = simd_normalize(a + b)
            #expect(catalogue.constellation(at: simd_normalize(middle + across)).id != catalogue.constellation(at: simd_normalize(middle - across)).id)
        }
    }

    @Test func damagedFilesAreRefused() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "cosmos-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        for text in ["", "{}", #"{"constellations":[],"borders":[],"starNames":{}}"#] {
            try Data(text.utf8).write(to: file)
            #expect(throws: (any Error).self) { try ConstellationCatalogue(contentsOf: file) }
        }
    }
}
