import CoreGraphics
import CosmosAstronomy
import CosmosCore
import CosmosRendering
import Foundation
import simd

/// Decides what goes into one picture: how bright the sky is, how faint the stars, which planets, which labels.
@MainActor struct SkySceneBuilder {
    let model: SkyMapModel
    let view: SkyView
    let snapshot: SkySnapshot
    let time: AstronomicalTime
    /// Nil shows the sky as if there were no air: always dark.
    let conditions: SkyConditions?
    let size: CGSize

    private var camera: SkyCamera { model.camera }
    private var options: SkyOptions { model.options }
    private var showsGround: Bool { view.isHorizontal && options.contains(.ground) }

    /// Closer views show fainter stars, as a telescope does. About magnitude 6, the naked-eye limit, at 60°.
    nonisolated static func faintestMagnitude(fieldOfView: Double) -> Double { min(14, max(6, 6 + 4.6 * log10(60 / fieldOfView))) }

    /// The Milky Way is shown this much stronger than it is, so that it can be seen on a screen in a lit room.
    private static let milkyWayBoost = 2.4
    /// cd/m² for a stored value of 1. A star of magnitude 0 on every square degree has 2.6 there (measured, see SolarSystemRenderer), and
    /// 17.78 magnitudes per square arcsecond.
    private static let milkyWayLuminance = SkyConditions.luminance(magnitudesPerSquareArcsecond: 17.78) / 2.6
    /// The faintest star for the unaided eye without any air or light.
    private static let darkLimit = 6.4

    private var starlight: Double { conditions?.starlight ?? 1 }

    func scene(now: Date) throws -> SkyScene {
        let step = Self.gridStep(fieldOfView: camera.fieldOfView), showsHorizontalGrid = view.isHorizontal && options.contains(.horizontalGrid)
        var scene = SkyScene(camera: camera, fromICRS: view.fromICRS, toEquatorial: view.toEquatorial, isHorizontal: view.isHorizontal,
                             showsGround: showsGround, faintestMagnitude: Self.darkLimit, frameGridStep: showsHorizontalGrid ? step : nil,
                             equatorialGridStep: options.contains(.equatorialGrid) ? step : nil)
        // Closer views show fainter stars, as a telescope does.
        scene.gain = Self.faintestMagnitude(fieldOfView: camera.fieldOfView) - 6
        scene.faintestAnywhere = faintestAnywhere + scene.gain
        scene.observerVelocity = snapshot.observerVelocity
        scene.isRed = options.contains(.redLight)
        scene.seconds = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1_000)
        scene.twinkling = options.contains(.twinkling) && !model.clock.isPaused ? 1 : 0
        scene.showsHorizonLine = view.isHorizontal && !showsGround
        setLight(in: &scene)
        // The map of the Milky Way has no more detail than a view of 25°, and is mixed out below that.
        let close = min(1, max(0, log2(camera.fieldOfView / 6) / 2))
        if options.contains(.milkyWay) {
            scene.milkyWay = Self.milkyWayLuminance * Self.milkyWayBoost * (conditions?.exposure ?? 38) * (0.25 + 0.75 * close)
        }
        if options.contains(.constellationLines) { scene.figureOpacity = Float(starlight * (0.35 + 0.30 * close)) }
        if options.contains(.constellationBorders) { scene.borderOpacity = Float(starlight) }
        scene.artwork = artwork()
        if scene.faintestAnywhere > 7.5 {
            scene.deepStars = model.deepStarCells(around: view.fromICRS.transpose * camera.direction, radius: camera.cornerAngle(in: size) + .pi / 180, at: time)
        }

        scene.pictures = model.visiblePictures(view: view, camera: camera, size: size, starlight: starlight)
        let pictures = scene.pictures.filter { $0.opacity > 0.5 }.compactMap { picture in
            model.edge(ofPicture: picture.grid, view: view, camera: camera, size: size).map { DrawnPicture(index: picture.grid, length: picture.length, edge: $0) }
        }
        let deepSky = deepSky(pictures: pictures)
        scene.marks = deepSky.marks

        var bodyLabels: [SkyScene.Label] = [], discs: [(centre: CGPoint, radius: Double)] = []
        // Furthest first, so the Moon covers the Sun and not the other way round.
        for body in snapshot.bodies.sorted(by: { $0.distance > $1.distance }) {
            guard let centre = position(body.direction) else { continue }
            let drawn = try draw(body, at: centre, gain: scene.gain, into: &scene)
            if drawn.radius > 0 { discs.append((centre, drawn.radius)) }
            if options.contains(.planetLabels), drawn.isVisible, model.selection != .body(body.body) {
                bodyLabels.append(.init(body.body.name, at: centre, placement: .rightOf(gap: drawn.radius + 7), size: 13, colour: SIMD4(0.98, 0.86, 0.60, 0.95), isBold: true))
            }
        }
        markSelection(in: &scene, pictures: pictures)
        let starLabels = starLabels(gain: scene.gain, faintest: scene.faintestAnywhere, behind: discs, pictures: pictures)
        // The most famous stars come before the constellations, the others after them.
        scene.labels += cardinalLabels() + bodyLabels + starLabels.bright + deepSky.labels.famous + constellationLabels() + deepSky.labels.others + starLabels.others
        if showsHorizontalGrid {
            scene.labels += gridLabels(step: step, colour: SIMD4(0.45, 0.70, 0.60, 0.8), toFrame: matrix_identity_double3x3, isEquatorial: false)
        }
        if options.contains(.equatorialGrid) {
            scene.labels += gridLabels(step: step, colour: SIMD4(0.45, 0.62, 1, 0.8), toFrame: view.toEquatorial.transpose, isEquatorial: true)
        }
        return scene
    }

    // MARK: Light

    private func setLight(in scene: inout SkyScene) {
        if let photo = model.scenery.landscapes[model.landscape] {
            scene.landscape = .init(highest: photo.highest, lowest: photo.lowest, turn: model.landscapeTurn, reflection: photo.reflection)
        }
        guard let conditions else { return }
        scene.air = .init(exposure: conditions.exposure, naturalLight: conditions.naturalLight, artificialLight: conditions.artificialLight, sun: conditions.sun, moon: conditions.moon,
                          sunShare: conditions.sunShare, moonShare: conditions.moonShare, sunSlice: conditions.sunSlice, moonSlice: conditions.moonSlice)
        // A telescope spreads the light of the sky, but not that of stars. By day the sky stays as bright as it is.
        scene.air?.share = 1 + (min(1, max(0.05, pow(camera.fieldOfView / 30, 0.7))) - 1) * starlight
        scene.groundLight = SkyConditions.asSeen(conditions.illuminance + conditions.directIlluminance, luminance: conditions.meanLuminance) * (conditions.exposure / .pi)
    }

    /// The faintest star anywhere in the sky. Decides how many the GPU has to look at.
    private var faintestAnywhere: Double {
        guard let conditions else { return Self.darkLimit }
        let places = [SIMD3(0.0, 0, 1)] + stride(from: 0.0, to: 360, by: 45).flatMap { azimuth in [30.0, 60].map { SkyCamera.direction(longitude: azimuth, latitude: $0) } }
        return places.map(conditions.faintestMagnitude(toward:)).max()! + 0.3
    }

    /// How faint a star may be at this place, for the unaided eye.
    private func limit(toward direction: SIMD3<Double>) -> Double { conditions?.faintestMagnitude(toward: view.seen(direction)) ?? Self.darkLimit }

    /// The colour that the air leaves of white light, with its strongest part at 1.
    private func airColour(toward direction: SIMD3<Double>) -> SIMD3<Double> {
        guard let conditions else { return SIMD3(repeating: 1) }
        let kept = conditions.atmosphere.transmittance(altitude: HorizontalCoordinates(direction: view.seen(direction)).altitude)
        return kept / max(kept.max(), 1e-6)
    }

    // MARK: Constellation drawings

    private func artwork() -> [SkyScene.Artwork] {
        guard let artwork = model.scenery.artwork, starlight > 0.01 else { return [] }
        let selected: String? = if case .constellation(let index) = model.selection { model.constellations?.constellations[index].id } else { nil }
        let showsAll = options.contains(.artwork), close = min(1, max(0, log2(camera.fieldOfView / 8)))
        return artwork.drawings.enumerated().compactMap { index, drawing in
            guard showsAll || drawing.constellation == selected, close > 0 else { return nil }
            return .init(index: index, strength: Float((drawing.constellation == selected ? 0.20 : 0.085) * starlight * close))
        }
    }

    // MARK: Selection

    private func markSelection(in scene: inout SkyScene, pictures: [DrawnPicture]) {
        guard let selection = model.selection, let direction = model.direction(of: selection, in: snapshot),
              let centre = position(direction, evenIfHidden: true) else { return }
        let colour = SIMD4<Float>(0.62, 0.82, 1, 1), name = model.name(of: selection)
        let drawn: Double = if case .body(let body) = selection, let place = snapshot.bodies.first(where: { $0.body == body }) {
            max(4, radius(of: place, at: centre) * (body == .saturn ? 2.3 : 1))
        } else {
            mark(for: selection, at: centre)?.semiMajor ?? 4
        }
        if case .deepSky(let index) = selection, let caption = caption(for: index, among: pictures) {
            scene.labels.append(.init(name, at: caption, placement: .near, size: 15, colour: colour, isBold: true))
        } else if case .deepSky = selection, drawn > 100 {
            // The outline is large enough to show what is selected.
            scene.labels.append(.init(name, at: centre, placement: .near, size: 15, colour: colour, isBold: true))
        } else if case .constellation = selection {
            scene.labels.append(.init(name.uppercased(), at: centre, placement: .near, size: 17, colour: colour, spacing: 0.22, isBold: true))
        } else {
            // Something that fills the picture needs no ring.
            if drawn < size.height * 0.3 { scene.sprites.append(.init(kind: .ring, centre: centre, radius: drawn + 12, colour: SIMD3(0.45, 0.72, 1))) }
            scene.labels.append(.init(name, at: centre, placement: .rightOf(gap: min(drawn, size.height * 0.4) + 19), size: 15, colour: colour, isBold: true))
        }
    }

    /// On screen, or nil when outside the picture or below the ground.
    private func position(_ direction: SIMD3<Double>, evenIfHidden: Bool = false) -> CGPoint? { onScreen(view.seen(direction), evenIfHidden: evenIfHidden) }

    private func onScreen(_ seen: SIMD3<Double>, evenIfHidden: Bool = false) -> CGPoint? {
        if !evenIfHidden, model.isBehindGround(seen, isGroundShown: showsGround) { return nil }
        guard let point = camera.project(seen, in: size) else { return nil }
        // Room for the edge of a disc whose middle is outside.
        let margin = 60 + camera.focalLength(in: size) * 0.005
        return CGRect(origin: .zero, size: size).insetBy(dx: -margin, dy: -margin).contains(point) ? point : nil
    }

    // MARK: Bodies

    /// Points per radian at a place on screen. Stereographic projection enlarges towards the edges, equally in all directions.
    private func focal(at centre: CGPoint) -> Double {
        let focal = camera.focalLength(in: size), offset = hypot(centre.x - size.width / 2, centre.y - size.height / 2) / (2 * focal)
        return focal * (1 + offset * offset)
    }

    /// True size, except that the Sun and Moon are never smaller than 6 points, so that the phase can be seen in wide views.
    private func radius(of body: BodyPosition, at centre: CGPoint) -> Double {
        let radius = body.angularDiameter / 2 * .pi / 180 * focal(at: centre)
        return body.body == .sun || body.body == .moon ? max(6, radius) : radius
    }

    /// Adds a body: a disc when it is large enough, otherwise a point as bright as a star of its magnitude.
    private func draw(_ body: BodyPosition, at centre: CGPoint, gain: Double, into scene: inout SkyScene) throws -> (radius: Double, isVisible: Bool) {
        let radius = radius(of: body, at: centre), colour = airColour(toward: body.direction), seen = view.seen(body.direction)
        let isSun = body.body == .sun, isMoon = body.body == .moon, above = limit(toward: body.direction) + gain - (body.magnitude ?? 0)
        if !isSun, !isMoon, radius < 2.2 {
            // On a dark sky planets stay visible even when they are too faint for this view, so that they can be found.
            let strength = max(above > 0 ? min(900, 0.10 * pow(10, 0.4 * above) * min(1, above / 0.6)) : 0, 0.12 * starlight)
            guard strength > 0.02 else { return (0, false) }
            scene.sprites.append(.init(kind: .point, centre: centre, colour: SIMD3<Float>(SIMD3<Double>(body.body.measuredColour) * colour), strength: strength))
            return (2, true)
        }
        // Everything gets the exposure that suits it on a dark sky, as in photographs. By day the sky's exposure is shorter.
        let distance = body.sunDistance / 149_597_870.7, surface = isSun ? 1e9 : 128_000 / .pi * 0.35 / (distance * distance)
        let passed = conditions?.atmosphere.transmittance(altitude: HorizontalCoordinates(direction: seen).altitude) ?? SIMD3(repeating: 1)
        let appearance = try model.engine.appearance(of: body, at: time)
        // An eclipsed Moon is ten thousand times fainter, which eyes and cameras adapt to.
        let shadow = isMoon ? 1 - model.engine.sunlightOnMoon(body, fromMoonToEarth: appearance.fromMoonToEarth) : 0
        let strongest = isSun ? (radius > 40 ? 1.5 : 5) : isMoon ? 2.2 + 14 * pow(shadow, 6) : 1.7
        let strength = min(strongest, surface * (conditions?.exposure ?? 1) * passed.max())
        let views = orientation(of: body.direction, at: centre), angular = asin(body.body.radius / body.distance)
        var drawn = SolarSystemScene.Body(
            centre: body.direction * body.distance, radius: body.body.radius, polarRadius: body.body.polarRadius, toFixed: appearance.toFixed,
            colour: body.body.measuredColour, toSun: body.toSun * body.sunDistance,
            shadowCaster: isMoon ? (appearance.fromMoonToEarth, SolarSystemBody.earth.radius) : nil,
            rings: body.body.rings.map { .init(inner: $0.inner / body.body.radius, outer: $0.outer / body.body.radius, opticalDepth: $0.opticalDepth) },
            surface: body.body.surfaceMap.map { .init(name: $0.name, centreLongitude: $0.centreLongitude, isPlanetographic: $0.isPlanetographic, isRelative: $0.isRelative) })
        drawn.limbDarkening = body.body.limbDarkening
        drawn.isDusty = body.body.isDustyAndAirless
        drawn.ringScan = body.body.ringScan.map { $0.lowerBound / body.body.radius ... $0.upperBound / body.body.radius }
        // The Moon's night side in the light of Earth, which is full there when the Moon is new. Shown stronger than it is.
        if isMoon { drawn.nightLight = 0.035 * pow(1 - body.illuminatedFraction, 2) }
        let globe = SkyScene.Globe(body: drawn, toView: views.toView, centre: centre, focal: radius / tan(angular), tint: colour * strength, vertical: views.up, flattening: views.flattening)
        let tint = SIMD3<Float>(colour)
        if isSun {
            let share = conditions?.sunShare ?? 1
            scene.sprites.append(.init(kind: .glare, centre: centre, radius: radius + min(260, 120 + radius * 3), colour: tint, strength: 1.3 * pow(share, 0.25), inner: radius))
        } else if isMoon {
            let light = body.illuminatedFraction * (1 - shadow) * starlight
            if light > 0.02 { scene.sprites.append(.init(kind: .glare, centre: centre, radius: radius + 110, colour: tint, strength: 0.32 * light, inner: radius)) }
        } else if radius < 14, above > 0 {
            // Bright planets keep some of their glare until their disc is large.
            scene.sprites.append(.init(kind: .glare, centre: centre, radius: radius + 16, colour: SIMD3<Float>(colour) * body.body.measuredColour, strength: 0.30 * min(1, above / 8) * (1 - radius / 14), inner: radius))
        }
        scene.globes.append(globe)
        let isLight = isSun || (isMoon ? (limit(toward: body.direction) + gain > body.magnitude ?? 0) : strength > 0.08)
        return (radius, isLight)
    }

    /// The axes of a camera that looks straight at a direction and is turned like the map there; the vertical on screen; and how much
    /// refraction flattens something there, which shows only close to the horizon.
    private func orientation(of direction: SIMD3<Double>, at centre: CGPoint) -> (toView: simd_double3x3, up: SIMD2<Double>, flattening: Double) {
        let east = simd_length(simd_cross(SIMD3(0, 0, 1), direction)) > 1e-9 ? simd_normalize(simd_cross(SIMD3(0, 0, 1), direction)) : SIMD3(0, 1, 0), north = simd_cross(direction, east)
        func onScreen(_ to: SIMD3<Double>) -> SIMD2<Double>? {
            // Without refraction, which would bend the direction of north as well as flatten the disc.
            let step = 1e-4, frame = view.fromICRS
            guard let a = camera.project(frame * simd_normalize(direction - to * step), in: size), let b = camera.project(frame * simd_normalize(direction + to * step), in: size) else { return nil }
            return SIMD2(b.x - a.x, a.y - b.y)
        }
        let n = onScreen(north).map { simd_normalize($0) } ?? SIMD2(0, 1)
        let toView = simd_double3x3(rows: [north * n.x - east * n.y, north * n.y + east * n.x, direction])
        guard view.isHorizontal else { return (toView, SIMD2(0, 1), 0) }
        let place = view.fromICRS * direction, horizontal = HorizontalCoordinates(direction: place)
        let up = SkyCamera.direction(longitude: -horizontal.azimuth, latitude: min(89.99, horizontal.altitude + 0.01)), low = camera.project(place, in: size), high = camera.project(up, in: size)
        let vertical = low.flatMap { low in high.map { SIMD2($0.x - low.x, low.y - $0.y) } } ?? SIMD2(0, 1)
        func seenAltitude(_ altitude: Double) -> Double { HorizontalCoordinates(direction: SkyCamera.direction(longitude: 0, latitude: altitude)).refractedAltitude }
        let below = seenAltitude(horizontal.altitude - 0.25), above = seenAltitude(horizontal.altitude + 0.25)
        return (toView, simd_length(vertical) > 0 ? simd_normalize(vertical) : SIMD2(0, 1), max(0, 0.5 / max(0.3, above - below) - 1))
    }

    // MARK: Galaxies, nebulae and star clusters

    /// A telescope picture that is on screen, with its outline.
    private struct DrawnPicture { let index: Int, length: Double, edge: CGPath }

    /// Below the picture that is mainly of this object, so that the name does not cover it.
    private func caption(for object: Int, among pictures: [DrawnPicture]) -> CGPoint? {
        guard let picture = pictures.first(where: { model.isMainObject(object, ofPicture: $0.index) }) else { return nil }
        let frame = picture.edge.boundingBoxOfPath
        return CGPoint(x: min(size.width - 80, max(80, frame.midX)), y: min(size.height - 70, max(30, frame.maxY + 12)))
    }

    private func deepSky(pictures: [DrawnPicture]) -> (marks: [SkyScene.Mark], labels: (famous: [SkyScene.Label], others: [SkyScene.Label])) {
        guard options.contains(.deepSky), starlight > 0.05, let catalogue = model.deepSky else { return ([], ([], [])) }
        let showsNumbers = camera.fieldOfView < 12
        var marks: [SkyScene.Mark] = [], famous: [SkyScene.Label] = [], others: [SkyScene.Label] = []
        for index in model.visibleDeepSky(view: view, camera: camera, size: size) {
            let object = catalogue.objects[index], seen = view.seen(SIMD3<Double>(model.directions.deepSky[index]))
            guard !model.isBehindGround(seen, isGroundShown: showsGround), let centre = camera.project(seen, in: size), var mark = mark(for: .deepSky(index), at: centre) else { continue }
            // A picture shows its objects better than an outline does. Small ones inside a wide picture keep theirs.
            let isPictured = pictures.contains { picture in
                model.pictureIndex(of: index) == picture.index || (mark.semiMajor * 2 > picture.length * 0.1 && picture.edge.contains(centre))
            }
            // Very large outlines would dominate the picture.
            mark.opacity = Float(starlight * 0.75 * min(1, max(0.3, 60 / mark.semiMajor)))
            if !isPictured { marks.append(mark) }
            let isFamous = object.messier != nil || !object.names.isEmpty
            guard isFamous || showsNumbers, model.selection != .deepSky(index), famous.count + others.count < 40 else { continue }
            let text = SIMD4(simd_min(mark.colour * 1.7 + 0.12, SIMD3(repeating: 1)), Float(starlight) * 0.9)
            let caption = caption(for: index, among: pictures)
            let label = SkyScene.Label(object.displayName, at: caption ?? centre, placement: caption != nil || mark.semiMajor > 60 ? .near : .rightOf(gap: mark.semiMajor + 5),
                                       size: isFamous ? 12 : 10, colour: isFamous ? text : text * SIMD4(1, 1, 1, 0.6))
            if object.prominence < 4 { famous.append(label) } else { others.append(label) }
        }
        return (marks, (famous, others))
    }

    /// The outline at the object's true size and angle, or a small symbol where that would be too small to see.
    /// A circle across the longer side when the angle is not known.
    private func mark(for selection: SkyObject, at centre: CGPoint) -> SkyScene.Mark? {
        guard case .deepSky(let index) = selection, let object = model.deepSky?.objects[index], index < model.directions.deepSky.count else { return nil }
        let focal = camera.focalLength(in: size), offset = hypot(centre.x - size.width / 2, centre.y - size.height / 2) / (2 * focal)
        let pointsPerArcminute = .pi / 180 / 60 * focal * (1 + offset * offset)
        var major = (object.majorAxis ?? 0) / 2 * pointsPerArcminute, minor = major, angle = 0.0
        if let short = object.minorAxis, let positionAngle = object.positionAngle {
            minor = short / 2 * pointsPerArcminute
            angle = screenAngle(of: positionAngle, at: SIMD3<Double>(model.directions.deepSky[index]), centre: centre)
        }
        if major < 5 { (major, minor) = (5, major > 0 ? max(2.5, 5 * minor / major) : 5) }
        let (style, colour) = Self.symbol(for: object.kind)
        return .init(style: style, centre: centre, semiMajor: major, semiMinor: max(minor, 1.5), angle: angle, colour: colour)
    }

    /// Turns an angle on the sky, from north through east, into one on the screen.
    private func screenAngle(of positionAngle: Double, at direction: SIMD3<Double>, centre: CGPoint) -> Double {
        let east = simd_cross(SIMD3(0, 0, 1), direction)
        guard simd_length(east) > 1e-9 else { return 0 }
        let e = simd_normalize(east), n = simd_cross(direction, e), angle = positionAngle * .pi / 180
        guard let next = camera.project(view.seen(simd_normalize(direction + (n * cos(angle) + e * sin(angle)) * 1e-4)), in: size),
              let start = camera.project(view.seen(direction), in: size) else { return 0 }
        return atan2(start.y - next.y, next.x - start.x)
    }

    private static func symbol(for kind: DeepSkyObject.Kind) -> (SkyScene.Mark.Style, SIMD3<Float>) {
        switch kind {
        case .galaxy, .galaxyPair, .galaxyTriplet, .galaxyGroup: (.outline, SIMD3(0.46, 0.16, 0.22))
        case .openCluster, .association, .asterism: (.dashed, SIMD3(0.42, 0.34, 0.10))
        case .globularCluster: (.crossed, SIMD3(0.42, 0.34, 0.10))
        case .planetaryNebula: (.ticked, SIMD3(0.10, 0.36, 0.40))
        case .clusterWithNebula: (.dashed, SIMD3(0.10, 0.38, 0.22))
        case .nebula, .ionisedRegion, .emissionNebula, .reflectionNebula, .supernovaRemnant: (.outline, SIMD3(0.10, 0.38, 0.22))
        case .darkNebula: (.dashed, SIMD3(0.20, 0.20, 0.22))
        }
    }

    // MARK: Labels

    private func cardinalLabels() -> [SkyScene.Label] {
        guard view.isHorizontal, options.contains(.cardinalPoints) else { return [] }
        return ["N", "NE", "E", "SE", "S", "SW", "W", "NW"].enumerated().compactMap { index, name in
            guard let point = onScreen(SkyCamera.direction(longitude: Double(index) * -45, latitude: 0), evenIfHidden: true) else { return nil }
            let isMain = name.count == 1
            return .init(name, at: CGPoint(x: point.x, y: point.y + 18), placement: .centred, size: isMain ? 19 : 12,
                         colour: name == "N" ? SIMD4(1, 0.42, 0.34, 1) : SIMD4(1, 1, 1, isMain ? 0.92 : 0.6), isBold: isMain)
        }
    }

    private func constellationLabels() -> [SkyScene.Label] {
        guard options.contains(.constellationNames), starlight > 0.05 else { return [] }
        return model.directions.constellations.enumerated().compactMap { index, direction in
            guard model.selection != .constellation(index), let point = position(direction) else { return nil }
            return .init(model.name(of: .constellation(index)).uppercased(), at: point, placement: .near, size: 11.5, colour: SIMD4(0.52, 0.74, 0.92, 0.72 * Float(starlight)), spacing: 0.22)
        }
    }

    private func starLabels(gain: Double, faintest: Double, behind discs: [(centre: CGPoint, radius: Double)], pictures: [DrawnPicture]) -> (bright: [SkyScene.Label], others: [SkyScene.Label]) {
        guard options.contains(.starNames) else { return ([], []) }
        // Catalogue numbers appear only in close views, and only for the brighter stars there.
        let showsNumbers = camera.fieldOfView < 6
        var labels: [SkyScene.Label] = [], bright = 0
        for index in model.visibleStars(view: view, camera: camera, size: size, faintest: showsNumbers ? min(faintest - 1.5, 9) : faintest - 2) {
            let star = model.catalogue.stars[index], direction = SIMD3<Double>(model.directions.stars[index])
            guard model.selection != .star(index), showsNumbers || star.name != nil, let point = position(direction),
                  star.magnitude < limit(toward: direction) + gain - (star.magnitude < 1.5 ? 0.5 : 2),
                  !discs.contains(where: { hypot($0.centre.x - point.x, $0.centre.y - point.y) < $0.radius }),
                  // Numbers would clutter a picture.
                  star.name != nil || !pictures.contains(where: { $0.edge.contains(point) }) else { continue }
            let isNamed = star.name != nil
            labels.append(.init(star.displayName, at: point, placement: .rightOf(gap: star.magnitude < 1.5 ? 11 : 8), size: isNamed ? (star.magnitude < 1.5 ? 13 : 12) : 10,
                                colour: isNamed ? SIMD4(0.86, 0.90, 1, star.magnitude < 1.5 ? 0.95 : 0.72) : SIMD4(0.70, 0.78, 0.92, 0.45)))
            if star.magnitude < 1.5 { bright = labels.count } // the brightest come first
            if labels.count == 40 { break }
        }
        return (Array(labels[..<bright]), Array(labels[bright...]))
    }

    // MARK: Grid

    /// Degrees between lines: about six lines from top to bottom. 15° is one hour of right ascension.
    nonisolated static func gridStep(fieldOfView: Double) -> Double {
        [0.025, 0.05, 0.25, 0.5, 1, 5, 15].first { $0 >= fieldOfView / 8 } ?? 15
    }

    /// Values along the lines through the middle of the picture.
    private func gridLabels(step: Double, colour: SIMD4<Float>, toFrame: simd_double3x3, isEquatorial: Bool) -> [SkyScene.Label] {
        let middle = SkyCamera.angles(toFrame.transpose * camera.direction)
        func label(_ longitude: Double, _ latitude: Double, _ text: String) -> SkyScene.Label? {
            let direction = toFrame * SkyCamera.direction(longitude: longitude, latitude: latitude)
            guard let point = onScreen(isEquatorial ? view.refracted(direction) : direction) else { return nil }
            return .init(text, at: CGPoint(x: point.x, y: point.y - 9), placement: .rightOf(gap: 3), size: 11, colour: colour)
        }
        let parallels = (-9...9).compactMap { offset -> SkyScene.Label? in
            let latitude = (middle.latitude / step).rounded() * step + Double(offset) * step
            guard abs(latitude) < 89.999 else { return nil }
            return label(middle.longitude, latitude, isEquatorial ? PositionText.shortDeclination(latitude) : PositionText.shortAngle(latitude, signed: true))
        }
        let meridians = (-12...12).compactMap { offset -> SkyScene.Label? in
            let longitude = (middle.longitude / step).rounded() * step + Double(offset) * step
            guard abs(Double(offset) * step) < 180 else { return nil }
            let turned = (isEquatorial ? longitude : -longitude).truncatingRemainder(dividingBy: 360), positive = turned < -1e-9 ? turned + 360 : abs(turned)
            return label(longitude, middle.latitude, isEquatorial ? PositionText.shortRightAscension(positive) : PositionText.shortAngle(positive, signed: false))
        }
        return parallels + meridians
    }
}
