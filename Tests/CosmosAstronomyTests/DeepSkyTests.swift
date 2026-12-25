@testable import CosmosAstronomy
import CosmosCore
import Foundation
import simd
import Testing

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let catalogue = Result { try DeepSkyCatalogue(contentsOf: root.appending(path: "Resources/DeepSky/deep-sky.json")) }
private let constellations = Result { try ConstellationCatalogue(contentsOf: root.appending(path: "Resources/Constellations/constellations.json")) }

@Suite struct DeepSkyTests {
    private func object(_ number: String) throws -> DeepSkyObject {
        let catalogue = try catalogue.get()
        return catalogue.objects[try #require(catalogue.index(ofNumber: number), "\(number)")]
    }

    /// Well-known positions, to the nearest few arcminutes.
    @Test(arguments: [("M31", 10.68, 41.27, "And", DeepSkyObject.Kind.galaxy), ("M42", 83.82, -5.39, "Ori", .clusterWithNebula),
                      ("M13", 250.42, 36.46, "Her", .globularCluster), ("M45", 56.87, 24.11, "Tau", .openCluster),
                      ("M57", 283.40, 33.03, "Lyr", .planetaryNebula), ("NGC 5139", 201.70, -47.48, "Cen", .globularCluster),
                      ("M87", 187.71, 12.39, "Vir", .galaxy), ("B 33", 85.25, -2.46, "Ori", .darkNebula)])
    func famousObjectsAreInTheRightPlace(number: String, ra: Double, dec: Double, constellation: String, kind: DeepSkyObject.Kind) throws {
        let object = try object(number == "B 33" ? "Barnard 33" : number)
        #expect(abs(object.rightAscension - ra) < 0.05 && abs(object.declination - dec) < 0.05 && object.kind == kind)
        #expect(try constellations.get().constellation(at: object.direction).id == constellation)
    }

    @Test func messierObjectsAreComplete() throws {
        let found = Set(try catalogue.get().objects.compactMap(\.messier))
        // M40 is a double star; M102 is listed as a second sighting of M101.
        #expect(Set(1...110).subtracting(found) == [40, 102])
        #expect(try object("M 102").id == "NGC 5457")
    }

    @Test func numbersAreFoundHoweverTheyAreTyped() throws {
        for text in ["M31", "m 31", "Messier 31", "NGC 224", "ngc224"] { #expect(try object(text).names.first == "Andromeda Galaxy") }
        #expect(try object("NGC 4884").id == "NGC 4889") // a duplicate entry
        #expect(try catalogue.get().index(ofNumber: "NGC 99999") == nil)
    }

    /// Each method against a value measured another way.
    @Test func distancesAreReasonable() throws {
        // Pleiades: 136 parsecs from radio interferometry (Melis and others, 2014).
        let pleiades = try object("M45"), omega = try object("NGC 5139")
        #expect(abs(try #require(pleiades.distance) - 444) < 10)
        #expect(pleiades.distanceMethod == .parallax)
        #expect(omega.distance == 17_000 && omega.distanceMethod == .harris)
        // The Coma cluster of galaxies is about 100 megaparsecs away.
        let coma = try object("NGC 4889")
        #expect(coma.distanceMethod == .redshift)
        #expect(abs(try #require(coma.distance) / 326e6 - 1) < 0.1)
        // Too near for its redshift to say anything: Andromeda is even approaching.
        #expect(try object("M31").distance == nil)
        for object in try catalogue.get().objects where object.distanceMethod == .redshift { #expect(object.kind == .galaxy && object.distance! > 1e8) }
    }

    @Test func doubtfulValuesAreWithheld() throws {
        #expect(try object("NGC 5139").magnitude == .visual(3.68)) // 5.33 in OpenNGC
        #expect(try object("NGC 5138").magnitude == .doubtful)
        #expect(try object("M88").magnitude == .blue(10.24))
        #expect(try object("Barnard 33").magnitude == .unknown)
        #expect(try object("NGC 6960").majorAxis == nil) // the size given is that of the whole Veil Nebula
    }

    @Test func damagedFilesAreRefused() throws {
        for text in ["", "[]", #"[{"id":"X 1","kind":"G","ra":400,"dec":0}]"#, #"[{"id":"X 1","kind":"G","ra":1,"dec":0,"distance":5}]"#,
                     #"[{"id":"X 1","kind":"G","ra":1,"dec":0,"size":[]}]"#, #"[{"id":"X 1","kind":"Planet","ra":1,"dec":0}]"#] {
            let url = URL.temporaryDirectory.appending(path: "deep-sky-\(UUID()).json")
            defer { try? FileManager.default.removeItem(at: url) }
            try Data(text.utf8).write(to: url)
            #expect(throws: (any Error).self) { try DeepSkyCatalogue(contentsOf: url) }
        }
    }
}
