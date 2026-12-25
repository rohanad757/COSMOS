import AppKit
import CosmosAstronomy
import CosmosCore
import CosmosMissions
import CosmosRendering
import Observation
import simd

/// Spacecraft in the solar system: where they are, where they have been and where they go.
@MainActor @Observable final class ProbesModel: TimeControlled, SpacePicture {
    enum Centre: Hashable { case body(SolarSystemBody), probe(Int) }

    /// A trajectory ready for drawing.
    struct Route: Sendable {
        var trajectory: Trajectory
        /// Julian dates (TDB) of `points`.
        var times: [Double]
        /// Kilometres from the Sun, or from the body in `around` at the same moment.
        var points: [SIMD3<Double>]
        var around: SolarSystemBody?
    }

    private(set) var clock = SimulationClock()
    private(set) var centre = Centre.body(.sun)
    private(set) var selection: Int?
    private(set) var routes: [Int: Route] = [:]
    var problem: String?
    var frameReport = ""

    let engine: AstronomyEngine
    let speeds = [SimulationClock.speeds[0]] + SimulationClock.speeds.suffix(3) + [.init(title: "1 Month per Second", rate: 2_629_800), .init(title: "1 Year per Second", rate: 31_557_600)]
    @ObservationIgnored var options = SkyOptions.standard { didSet { requestDraw() } }
    @ObservationIgnored var requestDraw: () -> Void = {}
    /// The view that shows this now. A view that closes late must not cut off the one that replaced it.
    @ObservationIgnored weak var viewer: AnyObject?
    /// Circling the centre, on ecliptic axes.
    @ObservationIgnored private(set) var camera = overview
    @ObservationIgnored private var glide: (camera: OrbitCamera, centre: SIMD3<Double>, start: Date)?
    @ObservationIgnored private var orbits: [SolarSystemBody: OrbitPath] = [:]
    @ObservationIgnored private var pictures = 0
    @ObservationIgnored private var shown: [(probe: Int, point: CGPoint)] = []

    private static let overview = OrbitCamera(longitude: -90, latitude: 42, distance: 7.5e8)
    static let furthest = 1.2e11, glideDuration = 2.0

    init(engine: AstronomyEngine) { self.engine = engine }

    // MARK: Data

    func setTrajectory(_ trajectory: Trajectory, for probe: Probe) async {
        guard routes[probe.id]?.trajectory != trajectory else { return }
        routes[probe.id] = await Self.route(trajectory, probe: probe, engine: engine)
        requestDraw()
    }

    func clearRoutes() { routes = [:] }

    @concurrent private static func route(_ trajectory: Trajectory, probe: Probe, engine: AstronomyEngine) async -> Route {
        let times = trajectory.drawingTimes(), places = times.map { trajectory.state(at: $0)!.position }
        guard let body = probe.companion else { return Route(trajectory: trajectory, times: times, points: places) }
        let points = zip(times, places).compactMap { time, place in engine.position(of: body, julianDate: time).map { place - $0 } }
        return points.count == times.count ? Route(trajectory: trajectory, times: times, points: points, around: body) : Route(trajectory: trajectory, times: times, points: places)
    }

    static func julianDate(_ time: AstronomicalTime) -> Double { time.tdb.day + time.tdb.fraction }

    /// Kilometres from the Sun and per second. Nil if no path covers the moment.
    func state(of probe: Int, at date: Date) -> (position: SIMD3<Double>, velocity: SIMD3<Double>)? {
        routes[probe]?.trajectory.state(at: Self.julianDate(engine.time(at: date)))
    }

    // MARK: Control

    func setRate(_ rate: Double) { clock.setRate(rate, at: .now); requestDraw() }
    func setDate(_ date: Date) { clock.set(date, at: .now); requestDraw() }
    func returnToNow() { clock.returnToNow(); requestDraw() }
    func select(_ probe: Int?) { selection = probe; requestDraw() }
    func clearSelection() { select(nil) }

    func turn(x: Double, y: Double) {
        camera.look(longitude: camera.longitude - x * 0.3, latitude: camera.latitude + y * 0.3)
        requestDraw()
    }

    func zoom(by factor: Double) {
        let closest = switch centre { case .body(let body): body.radius * 1.5; case .probe: 50_000.0 }
        camera.distance = min(Self.furthest, max(closest, camera.distance / factor))
        requestDraw()
    }

    func showInner(now: Date = .now) { move(to: .body(.sun), Self.overview, now: now) }
    func showPlanets(now: Date = .now) { move(to: .body(.sun), OrbitCamera(longitude: -90, latitude: 38, distance: 1.35e10), now: now) }
    func showAll(now: Date = .now) { move(to: .body(.sun), OrbitCamera(longitude: -60, latitude: 24, distance: 6.2e10), now: now) }

    func go(to number: Int, now: Date = .now) {
        guard let probe = Probe.all.first(where: { $0.id == number }), let place = state(of: number, at: clock.date(at: now))?.position else { return }
        selection = number
        if let body = probe.companion, let state = try? engine.solarSystem(at: engine.time(at: clock.date(at: now)), rotation: false) {
            // Both the spacecraft and what it stays close to.
            move(to: .body(body), OrbitCamera(longitude: camera.longitude, latitude: 35, distance: max(body.radius * 6, simd_distance(place, state[body].position) * 3.2)), now: now)
        } else {
            move(to: .probe(number), OrbitCamera(longitude: camera.longitude, latitude: 30, distance: max(3e6, simd_length(place) * 0.5)), now: now)
        }
    }

    private func move(to centre: Centre, _ end: OrbitCamera, now: Date) {
        if let state = try? engine.solarSystem(at: engine.time(at: clock.date(at: now)), rotation: false), !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            glide = (camera, place(of: self.centre, state: state, date: clock.date(at: now)), now)
        }
        self.centre = centre
        camera = end
        requestDraw()
    }

    private func place(of centre: Centre, state: SolarSystemState, date: Date) -> SIMD3<Double> {
        switch centre {
        case .body(let body): state[body].position
        case .probe(let number): self.state(of: number, at: date)?.position ?? .zero
        }
    }

    var timeUntilNextFrame: TimeInterval { glide != nil || abs(clock.rate) > 1 ? 0 : clock.isPaused ? 3_600 : 1 }

    // MARK: Pictures

    func scene(size: CGSize, now: Date) throws -> SolarSystemScene {
        let date = clock.date(at: now), time = engine.time(at: date), state = try engine.solarSystem(at: time), julian = Self.julianDate(time)
        var middle = place(of: centre, state: state, date: date), camera = camera
        if let glide {
            let share = max(0, now.timeIntervalSince(glide.start) / Self.glideDuration), e = share * share * (3 - 2 * share)
            if share >= 1 { self.glide = nil } else {
                let turn = (camera.longitude - glide.camera.longitude).remainder(dividingBy: 360)
                middle = glide.centre + (middle - glide.centre) * e
                camera = OrbitCamera(longitude: glide.camera.longitude + turn * e, latitude: glide.camera.latitude + (camera.latitude - glide.camera.latitude) * e,
                                     distance: exp(log(glide.camera.distance) + log(camera.distance / glide.camera.distance) * e))
            }
        }
        let eye = middle + AstronomyEngine.toEcliptic.transpose * camera.offset
        let builder = SolarSystemSceneBuilder(state: state, eye: eye, toView: camera.toView, size: size, options: options.union([.orbits, .planetLabels]), selection: nil)
        for body in SolarSystemBody.allCases where body != .sun && builder.showsOrbit(of: body) && orbits[body]?.covers(time) != true {
            orbits[body] = try engine.orbit(of: body, around: time)
        }
        var scene = builder.scene(orbits: orbits, time: time).scene
        let toView = scene.toView, focal = OrbitCamera.focalLength(in: size)
        shown = []
        var names: [SkyScene.Label] = [], dots: [SIMD4<Float>] = []
        for probe in Probe.all {
            guard let route = routes[probe.id], let here = route.trajectory.state(at: julian)?.position else { continue }
            let isSelected = probe.id == selection, base = route.around.map { state[$0].position } ?? .zero, relative = here - eye
            // Those close to a planet would only cover it when seen from afar.
            let apart = route.around.map { simd_distance(here, state[$0].position) / simd_length(relative) * focal } ?? .infinity
            guard isSelected || apart > 12 else { continue }
            // An orbiter's path is only worth drawing if the table is fine enough to show it.
            if probe.orbits == nil || probe.companion != nil {
                // Only the selected path is shown whole. Others fade away from today, the later the further out, where everything is slower.
                let strength: Float = isSelected ? 1 : selection == nil ? 0.6 : 0.25, days = 60 * max(1, simd_length(here) / 149_597_870.7)
                let next = route.times.firstIndex { $0 > julian } ?? route.points.count
                var points = zip(route.times, route.points).map { time, place in
                    SIMD4(SIMD3<Float>(base + place - eye), (time <= julian ? 0.75 : 0.3) * strength * (isSelected ? 1 : Float(exp(-abs(time - julian) / days))))
                }
                points.insert(SIMD4(SIMD3<Float>(relative), 0.75 * strength), at: next)
                scene.paths.append(.init(points: points, colour: isSelected ? SIMD3(0.30, 0.60, 1) : SIMD3(0.35, 0.75, 0.65)))
            }
            dots += [SIMD4(SIMD3<Float>(relative), 1), .zero]
            scene.bodies.append(.init(centre: relative, radius: 0.01, polarRadius: 0.01, toFixed: matrix_identity_double3x3, colour: SIMD3(0.55, 1, 0.85), toSun: -here))
            guard let point = OrbitCamera.project(toView * relative, in: size), CGRect(origin: .zero, size: size).insetBy(dx: -50, dy: -50).contains(point) else { continue }
            shown.append((probe.id, point))
            let label = SkyScene.Label(probe.name, at: point, placement: .rightOf(gap: isSelected ? 14 : 7), size: isSelected ? 14 : 12,
                                       colour: isSelected ? SIMD4(0.55, 0.75, 1, 1) : SIMD4(0.55, 0.92, 0.80, 1))
            if isSelected { scene.selection = (point, 10); names.insert(label, at: 0) } else { names.append(label) }
        }
        scene.labels = names + scene.labels
        // Points of a fixed size, on axes that start at the camera so that they stay exact far from the Sun.
        pictures -= 1
        scene.satellites = .init(version: pictures, states: dots, age: 0, toSky: matrix_identity_double3x3, centre: .zero, toSun: .zero)
        return scene
    }

    func click(at point: CGPoint, twice: Bool) {
        let found = shown.map { ($0.probe, hypot($0.point.x - point.x, $0.point.y - point.y)) }.filter { $0.1 < 14 }.min { $0.1 < $1.1 }?.0
        if let found, twice { go(to: found) } else if !twice || found != nil { select(found) }
    }
}

extension Probe {
    /// What the path is drawn around, because the spacecraft stays with it.
    var companion: SolarSystemBody? { orbits == .jupiter ? .jupiter : [-170, -21].contains(id) ? .earth : nil }
}
