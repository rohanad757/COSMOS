import AppKit
import CosmosAstronomy
import CosmosCore
import CosmosMissions
import CosmosRendering
import Observation
import simd

/// Something on the map that can be selected.
enum SkyObject: Hashable, Sendable {
    case body(SolarSystemBody)
    /// Position in the catalogue's list, brightest first.
    case star(Int)
    /// Position in the list of constellations.
    case constellation(Int)
    /// Position in the list of galaxies, nebulae and star clusters.
    case deepSky(Int)
    /// Position in the file of faint stars.
    case deepStar(Int)
    /// Catalogue number.
    case satellite(Int)
}

/// The state of the sky map: what time it shows, where it looks and what is selected.
@MainActor @Observable
final class SkyMapModel: TimeControlled {
    private(set) var clock = SimulationClock()
    private(set) var camera: SkyCamera
    private(set) var selection: SkyObject?
    /// Whether the camera keeps the selected object in the middle.
    private(set) var isFollowing = false
    /// Why the sky cannot be drawn, if it cannot.
    var problem: String?
    var frameReport = ""

    let speeds = SimulationClock.speeds
    let engine: AstronomyEngine
    let catalogue: StarCatalogue
    /// Nil if their data could not be opened.
    let constellations: ConstellationCatalogue?
    let deepSky: DeepSkyCatalogue?
    let scenery: SkyScenery
    let satellites: SkySatellites
    /// Whether the sky survey is part of the picture, which needs its credit.
    private(set) var showsSurvey = false
    /// Why no sharper images of the survey arrive, if so.
    var surveyProblem: String?
    /// Loads sharper images. Nil without internet, as in tests.
    let surveyDetail: TileDownloader?
    /// Whether it may.
    private(set) var loadsSurveyDetail = false
    @ObservationIgnored var options = SkyOptions.standard { didSet { requestDraw() } }
    @ObservationIgnored var landscape = Landscape.hilltop { didSet { if landscape != oldValue { landscapeChanged(landscape); requestDraw() } } }
    @ObservationIgnored var darkness = SkyDarkness.countryside { didSet { requestDraw() } }
    /// Until it has been calculated, the sky is black at any time of day.
    @ObservationIgnored var atmosphere: SkyAtmosphere? { didSet { atmosphereChanged(); requestDraw() } }
    /// For times written on the map.
    @ObservationIgnored var timeZone = TimeZone.current { didSet { if timeZone != oldValue { requestDraw() } } }
    @ObservationIgnored var place: GeographicLocation? { didSet { if place != oldValue { placeChanged(from: oldValue) } } }
    /// Asks the view for a new picture.
    @ObservationIgnored var requestDraw: () -> Void = {}
    /// The view that shows this now. A view that closes late must not cut off the one that replaced it.
    @ObservationIgnored weak var viewer: AnyObject?
    /// Receives new directions for the renderer.
    @ObservationIgnored var directionsChanged: (SkyDirections) -> Void = { _ in }
    /// Receives the faint stars of one cell, or nil when they are no longer needed.
    @ObservationIgnored var deepStarsChanged: (Int, [SIMD4<Float>]?) -> Void = { _, _ in }
    @ObservationIgnored var landscapeChanged: (Landscape) -> Void = { _ in }
    @ObservationIgnored var atmosphereChanged: () -> Void = {}

    @ObservationIgnored let indexByNumber: [Int: Int]
    @ObservationIgnored let namedStars: [Int]
    @ObservationIgnored let namedDeepSky: [Int]
    /// Deep-sky objects with the magnitude that decides when they appear, the most prominent first.
    @ObservationIgnored private let deepSkyRanking: [(index: Int, prominence: Double)]
    @ObservationIgnored private(set) var directions = SkyDirections()
    @ObservationIgnored private var directionsFor: (date: Date, place: GeographicLocation?)?
    @ObservationIgnored private var refresh: Task<Void, Never>?
    /// Two values for each star, as `SkyRenderer.setDeepStars` wants them, by cell.
    @ObservationIgnored private(set) var deepStars: [Int: [SIMD4<Float>]] = [:]
    @ObservationIgnored private var deepStarsYear = 0.0
    @ObservationIgnored private var deepStarsLoading: Task<Void, Never>?
    @ObservationIgnored private var turn: (from: SIMD3<Double>, start: Date)?
    /// Zooming that takes a moment: from and to a field of view.
    @ObservationIgnored private var glide: (from: Double, to: Double, start: Date, duration: Double)?
    /// The map keeps moving for a moment after a quick drag. Points per second.
    @ObservationIgnored private var coast: (velocity: CGVector, last: Date)?
    /// The last picture, so that clicks refer to what was on screen.
    @ObservationIgnored private(set) var shown: (view: SkyView, snapshot: SkySnapshot, date: Date, conditions: SkyConditions?, scene: SkyScene, size: CGSize)?

    private static let turnDuration = 0.8

    init(engine: AstronomyEngine, catalogue: StarCatalogue, constellations: ConstellationCatalogue?, deepSky: DeepSkyCatalogue?,
         scenery: SkyScenery = SkyScenery(), surveyDetail: TileDownloader? = nil, orbits: Downloader? = nil, place: GeographicLocation?) {
        self.engine = engine
        self.catalogue = catalogue
        self.constellations = constellations
        self.deepSky = deepSky
        self.surveyDetail = surveyDetail
        self.scenery = scenery
        satellites = SkySatellites(engine: engine, downloader: orbits)
        namedDeepSky = (deepSky?.objects ?? []).indices.filter { deepSky?.objects[$0].names.isEmpty == false }
        deepSkyRanking = (deepSky?.objects ?? []).enumerated().map { ($0, $1.prominence) }.sorted { $0.1 < $1.1 }
        self.place = place
        camera = Self.startingCamera(for: place)
        indexByNumber = Dictionary(uniqueKeysWithValues: catalogue.stars.enumerated().map { ($1.id, $0) })
        namedStars = catalogue.stars.indices.filter { catalogue.stars[$0].name != nil }
    }

    /// Towards the equator, where the planets are; or Orion when there is no horizon.
    private static func startingCamera(for place: GeographicLocation?) -> SkyCamera {
        guard let place else { return SkyCamera(longitude: 83, latitude: 0, fieldOfView: 80) }
        return SkyCamera(longitude: place.latitude >= 0 ? 180 : 0, latitude: 30, fieldOfView: 80)
    }

    private func placeChanged(from old: GeographicLocation?) {
        // The map turns to other axes, so the old direction means nothing. A followed object is found again by itself.
        if (old == nil) != (place == nil) {
            if isFollowing { turn = nil } else { camera = Self.startingCamera(for: place) }
        }
        requestDraw()
    }

    // MARK: Control

    func setRate(_ rate: Double) { clock.setRate(rate, at: .now); requestDraw() }
    func setDate(_ date: Date) { clock.set(date, at: .now); requestDraw() }
    func returnToNow() { clock.returnToNow(); requestDraw() }

    func drag(from start: CGPoint, to end: CGPoint, in size: CGSize) {
        isFollowing = false
        coast = nil
        camera.drag(from: start, to: end, in: size)
        requestDraw()
    }

    /// Lets the map run on after a drag.
    func release(velocity: CGVector) {
        guard hypot(velocity.dx, velocity.dy) > 60, !Self.reducesMotion else { return }
        coast = (velocity, .now)
        requestDraw()
    }

    func holdStill() { coast = nil }

    /// Zooms towards `point`, or the middle of the picture.
    func zoom(by factor: Double, around point: CGPoint? = nil, in size: CGSize = CGSize(width: 1, height: 1)) {
        glide = nil
        if let point, !isFollowing {
            camera.zoom(by: factor, around: point, in: size)
        } else {
            camera.setFieldOfView(camera.fieldOfView / factor)
        }
        requestDraw()
    }

    /// The same as a short movement, for buttons and keys.
    func glide(by factor: Double) { glide(to: (glide?.to ?? camera.fieldOfView) / factor, duration: 0.35) }

    private func glide(to fieldOfView: Double, duration: Double) {
        guard !Self.reducesMotion else { return zoom(by: camera.fieldOfView / fieldOfView) }
        let range = SkyCamera.fieldOfViewRange
        glide = (camera.fieldOfView, min(range.upperBound, max(range.lowerBound, fieldOfView)), .now, duration)
        requestDraw()
    }

    private static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    func select(_ object: SkyObject?) {
        selection = object
        if object == nil { isFollowing = false }
        requestDraw()
    }

    /// Turns to the object and keeps it in the middle.
    func follow(_ object: SkyObject) {
        selection = object
        isFollowing = true
        coast = nil
        turn = Self.reducesMotion ? nil : (camera.direction, .now)
        requestDraw()
    }

    /// Turns to a search result. After a close view of something else it steps back, so that the object can be recognised.
    func find(_ object: SkyObject) {
        follow(object)
        let least = max(4, closeUp(of: object))
        if camera.fieldOfView < least { glide(to: least, duration: 1.2) }
    }

    /// Turns to the object and moves so close that it fills a good part of the picture.
    func approach(_ object: SkyObject) {
        follow(object)
        glide(to: closeUp(of: object), duration: 1.6)
    }

    /// Degrees from top to bottom that show the object well.
    func closeUp(of object: SkyObject) -> Double {
        switch object {
        case .body(let body):
            let size = shown?.snapshot.bodies.first { $0.body == body }?.angularDiameter ?? 0.5
            return size * (body == .saturn ? 5 : 2.6)
        case .star, .deepStar: return 3
        // Only ever a point, so a view that shows where it is going.
        case .satellite: return 24
        case .constellation(let index): return min(80, max(20, (constellations?.constellations[index].area ?? 600).squareRoot() * 1.7))
        case .deepSky(let index):
            // The survey shows no more detail than a view of about 0.3° does.
            return min(30, max(0.3, (deepSky?.objects[index].majorAxis ?? 10) / 60 * 3))
        }
    }

    func stopFollowing() { isFollowing = false }

    // MARK: Drawing

    /// Builds the picture for this moment. Also moves the camera while it follows something.
    func scene(size: CGSize, now: Date = .now) throws -> SkyScene {
        let date = clock.date(at: now), time = engine.time(at: date)
        let snapshot = try engine.snapshot(at: time, from: place)
        refreshDirections(for: date)
        moveCamera(now: now, size: size)
        if isFollowing, let selection, let target = direction(of: selection, in: snapshot, at: date) {
            let seen = SkyView(snapshot.frame).seen(target)
            // A satellite sets within minutes. Following it further would only show the ground.
            if case .satellite = selection, seen.z < 0 { stopFollowing() } else { look(at: seen, now: now) }
        }
        let view = SkyView(snapshot.frame), conditions = try conditions(for: snapshot, at: time)
        let scene = try SkySceneBuilder(model: self, date: date, view: view, snapshot: snapshot, time: time, conditions: options.contains(.atmosphere) ? conditions : nil, size: size).scene(now: now)
        shown = (view, snapshot, date, options.contains(.atmosphere) ? conditions : nil, scene, size)
        // Only when it changes, because every change lays out the window again.
        if showsSurvey != (scene.surveyStrength > 0.1) { showsSurvey.toggle() }
        return scene
    }

    /// The light of the sky, or nil without a location or while the table of skies is being calculated.
    func conditions(for snapshot: SkySnapshot, at time: AstronomicalTime) throws -> SkyConditions? {
        guard let atmosphere, let moon = snapshot.bodies.first(where: { $0.body == .moon }) else { return nil }
        let share = engine.sunlightOnMoon(moon, fromMoonToEarth: try engine.appearance(of: moon, at: time).fromMoonToEarth)
        return SkyConditions(snapshot, atmosphere: atmosphere, darkness: darkness, sunlightOnMoon: share)
    }

    /// Whether the camera moves by itself, so that every frame needs a new picture.
    var isMoving: Bool { (isFollowing && turn != nil) || glide != nil || coast != nil }

    /// How long this picture stays accurate to half a pixel, in seconds. Twinkling is not counted.
    func timeUntilNextFrame(size: CGSize) -> Double {
        if isMoving { return 0 }
        let radiansPerSecond = abs(clock.rate) * 2 * .pi / 86_164, focal = camera.focalLength(in: size)
        let sky = 0.25 / max(1e-9, radiansPerSecond * focal)
        // Satellites are much faster than the stars. A point of light may move a little further between two pictures.
        let satellites = 0.4 / max(1e-9, abs(clock.rate) * (shown?.scene.fastestSatellite ?? 0) * focal)
        return min(1, sky, satellites)
    }

    private func moveCamera(now: Date, size: CGSize) {
        if let glide {
            let progress = min(1, now.timeIntervalSince(glide.start) / glide.duration), t = progress * progress * (3 - 2 * progress)
            camera.setFieldOfView(exp(log(glide.from) + (log(glide.to) - log(glide.from)) * t))
            if progress >= 1 { self.glide = nil }
        }
        if let coast {
            let seconds = min(0.1, max(0, now.timeIntervalSince(coast.last))), middle = CGPoint(x: size.width / 2, y: size.height / 2)
            camera.drag(from: middle, to: CGPoint(x: middle.x + coast.velocity.dx * seconds, y: middle.y + coast.velocity.dy * seconds), in: size)
            let slower = CGVector(dx: coast.velocity.dx * exp(-4 * seconds), dy: coast.velocity.dy * exp(-4 * seconds))
            self.coast = hypot(slower.dx, slower.dy) < 8 ? nil : (slower, now)
        }
    }

    // MARK: Sky survey

    func allowSurveyDetail(_ allowed: Bool) async {
        guard let surveyDetail else { return }
        await surveyDetail.setAllowed(allowed)
        loadsSurveyDetail = allowed
        surveyProblem = nil
        requestDraw()
    }

    // MARK: Data for the renderer

    /// Stars move slowly on ICRS axes, so their directions are recalculated in the background, a tenth of a day apart.
    private func refreshDirections(for date: Date) {
        if let done = directionsFor, done.place == place, abs(done.date.timeIntervalSince(date)) < 8_640 { return }
        guard refresh == nil else { return }
        refresh = Task { [engine, catalogue, constellations, deepSky, scenery, place] in
            let result = await SkyDirections.calculate(engine, catalogue, constellations, deepSky, scenery.artwork, date, place)
            refresh = nil
            switch result {
            case .success(let values):
                directions = values
                directionsFor = (date, place)
                directionsChanged(values)
            case .failure(let error):
                problem = "Star positions could not be calculated. \(error)"
            }
            requestDraw()
        }
    }

    /// Loads the faint stars of the cells in view and forgets those far away. Returns what is ready.
    func deepStarCells(around direction: SIMD3<Double>, radius: Double, at time: AstronomicalTime) -> [Int] {
        guard let catalogue = scenery.deepStars else { return [] }
        let wanted = catalogue.cells(around: direction, radius: radius), year = (time.tdb.julianDate - 2_451_545) / 365.25
        if abs(year - deepStarsYear) > 0.5 { // their own motion has become visible
            for cell in deepStars.keys { deepStarsChanged(cell, nil) }
            (deepStars, deepStarsYear) = ([:], year)
        }
        if deepStars.count > 160 {
            for cell in Set(deepStars.keys).subtracting(wanted) { deepStars[cell] = nil; deepStarsChanged(cell, nil) }
        }
        let missing = wanted.filter { deepStars[$0] == nil }
        if deepStarsLoading == nil, !missing.isEmpty {
            deepStarsLoading = Task {
                for cell in missing {
                    let values = await Self.deepStars(of: catalogue, cell: cell, years: year)
                    guard abs(year - deepStarsYear) <= 0.5 else { break }
                    deepStars[cell] = values
                    deepStarsChanged(cell, values)
                }
                deepStarsLoading = nil
                requestDraw()
            }
        }
        return wanted.filter { deepStars[$0] != nil }
    }

    @concurrent private static func deepStars(of catalogue: DeepStarCatalogue, cell: Int, years: Double) async -> [SIMD4<Float>] {
        catalogue.stars(inCell: cell, yearsSinceJ2000: years).flatMap { star in
            [SIMD4(star.direction, star.magnitude), SIMD4(StarColour.linearRGB(colourIndex: star.colourIndex.isNaN ? nil : Double(star.colourIndex)), 0)]
        }
    }

    /// Waits for everything that is being calculated in the background. For tests.
    func finishRefreshing() async {
        await refresh?.value
        await deepStarsLoading?.value
    }

    private func look(at target: SIMD3<Double>, now: Date) {
        guard let turn else { return camera.look(at: target) }
        let progress = now.timeIntervalSince(turn.start) / Self.turnDuration
        let angle = acos(min(1, max(-1, simd_dot(turn.from, target))))
        guard progress < 1, angle > 1e-6, angle < 3.1 else {
            self.turn = nil
            return camera.look(at: target)
        }
        let t = progress * progress * (3 - 2 * progress)
        camera.look(at: (turn.from * sin((1 - t) * angle) + target * sin(t * angle)) / sin(angle))
    }

    /// On ICRS axes.
    func direction(of object: SkyObject, in snapshot: SkySnapshot, at date: Date) -> SIMD3<Double>? {
        switch object {
        case .body(let body): snapshot.bodies.first { $0.body == body }?.direction
        case .star(let index): index < directions.stars.count ? SIMD3<Double>(directions.stars[index]) : nil
        case .satellite(let number):
            place.flatMap { satellites.places(at: date, from: $0)[number] }.map { SkyView(snapshot.frame).fromICRS.transpose * $0.now.direction }
        case .constellation(let index): index < directions.constellations.count ? directions.constellations[index] : nil
        case .deepSky(let index): index < directions.deepSky.count ? SIMD3<Double>(directions.deepSky[index]) : nil
        case .deepStar(let index):
            scenery.deepStars.map { simd_normalize($0.direction(of: $0.star(index), yearsSinceJ2000: deepStarsYear) + snapshot.observerVelocity) }
        }
    }

    /// How prominent a galaxy, nebula or cluster must be to appear: famous ones in wide views, faint ones close up.
    nonisolated static func deepSkyLimit(fieldOfView: Double) -> Double { max(4.5, 5.5 + 5 * log10(60 / fieldOfView)) }

    /// Galaxies, nebulae and clusters to draw, the most prominent first.
    func visibleDeepSky(view: SkyView, camera: SkyCamera, size: CGSize) -> [Int] {
        guard !directions.deepSky.isEmpty else { return [] }
        let middle = SIMD3<Float>(view.fromICRS.transpose * camera.direction)
        let corner = camera.cornerAngle(in: size) + .pi / 180, faintest = Self.deepSkyLimit(fieldOfView: camera.fieldOfView)
        return deepSkyRanking.prefix { $0.prominence < faintest }.map(\.index).filter { index in
            // Large ones reach into the picture from outside.
            let radius = (deepSky?.objects[index].majorAxis ?? 0) / 120 * .pi / 180
            return simd_dot(directions.deepSky[index], middle) > Float(cos(min(.pi, corner + radius)))
        }
    }

    /// Stars bright enough to be drawn and roughly inside the picture, brightest first.
    func visibleStars(view: SkyView, camera: SkyCamera, size: CGSize, faintest: Double) -> [Int] {
        guard !directions.stars.isEmpty else { return [] }
        let middle = SIMD3<Float>(view.fromICRS.transpose * camera.direction)
        // One degree more than the picture, because refraction lifts stars by up to 0.65°.
        let limit = Float(cos(min(.pi, camera.cornerAngle(in: size) + .pi / 180)))
        return directions.stars.withUnsafeBufferPointer { directions in
            (0..<catalogue.stars(brighterThan: faintest).count).filter { simd_dot(directions[$0], middle) > limit }
        }
    }
}

extension DeepSkyObject {
    /// The magnitude, made brighter for famous objects so that they appear first. Objects of unknown brightness get a
    /// modest one. Only used to choose what to draw, never shown.
    var prominence: Double {
        let brightness = switch magnitude {
        case .visual(let value): value
        case .blue(let value): value - 0.8
        case .doubtful, .unknown: (majorAxis ?? 0) > 60 ? 6.0 : messier != nil ? 8 : names.isEmpty ? 12 : 10
        }
        return brightness - (messier != nil ? 2 : 0) - (names.isEmpty ? 0 : 1)
    }
}

/// The frame the map is drawn in: the horizon, or the equator of date when there is no location.
struct SkyView {
    let fromICRS: simd_double3x3
    let toEquatorial: simd_double3x3
    let isHorizontal: Bool

    init(_ frame: SkyFrame) {
        fromICRS = frame.toHorizontal ?? frame.toEquatorial
        toEquatorial = frame.toEquatorial * fromICRS.transpose
        isHorizontal = frame.toHorizontal != nil
    }

    /// From ICRS axes to where it is seen, including refraction.
    func seen(_ direction: SIMD3<Double>) -> SIMD3<Double> { refracted(fromICRS * direction) }

    func refracted(_ direction: SIMD3<Double>) -> SIMD3<Double> {
        guard isHorizontal else { return direction }
        let place = HorizontalCoordinates(direction: direction)
        return SkyCamera.direction(longitude: -place.azimuth, latitude: place.refractedAltitude)
    }
}
