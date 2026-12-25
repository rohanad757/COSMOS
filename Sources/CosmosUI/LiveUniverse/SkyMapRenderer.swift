import CosmosAstronomy
import CosmosCore
import CosmosRendering
import Foundation

/// Sets up the renderer of the sky map. Large files load later; one that is unusable leaves its part out and the map working.
@MainActor enum SkyMapRenderer {
    /// What to do when the model has another landscape or has finished calculating the air.
    struct SceneryUpdates { let landscape: (Landscape) -> Void, air: () -> Void }

    static func make(model: SkyMapModel, files: AppEnvironment) throws -> (SkyRenderer, SceneryUpdates) {
        let metal = try MetalContext(shaderSource: files.skyShaderSource())
        func store(_ width: Int, _ what: String, _ locate: @escaping (String) throws -> URL) -> SurfaceMapStore {
            let store = SurfaceMapStore(context: metal, smallWidth: width, locate: locate)
            store.changed = { [weak model] in model?.requestDraw() }
            store.failed = { [weak model] name, error in model?.problem = "The \(what) “\(name)” could not be opened. \(error)" }
            return store
        }
        let stars = model.catalogue.stars.map { SIMD4(StarColour.linearRGB(colourIndex: $0.colourIndex), Float($0.magnitude)) }
        let renderer = try SkyRenderer(context: metal, stars: stars, survey: survey(model, files, metal), maps: store(1_024, "surface map", files.surfaceMap))

        func load(_ what: String, _ action: @escaping @MainActor () async throws -> Void) {
            Task { [weak model] in
                do { try await action() } catch { model?.problem = "\(what) could not be opened. \(error)" }
                model?.requestDraw()
            }
        }
        func showLandscape(_ landscape: Landscape) {
            guard landscape.place != nil else {
                renderer.landscape = nil
                return
            }
            load("The landscape") { [weak model] in
                let photo = try await SpaceTextures.compressed(contentsOf: files.landscape("\(landscape.rawValue).astc"), device: metal.device)
                if model?.landscape == landscape { renderer.landscape = photo }
            }
        }
        func showAir() {
            guard let atmosphere = model.atmosphere else { return }
            do {
                try renderer.setAir(logLuminance: atmosphere.logLuminance, size: (SkyAtmosphere.size.azimuth, SkyAtmosphere.size.altitude, SkyAtmosphere.size.sun),
                                    transmittance: atmosphere.transmittance)
            } catch { model.problem = "The daylight could not be prepared. \(error)" }
        }
        showLandscape(model.landscape)
        showAir()
        load("The Milky Way") { renderer.skyMap = try await SpaceTextures.compressed(contentsOf: files.spaceFile("milky-way.astc"), device: metal.device) }
        load("Saturn’s rings") { renderer.ringScan = try SpaceTextures.ringScan(contentsOf: files.spaceFile("saturn-rings.png"), context: metal) }
        if let drawings = model.scenery.artwork?.drawings {
            load("The constellation drawings") {
                renderer.drawings = try await SpaceTextures.drawings(contentsOf: drawings.map { try files.artwork("\($0.file).png") }, device: metal.device, queue: metal.queue)
            }
        }
        return (renderer, SceneryUpdates(landscape: showLandscape, air: showAir))
    }

    private static func survey(_ model: SkyMapModel, _ files: AppEnvironment, _ metal: MetalContext) -> SurveyTextures? {
        let map: SurveyMap
        do { map = try SurveyMap(contentsOf: files.survey()) } catch {
            model.problem = "The images of the sky could not be opened. \(error)"
            return nil
        }
        let textures = SurveyTextures(context: metal, builtIn: map.orders) { [weak model, detail = model.surveyDetail] tile in
            if let image = map.image(tile) { return image }
            guard let detail else { return nil }
            let image = await detail.image(order: tile.order, index: tile.index), problem = await detail.problem
            await MainActor.run { if model?.surveyProblem != problem { model?.surveyProblem = problem } }
            return image
        }
        textures.changed = { [weak model] in model?.requestDraw() }
        return textures
    }
}
