import CosmosAstronomy
import CosmosCore
import CosmosLocation
import CosmosMissions
import CosmosPersistence
@testable import CosmosUI
import CosmosRendering
import Foundation

/// The app's services with the real files of the project and no internet.
enum RealFiles {
    static let resources = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources")

    static let engine = Result {
        AstronomyEngine(kernel: try SPKKernel(contentsOf: resources.appending(path: "Ephemeris/de440s.bsp")),
                        earthOrientation: try EarthOrientationTable(contentsOf: resources.appending(path: "EarthOrientation/finals2000A.all")))
    }
    static let constellations = Result { try ConstellationCatalogue(contentsOf: resources.appending(path: "Constellations/constellations.json")) }
    static let stars = Result { try StarCatalogue(contentsOf: resources.appending(path: "Stars/hipparcos.stars")).named(constellations.get().starNames) }
    static let deepSky = Result { try DeepSkyCatalogue(contentsOf: resources.appending(path: "DeepSky/deep-sky.json")) }
    static let pictures = Result { try PictureCatalogue(contentsOf: resources.appending(path: "Pictures/pictures.json")) }
    static let deepStars = Result { try DeepStarCatalogue(contentsOf: resources.appending(path: "Stars/tycho2.deep")) }

    @MainActor static func environment() throws -> AppEnvironment {
        let resources = resources, shaders = resources.appending(path: "Shaders")
        return AppEnvironment(
            settingsStore: SettingsRepository(database: try SQLiteDatabase(.temporary)), storage: .temporary(reason: "test"),
            shaderSource: { try ShaderSource.selfTest.text(in: shaders) }, skyShaderSource: { try ShaderSource.sky.text(in: shaders) },
            solarSystemShaderSource: { try ShaderSource.solarSystem.text(in: shaders) }, scienceShaderSource: { try ShaderSource.science.text(in: shaders) },
            surfaceMap: { resources.appending(path: "Maps/\($0).jpg") }, spaceFile: { resources.appending(path: "Space/\($0)") },
            ephemeris: { try engine.get() }, starCatalogue: { try stars.get() }, deepStars: { resources.appending(path: "Stars/tycho2.deep") },
            artwork: { resources.appending(path: "Artwork/\($0)") }, landscape: { resources.appending(path: "Landscapes/\($0)") },
            constellations: { try constellations.get() }, deepSky: { try deepSky.get() }, pictures: { try pictures.get() },
            pictureFile: { resources.appending(path: "Pictures/\($0).jpg") }, sciencePicture: { resources.appending(path: "Science/\($0).jpg") },
            makeLocationProvider: { NoLocation() },
            makeDownloader: { Downloader(store: MemoryDownloads(), transport: NoInternet(), isAllowed: false) })
    }
}

@MainActor private final class NoLocation: LocationProvider {
    var onEvent: ((LocationEvent) -> Void)?
    func start() {}
    func stop() {}
}
