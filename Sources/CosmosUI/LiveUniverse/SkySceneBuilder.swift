import CoreGraphics
import CosmosAstronomy
import CosmosCore
import CosmosRendering
import Foundation
import simd

/// Decides what goes into one picture: how faint, which planets, which labels.
@MainActor struct SkySceneBuilder {
    let model: SkyMapModel
    let view: SkyView
    let snapshot: SkySnapshot
    let size: CGSize

    private var camera: SkyCamera { model.camera }
    private var options: SkyOptions { model.options }
    private var showsGround: Bool { view.isHorizontal && options.contains(.ground) }

    /// Closer views show fainter stars, as a telescope does. About magnitude 6, the naked-eye limit, at 60°.
    nonisolated static func faintestMagnitude(fieldOfView: Double) -> Double { min(14, max(5, 6 + 3.6 * log10(60 / fieldOfView))) }

    func scene() -> SkyScene {
        let faintest = Self.faintestMagnitude(fieldOfView: camera.fieldOfView)
        let step = Self.gridStep(fieldOfView: camera.fieldOfView)
        let showsHorizontalGrid = view.isHorizontal && options.contains(.horizontalGrid)
        var scene = SkyScene(camera: camera, fromICRS: view.fromICRS, toEquatorial: view.toEquatorial, isHorizontal: view.isHorizontal,
                             showsGround: showsGround, faintestMagnitude: faintest, frameGridStep: showsHorizontalGrid ? step : nil,
                             equatorialGridStep: options.contains(.equatorialGrid) ? step : nil)

        scene.showsFigures = options.contains(.constellationLines)
        scene.showsBorders = options.contains(.constellationBorders)

        scene.pictures = model.visiblePictures(view: view, camera: camera, size: size)
        let pictures = scene.pictures.filter { $0.opacity > 0.5 }.compactMap { picture in
            model.edge(ofPicture: picture.grid, view: view, camera: camera, size: size).map { DrawnPicture(index: picture.grid, length: picture.length, edge: $0) }
        }
        let deepSky = deepSky(pictures: pictures)
        scene.marks = deepSky.marks
        var bodyLabels: [SkyScene.Label] = []
        // Furthest first, so the Moon covers the Sun and not the other way round.
        for body in snapshot.bodies.sorted(by: { $0.distance > $1.distance }) {
            guard let centre = position(body.direction) else { continue }
            let sprite = sprite(for: body, at: centre, faintest: faintest)
            scene.sprites.append(sprite)
            if options.contains(.planetLabels), model.selection != .body(body.body) {
                bodyLabels.append(.init(body.body.name, at: centre, placement: .rightOf(gap: sprite.radius + 5), size: 13, colour: SIMD4(0.85, 0.75, 0.50, 1)))
            }
        }
        if let selection = model.selection, let direction = model.direction(of: selection, in: snapshot),
           let centre = position(direction, evenIfHidden: true) {
            let drawn = snapshot.bodies.first { .body($0.body) == selection }.map { sprite(for: $0, at: centre, faintest: faintest).radius }
                ?? mark(for: selection, at: centre)?.semiMajor ?? 4
            if case .deepSky(let index) = selection, let caption = caption(for: index, among: pictures) {
                scene.labels.append(.init(model.name(of: selection), at: caption, placement: .near, size: 14, colour: SIMD4(0.55, 0.75, 1, 1)))
            } else if case .deepSky = selection, drawn > 100 {
                // The outline is large enough to show what is selected.
                scene.labels.append(.init(model.name(of: selection), at: centre, placement: .near, size: 14, colour: SIMD4(0.55, 0.75, 1, 1)))
            } else if case .constellation = selection {
                scene.labels.append(.init(model.name(of: selection), at: centre, placement: .near, size: 16, colour: SIMD4(0.55, 0.75, 1, 1)))
            } else {
                scene.sprites.append(.init(kind: .ring, centre: centre, radius: drawn + 8, colour: SIMD3(0.35, 0.60, 1)))
                scene.labels.append(.init(model.name(of: selection), at: centre, placement: .rightOf(gap: drawn + 13), size: 14, colour: SIMD4(0.55, 0.75, 1, 1)))
            }
        }
        let starLabels = starLabels(faintest: faintest, behind: scene.sprites.filter { $0.kind == .lit || $0.kind == .sun }, pictures: pictures)
        // The most famous stars come before the constellations, the others after them.
        scene.labels += cardinalLabels() + bodyLabels + starLabels.bright + deepSky.labels.famous + constellationLabels() + deepSky.labels.others + starLabels.others
        if showsHorizontalGrid {
            scene.labels += gridLabels(step: step, colour: SIMD4(0.22, 0.34, 0.30, 1), toFrame: matrix_identity_double3x3, isEquatorial: false)
        }
        if options.contains(.equatorialGrid) {
            scene.labels += gridLabels(step: step, colour: SIMD4(0.16, 0.28, 0.50, 1), toFrame: view.toEquatorial.transpose, isEquatorial: true)
        }
        return scene
    }

    /// On screen, or nil when outside the picture or below the ground.
    private func position(_ direction: SIMD3<Double>, evenIfHidden: Bool = false) -> CGPoint? { onScreen(view.seen(direction), evenIfHidden: evenIfHidden) }

    private func onScreen(_ seen: SIMD3<Double>, evenIfHidden: Bool = false) -> CGPoint? {
        if showsGround, !evenIfHidden, seen.z < 0 { return nil }
        guard let point = camera.project(seen, in: size) else { return nil }
        // Room for the edge of a disc whose middle is outside.
        let margin = 60 + camera.focalLength(in: size) * 0.005
        return CGRect(origin: .zero, size: size).insetBy(dx: -margin, dy: -margin).contains(point) ? point : nil
    }

    // MARK: Bodies

    /// A disc at its true size and phase when it is large enough, otherwise a point as bright as a star of that magnitude.
    /// The Sun and Moon are never drawn smaller than 6 points, so that the phase can be seen in wide views.
    private func sprite(for body: BodyPosition, at centre: CGPoint, faintest: Double) -> SkyScene.Sprite {
        let focal = camera.focalLength(in: size), offset = hypot(centre.x - size.width / 2, centre.y - size.height / 2) / (2 * focal)
        let trueRadius = body.angularDiameter / 2 * .pi / 180 * focal * (1 + offset * offset)
        let colour = body.body.displayColour
        switch body.body {
        case .sun: return .init(kind: .sun, centre: centre, radius: max(6, trueRadius), colour: colour)
        case .moon: return .init(kind: .lit, centre: centre, radius: max(6, trueRadius), colour: colour, light: light(on: body, at: centre))
        default:
            // Unlike stars, planets stay visible when they are too faint for this view.
            let pointRadius = min(4.5, max(0.9, 0.55 + 0.34 * (faintest - (body.magnitude ?? 0))))
            if trueRadius < pointRadius { return .init(kind: .point, centre: centre, radius: pointRadius, colour: colour) }
            return .init(kind: .lit, centre: centre, radius: trueRadius, colour: colour, light: light(on: body, at: centre))
        }
    }

    /// The direction of sunlight on the disc, as seen on screen.
    private func light(on body: BodyPosition, at centre: CGPoint) -> SIMD3<Float> {
        let phase = body.phaseAngle * .pi / 180
        let sideways = body.toSun - simd_dot(body.toSun, body.direction) * body.direction
        guard simd_length(sideways) > 1e-9,
              let next = camera.project(view.seen(simd_normalize(body.direction + simd_normalize(sideways) * 1e-5)), in: size) else { return SIMD3(0, 0, 1) }
        let (x, y) = (next.x - centre.x, centre.y - next.y), length = max(hypot(x, y), 1e-12)
        return SIMD3(Float(x / length * sin(phase)), Float(y / length * sin(phase)), Float(cos(phase)))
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
        guard options.contains(.deepSky), let catalogue = model.deepSky else { return ([], ([], [])) }
        let showsNumbers = camera.fieldOfView < 12
        var marks: [SkyScene.Mark] = [], famous: [SkyScene.Label] = [], others: [SkyScene.Label] = []
        for index in model.visibleDeepSky(view: view, camera: camera, size: size) {
            let object = catalogue.objects[index], seen = view.seen(SIMD3<Double>(model.directions.deepSky[index]))
            guard !(showsGround && seen.z < 0), let centre = camera.project(seen, in: size), let mark = mark(for: .deepSky(index), at: centre) else { continue }
            // A picture shows its objects better than an outline does. Small ones inside a wide picture keep theirs.
            let isPictured = pictures.contains { picture in
                model.pictureIndex(of: index) == picture.index || (mark.semiMajor * 2 > picture.length * 0.1 && picture.edge.contains(centre))
            }
            if !isPictured { marks.append(mark) }
            let isFamous = object.messier != nil || !object.names.isEmpty
            guard isFamous || showsNumbers, model.selection != .deepSky(index), famous.count + others.count < 40 else { continue }
            let text = SIMD4(mark.colour * 1.25, 1)
            let caption = caption(for: index, among: pictures)
            let label = SkyScene.Label(object.displayName, at: caption ?? centre, placement: caption != nil || mark.semiMajor > 60 ? .near : .rightOf(gap: mark.semiMajor + 5),
                                       size: isFamous ? 12 : 10, colour: isFamous ? text : text * 0.6)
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
            return .init(name, at: CGPoint(x: point.x, y: point.y + 14), placement: .centred, size: name.count == 1 ? 17 : 12, colour: SIMD4(0.75, 0.30, 0.22, 1))
        }
    }

    private func constellationLabels() -> [SkyScene.Label] {
        guard options.contains(.constellationNames) else { return [] }
        return model.directions.constellations.enumerated().compactMap { index, direction in
            guard model.selection != .constellation(index), let point = position(direction) else { return nil }
            return .init(model.name(of: .constellation(index)), at: point, placement: .near, size: 13, colour: SIMD4(0.26, 0.42, 0.52, 1))
        }
    }

    private func starLabels(faintest: Double, behind discs: [SkyScene.Sprite], pictures: [DrawnPicture]) -> (bright: [SkyScene.Label], others: [SkyScene.Label]) {
        guard options.contains(.starNames) else { return ([], []) }
        // Catalogue numbers appear only in close views, and only for the brighter stars there.
        let showsNumbers = camera.fieldOfView < 12
        var labels: [SkyScene.Label] = [], bright = 0
        for index in model.visibleStars(view: view, camera: camera, size: size, faintest: showsNumbers ? faintest - 1.5 : faintest - 3) {
            let star = model.catalogue.stars[index]
            guard model.selection != .star(index), showsNumbers || star.name != nil,
                  let point = position(SIMD3<Double>(model.directions.stars[index])),
                  !discs.contains(where: { hypot($0.centre.x - point.x, $0.centre.y - point.y) < $0.radius }),
                  // Numbers would clutter a picture.
                  star.name != nil || !pictures.contains(where: { $0.edge.contains(point) }) else { continue }
            let isNamed = star.name != nil
            labels.append(.init(star.displayName, at: point, placement: .rightOf(gap: 8), size: isNamed ? 12 : 10,
                                colour: isNamed ? SIMD4(0.42, 0.50, 0.62, 1) : SIMD4(0.20, 0.25, 0.32, 1)))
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
