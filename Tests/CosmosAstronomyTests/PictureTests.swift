@testable import CosmosAstronomy
import Foundation
import ImageIO
import simd
import Testing

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let folder = root.appending(path: "Resources/Pictures")
private let catalogue = Result { try PictureCatalogue(contentsOf: folder.appending(path: "pictures.json")) }
private let deepSky = Result { try DeepSkyCatalogue(contentsOf: root.appending(path: "Resources/DeepSky/deep-sky.json")) }

private func direction(_ ra: Double, _ dec: Double) -> SIMD3<Double> {
    let (a, d) = (ra * .pi / 180, dec * .pi / 180)
    return SIMD3(cos(d) * cos(a), cos(d) * sin(a), sin(d))
}
/// Arcseconds.
private func gap(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { 2 * asin(simd_length(a - b) / 2) * 180 / .pi * 3_600 }

@Suite struct PictureTests {
    /// Gaia and Hipparcos stars that were kept out when the pictures were placed. A mirrored, turned or shifted picture fails.
    @Test func starsLieWhereTheCataloguesSay() throws {
        let lines = try String(contentsOf: root.appending(path: "Tests/CosmosAstronomyTests/Fixtures/picture-stars.csv"), encoding: .utf8)
            .split(separator: "\n").filter { !$0.hasPrefix("#") }.map { $0.split(separator: ",") }
        var worst = 0.0, seen = Set<String>()
        for line in lines {
            let picture = try #require(try catalogue.get().pictures.first { $0.id == line[0] }), values = line[1...].compactMap { Double($0) }
            let off = gap(picture.direction(u: values[2], v: values[3]), direction(values[0], values[1]))
            #expect(off < picture.width * 3_600 * 0.002, "\(picture.id) is off by \(off)″")
            worst = max(worst, off)
            seen.insert(picture.id)
        }
        print("PICTURES \(lines.count) stars in \(seen.count) pictures, worst \(worst)″")
        #expect(lines.count > 150 && seen.count == 35)
        // Too few stars for that in the Cat's Eye Nebula: its central star is where the catalogue puts the nebula.
        let cat = try #require(try catalogue.get().pictures.first { $0.id == "heic0414a" })
        #expect(gap(cat.direction(u: 351 / 350.0 - 1, v: 354 / 350.0 - 1), direction(269.63915, 66.63299)) < 1)
    }

    /// Every picture has a file of the right shape and shows the objects it is said to show.
    @Test func filesAndObjectsBelongToThePictures() throws {
        let pictures = try catalogue.get().pictures, objects = try deepSky.get()
        #expect(pictures.count == 36 && Set(pictures.map(\.id)).count == 36)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".jpg") }) == Set(pictures.map { "\($0.id).jpg" }))
        for picture in pictures {
            let source = try #require(CGImageSourceCreateWithURL(folder.appending(path: "\(picture.id).jpg") as CFURL, nil))
            let details = try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
            let width = try #require(details[kCGImagePropertyPixelWidth] as? Double), height = try #require(details[kCGImagePropertyPixelHeight] as? Double)
            #expect(max(width, height) <= 2_048)
            #expect(abs(width / height / (picture.width / picture.height) - 1) < 0.02, "\(picture.id)")
            for id in picture.objects {
                let index = try #require(objects.index(ofNumber: id), "\(id)"), place = objects.objects[index].direction
                let corners = [(-1, -1), (1, -1), (1, 1), (-1, 1)].map { picture.direction(u: $0.0, v: $0.1) }
                // Inside when it lies on the same side of all four edges.
                let sides = zip(corners, corners[1...] + corners[..<1]).map { simd_dot(simd_cross($0, $1), place) > 0 }
                // The Carina Nebula is far larger than its picture, and its listed middle lies just outside.
                let reach = (objects.objects[index].majorAxis ?? 0) * 30
                #expect(Set(sides).count == 1 || gap(place, picture.direction(u: 0, v: 0)) < reach, "\(id) is outside \(picture.id)")
            }
        }
    }

    /// The licence requires the credit, a link and a note of the changes.
    @Test func creditsAreComplete() throws {
        let notes = try String(contentsOf: folder.appending(path: "SOURCE.md"), encoding: .utf8)
        for picture in try catalogue.get().pictures {
            #expect(["ESO", "NASA", "ESA", "NOIRLab", "European Space Agency"].contains { picture.credit.contains($0) }, "\(picture.id)")
            #expect(["esahubble.org", "www.eso.org", "noirlab.edu"].contains(picture.page.host()) && picture.page.path().contains(picture.id))
            #expect(notes.contains(picture.credit) && !picture.telescope.isEmpty && !picture.light.isEmpty)
        }
        #expect(notes.contains("**Changes:**") && notes.contains("creativecommons.org/licenses/by/4.0"))
        for id in ["eso1914a", "eso1714a", "eso1302a"] {
            #expect(try catalogue.get().pictures.first { $0.id == id }?.light.contains("infrared only") == true)
        }
    }

    @Test func rejectsDamagedFiles() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        for text in ["[]", "[{}]", "no"] {
            try Data(text.utf8).write(to: url)
            #expect(throws: (any Error).self) { try PictureCatalogue(contentsOf: url) }
        }
    }
}
