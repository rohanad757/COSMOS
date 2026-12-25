import CoreGraphics
import CosmosAstronomy
import CosmosRendering
import simd

extension SkyMapModel {
    /// The object drawn nearest to `point`, preferring bright ones. Nil if nothing is close.
    func object(at point: CGPoint) -> SkyObject? {
        guard let shown else { return nil }
        let camera = shown.scene.camera
        func distance(_ direction: SIMD3<Double>) -> Double? {
            let seen = shown.view.seen(direction)
            if isBehindGround(seen, isGroundShown: shown.scene.showsGround) { return nil }
            return camera.project(seen, in: shown.size).map { hypot($0.x - point.x, $0.y - point.y) }
        }
        var best: (object: SkyObject, score: Double)?
        func consider(_ object: SkyObject, _ direction: SIMD3<Double>, magnitude: Double, reach: Double) {
            guard let distance = distance(direction), distance < reach else { return }
            let score = distance + max(-2, magnitude)
            if score < best?.score ?? .infinity { best = (object, score) }
        }
        /// Only what the sky's brightness and the air let through there.
        func isVisible(_ direction: SIMD3<Double>, _ magnitude: Double) -> Bool {
            magnitude < (shown.conditions?.faintestMagnitude(toward: shown.view.seen(direction)) ?? shown.scene.faintestMagnitude) + shown.scene.gain
        }
        for body in shown.snapshot.bodies {
            let radius = body.angularDiameter / 2 * .pi / 180 * camera.focalLength(in: shown.size)
            if radius < 4, let magnitude = body.magnitude, shown.conditions?.starlight == 0, !isVisible(body.direction, magnitude) { continue }
            consider(.body(body.body), body.direction, magnitude: radius > 12 ? -2 : body.magnitude ?? 0, reach: max(12, radius))
        }
        let faintest = shown.scene.faintestAnywhere
        for index in visibleStars(view: shown.view, camera: camera, size: shown.size, faintest: faintest) {
            let direction = SIMD3<Double>(directions.stars[index]), magnitude = catalogue.stars[index].magnitude
            guard let away = distance(direction), away < 12, isVisible(direction, magnitude) else { continue }
            consider(.star(index), direction, magnitude: magnitude, reach: 12)
        }
        if let stars = scenery.deepStars {
            let middle = SIMD3<Float>(shown.view.fromICRS.transpose * camera.direction(at: point, in: shown.size)), limit = Float(cos(min(0.3, 14 / camera.focalLength(in: shown.size) + 0.012)))
            for cell in shown.scene.deepStars {
                guard let values = deepStars[cell] else { continue }
                for index in stride(from: 0, to: values.count, by: 2) {
                    let value = values[index]
                    if Double(value.w) > faintest { break }
                    guard simd_dot(SIMD3(value.x, value.y, value.z), middle) > limit else { continue }
                    let direction = simd_normalize(SIMD3(Double(value.x), Double(value.y), Double(value.z)) + shown.snapshot.observerVelocity)
                    guard let away = distance(direction), away < 10, isVisible(direction, Double(value.w)) else { continue }
                    consider(.deepStar(stars.cells[cell].stars.lowerBound + index / 2), direction, magnitude: Double(value.w), reach: 10)
                }
            }
        }
        if options.contains(.deepSky), shown.conditions?.starlight ?? 1 > 0.1 {
            for index in visibleDeepSky(view: shown.view, camera: camera, size: shown.size) {
                guard let object = deepSky?.objects[index] else { continue }
                let direction = SIMD3<Double>(directions.deepSky[index])
                consider(.deepSky(index), direction, magnitude: object.prominence, reach: 12)
                // Anywhere inside a large object counts too, unless something else is near the pointer.
                let radius = (object.minorAxis ?? object.majorAxis ?? 0) / 120 * .pi / 180 * camera.focalLength(in: shown.size)
                if let distance = distance(direction), distance < radius, 100 + radius < best?.score ?? .infinity { best = (.deepSky(index), 100 + radius) }
            }
        }
        if best == nil, let picture = picture(at: point) { return objectOfPicture[picture].map(SkyObject.deepSky) }
        return best?.object
    }

    // MARK: Telescope pictures

    /// The picture that shows an object, if there is one.
    func picture(of object: SkyObject) -> TelescopePicture? {
        guard case .deepSky(let index) = object else { return nil }
        return pictureOfObject[index].flatMap { pictures?.pictures[$0] }
    }

    /// Below the horizon or behind a hill. `seen` is on the axes of the horizon.
    func isBehindGround(_ seen: SIMD3<Double>, isGroundShown: Bool) -> Bool {
        guard isGroundShown else { return false }
        let place = HorizontalCoordinates(direction: seen)
        guard let photo = scenery.landscapes[landscape] else { return place.altitude < 0 }
        let turned = (place.azimuth - landscapeTurn).truncatingRemainder(dividingBy: 360)
        return place.altitude < photo.skyline[min(359, Int(turned < 0 ? turned + 360 : turned))]
    }

    /// Degrees of azimuth at the photo's left edge. The desert's lowest hills belong where the map looks first.
    var landscapeTurn: Double { landscape == .desert ? ((place?.latitude ?? 0) >= 0 ? 180 : 0) - 138 : 0 }

    /// The closest view among the pictures drawn at `point`.
    private func picture(at point: CGPoint) -> Int? {
        guard let shown else { return nil }
        return shown.scene.pictures.last { $0.opacity > 0.5 && edge(ofPicture: $0.grid, view: shown.view, camera: shown.scene.camera, size: shown.size)?.contains(point) == true }?.grid
    }

    /// The outline on screen, or nil if part of it is behind the viewer.
    func edge(ofPicture index: Int, view: SkyView, camera: SkyCamera, size: CGSize) -> CGPath? {
        let side = SkyScene.pictureSquares, row = side + 1, first = index * row * row
        guard first + row * row <= directions.pictures.count else { return nil }
        let around = (0..<side).map { $0 } + (0..<side).map { $0 * row + side } + (0..<side).map { side * row + side - $0 } + (0..<side).map { (side - $0) * row }
        let points = around.compactMap { camera.project(view.seen(SIMD3<Double>(directions.pictures[first + $0])), in: size) }
        guard points.count == around.count else { return nil }
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        return path
    }

    /// Pictures large enough to be worth drawing. They fade in while zooming.
    func visiblePictures(view: SkyView, camera: SkyCamera, size: CGSize, starlight: Double = 1) -> [SkyScene.Picture] {
        guard options.contains(.telescopePictures), let pictures, !directions.pictures.isEmpty else { return [] }
        let row = SkyScene.pictureSquares + 1, middle = view.fromICRS.transpose * camera.direction, corner = camera.cornerAngle(in: size)
        return pictures.pictures.enumerated().compactMap { index, picture in
            let centre = SIMD3<Double>(directions.pictures[index * row * row + row * row / 2]), long = max(picture.width, picture.height)
            let away = acos(min(1, max(-1, simd_dot(centre, middle))))
            guard away < corner + (long * 0.75 + 0.6) * .pi / 180 else { return nil }
            // Stereographic projection enlarges towards the edges.
            let length = long * .pi / 180 * camera.focalLength(in: size) * 2 / (1 + cos(min(away, 2)))
            let t = min(1, max(0, (length - 24) / 40)), opacity = Float(t * t * (3 - 2 * t) * starlight)
            return opacity > 0 ? .init(name: picture.id, grid: index, length: length, opacity: opacity) : nil
        }
    }

    /// The picture that is mainly of this object, or shows it as well.
    func pictureIndex(of object: Int) -> Int? { pictureOfObject[object] }
    func isMainObject(_ object: Int, ofPicture picture: Int) -> Bool { objectOfPicture[picture] == object }
}
