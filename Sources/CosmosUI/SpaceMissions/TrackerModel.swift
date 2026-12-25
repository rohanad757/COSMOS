import AppKit
import CosmosAstronomy
import CosmosCore
import CosmosOrbits
import CosmosRendering
import Observation
import simd

/// A 3D view of space that `SpaceMetalView` shows and controls.
@MainActor protocol SpacePicture: AnyObject {
    var clock: SimulationClock { get }
    var options: SkyOptions { get }
    var problem: String? { get set }
    var frameReport: String { get set }
    var requestDraw: () -> Void { get set }
    var viewer: AnyObject? { get set }
    var timeUntilNextFrame: TimeInterval { get }
    func scene(size: CGSize, now: Date) throws -> SolarSystemScene
    func turn(x: Double, y: Double)
    func zoom(by factor: Double)
    func click(at point: CGPoint, twice: Bool)
    func setRate(_ rate: Double)
    func clearSelection()
}

/// Earth with satellites: what time it shows, from where, and what is selected.
@MainActor @Observable final class TrackerModel: TimeControlled, SpacePicture {
    enum Viewpoint: String, CaseIterable, Identifiable {
        case globe = "Whole Earth", follow = "Follow", onboard = "Look Out"
        var id: Self { self }
    }

    private(set) var clock = SimulationClock()
    private(set) var viewpoint = Viewpoint.globe
    /// Whether the camera turns with the ground, so that countries stay where they are.
    private(set) var turnsWithEarth = true
    /// A catalogue number.
    private(set) var selection: Int?
    private(set) var satellites: [MeanElements] = []
    private(set) var nextPass: SatellitePass?
    private(set) var isSearchingPass = false
    var problem: String?
    var frameReport = ""

    let engine: AstronomyEngine
    let speeds = Array(SimulationClock.speeds.prefix(5))
    @ObservationIgnored var options = SkyOptions.standard { didSet { requestDraw() } }
    @ObservationIgnored var requestDraw: () -> Void = {}
    /// The view that shows this now. A view that closes late must not cut off the one that replaced it.
    @ObservationIgnored weak var viewer: AnyObject?
    @ObservationIgnored var place: GeographicLocation? { didSet { if place != oldValue { findNextPass(); requestDraw() } } }
    @ObservationIgnored let swarm = SatelliteSwarm()

    /// Around Earth's centre, on axes that turn with Earth or not.
    @ObservationIgnored private(set) var camera = OrbitCamera(longitude: 10, latitude: 25, distance: 30_000)
    /// While following: how far the camera is from straight above the satellite, in degrees.
    @ObservationIgnored private var beside = SIMD2(-14.0, -18.0)
    /// On board: degrees to the right of the direction of flight, and above the horizontal.
    @ObservationIgnored private var gaze = SIMD2(0.0, -24.0)
    @ObservationIgnored private var glide: (from: OrbitCamera, start: Date)?
    @ObservationIgnored private var lines: (key: Int, date: Date, orbit: [SIMD4<Double>], ground: [SIMD4<Double>])?
    @ObservationIgnored private var search: Task<Void, Never>?
    @ObservationIgnored private var height = 800.0
    /// The last picture, so that clicks refer to what was on screen.
    @ObservationIgnored private var shown: (toView: simd_double3x3, swarm: SolarSystemScene.Swarm, size: CGSize)?

    static let glideDuration = 1.4
    static let closest = 6_378.0 * 1.06, furthest = 600_000.0
    /// The two space stations, which carry people.
    nonisolated static let stations: Set<Int> = [25_544, 48_274]

    init(engine: AstronomyEngine) { self.engine = engine }

    // MARK: Satellites

    func setSatellites(_ satellites: [SGP4]) {
        swarm.set(satellites, emphasised: Self.stations)
        self.satellites = satellites.map(\.elements)
        lines = nil
        if let selection, swarm[selection] == nil { select(nil) } else { findNextPass() }
        requestDraw()
    }

    var selected: MeanElements? { selection.flatMap { swarm[$0]?.elements } }

    func select(_ number: Int?) {
        guard number != selection else { return }
        selection = number
        lines = nil
        if number == nil, viewpoint != .globe { setViewpoint(.globe) }
        findNextPass()
        requestDraw()
    }

    func clearSelection() { select(nil) }

    /// By name or catalogue number, the stations first.
    func search(_ text: String) -> [MeanElements] {
        let words = text.split(separator: " ")
        guard !words.isEmpty else { return [] }
        func rank(_ satellite: MeanElements) -> Int { Self.stations.contains(satellite.catalogueNumber) ? 0 : satellite.name.lowercased().hasPrefix(words[0].lowercased()) ? 1 : 2 }
        return satellites.filter { satellite in
            String(satellite.catalogueNumber) == text || words.allSatisfy { satellite.title.localizedCaseInsensitiveContains($0) }
        }.sorted { (rank($0), $0.name.count, $0.name) < (rank($1), $1.name.count, $1.name) }
    }

    private func findNextPass() {
        search?.cancel()
        nextPass = nil
        isSearchingPass = false
        guard let selection, let satellite = swarm[selection], let place else { return }
        isSearchingPass = true
        search = Task { [engine] in
            let found = await Self.firstPass(of: satellite, engine: engine, place: place)
            guard !Task.isCancelled else { return }
            nextPass = found
            isSearchingPass = false
        }
    }

    @concurrent private static func firstPass(of satellite: SGP4, engine: AstronomyEngine, place: GeographicLocation) async -> SatellitePass? {
        // Day by day, because the first one usually comes soon.
        for day in 0..<10 where !Task.isCancelled {
            let start = Date.now + Double(day) * 86_400
            if let pass = try? PassFinder(engine: engine, place: place, interval: DateInterval(start: start, duration: 86_400)).passes(of: satellite, onlyVisible: true).first { return pass }
        }
        return nil
    }

    func finishSearching() async { await search?.value }

    // MARK: Time and camera

    func setRate(_ rate: Double) { clock.setRate(rate, at: .now); requestDraw() }
    func setDate(_ date: Date) { clock.set(date, at: .now); requestDraw() }
    func returnToNow() { clock.returnToNow(); requestDraw() }

    func setViewpoint(_ viewpoint: Viewpoint, now: Date = .now) {
        guard viewpoint == .globe || selection != nil else { return }
        let before = self.viewpoint
        self.viewpoint = viewpoint
        if viewpoint == .follow {
            glide = (camera, now)
            if before != .follow { camera.distance = min(camera.distance, max(16_000, height + 9_000)) }
        }
        if viewpoint == .onboard { gaze = SIMD2(0, -24) }
        requestDraw()
    }

    func setTurnsWithEarth(_ turns: Bool, now: Date = .now) {
        guard turns != turnsWithEarth else { return }
        // The camera stays where it is in space.
        let angle = AstronomyEngine.siderealDegrees(at: engine.time(at: clock.date(at: now)))
        turnsWithEarth = turns
        camera.look(longitude: camera.longitude + (turns ? -angle : angle), latitude: camera.latitude)
        requestDraw()
    }

    func turn(x: Double, y: Double) {
        switch viewpoint {
        case .onboard: gaze = SIMD2((gaze.x - x * 0.12).remainder(dividingBy: 360), min(89, max(-89, gaze.y + y * 0.12)))
        default:
            // Slower close to the ground, where a small turn moves the view a long way.
            let speed = 0.3 * min(1, (camera.distance - 6_378) / 12_000)
            if viewpoint == .follow { beside = SIMD2((beside.x - x * speed).remainder(dividingBy: 360), min(80, max(-80, beside.y + y * speed))) }
            else { camera.look(longitude: camera.longitude - x * speed, latitude: camera.latitude + y * speed) }
        }
        glide = nil
        requestDraw()
    }

    func zoom(by factor: Double) {
        guard viewpoint != .onboard else { return }
        camera.distance = min(Self.furthest, max(Self.closest, 6_378 + (camera.distance - 6_378) / factor))
        requestDraw()
    }

    /// Turns to a place on the ground.
    func look(at place: GeographicLocation, now: Date = .now) {
        viewpoint = .globe
        glide = (camera, now)
        if !turnsWithEarth { setTurnsWithEarth(true, now: now) }
        camera = OrbitCamera(longitude: place.longitude, latitude: place.latitude, distance: 14_000)
        requestDraw()
    }

    func showAll(now: Date = .now) {
        viewpoint = .globe
        glide = (camera, now)
        camera.distance = 110_000
        requestDraw()
    }

    var timeUntilNextFrame: TimeInterval {
        if glide != nil { return 0 }
        if clock.isPaused { return 3_600 }
        // Often enough that nothing jumps by more than half a point: the nearest thing moves at 8 km/s.
        let away = viewpoint == .onboard ? height : max(200, camera.distance - 6_378 - 400)
        return min(1, 0.5 / (8 * abs(clock.rate) * 900 / max(away, 1)))
    }

    // MARK: Pictures

    func scene(size: CGSize, now: Date) throws -> SolarSystemScene {
        let date = clock.date(at: now), time = engine.time(at: date), state = try engine.solarSystem(at: time), frame = try engine.earthFrame(at: time)
        let toSky = frame.toFixed.transpose * frame.fromTEME, earth = state[.earth].position
        let current = selection.flatMap { swarm[$0] }, orbit = current.flatMap { try? $0.state(at: date) }
        if let orbit { height = simd_length(orbit.position) - 6_378 }

        // From Earth's centre, on ICRS axes.
        var eye: SIMD3<Double>, toView: simd_double3x3
        if viewpoint == .onboard, let orbit {
            (eye, toView) = Self.onboard(place: toSky * orbit.position, velocity: toSky * orbit.velocity, gaze: gaze)
        } else {
            let axes = turnsWithEarth ? frame.toFixed : matrix_identity_double3x3
            if viewpoint == .follow, let orbit {
                let angles = SkyCamera.angles(axes * (toSky * orbit.position))
                camera.look(longitude: angles.longitude + beside.x, latitude: angles.latitude + beside.y)
            }
            let pose = pose(now: now)
            (eye, toView) = (axes.transpose * pose.offset, pose.toView * axes)
        }

        let quiet = options.subtracting([.orbits, .planetLabels])
        let builder = SolarSystemSceneBuilder(state: state, eye: earth + eye, toView: toView * AstronomyEngine.toEcliptic.transpose, size: size, options: quiet, selection: nil)
        var scene = builder.scene(orbits: [:], time: time).scene
        let states = swarm.states(at: date)
        let satellites = SolarSystemScene.Swarm(version: states.version, states: states.states, age: states.age, toSky: toSky, centre: -eye,
                                                toSun: simd_normalize(frame.fromTEME.transpose * frame.sun))
        scene.satellites = satellites
        shown = (toView, satellites, size)

        func onScreen(_ place: SIMD3<Double>) -> CGPoint? {
            // Both from the camera. Hidden if the line of sight meets Earth first.
            let relative = place - eye
            guard !Self.isBehindEarth(place, from: eye) else { return nil }
            return OrbitCamera.project(toView * relative, in: size)
        }
        if let place, let point = onScreen(frame.toFixed.transpose * GroundStation(place).position * 1.001) {
            scene.labels.append(.init("◎ Your location", at: point, placement: .rightOf(gap: -6), size: 12, colour: SIMD4(0.55, 0.9, 0.65, 1)))
        }
        if let current, let orbit, abs(date.timeIntervalSince(current.elements.epoch)) < SatelliteSwarm.oldest {
            let lines = lines(of: current, at: date, frame: frame)
            func path(_ points: [SIMD4<Double>], _ turn: simd_double3x3, _ colour: SIMD3<Float>) {
                scene.paths.append(.init(points: points.map { SIMD4(SIMD3<Float>(turn * SIMD3($0.x, $0.y, $0.z) - eye), Float($0.w)) }, colour: colour))
            }
            if viewpoint != .onboard { path(lines.orbit, toSky, SIMD3(0.30, 0.55, 1)) }
            path(lines.ground, frame.toFixed.transpose, SIMD3(1, 0.62, 0.18))
            if viewpoint != .onboard { path(Self.horizon(below: frame.fromTEME * orbit.position), frame.toFixed.transpose, SIMD3(0.35, 0.8, 0.5)) }
            if viewpoint != .onboard, let point = onScreen(toSky * orbit.position) {
                scene.selection = (point, 10)
                scene.labels.insert(.init(current.elements.title, at: point, placement: .rightOf(gap: 14), size: 14, colour: SIMD4(0.55, 0.75, 1, 1)), at: 0)
            }
        }
        // Names for the stations, and for everything if there is little to name.
        for index in swarm.satellites.indices where swarm.satellites.count <= 40 || Self.stations.contains(swarm.satellites[index].elements.catalogueNumber) {
            let elements = swarm.satellites[index].elements
            guard elements.catalogueNumber != selection, let place = SatelliteSwarm.place(index, in: states.states, age: states.age), let point = onScreen(toSky * place) else { continue }
            scene.labels.append(.init(elements.title, at: point, placement: .rightOf(gap: 8), size: 12, colour: SIMD4(0.85, 0.82, 0.74, 1)))
        }
        return scene
    }

    private func pose(now: Date) -> OrbitCamera {
        guard let glide else { return camera }
        let share = now.timeIntervalSince(glide.start) / Self.glideDuration
        guard share < 1, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { self.glide = nil; return camera }
        let s = max(0, share), e = s * s * (3 - 2 * s), turn = (camera.longitude - glide.from.longitude).remainder(dividingBy: 360)
        return OrbitCamera(longitude: glide.from.longitude + turn * e, latitude: glide.from.latitude + (camera.latitude - glide.from.latitude) * e,
                           distance: exp(log(glide.from.distance) + log(camera.distance / glide.from.distance) * e))
    }

    /// The view of someone on the satellite. Rows of the result: right, up, forward.
    static func onboard(place: SIMD3<Double>, velocity: SIMD3<Double>, gaze: SIMD2<Double>) -> (eye: SIMD3<Double>, toView: simd_double3x3) {
        let up = simd_normalize(place), right = simd_normalize(simd_cross(velocity, up)), ahead = simd_cross(up, right)
        let (yaw, pitch) = (gaze.x * .pi / 180, gaze.y * .pi / 180), level = cos(yaw) * ahead + sin(yaw) * right
        let forward = cos(pitch) * level + sin(pitch) * up, side = cos(yaw) * right - sin(yaw) * ahead
        return (place, simd_double3x3(rows: [side, simd_cross(side, forward), forward]))
    }

    /// Whether Earth is in the way. Both from Earth's centre; Earth counts as a ball of its polar radius.
    static func isBehindEarth(_ place: SIMD3<Double>, from eye: SIMD3<Double>) -> Bool {
        let way = place - eye, length = simd_length(way), direction = way / max(length, 1e-9), along = -simd_dot(eye, direction)
        guard along > 0, along < length else { return false }
        return simd_length_squared(eye + along * direction) < 6_356 * 6_356
    }

    /// The orbit from half a revolution ago to half a revolution ahead, on the satellites' axes, and the points on the ground
    /// below it from half a revolution ago to one and a half ahead. The last number is the opacity.
    private func lines(of satellite: SGP4, at date: Date, frame: EarthFrame) -> (orbit: [SIMD4<Double>], ground: [SIMD4<Double>]) {
        let number = satellite.elements.catalogueNumber, period = satellite.elements.period * 60
        if let lines, lines.key == number, abs(date.timeIntervalSince(lines.date)) < period / 360 { return (lines.orbit, lines.ground) }
        let sun = simd_normalize(frame.fromTEME.transpose * frame.sun) * 1.5e8
        let orbit = (-150...150).compactMap { index -> SIMD4<Double>? in
            let share = Double(index) / 300
            guard let place = try? satellite.state(at: date + share * period).position else { return nil }
            let light = Sunlight(at: place, sun: sun) == .full ? 1 : 0.35
            return SIMD4(place, (share < 0 ? 0.55 + share : 0.95 - share * 0.8) * light)
        }
        let ground = (-120...360).compactMap { index -> SIMD4<Double>? in
            let share = Double(index) / 240, seconds = share * period
            guard let place = try? satellite.state(at: date + seconds).position else { return nil }
            // Earth turns below the orbit.
            let angle = 7.292_115_9e-5 * seconds, fixed = frame.fromTEME * place
            let turned = SIMD3(cos(angle) * fixed.x + sin(angle) * fixed.y, cos(angle) * fixed.y - sin(angle) * fixed.x, fixed.z)
            return Self.onGround(GroundPoint(below: turned)).map { SIMD4($0, share < 0 ? 0.45 + share * 0.8 : 0.95 - share * 0.5) }
        }
        lines = (number, date, orbit, ground)
        return (orbit, ground)
    }

    /// Lifted a little, so that it is not lost in the surface.
    private static func onGround(_ point: GroundPoint) -> SIMD3<Double>? {
        GeographicLocation(latitude: point.latitude, longitude: point.longitude, elevation: 6_000).map { GroundStation($0).position }
    }

    /// Where on Earth the satellite is just rising or setting: a circle, with Earth as a ball.
    static func horizon(below fixed: SIMD3<Double>) -> [SIMD4<Double>] {
        let point = GroundPoint(below: fixed), reach = acos(min(1, 6_371 / (6_371 + max(point.altitude, 0))))
        let latitude = point.latitude * .pi / 180
        return (0...180).compactMap { step in
            let azimuth = Double(step) / 90 * .pi
            let north = asin(min(1, max(-1, sin(latitude) * cos(reach) + cos(latitude) * sin(reach) * cos(azimuth))))
            let east = atan2(sin(azimuth) * sin(reach) * cos(latitude), cos(reach) - sin(latitude) * sin(north))
            let longitude = (point.longitude + east * 180 / .pi).remainder(dividingBy: 360)
            return onGround(GroundPoint(longitude: longitude, latitude: north * 180 / .pi)).map { SIMD4($0, 0.55) }
        }
    }

    // MARK: Selecting

    func click(at point: CGPoint, twice: Bool) {
        guard let number = satellite(at: point) else { return twice ? () : select(nil) }
        select(number)
        if twice { setViewpoint(.follow) }
    }

    /// The nearest one within a few points. Stations win, because they are drawn larger.
    func satellite(at point: CGPoint) -> Int? {
        guard let shown else { return nil }
        let eye = -shown.swarm.centre
        var best: (number: Int, away: Double)?
        for (index, satellite) in swarm.satellites.enumerated() {
            guard let place = SatelliteSwarm.place(index, in: shown.swarm.states, age: shown.swarm.age) else { continue }
            let there = shown.swarm.toSky * place
            guard let seen = OrbitCamera.project(shown.toView * (there - eye), in: shown.size) else { continue }
            let number = satellite.elements.catalogueNumber
            let away = Double(hypot(seen.x - point.x, seen.y - point.y)) - (Self.stations.contains(number) ? 6 : 0)
            if away < 9, away < best?.away ?? .infinity, !Self.isBehindEarth(there, from: eye) { best = (number, away) }
        }
        return best?.number
    }
}

extension MeanElements {
    /// The catalogue calls stations by their first piece.
    var title: String {
        switch catalogueNumber {
        case 25_544: "International Space Station"
        case 48_274: "Tiangong Space Station"
        case 20_580: "Hubble Space Telescope"
        default: name
        }
    }
}
