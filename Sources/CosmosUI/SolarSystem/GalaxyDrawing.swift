import CosmosAstronomy
import CosmosRendering
import simd

/// Connects the galaxies' measured shapes, and the stars' distances, to the renderer.
enum GalaxyDrawing {
    static let models = [GalaxyModel.milkyWay, .andromeda]

    /// In the order of `models`.
    static func shapes(side: Int = 512) -> [GalaxyShape] {
        models.map { model in
            var map: [SIMD4<Float>] = []
            map.reserveCapacity(side * side)
            for row in 0..<side {
                for column in 0..<side {
                    func place(_ index: Int) -> Double { ((Double(index) + 0.5) / Double(side) * 2 - 1) * model.radius }
                    let light = model.light(x: place(column), y: place(row))
                    map.append(SIMD4(Float(light.old), Float(light.young), Float(light.dust), 0))
                }
            }
            return GalaxyShape(map: map, side: side, radius: model.radius, heights: model.heights,
                               bulge: (model.bulge.scale, model.bulge.angle, model.bulge.brightness))
        }
    }

    /// 0 to 1: how much the models show. Near the Sun the real picture of the Milky Way takes their place; it is only right
    /// for as long as the ship is much closer to the Sun than most of the stars in it.
    static func modelShare(from eye: SIMD3<Double>) -> Double {
        let share = min(1, max(0, log10(max(simd_length(eye) / DistantPlace.kilometresPerLightYear, 1) / 200)))
        return share * share * (3 - 2 * share)
    }

    /// The galaxies as seen from `eye`, in kilometres from the Sun. Near the Sun they are left out: from inside, a smooth
    /// model does not look like the real Milky Way.
    static func scenes(from eye: SIMD3<Double>, in state: SolarSystemState) -> [SolarSystemScene.Galaxy] {
        let opacity = modelShare(from: eye)
        guard opacity > 0 else { return [] }
        let cameras = models.map { $0.toDisc * (eye - state.position(of: .distant($0.place))) / (1_000 * DistantPlace.kilometresPerParsec) }
        // Like an eye, the picture adapts to the brightest surroundings. Otherwise the inside of a galaxy would be white.
        let exposure = zip(models, cameras).map { model, camera in
            let light = model.surroundings(at: camera)
            return 1.4 / (1 + 70 * light.disc + 14 * light.bulge)
        }.min()!
        return models.indices.map { .init(shape: $0, camera: cameras[$0], toDisc: models[$0].toDisc, opacity: opacity, exposure: exposure) }
    }

    /// Light-years from the Sun; 0 where the distance is not known well enough.
    static func distances(of stars: [CatalogueStar]) -> [Float] {
        stars.map { star in
            switch star.id {
            // Alpha Centauri's two stars circle each other, but Hipparcos measured them at different distances. Their orbit gives 750.81 mas (Akeson et al. 2021).
            case 71_683, 71_681: Float(1_000 / 750.81 * 3.261_563_777)
            default: Float(star.distance ?? 0)
            }
        }
    }

    /// Colour and brightness for the renderer. Proxima Centauri is drawn as a body of its own, from newer data.
    static func appearance(of stars: [CatalogueStar]) -> [SIMD4<Float>] {
        stars.map { SIMD4(StarColour.linearRGB(colourIndex: $0.colourIndex), $0.id == 70_890 ? 99 : Float($0.magnitude)) }
    }
}
