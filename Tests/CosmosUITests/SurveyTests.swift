import CosmosAstronomy
import CosmosCore
import CosmosMissions
import CosmosRendering
@testable import CosmosUI
import Foundation
import simd
import Testing

private let size = CGSize(width: 1_000, height: 700)
private let greenwich = GeographicLocation(latitude: 51.4779, longitude: 0)
private let evening = Date(timeIntervalSince1970: 1_799_442_000) // 2027-01-08T21:00:00Z

/// The real sky in Live Universe, from the images that are built in.
@MainActor @Suite struct SurveyTests {
    private func model(at place: GeographicLocation?, detail: TileDownloader? = nil) async throws -> SkyMapModel {
        let model = SkyMapModel(engine: try RealFiles.engine.get(), catalogue: try RealFiles.stars.get(), constellations: nil, deepSky: try RealFiles.deepSky.get(), surveyDetail: detail, place: place)
        model.setDate(evening)
        model.setRate(0)
        _ = try model.scene(size: size)
        await model.finishRefreshing()
        return model
    }

    private func survey(finer: @escaping @Sendable (SkyTile) async -> Data? = { _ in nil }) throws -> (SkyRenderer, SurveyTextures) {
        let context = try MetalContext(shaderSource: ShaderSource.sky.text(in: RealFiles.resources.appending(path: "Shaders")))
        let map = try SurveyMap(contentsOf: RealFiles.resources.appending(path: "Survey/dss2.tiles"))
        let textures = SurveyTextures(context: context, builtIn: map.orders) { tile in if let image = map.image(tile) { image } else { await finer(tile) } }
        return (try SkyRenderer(context: context, stars: [SIMD4(1, 1, 1, 30)], survey: textures), textures)
    }

    private func load(_ scene: SkyScene, _ renderer: SkyRenderer, _ textures: SurveyTextures) async throws -> [UInt8] {
        for _ in 0..<40 { _ = try renderer.render(scene, size: size, scale: 2); await textures.finishLoading() }
        return try renderer.render(scene, size: size, scale: 2).pixels
    }

    /// Draws the survey alone, as the finished map does, and looks for light exactly where the catalogue has bright stars. A tile that is
    /// mirrored, turned or in the wrong place fails, and so does a wrong path through aberration, refraction and projection.
    @Test(arguments: [greenwich, nil]) func starsInTheImagesAreWhereTheCatalogueHasThem(place: GeographicLocation?) async throws {
        let model = try await model(at: place), (renderer, textures) = try survey(), stars = try RealFiles.stars.get().stars
        model.options = [.skySurvey]
        var found = 0, total = 0
        for (longitude, latitude) in [(20.0, 45.0), (110, 60), (200, 40), (290, 50), (180, 25)] {
            model.stopFollowing()
            let camera = SkyCamera(longitude: longitude, latitude: latitude, fieldOfView: 20), view = SkyView(try model.engine.snapshot(at: model.engine.time(at: evening), from: place).frame)
            // The scene of the app, turned to the wanted place.
            var scene = try model.scene(size: size)
            scene.camera = camera
            scene.survey = SkySurvey.tiles(order: 3, view: view, camera: camera, size: size, hidesBelowHorizon: false)
            (scene.surveyStrength, scene.air, scene.sprites, scene.labels, scene.showsGround, scene.globes, scene.milkyWay) = (1, nil, [], [], false, [], 0)
            let pixels = try await load(scene, renderer, textures), width = Int(size.width) * 2, height = Int(size.height) * 2
            func light(_ x: Int, _ y: Int) -> Int { (0..<3).reduce(0) { $0 + Int(pixels[(y * width + x) * 4 + $1]) } }
            for (index, star) in stars.enumerated().prefix(4_000) where star.magnitude > 4 {
                guard let point = camera.project(view.seen(SIMD3<Double>(model.directions.stars[index])), in: size) else { continue }
                let x = Int(point.x * 2), y = Int(point.y * 2)
                guard x > 24, y > 24, x < width - 24, y < height - 24 else { continue }
                let centre = light(x, y), around = (0..<48).map { light(x + Int(20 * cos(Double($0) / 48 * 2 * .pi)), y + Int(20 * sin(Double($0) / 48 * 2 * .pi))) }.sorted()
                total += 1
                if centre > around[36] + 60 { found += 1 }
            }
        }
        print("SURVEY STARS \(found) of \(total), textures \(textures.memory / 1_000_000) MB")
        #expect(total > 100 && Double(found) > Double(total) * 0.95)
        #expect(textures.memory < 260_000_000)
    }

    /// No gaps and no place covered twice, from the widest view to the closest, anywhere in the sky.
    @Test func tilesCoverThePicture() async throws {
        let view = SkyView(try RealFiles.engine.get().snapshot(at: RealFiles.engine.get().time(at: evening), from: greenwich).frame)
        for (longitude, latitude, field) in [(0.0, 89.0, 60.0), (120, 40, 100), (200, 51.5, 30), (300, 30, 8), (10, 70, 2), (250, 45, 0.3)] {
            let camera = SkyCamera(longitude: longitude, latitude: latitude, fieldOfView: field)
            let order = SkySurvey.order(for: camera, size: size, finest: 9), tiles = SkySurvey.tiles(order: order, view: view, camera: camera, size: size, hidesBelowHorizon: false)
            #expect(tiles.count < 150 && Set(tiles).count == tiles.count, "\(tiles.count) tiles at \(field)°")
            for x in stride(from: 5.0, through: 995, by: 90) {
                for y in stride(from: 5.0, through: 695, by: 69) {
                    // The nearest tile centre belongs to a neighbour at worst, so ask the squares themselves.
                    let target = camera.direction(at: CGPoint(x: x, y: y), in: size), altitude = HorizontalCoordinates(direction: target)
                    let sky = view.fromICRS.transpose * SkyCamera.direction(longitude: -altitude.azimuth, latitude: altitude.altitude - (altitude.refractedAltitude - altitude.altitude))
                    let count = tiles.count { tile in
                        let corners = [(0.0, 0.0), (1, 0), (1, 1), (0, 1)].map { tile.direction(u: $0.0, v: $0.1) }
                        let sides = zip(corners, corners[1...] + corners[..<1]).map { simd_dot(simd_cross($0, $1), sky) / simd_length($0 - $1) }, near = simd_dot(tile.centre, sky) > 0
                        return near && (sides.allSatisfy { $0 > -0.03 * simd_length(corners[0] - corners[2]) } || sides.allSatisfy { $0 < 0.03 * simd_length(corners[0] - corners[2]) })
                    }
                    #expect(count >= 1, "gap at \(x), \(y) in \(field)°")
                }
            }
        }
    }

    /// The survey takes over from the Milky Way and the symbols as the view gets closer, and goes when it is switched off or by day.
    @Test func theRealSkyReplacesSymbols() async throws {
        let model = try await model(at: nil), nebula = SkyObject.deepSky(try #require(try RealFiles.deepSky.get().index(ofNumber: "M42")))
        model.options = [.skySurvey, .deepSky, .milkyWay]
        model.follow(nebula)
        _ = try model.scene(size: size, now: .now + 5)
        model.zoom(by: model.camera.fieldOfView / 120)
        var scene = try model.scene(size: size)
        #expect(scene.surveyStrength == 0 && scene.survey.isEmpty && scene.milkyWay > 0 && !scene.marks.isEmpty && !model.showsSurvey)
        model.zoom(by: 60)
        scene = try model.scene(size: size)
        #expect(scene.surveyStrength == 1 && !scene.survey.isEmpty && scene.milkyWay == 0 && scene.marks.isEmpty && model.showsSurvey)
        // Its name stands below the nebula.
        #expect(try #require(scene.labels.first { $0.text == "Orion Nebula" }).anchor.y > 400)
        // Without permission only what is built in is asked for.
        #expect(scene.survey.allSatisfy { $0.order == 3 })
        model.options = [.deepSky, .milkyWay]
        scene = try model.scene(size: size)
        #expect(scene.survey.isEmpty && scene.milkyWay > 0 && !scene.marks.isEmpty && !model.showsSurvey)
        let day = try await self.model(at: greenwich)
        day.atmosphere = SkyAtmosphere.shared
        day.options = [.skySurvey, .atmosphere]
        day.setDate(Date(timeIntervalSince1970: 1_799_409_600)) // noon
        day.zoom(by: 20)
        #expect(try day.scene(size: size).survey.isEmpty)
    }

    /// Finer tiles are asked for only with permission, and only those in the picture.
    @Test func sharperImagesNeedPermission() async throws {
        let detail = TileDownloader(transport: NoInternet(), folder: nil), model = try await model(at: nil, detail: detail)
        model.options = [.skySurvey]
        model.zoom(by: 40)
        #expect(try model.scene(size: size).survey.allSatisfy { $0.order == 3 })
        await model.allowSurveyDetail(true)
        #expect(try model.scene(size: size).survey.allSatisfy { $0.order > 5 })
        await model.allowSurveyDetail(false)
        #expect(try model.scene(size: size).survey.allSatisfy { $0.order == 3 })
    }

    /// While sharper images are missing, the built-in ones fill their place, and without internet that stays so.
    @Test func coarseImagesFillInForSharperOnes() async throws {
        let asked = Asked(), (renderer, textures) = try survey { tile in await asked.add(tile); return nil }
        let model = try await model(at: nil, detail: TileDownloader(transport: NoInternet(), folder: nil))
        model.options = [.skySurvey]
        await model.allowSurveyDetail(true)
        model.zoom(by: 12)
        let scene = try model.scene(size: size)
        #expect(scene.survey.allSatisfy { $0.order > 4 })
        let pixels = try await load(scene, renderer, textures)
        let lit = stride(from: 0, to: pixels.count, by: 4).count { pixels[$0] > 0 || pixels[$0 + 1] > 0 || pixels[$0 + 2] > 0 }
        #expect(Double(lit) > Double(pixels.count / 4) * 0.98)
        #expect(textures.finestOrder == 3)
        // Each one that failed waits before it is asked for again.
        let tiles = await asked.tiles
        #expect(!tiles.isEmpty && Set(tiles).count == tiles.count && Set(tiles).isSubset(of: Set(scene.survey)))
    }
}

private actor Asked {
    var tiles: [SkyTile] = []
    func add(_ tile: SkyTile) { tiles.append(tile) }
}
