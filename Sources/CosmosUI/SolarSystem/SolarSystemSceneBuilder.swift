import CosmosAstronomy
import CosmosCore
import CoreGraphics
import CosmosRendering
import Foundation
import simd

/// Turns positions into one picture. Sizes and distances are never changed; bodies too small to see become points of light.
struct SolarSystemSceneBuilder {
    let state: SolarSystemState
    let options: SkyOptions
    let selection: Landmark?
    /// Whether to show what lies outside the solar system.
    let showsDistant: Bool
    let size: CGSize
    /// The camera's place: kilometres from the Sun on ICRS axes.
    private let eye: SIMD3<Double>
    private let toView: simd_double3x3
    private let focal: Double

    /// `toView` starts from ecliptic axes.
    init(state: SolarSystemState, eye: SIMD3<Double>, toView: simd_double3x3, size: CGSize, options: SkyOptions, selection: Landmark?, showsDistant: Bool = false) {
        self.state = state
        self.options = options
        self.selection = selection
        self.showsDistant = showsDistant
        self.size = size
        self.eye = eye
        self.toView = toView * AstronomyEngine.toEcliptic
        focal = OrbitCamera.focalLength(in: size)
    }

    typealias Place = (landmark: Landmark, point: CGPoint, radius: Double)

    func scene(orbits: [SolarSystemBody: OrbitPath], time: AstronomicalTime) -> (scene: SolarSystemScene, places: [Place]) {
        var scene = SolarSystemScene(toView: toView, solarRadius: SolarSystemBody.sun.radius)
        scene.faintestStar = options.contains(.longExposure) ? SolarSystemScene.longExposureLimit : SolarSystemScene.eyeLimit
        scene.milkyWay = options.contains(.milkyWay) ? 1 - GalaxyDrawing.modelShare(from: eye) : 0
        // From another star the planets would all lie on top of the Sun.
        let bodies = state.bodies.filter { $0.body == .sun || .body($0.body) == selection || simd_length($0.position) / max(simd_length(eye), 1) * focal > 1 }
        scene.bodies = bodies.map(body)
        if showsDistant {
            var proxima = body(.proximaCentauri, colour: StarColour.linearRGB(colourIndex: 1.807))
            // 11.01 from here, at 4.2465 light-years, in the Hipparcos catalogue.
            proxima.magnitude = 11.01 + 5 * log10(max(simd_length(proxima.centre), 1) / (4.2465 * DistantPlace.kilometresPerLightYear))
            scene.bodies += [proxima, blackHole]
            scene.galaxies = GalaxyDrawing.scenes(from: eye, in: state)
            scene.fromSun = eye / DistantPlace.kilometresPerLightYear
            // Stars at unknown distances are mostly remote. They fade out before the ship gets among them.
            let away = simd_length(scene.fromSun), share = min(1, max(0, (away - 20) / 180))
            scene.unplacedStars = 1 - share * share * (3 - 2 * share)
        }
        if options.contains(.orbits) {
            for body in SolarSystemBody.allCases where showsOrbit(of: body) {
                guard let path = orbits[body], let parent = body.parent else { continue }
                let start = state[parent].position - eye
                scene.paths.append(.init(points: path.points(through: state, at: time).map { point, age in
                    SIMD4(SIMD3<Float>(start + point), Float(0.06 + 0.40 * pow(1 - age, 1.6)))
                }, colour: body.displayColour * 0.7))
            }
        }

        var places: [Place] = []
        for state in bodies {
            let relative = state.position - eye
            guard let point = OrbitCamera.project(toView * relative, in: size) else { continue }
            let radius = max(SolarSystemRenderer.dotRadius, state.body.radius / simd_length(relative) * focal)
            if !isHidden(state.body, at: point) { places.append((.body(state.body), point, radius)) }
        }
        if showsDistant { places += DistantPlace.allCases.compactMap(place) }
        if let place = places.first(where: { $0.landmark == selection }), place.radius < 60 {
            scene.selection = (place.point, place.radius + 8)
        }
        if options.contains(.planetLabels) {
            // Earlier labels win where two would overlap; the Moon is so close to Earth that it comes last.
            func rank(_ landmark: Landmark) -> Int { landmark == selection ? 0 : landmark == .sun ? 1 : landmark == .moon ? 4 : landmark.body == nil ? 3 : 2 }
            // Names of dots sit a little lower, so that the orbit does not run through them.
            scene.labels = places.filter { $0.radius < 200 }.sorted { rank($0.landmark) < rank($1.landmark) }.map { place in
                SkyScene.Label(place.landmark.name, at: CGPoint(x: place.point.x, y: place.point.y + (place.radius < 10 ? 9 : 0)), placement: .rightOf(gap: place.radius * max(1, place.landmark.body.map(ringReach) ?? 1) + (place.landmark == selection ? 13 : 7)),
                               size: place.landmark == selection ? 14 : 12, colour: place.landmark == selection ? SIMD4(0.55, 0.75, 1, 1) : SIMD4(0.72, 0.74, 0.80, 1))
            }
        }
        return (scene, places)
    }

    /// Where a distant place is on screen. Galaxies are as large as their discs.
    private func place(_ distant: DistantPlace) -> Place? {
        let relative = state.position(of: .distant(distant)) - eye, away = simd_length(relative), kiloparsec = 1_000 * DistantPlace.kilometresPerParsec
        // The Milky Way has a place of its own only from outside. From there its centre needs no second name.
        let isOutside = simd_distance(state.position(of: .milkyWay), eye) > 14 * kiloparsec
        if distant == .milkyWay, !isOutside { return nil }
        if distant == .sagittariusA, isOutside, selection != .sagittariusA { return nil }
        guard let point = OrbitCamera.project(toView * relative, in: size) else { return nil }
        let radius = distant == .milkyWay ? 14 * kiloparsec : distant == .andromeda ? 20 * kiloparsec : distant.radius ?? 0
        guard !isHidden(at: point, distance: away) else { return nil }
        return (.distant(distant), point, max(SolarSystemRenderer.dotRadius, radius / away * focal))
    }

    private func body(_ distant: DistantPlace, colour: SIMD3<Float>) -> SolarSystemScene.Body {
        let radius = distant.radius ?? 1
        return .init(centre: state.position(of: .distant(distant)) - eye, radius: radius, polarRadius: radius, toFixed: matrix_identity_double3x3, colour: colour, toSun: .zero)
    }

    private var blackHole: SolarSystemScene.Body {
        var body = body(.sagittariusA, colour: SIMD3(1, 0.42, 0.10))
        body.isBlackHole = true
        return body
    }

    /// Orbits that would be a speck are left out: the Moon's, and Mercury's from very far away.
    func showsOrbit(of body: SolarSystemBody) -> Bool {
        guard let parent = body.parent else { return false }
        let extent = simd_distance(state[body].position, state[parent].position)
        return extent / max(simd_distance(state[parent].position, eye), 1) * focal > 6
    }

    private func ringReach(_ body: SolarSystemBody) -> Double { (body.rings.last?.outer ?? 0) / body.radius }

    private func body(_ state: BodyState) -> SolarSystemScene.Body {
        let body = state.body
        // Only Earth and the Moon come close enough to each other to cast visible shadows.
        let caster: SolarSystemBody? = body == .earth ? .moon : body == .moon ? .earth : nil
        var drawn = SolarSystemScene.Body(
            centre: state.position - eye, radius: body.radius, polarRadius: body.polarRadius, toFixed: state.toFixed,
            colour: body.measuredColour, toSun: -state.position,
            shadowCaster: caster.map { (self.state[$0].position - state.position, $0.radius) },
            rings: body.rings.map { .init(inner: $0.inner / body.radius, outer: $0.outer / body.radius, opticalDepth: $0.opticalDepth) },
            gridStep: options.contains(.surfaceGrid) ? 30 : nil,
            surface: body.surfaceMap.map { .init(name: $0.name, centreLongitude: $0.centreLongitude, isPlanetographic: $0.isPlanetographic, hasBlueAir: body == .earth, isRelative: $0.isRelative) })
        drawn.magnitude = body.visualMagnitude(toSun: -state.position, toObserver: eye - state.position)
        drawn.limbDarkening = body.limbDarkening
        drawn.isDusty = body.isDustyAndAirless
        drawn.ringScan = body.ringScan.map { $0.lowerBound / body.radius ... $0.upperBound / body.radius }
        return drawn
    }

    /// Whether a nearer body covers the middle of this one.
    private func isHidden(_ body: SolarSystemBody, at point: CGPoint) -> Bool { isHidden(at: point, distance: simd_distance(state[body].position, eye), except: body) }

    private func isHidden(at point: CGPoint, distance far: Double, except body: SolarSystemBody? = nil) -> Bool {
        return state.bodies.contains { other in
            let near = simd_distance(other.position, eye)
            guard other.body != body, near < far, let centre = OrbitCamera.project(toView * (other.position - eye), in: size) else { return false }
            let radius = other.body.radius / near * focal
            return radius > 4 && hypot(centre.x - point.x, centre.y - point.y) < radius
        }
    }
}
