import CosmosAstronomy
import CosmosCore
import CosmosOrbits
import CosmosRendering
import Foundation
import simd

extension SkyMapModel {
    /// Those that could be seen now: above the horizon, lit by the Sun, in front of a sky that is not bright. The stations first.
    func visibleSatellites(at date: Date, starlight: Double) -> [SkySatellites.Place] {
        guard let place, options.contains(.satellites), starlight > 0.02, abs(clock.rate) <= SkySatellites.fastest else { return [] }
        let places = satellites.places(at: date, from: place)
        return satellites.all.compactMap { places[$0.elements.catalogueNumber] }.filter { $0.now.direction.z > 0 && $0.now.sunlight != .none }
    }
}

/// Space stations and satellites: moving points of light with a short streak, and the whole path of the selected one.
extension SkySceneBuilder {
    private static let colour = SIMD3<Float>(1, 0.97, 0.90)
    private static let labelColour = SIMD4<Float>(0.56, 0.93, 0.80, 0.95)

    /// Returns the names, the stations first.
    func addSatellites(to scene: inout SkyScene) -> [SkyScene.Label] {
        guard view.isHorizontal else { return [] }
        if case .satellite(let number) = model.selection { addPath(of: number, to: &scene) }
        var labels: [SkyScene.Label] = []
        for satellite in model.visibleSatellites(at: date, starlight: starlight) {
            guard let end = onScreen(view.refracted(satellite.now.direction)) else { continue }
            let above = limit(toward: view.fromICRS.transpose * satellite.now.direction) + scene.gain - SkySatellites.drawnMagnitude(satellite.number)
            guard above > 0 else { continue }
            scene.fastestSatellite = max(scene.fastestSatellite, satellite.speed)
            let strength = min(60, 0.10 * pow(10, 0.4 * above)) * min(1, above / 0.6) * (satellite.now.sunlight == .partial ? 0.4 : 1)
            // Shows which way it flies, also in a still picture.
            if let start = onScreen(view.refracted(satellite.before)) {
                let length = hypot(end.x - start.x, end.y - start.y), count = min(24, Int(length / 2.2))
                for index in 0..<max(0, count) {
                    let share = Double(index + 1) / Double(count + 1)
                    scene.sprites.append(.init(kind: .point, centre: CGPoint(x: start.x + (end.x - start.x) * share, y: start.y + (end.y - start.y) * share),
                                               colour: Self.colour, strength: min(strength, 1.2) * 0.45 * share * share))
                }
            }
            scene.sprites.append(.init(kind: .point, centre: end, colour: Self.colour, strength: strength))
            guard model.selection != .satellite(satellite.number), let name = model.satellites[satellite.number]?.elements.title else { continue }
            let isStation = TrackerModel.stations.contains(satellite.number)
            labels.append(.init(name, at: end, placement: .rightOf(gap: 9), size: isStation ? 13 : 10.5, colour: isStation ? Self.labelColour : Self.labelColour * SIMD4(1, 1, 1, 0.65), isBold: isStation))
        }
        return labels
    }

    /// A dot every ten seconds, amber in sunlight and dim in Earth's shadow, with the time at every full minute.
    private func addPath(of number: Int, to scene: inout SkyScene) {
        guard let place = model.place, abs(model.clock.rate) <= SkySatellites.fastest else { return }
        let track = model.satellites.track(of: number, at: date, from: place)
        var last: CGPoint?, lastLabel: CGPoint?
        for (moment, sighting) in track {
            guard let point = onScreen(view.refracted(sighting.direction)) else { continue }
            // Satellites far away hardly move, and their dots would pile up.
            if let last, hypot(last.x - point.x, last.y - point.y) < 5 { continue }
            last = point
            let isLit = sighting.sunlight == .full
            scene.sprites.append(.init(kind: .point, centre: point, colour: isLit ? SIMD3(1, 0.62, 0.22) : SIMD3(0.45, 0.55, 0.75), strength: isLit ? 0.7 : 0.4))
            let second = moment.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
            if second < 10, lastLabel.map({ hypot($0.x - point.x, $0.y - point.y) > 60 }) ?? true {
                lastLabel = point
                scene.labels.append(.init(PositionText.shortTime(moment, in: model.timeZone), at: point, placement: .rightOf(gap: 7), size: 10.5, colour: isLit ? SIMD4(1, 0.78, 0.48, 0.9) : SIMD4(0.65, 0.72, 0.86, 0.7)))
            }
        }
        if case .satellite(let selected) = model.selection, let now = model.satellites.places(at: date, from: place)[selected], now.now.direction.z > 0 {
            scene.fastestSatellite = max(scene.fastestSatellite, now.speed)
        }
    }
}
