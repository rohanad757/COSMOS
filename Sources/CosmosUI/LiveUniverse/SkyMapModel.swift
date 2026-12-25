import AppKit
import CosmosAstronomy
import CosmosCore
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
}

/// Unit vectors on ICRS axes as seen from the observer, all for the same moment.
struct SkyDirections: Sendable {
    /// In the catalogue's order.
    var stars: [SIMD3<Float>] = []
    /// Every two are the ends of one short piece of line.
    var figures: [SIMD3<Float>] = []
    var borders: [SIMD3<Float>] = []
    /// Where the name of each constellation goes.
    var constellations: [SIMD3<Double>] = []
    /// In the catalogue's order.
    var deepSky: [SIMD3<Float>] = []
    /// The corners of every picture's squares, as `SkyRenderer.setPictureGrids` wants them.
    var pictures: [SIMD3<Float>] = []
}

/// The state of the sky map: what time it shows, where it looks and what is selected. Builds each picture.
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
    let pictures: PictureCatalogue?
    /// The credits of the pictures that are large enough to look at.
    private(set) var pictureCredits: [String] = []
    @ObservationIgnored var options = SkyOptions.standard { didSet { requestDraw() } }
    @ObservationIgnored var place: GeographicLocation? { didSet { if place != oldValue { placeChanged(from: oldValue) } } }
    /// Asks the view for a new picture.
    @ObservationIgnored var requestDraw: () -> Void = {}
    /// Receives new directions for the renderer.
    @ObservationIgnored var directionsChanged: (SkyDirections) -> Void = { _ in }

    @ObservationIgnored private let indexByNumber: [Int: Int]
    @ObservationIgnored private let namedStars: [Int]
    @ObservationIgnored private let namedDeepSky: [Int]
    /// Which picture shows a deep-sky object, and which object a picture is mainly of.
    @ObservationIgnored private let pictureOfObject: [Int: Int]
    @ObservationIgnored private let objectOfPicture: [Int: Int]
    /// Deep-sky objects with the magnitude that decides when they appear, the most prominent first.
    @ObservationIgnored private let deepSkyRanking: [(index: Int, prominence: Double)]
    @ObservationIgnored private(set) var directions = SkyDirections()
    @ObservationIgnored private var directionsFor: (date: Date, place: GeographicLocation?)?
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var turn: (from: SIMD3<Double>, start: Date)?
    /// The last picture, so that clicks refer to what was on screen.
    @ObservationIgnored private var shown: (view: SkyView, snapshot: SkySnapshot, scene: SkyScene, size: CGSize)?

    private static let turnDuration = 0.8

    init(engine: AstronomyEngine, catalogue: StarCatalogue, constellations: ConstellationCatalogue?, deepSky: DeepSkyCatalogue?,
         pictures: PictureCatalogue? = nil, place: GeographicLocation?) {
        self.engine = engine
        self.catalogue = catalogue
        self.constellations = constellations
        self.deepSky = deepSky
        self.pictures = pictures
        var pictureOfObject: [Int: Int] = [:], objectOfPicture: [Int: Int] = [:]
        for (picture, details) in (pictures?.pictures ?? []).enumerated() {
            let objects = details.objects.compactMap { deepSky?.index(ofNumber: $0) }
            objectOfPicture[picture] = objects.first
            for object in objects { pictureOfObject[object] = picture }
        }
        self.pictureOfObject = pictureOfObject
        self.objectOfPicture = objectOfPicture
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
        camera.drag(from: start, to: end, in: size)
        requestDraw()
    }

    /// Zooms towards `point`, or the middle of the picture.
    func zoom(by factor: Double, around point: CGPoint? = nil, in size: CGSize = CGSize(width: 1, height: 1)) {
        if let point, !isFollowing {
            camera.zoom(by: factor, around: point, in: size)
        } else {
            camera.setFieldOfView(camera.fieldOfView / factor)
        }
        requestDraw()
    }

    func select(_ object: SkyObject?) {
        selection = object
        if object == nil { isFollowing = false }
        requestDraw()
    }

    /// Turns to the object and keeps it in the middle.
    func follow(_ object: SkyObject) {
        selection = object
        isFollowing = true
        turn = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : (camera.direction, .now)
        requestDraw()
    }

    func stopFollowing() { isFollowing = false }

    // MARK: Search

    func name(of object: SkyObject) -> String {
        switch object {
        case .body(let body): body.name
        case .star(let index): catalogue.stars[index].displayName
        case .constellation(let index): constellations?.constellations[index].name ?? ""
        case .deepSky(let index): deepSky?.objects[index].displayName ?? ""
        }
    }

    /// Solar system bodies, constellations and named stars by any part of the name, other stars by Hipparcos number.
    /// Constellations also by meaning ("Great Bear") and abbreviation ("UMa"). Galaxies, nebulae and clusters by name or by
    /// catalogue number, such as "M31" or "NGC 224".
    func search(_ text: String) -> [SkyObject] {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return [] }
        let bodies = SolarSystemBody.seenFromEarth.filter { $0.name.localizedStandardContains(text) }.map(SkyObject.body)
        let groups = (constellations?.constellations ?? []).enumerated().filter { _, constellation in
            constellation.name.localizedStandardContains(text) || constellation.id.lowercased() == text.lowercased()
                || constellation.meaning?.localizedStandardContains(text) == true
        }.map { SkyObject.constellation($0.offset) }
        let stars = namedStars.filter { catalogue.stars[$0].name?.localizedStandardContains(text) == true }.map(SkyObject.star)
        let deep = namedDeepSky.filter { index in
            deepSky?.objects[index].names.contains { $0.localizedStandardContains(text) } == true
        }.map(SkyObject.deepSky)
        if let index = deepSky?.index(ofNumber: text) { return [.deepSky(index)] }
        let digits = text.uppercased().hasPrefix("HIP") ? text.dropFirst(3).trimmingCharacters(in: .whitespaces) : text
        let numbered = Int(digits).flatMap { indexByNumber[$0] }.map { [SkyObject.star($0)] } ?? []
        // Names starting with the text come first.
        let named = bodies + groups + stars + deep, first = named.filter { name(of: $0).range(of: text, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil }
        return first + named.filter { !first.contains($0) } + numbered.filter { !stars.contains($0) }
    }

    // MARK: Drawing

    /// Builds the picture for this moment. Also moves the camera while it follows something.
    func scene(size: CGSize, now: Date = .now) throws -> SkyScene {
        let date = clock.date(at: now)
        let snapshot = try engine.snapshot(at: engine.time(at: date), from: place)
        refreshDirections(for: date)
        if isFollowing, let selection, let target = direction(of: selection, in: snapshot) {
            look(at: SkyView(snapshot.frame).seen(target), now: now)
        }
        let view = SkyView(snapshot.frame)
        let scene = SkySceneBuilder(model: self, view: view, snapshot: snapshot, size: size).scene()
        shown = (view, snapshot, scene, size)
        let credits = scene.pictures.filter { $0.length > 150 && $0.opacity > 0 }.compactMap { pictures?.pictures[$0.grid].credit }
        // Only when it changes, because every change lays out the window again.
        if credits != pictureCredits { pictureCredits = credits }
        return scene
    }

    /// How long this picture stays accurate to half a pixel, in seconds.
    func timeUntilNextFrame(size: CGSize) -> Double {
        if isFollowing, turn != nil { return 0 }
        let radiansPerSecond = abs(clock.rate) * 2 * .pi / 86_164
        return min(1, 0.25 / max(1e-9, radiansPerSecond * camera.focalLength(in: size)))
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

    /// Stars move slowly on ICRS axes, so their directions are recalculated in the background, a tenth of a day apart.
    private func refreshDirections(for date: Date) {
        if let done = directionsFor, done.place == place, abs(done.date.timeIntervalSince(date)) < 8_640 { return }
        guard refresh == nil else { return }
        refresh = Task { [engine, catalogue, constellations, deepSky, pictures, place] in
            let result = await Self.directions(engine, catalogue, constellations, deepSky, pictures, date, place)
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

    @concurrent private static func directions(_ engine: AstronomyEngine, _ catalogue: StarCatalogue, _ constellations: ConstellationCatalogue?,
                                               _ deepSky: DeepSkyCatalogue?, _ pictures: PictureCatalogue?, _ date: Date,
                                               _ place: GeographicLocation?) async -> Result<SkyDirections, any Error> {
        Result {
            let time = engine.time(at: date)
            var result = SkyDirections(stars: try engine.directions(of: catalogue.stars, at: time, from: place))
            if let deepSky { result.deepSky = try engine.directions(of: deepSky.objects.map(\.direction), at: time, from: place) }
            if let pictures { result.pictures = try engine.directions(of: pictures.pictures.flatMap(Self.corners), at: time, from: place) }
            guard let constellations else { return result }
            result.borders = try engine.directions(of: constellations.borders, at: time, from: place)
            let needed = Set(constellations.constellations.flatMap { $0.figure.flatMap { [$0.x, $0.y] } })
            let starAt = Dictionary(uniqueKeysWithValues: catalogue.stars.enumerated().filter { needed.contains($1.id) }.map { ($1.id, SIMD3<Double>(result.stars[$0])) })
            for constellation in constellations.constellations {
                for pair in constellation.figure {
                    if let from = starAt[pair.x], let to = starAt[pair.y] { result.figures += Self.pieces(from, to) }
                }
                let stars = Set(constellation.figure.flatMap { [$0.x, $0.y] }).sorted().compactMap { starAt[$0] }
                result.constellations.append(Self.labelPlace(for: constellation, among: stars, in: constellations))
            }
            return result
        }
    }

    /// Row by row from the top left.
    nonisolated static func corners(of picture: TelescopePicture) -> [SIMD3<Double>] {
        let side = SkyScene.pictureSquares
        return (0...side).flatMap { row in
            (0...side).map { picture.direction(u: Double($0) / Double(side) * 2 - 1, v: Double(row) / Double(side) * 2 - 1) }
        }
    }

    /// Follows the shortest path across the sky in steps of at most 2°.
    nonisolated static func pieces(_ from: SIMD3<Double>, _ to: SIMD3<Double>) -> [SIMD3<Float>] {
        let angle = 2 * asin(min(1, simd_length(from - to) / 2))
        let count = max(1, Int((angle * 90 / .pi).rounded(.up)))
        guard count > 1 else { return [SIMD3<Float>(from), SIMD3<Float>(to)] }
        let points = (0...count).map { step -> SIMD3<Float> in
            let t = Double(step) / Double(count)
            return SIMD3<Float>((from * sin((1 - t) * angle) + to * sin(t * angle)) / sin(angle))
        }
        return zip(points, points.dropFirst()).flatMap { [$0, $1] }
    }

    /// The middle of the figure, or its star nearest to there if the middle lies in a neighbour. Serpens is in two parts.
    nonisolated private static func labelPlace(for constellation: Constellation, among stars: [SIMD3<Double>], in all: ConstellationCatalogue) -> SIMD3<Double> {
        let middle = simd_normalize(stars.reduce(.zero, +))
        func isInside(_ direction: SIMD3<Double>) -> Bool { all.constellation(at: direction).id == constellation.id }
        if isInside(middle) { return middle }
        return stars.filter(isInside).max { simd_dot($0, middle) < simd_dot($1, middle) } ?? middle
    }

    /// Waits for star directions being calculated. For tests.
    func finishRefreshing() async { await refresh?.value }

    /// On ICRS axes.
    func direction(of object: SkyObject, in snapshot: SkySnapshot) -> SIMD3<Double>? {
        switch object {
        case .body(let body): snapshot.bodies.first { $0.body == body }?.direction
        case .star(let index): index < directions.stars.count ? SIMD3<Double>(directions.stars[index]) : nil
        case .constellation(let index): index < directions.constellations.count ? directions.constellations[index] : nil
        case .deepSky(let index): index < directions.deepSky.count ? SIMD3<Double>(directions.deepSky[index]) : nil
        }
    }

    /// The object drawn nearest to `point`, preferring bright ones. Nil if nothing is close.
    func object(at point: CGPoint) -> SkyObject? {
        guard let shown else { return nil }
        let camera = shown.scene.camera
        func distance(_ direction: SIMD3<Double>) -> Double? {
            let seen = shown.view.seen(direction)
            if shown.scene.showsGround, seen.z < 0 { return nil }
            return camera.project(seen, in: shown.size).map { hypot($0.x - point.x, $0.y - point.y) }
        }
        var best: (object: SkyObject, score: Double)?
        func consider(_ object: SkyObject, _ direction: SIMD3<Double>, magnitude: Double, reach: Double) {
            guard let distance = distance(direction), distance < reach else { return }
            let score = distance + max(-2, magnitude)
            if score < best?.score ?? .infinity { best = (object, score) }
        }
        for body in shown.snapshot.bodies {
            let radius = body.angularDiameter / 2 * .pi / 180 * camera.focalLength(in: shown.size)
            consider(.body(body.body), body.direction, magnitude: radius > 12 ? -2 : body.magnitude ?? 0, reach: max(12, radius))
        }
        for index in visibleStars(view: shown.view, camera: camera, size: shown.size, faintest: shown.scene.faintestMagnitude) {
            consider(.star(index), SIMD3<Double>(directions.stars[index]), magnitude: catalogue.stars[index].magnitude, reach: 12)
        }
        if options.contains(.deepSky) {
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
    func visiblePictures(view: SkyView, camera: SkyCamera, size: CGSize) -> [SkyScene.Picture] {
        guard options.contains(.telescopePictures), let pictures, !directions.pictures.isEmpty else { return [] }
        let row = SkyScene.pictureSquares + 1, middle = view.fromICRS.transpose * camera.direction, corner = camera.cornerAngle(in: size)
        return pictures.pictures.enumerated().compactMap { index, picture in
            let centre = SIMD3<Double>(directions.pictures[index * row * row + row * row / 2]), long = max(picture.width, picture.height)
            let away = acos(min(1, max(-1, simd_dot(centre, middle))))
            guard away < corner + (long * 0.75 + 0.6) * .pi / 180 else { return nil }
            // Stereographic projection enlarges towards the edges.
            let length = long * .pi / 180 * camera.focalLength(in: size) * 2 / (1 + cos(min(away, 2)))
            let t = min(1, max(0, (length - 24) / 40)), opacity = Float(t * t * (3 - 2 * t))
            return opacity > 0 ? .init(name: picture.id, grid: index, length: length, opacity: opacity) : nil
        }
    }

    /// The picture that is mainly of this object, or shows it as well.
    func pictureIndex(of object: Int) -> Int? { pictureOfObject[object] }
    func isMainObject(_ object: Int, ofPicture picture: Int) -> Bool { objectOfPicture[picture] == object }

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
