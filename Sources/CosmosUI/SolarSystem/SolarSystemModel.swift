import AppKit
import CosmosAstronomy
import CosmosCore
import CosmosJourney
import CosmosRendering
import Observation
import simd

/// The state of the 3D solar system: what time it shows, where the camera is and what is selected. Builds each picture.
@MainActor @Observable
final class SolarSystemModel: TimeControlled {
    private(set) var clock = SimulationClock()
    /// On ecliptic axes, circling `centre`. During a journey this is where it will end.
    private(set) var camera = overview(.inner)
    private(set) var centre = SolarSystemBody.sun
    private(set) var selection: Landmark?
    /// Why nothing can be drawn, if so.
    var problem: String?
    var frameReport = ""
    /// What the ship's instruments show. Nil when the camera is not in the ship.
    var ship: ShipReadout?

    let engine: AstronomyEngine
    let catalogue: StarCatalogue
    let speeds = SimulationClock.speeds + [.init(title: "1 Month per Second", rate: 2_629_800), .init(title: "1 Year per Second", rate: 31_557_600)]
    @ObservationIgnored var controls = FlightControls.standard { didSet { releaseKeys() } }
    @ObservationIgnored var options = SkyOptions.standard { didSet { requestDraw() } }
    /// Asks the view for a new picture.
    @ObservationIgnored var requestDraw: () -> Void = {}
    /// The view that shows this now. A view that closes late must not cut off the one that replaced it.
    @ObservationIgnored weak var viewer: AnyObject?
    @ObservationIgnored var starsChanged: ([SIMD3<Float>]) -> Void = { _ in }

    @ObservationIgnored private(set) var stars: [SIMD3<Float>] = []
    @ObservationIgnored private var starsFor: Date?
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var orbits: [SolarSystemBody: OrbitPath] = [:]
    /// A camera movement under way: where it began, relative to the new centre.
    /// The ship itself changes with every picture, so views read `ship` instead.
    @ObservationIgnored var flight: Flight?
    @ObservationIgnored var held: Set<FlightAction> = []
    @ObservationIgnored var lastStep: Date?
    @ObservationIgnored var rateBeforePause = 1.0
    @ObservationIgnored var shipMessage: String?
    /// Gives the 3D view the keyboard.
    @ObservationIgnored var takeKeyboard: () -> Void = {}
    @ObservationIgnored private var move: (camera: OrbitCamera, offset: SIMD3<Double>, start: Date)?
    /// The last picture, so that clicks refer to what was on screen.
    @ObservationIgnored private var shown: [SolarSystemSceneBuilder.Place] = []

    static let moveDuration = 2.4

    init(engine: AstronomyEngine, catalogue: StarCatalogue) {
        self.engine = engine
        self.catalogue = catalogue
    }

    enum Overview: String, CaseIterable, Identifiable {
        case inner = "Inner Planets", whole = "Whole Solar System"
        var id: Self { self }
    }

    private static func overview(_ view: Overview) -> OrbitCamera {
        OrbitCamera(longitude: -90, latitude: 38, distance: view == .inner ? 6.5e8 : 1.35e10)
    }

    // MARK: Control

    func setRate(_ rate: Double) { setRate(rate, at: .now) }
    func setRate(_ rate: Double, at now: Date) { clock.setRate(rate, at: now); requestDraw() }
    func setDate(_ date: Date) { clock.set(date, at: .now); dateChanged() }
    func returnToNow() { clock.returnToNow(); dateChanged() }

    func select(_ landmark: Landmark?) { selection = landmark; requestDraw() }

    /// Turns the camera around the centre. `x` and `y` are the movement on screen in points.
    func turn(x: Double, y: Double) {
        if turnShip(x: x, y: y) { return }
        // Slower close to the surface, where a small turn moves the view a long way.
        let speed = 0.3 * min(1, (camera.distance - centre.radius) / centre.radius)
        camera.look(longitude: camera.longitude - x * speed, latitude: camera.latitude + y * speed)
        requestDraw()
    }

    func look(longitude: Double, latitude: Double) { camera.look(longitude: longitude, latitude: latitude); requestDraw() }

    func zoom(by factor: Double) {
        guard flight == nil else { return }
        // Zooming changes the height above the surface, so that it stays smooth down to the ground.
        let height = max(camera.distance - centre.radius, centre.radius * 0.05) / factor
        camera.distance = min(OrbitCamera.furthest, max(centre.radius * 1.1, centre.radius + height))
        requestDraw()
    }

    /// Moves the camera to a body and keeps it in the middle. In the ship, flies there.
    func go(to body: SolarSystemBody, now: Date = .now) {
        guard flight == nil else { return launch(to: .body(body), now: now) }
        guard let state = try? state(at: now) else { return }
        selection = .body(body)
        start(to: body, end: Self.viewpoint(of: body, in: state, from: camera.longitude), state: state, now: now)
    }

    /// Only the ship reaches places outside the solar system.
    func visit(_ landmark: Landmark, now: Date = .now) {
        if let body = landmark.body { return go(to: body, now: now) }
        board(now: now)
        launch(to: landmark, now: now)
    }

    /// A good place to look at a body from. `longitude` is where to look at the Sun from.
    static func viewpoint(of body: SolarSystemBody, in state: SolarSystemState, from longitude: Double) -> OrbitCamera {
        let size = max(body.radius, body.rings.last.map { $0.outer * 0.75 } ?? 0)
        var end = OrbitCamera(longitude: longitude, latitude: 20, distance: size * 5)
        if body != .sun {
            // From the sunlit side, a little to one side so that the shadow gives it depth.
            let sun = SkyCamera.angles(AstronomyEngine.toEcliptic * -state[body].position)
            end.look(longitude: sun.longitude + 40, latitude: sun.latitude + 14)
        }
        return end
    }

    func show(_ overview: Overview, now: Date = .now, isAnimated: Bool = true) {
        guard flight == nil else { return }
        guard let state = try? state(at: now) else { return }
        start(to: .sun, end: Self.overview(overview), state: state, now: now)
        if !isAnimated { move = nil }
    }

    private func start(to body: SolarSystemBody, end: OrbitCamera, state: SolarSystemState, now: Date) {
        start(to: body, end: end, from: pose(state: state, now: now), state: state, now: now)
    }

    func start(to body: SolarSystemBody, end: OrbitCamera, from pose: (camera: OrbitCamera, centre: SIMD3<Double>), state: SolarSystemState, now: Date) {
        move = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : (pose.camera, pose.centre - state[body].position, now)
        centre = body
        camera = end
        requestDraw()
    }

    func state(at now: Date) throws -> SolarSystemState { try engine.solarSystem(at: engine.time(at: clock.date(at: now))) }

    /// The camera at this moment, and the point it circles: kilometres from the Sun on ICRS axes.
    func pose(state: SolarSystemState, now: Date) -> (camera: OrbitCamera, centre: SIMD3<Double>) {
        let end = state[centre].position
        guard let move else { return (camera, end) }
        let share = min(1, max(0, now.timeIntervalSince(move.start) / Self.moveDuration))
        let e = share * share * share * (share * (share * 6 - 15) + 10)
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * e }
        let turn = (camera.longitude - move.camera.longitude).remainder(dividingBy: 360)
        // Backing away in the middle shows where the journey leads.
        let away = sin(.pi * e) * simd_length(move.offset) * 0.6
        return (OrbitCamera(longitude: move.camera.longitude + turn * e, latitude: mix(move.camera.latitude, camera.latitude),
                            distance: exp(mix(log(move.camera.distance), log(camera.distance))) + away),
                end + move.offset * (1 - e))
    }

    // MARK: Pictures

    func scene(size: CGSize, now: Date = .now) throws -> SolarSystemScene {
        let date = clock.date(at: now), time = engine.time(at: date), state = try engine.solarSystem(at: time)
        if let move, now.timeIntervalSince(move.start) >= Self.moveDuration { self.move = nil }
        refreshStars(at: date)
        advanceShip(now: now, date: date, state: state)
        let eye: SIMD3<Double>, toView: simd_double3x3
        if let flight {
            (eye, toView) = (flight.place.position(in: state), flight.toView)
        } else {
            let pose = pose(state: state, now: now)
            (eye, toView) = (pose.centre + AstronomyEngine.toEcliptic.transpose * pose.camera.offset, pose.camera.toView)
        }

        let builder = SolarSystemSceneBuilder(state: state, eye: eye, toView: toView, size: size, options: options, selection: selection, showsDistant: flight != nil)
        if options.contains(.orbits) {
            for body in SolarSystemBody.allCases where body != .sun && builder.showsOrbit(of: body) && orbits[body]?.covers(time) != true {
                orbits[body] = try engine.orbit(of: body, around: time)
            }
        }
        let (scene, places) = builder.scene(orbits: orbits, time: time)
        shown = places
        return scene
    }

    /// Seconds until the picture has changed visibly.
    var timeUntilNextFrame: TimeInterval { move != nil || flight?.isMoving(timeRuns: clock.rate > 0) == true || abs(clock.rate) > 1 ? 0 : clock.isPaused ? 3_600 : 1 }

    /// The body drawn at a point, the nearest one if several are.
    func landmark(at point: CGPoint) -> Landmark? {
        shown.filter { hypot($0.point.x - point.x, $0.point.y - point.y) < max($0.radius, 12) }
            .min { a, b in
                // Small ones first: they are harder to hit.
                a.radius == b.radius ? hypot(a.point.x - point.x, a.point.y - point.y) < hypot(b.point.x - point.x, b.point.y - point.y) : a.radius < b.radius
            }?.landmark
    }

    // MARK: Stars

    /// The stars drift by at most 10 arcseconds a year, so this is rarely needed.
    private func refreshStars(at date: Date) {
        guard refresh == nil, starsFor.map({ abs(date.timeIntervalSince($0)) > 5 * 31_557_600 }) ?? true else { return }
        starsFor = date
        refresh = Task { [engine, catalogue] in
            stars = await Self.directions(engine, catalogue, date)
            refresh = nil
            starsChanged(stars)
            requestDraw()
        }
    }

    @concurrent private static func directions(_ engine: AstronomyEngine, _ catalogue: StarCatalogue, _ date: Date) async -> [SIMD3<Float>] {
        engine.directions(ofStarsAround: catalogue.stars, at: engine.time(at: date))
    }

    func finishRefreshing() async { await refresh?.value }

    // MARK: Details

    struct Facts {
        let name: String, kind: String
        let rows: [ObjectInfo.Row]
        let note: String?
    }

    func facts(about landmark: Landmark, at date: Date) throws -> Facts {
        let state = try engine.solarSystem(at: engine.time(at: date))
        return switch landmark {
        case .body(let body): facts(about: body, in: state)
        case .distant(let place): facts(about: place, in: state)
        }
    }

    private func facts(about body: SolarSystemBody, in state: SolarSystemState) -> Facts {
        func number(_ value: Double, _ digits: Int) -> String { value.formatted(.number.precision(.fractionLength(digits))) }
        func days(_ value: Double) -> String {
            let value = abs(value)
            return value < 2 ? "\(number(value * 24, 2)) hours" : value < 1_000 ? "\(number(value, 2)) days" : "\(number(value / 365.25, 2)) years"
        }
        var rows: [ObjectInfo.Row] = []
        if body != .sun { rows.append(.init(label: "Distance from Sun", value: PositionText.length(state.distance(body, .sun)))) }
        if body != .earth {
            let distance = state.distance(body, .earth)
            rows += [.init(label: "Distance from Earth", value: PositionText.length(distance)),
                     .init(label: "Light travel time to Earth", value: PositionText.duration(distance / 299_792.458))]
        }
        if let speed = state.speed(of: body), let parent = body.parent {
            rows.append(.init(label: parent == .sun ? "Speed around Sun" : "Speed around Earth", value: "\(number(speed, 2)) km/s"))
        }
        if let period = body.orbitalPeriod { rows.append(.init(label: "Orbital period", value: days(period))) }
        rows.append(.init(label: "Rotation period", value: days(body.rotationPeriod)))
        if let tilt = state.axialTilt(of: body) { rows.append(.init(label: "Axial tilt", value: "\(number(tilt, 1))°\(tilt > 90 ? ", turns backwards" : "")")) }
        rows.append(.init(label: "Equatorial radius", value: "\(number(body.radius, body.radius < 10_000 ? 1 : 0)) km"))
        if body.polarRadius != body.radius { rows.append(.init(label: "Polar radius", value: "\(number(body.polarRadius, body.radius < 10_000 ? 1 : 0)) km")) }
        let note: String? = switch body {
        case .sun: "The glare around the disc is a visual effect: light that spreads in a camera. Stars are shown as in a longer exposure; next to the real Sun a camera would not record them."
        case .saturn: "The rings are a reconstruction: their edges are measured, but each has one typical density. The real rings are far more finely divided."
        case .jupiter, .uranus, .neptune: "The rotation is that of the interior. Clouds move at other speeds. Its thin, dark rings are not shown."
        case .pluto: "Drawn at the centre of mass of Pluto and its moon Charon, about 2,100 km from Pluto’s own centre."
        default: nil
        }
        return Facts(name: body.name, kind: body.kind, rows: rows, note: note)
    }
}
