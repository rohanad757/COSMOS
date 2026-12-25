import CosmosAstronomy
import CosmosCore
import CosmosRendering
@testable import CosmosUI
import Foundation
import simd
import Testing

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let resources = root.appending(path: "Resources")
private let engine = Result {
    AstronomyEngine(kernel: try SPKKernel(contentsOf: resources.appending(path: "Ephemeris/de440s.bsp")),
                    earthOrientation: try EarthOrientationTable(contentsOf: resources.appending(path: "EarthOrientation/finals2000A.all")))
}
private let catalogue = Result { try StarCatalogue(contentsOf: resources.appending(path: "Stars/hipparcos.stars")) }
private let deepSky = Result { try DeepSkyCatalogue(contentsOf: resources.appending(path: "DeepSky/deep-sky.json")) }
private let pictures = Result { try PictureCatalogue(contentsOf: resources.appending(path: "Pictures/pictures.json")) }
private let size = CGSize(width: 1_000, height: 700)
private let greenwich = GeographicLocation(latitude: 51.4779, longitude: 0)
private let evening = Date(timeIntervalSince1970: 1_798_149_600)

@MainActor @Suite struct PictureMapTests {
    private func model(at place: GeographicLocation?) async throws -> SkyMapModel {
        let model = SkyMapModel(engine: try engine.get(), catalogue: try catalogue.get(), constellations: nil, deepSky: try deepSky.get(),
                                pictures: try pictures.get(), place: place)
        model.setDate(evening)
        model.setRate(0)
        _ = try model.scene(size: size)
        await model.finishRefreshing()
        return model
    }

    private func renderer(for model: SkyMapModel) throws -> (SkyRenderer, SurfaceMapStore) {
        let context = try MetalContext(shaderSource: String(contentsOf: resources.appending(path: "Shaders/Sky.metal"), encoding: .utf8))
        let store = SurfaceMapStore(context: context, smallWidth: 512) { resources.appending(path: "Pictures/\($0).jpg") }
        store.failed = { name, error in Issue.record("\(name): \(error)") }
        let stars = try catalogue.get().stars.map { SIMD4(StarColour.linearRGB(colourIndex: $0.colourIndex), Float($0.magnitude)) }
        let renderer = try SkyRenderer(context: context, stars: stars, pictures: store)
        renderer.setDirections(model.directions.stars)
        renderer.setPictureGrids(model.directions.pictures)
        return (renderer, store)
    }

    private func object(_ picture: TelescopePicture) throws -> SkyObject {
        .deepSky(try #require(try deepSky.get().index(ofNumber: picture.objects[0])))
    }

    private func look(_ model: SkyMapModel, at picture: TelescopePicture, filling part: Double = 0.95) throws {
        model.follow(try object(picture))
        _ = try model.scene(size: size, now: .now + 5)
        model.stopFollowing()
        model.zoom(by: model.camera.fieldOfView / (max(picture.height, picture.width * 0.7) / part))
    }

    /// Draws every picture on the finished map and looks for light exactly where Gaia has stars, along the whole path:
    /// placement, aberration, refraction, projection and the GPU.
    @Test(arguments: [greenwich, nil])
    func starsInPicturesAppearAtTheirPlaceOnTheMap(place: GeographicLocation?) async throws {
        let model = try await model(at: place), (renderer, store) = try renderer(for: model), view = SkyView(try engine.get().snapshot(at: engine.get().time(at: evening), from: place).frame)
        model.options = [.telescopePictures]
        let checks = try String(contentsOf: root.appending(path: "Tests/CosmosAstronomyTests/Fixtures/picture-stars.csv"), encoding: .utf8)
            .split(separator: "\n").filter { !$0.hasPrefix("#") }.map { $0.split(separator: ",") }
        var found = 0, total = 0
        for picture in try pictures.get().pictures {
            try look(model, at: picture)
            var scene = try model.scene(size: size)
            scene.faintestMagnitude = -9 // none of the map's own stars
            scene.sprites = []
            scene.labels = []
            #expect(scene.pictures.contains { $0.name == picture.id && $0.opacity == 1 }, "\(picture.id)")
            for _ in 0..<2 { _ = try renderer.render(scene, size: size, scale: 2); await store.finishLoading() }
            let pixels = try renderer.render(scene, size: size, scale: 2).pixels, width = Int(size.width) * 2, height = Int(size.height) * 2
            func light(_ x: Int, _ y: Int) -> Int { (0..<3).reduce(0) { $0 + Int(pixels[(y * width + x) * 4 + $1]) } }
            var here = 0, count = 0
            for line in checks where line[0] == picture.id {
                let v = line[1...].compactMap { Double($0) }, ra = v[0] * .pi / 180, dec = v[1] * .pi / 180
                let star = try engine.get().directions(of: [SIMD3(cos(dec) * cos(ra), cos(dec) * sin(ra), sin(dec))], at: engine.get().time(at: evening), from: place)[0]
                guard let point = model.camera.project(view.seen(SIMD3<Double>(star)), in: size) else { continue }
                let x = Int(point.x * 2), y = Int(point.y * 2)
                guard x > 20, y > 20, x < width - 20, y < height - 20 else { continue }
                let centre = (-2...2).flatMap { dy in (-2...2).map { light(x + $0, y + dy) } }.max() ?? 0
                let around = (0..<48).map { light(x + Int(14 * cos(Double($0) / 48 * 2 * .pi)), y + Int(14 * sin(Double($0) / 48 * 2 * .pi))) }.sorted()
                count += 1
                if centre > around[36] + 12 { here += 1 }
            }
            if count >= 4 { #expect(here * 2 > count, "\(picture.id): \(here) of \(count)") }
            found += here
            total += count
        }
        print("PICTURE STARS \(found) of \(total), textures \(store.memory / 1_000_000) MB")
        #expect(total > 100 && Double(found) > Double(total) * 0.85)
        #expect(store.memory < 200_000_000)
    }

    @Test func picturesFadeInAndReplaceTheOutline() async throws {
        let model = try await model(at: nil), picture = try #require(try pictures.get().pictures.first { $0.id == "heic1310a" })
        model.options = [.telescopePictures, .deepSky]
        try look(model, at: picture)
        #expect(try model.scene(size: size).pictures.map(\.name) == ["heic1310a"])
        // The small galaxy IC 1296 beside the nebula keeps its outline.
        func isRing(_ mark: SkyScene.Mark) -> Bool { hypot(mark.centre.x - 500, mark.centre.y - 350) < 40 }
        let scene = try model.scene(size: size), name = try #require(scene.labels.first { $0.text == "Ring Nebula" })
        #expect(!scene.marks.contains(where: isRing) && !scene.sprites.contains { $0.kind == .ring })
        let edge = try #require(model.edge(ofPicture: scene.pictures[0].grid, view: SkyView(engine.get().snapshot(at: engine.get().time(at: evening), from: nil).frame),
                                           camera: scene.camera, size: size))
        #expect(name.anchor.y > edge.boundingBoxOfPath.maxY) // below the picture, not across it
        #expect(model.pictureCredits == [picture.credit])
        #expect(model.object(at: CGPoint(x: 560, y: 380)) == (try object(picture)))
        model.zoom(by: 0.01)
        #expect(try model.scene(size: size).pictures.contains { $0.name == "heic1310a" } == false)
        #expect(!model.pictureCredits.contains(picture.credit))
        model.zoom(by: 100)
        model.options = [.deepSky]
        #expect(try model.scene(size: size).pictures.isEmpty && model.scene(size: size).marks.contains(where: isRing))
        #expect(model.pictureCredits.isEmpty)
        // With outlines off, a picture can still be clicked.
        model.options = [.telescopePictures]
        _ = try model.scene(size: size)
        #expect(model.object(at: CGPoint(x: 560, y: 380)) == (try object(picture)))
        #expect(model.picture(of: try object(picture)) == picture && model.picture(of: .body(.mars)) == nil)
    }

    @Test func onlyPicturesInViewKeepTheirFullVersion() async throws {
        let model = try await model(at: nil), (renderer, store) = try renderer(for: model)
        model.options = [.telescopePictures]
        func show(_ id: String) async throws -> Int {
            try look(model, at: try #require(try pictures.get().pictures.first { $0.id == id }))
            for _ in 0..<3 { _ = try renderer.render(model.scene(size: size), size: size, scale: 2); await store.finishLoading() }
            return store.memory
        }
        let one = try await show("eso0907a"), two = try await show("noao-m31")
        #expect(one > 10_000_000 && two < one * 2)
        model.zoom(by: 0.001)
        _ = try renderer.render(model.scene(size: size), size: size, scale: 2)
        #expect(store.memory < 10_000_000)
    }

    /// Draws some pictures with the finished map around them, and measures one frame.
    @Test func drawsPicturesAmongTheStars() async throws {
        let model = try await model(at: nil), (renderer, store) = try renderer(for: model)
        model.options = SkyOptions.standard
        for (id, part) in [("noao-m31", 0.7), ("eso1723a", 0.7), ("eso1914a", 0.6), ("noao-m45", 0.8), ("eso0202a", 0.8), ("heic0506a", 0.8), ("eso0905a", 0.8), ("eso0936a", 0.4)] {
            try look(model, at: try #require(try pictures.get().pictures.first { $0.id == id }), filling: part)
            for _ in 0..<2 { _ = try renderer.render(model.scene(size: size), size: size, scale: 2); await store.finishLoading() }
            let start = ContinuousClock.now, scene = try model.scene(size: size), cpu = ContinuousClock.now - start
            let result = try renderer.render(scene, size: size, scale: 2)
            print("PICTURE FRAME \(id) cpu \(cpu) gpu \(result.gpuTime * 1_000) ms, \(scene.pictures.count) pictures")
            #expect(result.gpuTime < 0.012)
            guard let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] else { continue }
            try Data(result.pixels).write(to: URL(filePath: folder).appending(path: "ss-pic-\(id).bgra"))
        }
    }
}
