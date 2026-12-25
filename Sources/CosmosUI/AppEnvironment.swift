import CosmosAstronomy
import CosmosCore
import CosmosLocation
import CosmosMissions
import CosmosPersistence
import CosmosRendering
import Foundation

/// Creates and holds the app's services. The only place concrete implementations are chosen.
public struct AppEnvironment: Sendable {
    let settingsStore: any SettingsStore
    let storage: StorageStatus
    let shaderSource: @Sendable () throws -> String
    let skyShaderSource: @Sendable () throws -> String
    let solarSystemShaderSource: @Sendable () throws -> String
    let scienceShaderSource: @Sendable () throws -> String
    /// Where the surface map with a name is.
    let surfaceMap: @Sendable (String) throws -> URL
    /// The Milky Way and the scan of Saturn's rings, by their full file names.
    let spaceFile: @Sendable (String) throws -> URL
    let ephemeris: @Sendable () throws -> AstronomyEngine
    let starCatalogue: @Sendable () throws -> StarCatalogue
    /// Where the large catalogue of faint stars is.
    let deepStars: @Sendable () throws -> URL
    /// The constellation drawings and the landscapes, by their full file names.
    let artwork: @Sendable (String) throws -> URL
    let landscape: @Sendable (String) throws -> URL
    let constellations: @Sendable () throws -> ConstellationCatalogue
    let deepSky: @Sendable () throws -> DeepSkyCatalogue
    let pictures: @Sendable () throws -> PictureCatalogue
    /// Where the telescope picture with a name is.
    let pictureFile: @Sendable (String) throws -> URL
    /// Where the picture for Cosmic Science with a name is.
    let sciencePicture: @Sendable (String) throws -> URL
    let makeLocationProvider: @MainActor @Sendable () -> any LocationProvider
    /// The only part of the app that uses the internet.
    let makeDownloader: @Sendable () -> Downloader

    public init(settingsStore: any SettingsStore, storage: StorageStatus,
                shaderSource: @escaping @Sendable () throws -> String,
                skyShaderSource: @escaping @Sendable () throws -> String,
                solarSystemShaderSource: @escaping @Sendable () throws -> String,
                scienceShaderSource: @escaping @Sendable () throws -> String,
                surfaceMap: @escaping @Sendable (String) throws -> URL,
                spaceFile: @escaping @Sendable (String) throws -> URL,
                ephemeris: @escaping @Sendable () throws -> AstronomyEngine,
                starCatalogue: @escaping @Sendable () throws -> StarCatalogue,
                deepStars: @escaping @Sendable () throws -> URL,
                artwork: @escaping @Sendable (String) throws -> URL,
                landscape: @escaping @Sendable (String) throws -> URL,
                constellations: @escaping @Sendable () throws -> ConstellationCatalogue,
                deepSky: @escaping @Sendable () throws -> DeepSkyCatalogue,
                pictures: @escaping @Sendable () throws -> PictureCatalogue,
                pictureFile: @escaping @Sendable (String) throws -> URL,
                sciencePicture: @escaping @Sendable (String) throws -> URL,
                makeLocationProvider: @escaping @MainActor @Sendable () -> any LocationProvider,
                makeDownloader: @escaping @Sendable () -> Downloader) {
        self.settingsStore = settingsStore
        self.storage = storage
        self.shaderSource = shaderSource
        self.skyShaderSource = skyShaderSource
        self.solarSystemShaderSource = solarSystemShaderSource
        self.scienceShaderSource = scienceShaderSource
        self.surfaceMap = surfaceMap
        self.spaceFile = spaceFile
        self.ephemeris = ephemeris
        self.starCatalogue = starCatalogue
        self.deepStars = deepStars
        self.artwork = artwork
        self.landscape = landscape
        self.constellations = constellations
        self.deepSky = deepSky
        self.pictures = pictures
        self.pictureFile = pictureFile
        self.sciencePicture = sciencePicture
        self.makeLocationProvider = makeLocationProvider
        self.makeDownloader = makeDownloader
    }

    private static let installedCopy = InstalledCopy(program: Bundle.main.executableURL ?? Bundle.main.bundleURL)

    public static func live() -> AppEnvironment {
        _ = installedCopy // remembers the program as it is now
        let (database, storage) = openDatabase { try databaseURL() }
        return AppEnvironment(
            settingsStore: SettingsRepository(database: database),
            storage: storage,
            shaderSource: { try ShaderSource.selfTest.text { try resource($0, "metal", in: "Shaders") } },
            skyShaderSource: { try ShaderSource.sky.text { try resource($0, "metal", in: "Shaders") } },
            solarSystemShaderSource: { try ShaderSource.solarSystem.text { try resource($0, "metal", in: "Shaders") } },
            scienceShaderSource: { try ShaderSource.science.text { try resource($0, "metal", in: "Shaders") } },
            surfaceMap: { try resource($0, "jpg", in: "Maps") },
            spaceFile: { try resource(($0 as NSString).deletingPathExtension, ($0 as NSString).pathExtension, in: "Space") },
            ephemeris: {
                AstronomyEngine(kernel: try SPKKernel(contentsOf: resource("de440s", "bsp", in: "Ephemeris")),
                                earthOrientation: try EarthOrientationTable(contentsOf: resource("finals2000A", "all", in: "EarthOrientation")))
            },
            starCatalogue: { try StarCatalogue(contentsOf: resource("hipparcos", "stars", in: "Stars")) },
            deepStars: { try resource("tycho2", "deep", in: "Stars") },
            artwork: { try resource(($0 as NSString).deletingPathExtension, ($0 as NSString).pathExtension, in: "Artwork") },
            landscape: { try resource(($0 as NSString).deletingPathExtension, ($0 as NSString).pathExtension, in: "Landscapes") },
            constellations: { try ConstellationCatalogue(contentsOf: resource("constellations", "json", in: "Constellations")) },
            deepSky: { try DeepSkyCatalogue(contentsOf: resource("deep-sky", "json", in: "DeepSky")) },
            pictures: { try PictureCatalogue(contentsOf: resource("pictures", "json", in: "Pictures")) },
            pictureFile: { try resource($0, "jpg", in: "Pictures") },
            sciencePicture: { try resource($0, "jpg", in: "Science") },
            makeLocationProvider: { CoreLocationProvider() },
            // Starts switched off; the settings, once read, decide.
            makeDownloader: { Downloader(store: DownloadRepository(database: database), transport: SecureTransport(), isAllowed: false) }
        )
    }

    private static func resource(_ name: String, _ type: String, in folder: String) throws -> URL {
        try installedCopy.check()
        guard let url = Bundle.main.url(forResource: name, withExtension: type, subdirectory: folder) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "\(folder)/\(name).\(type)"])
        }
        return url
    }

    /// Falls back to temporary storage if the file cannot be opened. The file itself is left untouched.
    static func openDatabase(at url: () throws -> URL) -> (SQLiteDatabase, StorageStatus) {
        do {
            let file = try url()
            return (try SQLiteDatabase(.file(file)), .persistent(file))
        } catch {
            do {
                return (try SQLiteDatabase(.temporary), .temporary(reason: String(describing: error)))
            } catch {
                fatalError("SQLite cannot open even an in-memory database: \(error)")
            }
        }
    }

    /// Inside the sandbox this resolves to the app's own container.
    private static func databaseURL() throws -> URL {
        let folder = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Cosmos", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "cosmos.sqlite")
    }
}

public enum StorageStatus: Equatable, Sendable {
    case persistent(URL)
    case temporary(reason: String)
}
