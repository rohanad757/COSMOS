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
        for satellite in visibleSatellites(at: shown.date, starlight: shown.conditions?.starlight ?? 1) {
            let direction = shown.view.fromICRS.transpose * satellite.now.direction
            if isVisible(direction, SkySatellites.drawnMagnitude(satellite.number)) { consider(.satellite(satellite.number), direction, magnitude: 0, reach: 16) }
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
        return best?.object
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
}
