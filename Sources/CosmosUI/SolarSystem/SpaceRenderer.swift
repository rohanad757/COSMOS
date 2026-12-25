import CosmosAstronomy
import CosmosRendering
import Foundation

/// Sets up the renderer for every 3D view of space, with maps, the Milky Way and Saturn's rings.
@MainActor enum SpaceRenderer {
    /// Large files load later. `redraw` is called when one has arrived, `report` when one is unusable, which leaves the view working.
    static func make(files: AppEnvironment, stars: [CatalogueStar], redraw: @escaping () -> Void, report: @escaping (String) -> Void) throws -> SolarSystemRenderer {
        let metal = try MetalContext(shaderSource: files.solarSystemShaderSource())
        let maps = SurfaceMapStore(context: metal, locate: files.surfaceMap)
        maps.changed = redraw
        maps.failed = { name, error in report("The surface map “\(name)” could not be opened, so the body is plain. \(error)") }
        let renderer = try SolarSystemRenderer(context: metal, stars: GalaxyDrawing.appearance(of: stars), distances: GalaxyDrawing.distances(of: stars), maps: maps,
                                               galaxies: GalaxyDrawing.shapes())
        let locate = files.spaceFile
        Task {
            do {
                renderer.ringScan = try SpaceTextures.ringScan(contentsOf: locate("saturn-rings.png"), context: metal)
                renderer.skyMap = try await SpaceTextures.compressed(contentsOf: locate("milky-way.astc"), device: metal.device)
                redraw()
            } catch {
                report("The picture of the Milky Way or of Saturn’s rings could not be opened. \(error)")
            }
        }
        return renderer
    }
}
