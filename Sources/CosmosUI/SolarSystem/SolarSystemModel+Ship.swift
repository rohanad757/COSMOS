import CosmosAstronomy
import CosmosCore
import CosmosJourney
import CosmosRendering
import Foundation
import simd

/// What the ship's instruments show, updated a few times a second. Each change makes SwiftUI lay out the window again,
/// so it is not updated with every picture.
struct ShipReadout: Equatable {
    var isPaused: Bool, style: Flight.Style, speed: Double, pace: Double
    var follows: Landmark?
    /// The body the ship keeps up with, and the nearest one with the height above it.
    var reference: Landmark, nearest: Landmark, height: Double
    /// Where the ship is, in words.
    var surroundings: String
    /// Whether the picture contains a galaxy, which is not a photograph.
    var showsGalaxies: Bool
    /// Kilometres per second: simulated ones for scientific flight, seconds of watching for cinematic.
    var currentSpeed: Double
    var journey: Progress?
    var message: String?
    let updated: Date

    struct Progress: Equatable {
        let destination: Landmark, covered: Double, total: Double
        /// Of scientific journeys.
        let arrival: Date?
        /// Seconds of watching left, at the present speed of time.
        let secondsLeft: Double
    }
}

extension SolarSystemModel {
    static let paces = [(title: "Slow", value: 0.5), (title: "Normal", value: 1.0), (title: "Fast", value: 2.0)]

    // MARK: Aboard and ashore

    /// Takes the place of the camera, looking the same way.
    func board(now: Date = .now) {
        guard flight == nil, let state = try? state(at: now) else { return }
        let pose = pose(state: state, now: now)
        flight = Flight(at: pose.centre + AstronomyEngine.toEcliptic.transpose * pose.camera.offset,
                        longitude: pose.camera.longitude + 180, latitude: -pose.camera.latitude, in: state)
        lastStep = now
        held = []
        shipMessage = nil
        publish(now: now, state: state)
        takeKeyboard()
        requestDraw()
    }

    /// Back to the camera that circles a body: the one the ship is near.
    func leaveShip(now: Date = .now) {
        guard let flight, let state = try? state(at: now) else { return }
        if flight.isPaused { setRate(rateBeforePause, at: now) }
        let position = flight.place.position(in: state)
        guard let body = flight.place.reference.body, simd_length(position) < OrbitCamera.furthest * 2 else {
            // From light-years away there is no way back that could be shown as one movement.
            self.flight = nil
            ship = nil
            held = []
            if selection?.body == nil { select(nil) }
            return show(.inner, now: now, isAnimated: false)
        }
        if selection?.body == nil { select(nil) }
        // The same picture, seen as a camera circling a point ahead, so that nothing jumps.
        let ahead = max(simd_length(flight.place.offset), body.radius * 1.2)
        let camera = OrbitCamera(longitude: flight.longitude + 180, latitude: -flight.latitude, distance: ahead)
        let centre = position - AstronomyEngine.toEcliptic.transpose * camera.offset
        self.flight = nil
        ship = nil
        held = []
        let side = SkyCamera.angles(AstronomyEngine.toEcliptic * flight.place.offset)
        start(to: body, end: OrbitCamera(longitude: side.longitude, latitude: side.latitude, distance: min(OrbitCamera.furthest, max(ahead, body.radius * 1.1))),
              from: (camera, centre), state: state, now: now)
    }

    // MARK: Journeys

    func launch(to landmark: Landmark, now: Date = .now) {
        guard var flight, let state = try? state(at: now) else { return }
        if flight.isPaused { setRate(rateBeforePause, at: now); flight.isPaused = false }
        select(landmark)
        shipMessage = nil
        let date = clock.date(at: now), from = flight.place.position(in: state)
        func destination(_ state: SolarSystemState) -> Destination {
            switch landmark {
            case .body(let body):
                let side = SkyCamera.angles(AstronomyEngine.toEcliptic * from)
                let view = Self.viewpoint(of: body, in: state, from: side.longitude)
                return Destination(landmark, offset: AstronomyEngine.toEcliptic.transpose * view.offset)
            case .distant(let place):
                return Destination(landmark, offset: Self.viewpoint(of: place, from: from - state.position(of: landmark)))
            }
        }
        switch flight.style {
        case .cinematic:
            flight.launch(.cinematic(CinematicJourney(from: flight.place, to: destination(state), in: state, pace: flight.pace), elapsed: 0))
        case .scientific:
            func plan(_ end: Destination) throws -> ScientificJourney {
                try ScientificJourney(from: flight.place, to: end, speed: flight.speed, at: date, latest: SimulationClock.range.upperBound) { [engine] in
                    try engine.solarSystem(at: engine.time(at: $0), rotation: false)
                }
            }
            do {
                // The sunlit side is that of the arrival, which may be months later.
                let first = try plan(destination(state))
                let journey = try plan(destination(engine.solarSystem(at: engine.time(at: first.arrival), rotation: false)))
                flight.launch(.scientific(journey))
                // From the same moment as the departure, or the ship would leave before its own journey began.
                setRate(Self.rate(for: journey.duration, among: speeds.map(\.rate)), at: now)
            } catch JourneyError.arrivesTooLate {
                let distance = simd_distance(from, state.position(of: landmark)), time = distance / flight.speed
                let isReachable = distance / (0.99 * TravelTime.lightSpeed) < SimulationClock.range.upperBound.timeIntervalSince(date)
                shipMessage = "At this speed the trip takes about \(PositionText.travelTime(time)). COSMOS knows the planets only until 2149. \(isReachable ? "Choose a higher speed." : "Only a cinematic flight can go there.")"
            } catch {
                shipMessage = "The journey could not be calculated. \(error)"
            }
        }
        self.flight = flight
        publish(now: now, state: state)
        takeKeyboard()
        requestDraw()
    }

    /// The speed of time that shows a journey in about 25 seconds.
    static func rate(for duration: Double, among rates: [Double]) -> Double {
        rates.min { abs(log(duration / $0 / 25)) < abs(log(duration / $1 / 25)) } ?? 1
    }

    func stopJourney() { change { $0.stop() } }

    func follow(_ landmark: Landmark?) { change { $0.follows = landmark } }

    func setStyle(_ style: Flight.Style) {
        // A scientific journey ran time fast to be watchable. The other kind does not need that.
        if style == .cinematic, case .scientific = flight?.journey, clock.rate > 0 { setRate(1) }
        change(replans: true) { $0.style = style }
    }
    func setSpeed(_ speed: Double) { change(replans: true) { $0.speed = speed } }
    func setPace(_ pace: Double) { change(replans: true) { $0.pace = pace } }

    /// Changes the ship. A journey under way continues from where it is, with a new plan if needed.
    private func change(replans: Bool = false, _ body: (inout Flight) -> Void) {
        guard flight != nil else { return }
        let destination = flight?.journey?.destination.landmark
        body(&flight!)
        shipMessage = nil
        if replans, let destination {
            let wasPaused = flight!.isPaused
            flight!.stop()
            launch(to: destination)
            if wasPaused { setShipPaused(true) }
        } else {
            publish(now: .now)
            requestDraw()
        }
    }

    /// Stops the ship and the planets together, so that they go on together.
    func setShipPaused(_ isPaused: Bool) {
        guard flight != nil, flight?.isPaused != isPaused else { return }
        if isPaused { rateBeforePause = clock.rate }
        setRate(isPaused ? 0 : rateBeforePause)
        flight?.isPaused = isPaused
        releaseKeys()
        publish(now: .now)
        if !isPaused { takeKeyboard() }
    }

    /// Another date moves the planets, not the ship: it stays with the body it is near.
    func dateChanged() {
        if case .scientific = flight?.journey {
            flight?.stop()
            shipMessage = "The date was changed, so the journey ended here."
        }
        if flight != nil { publish(now: .now) }
        requestDraw()
    }

    // MARK: Keys and pointer

    func hold(_ action: FlightAction, _ isDown: Bool) {
        guard flight != nil else { return }
        if isDown { held.insert(action) } else { held.remove(action) }
        func axis(_ plus: FlightAction, _ minus: FlightAction) -> Double { (held.contains(plus) ? 1 : 0) - (held.contains(minus) ? 1 : 0) }
        let thrust = SIMD3(axis(.right, .left), axis(.up, .down), axis(.forward, .backward))
        flight?.isBoosting = held.contains(.boost)
        if thrust != .zero, flight?.journey != nil, flight?.isPaused == false {
            // Taking the controls ends the journey.
            flight?.stop()
            shipMessage = "You took the controls, so the journey ended here."
        }
        flight?.thrust = thrust
        requestDraw()
    }

    func releaseKeys() {
        held = []
        flight?.thrust = .zero
        flight?.isBoosting = false
        requestDraw()
    }

    /// Looks around. The picture follows the pointer. False if the camera is not in the ship.
    func turnShip(x: Double, y: Double) -> Bool {
        guard let flight else { return false }
        let perPoint = OrbitCamera.fieldOfView / 700
        self.flight?.look(longitude: flight.longitude + x * perPoint / max(0.1, cos(flight.latitude * .pi / 180)), latitude: flight.latitude + y * perPoint)
        if ship?.follows != nil { publish(now: .now) }
        requestDraw()
        return true
    }

    // MARK: Movement

    /// Moves the ship on to the picture that is about to be drawn.
    func advanceShip(now: Date, date: Date, state: SolarSystemState) {
        guard flight != nil else { return }
        // After a pause in drawing the ship continues, and does not leap.
        let seconds = min(0.1, max(0, now.timeIntervalSince(lastStep ?? now)))
        lastStep = now
        let journey = flight?.journey
        let event = flight?.advance(seconds: seconds, simulated: seconds * clock.rate, date: date, state: state)
        switch event {
        case .arrived(let landmark):
            if case .scientific(let journey) = journey {
                shipMessage = "Arrived at \(landmark.nameInText) after \(PositionText.length(journey.route.length)) in \(PositionText.travelTime(journey.duration))."
                // Not during the drawing under way, which began with the old speed of time.
                Task { if flight?.journey == nil { setRate(1) } }
            } else {
                shipMessage = "Arrived at \(landmark.nameInText)."
            }
        case .backAtTheStart: shipMessage = "Time ran back to the departure, so the ship is where it began."
        case .stoppedAt(let landmark): shipMessage = "The ship stopped just above \(landmark.nameInText)."
        case nil: break
        }
        if event != nil || now.timeIntervalSince(ship?.updated ?? .distantPast) > 0.2 {
            Task { publish(now: now, state: state) }
        }
    }

    func publish(now: Date, state known: SolarSystemState? = nil) {
        guard let flight, let state = known ?? (try? state(at: now)) else { return }
        let date = clock.date(at: now), here = flight.place.position(in: state)
        var nearest = flight.place.nearest(in: state)
        // Among the stars it makes no difference which planet is nearest, so the Sun stands for all of them.
        if nearest.landmark.body != nil, simd_length(here) > 0.1 * DistantPlace.kilometresPerLightYear { nearest = (.sun, simd_length(here) - SolarSystemBody.sun.radius) }
        var progress: ShipReadout.Progress?
        if let journey = flight.journey, let way = flight.progress(at: date, in: state) {
            var arrival: Date?, left: Double
            switch journey {
            case .scientific(let journey):
                arrival = journey.arrival
                left = clock.rate > 0 ? journey.arrival.timeIntervalSince(date) / clock.rate : .infinity
            case .cinematic(let journey, let elapsed): left = journey.duration - elapsed
            }
            progress = .init(destination: journey.destination.landmark, covered: way.covered, total: way.total, arrival: arrival, secondsLeft: left)
        }
        ship = ShipReadout(isPaused: flight.isPaused, style: flight.style, speed: flight.speed, pace: flight.pace, follows: flight.follows,
                           reference: flight.place.reference, nearest: nearest.landmark, height: nearest.height, surroundings: surroundings(of: flight.place, in: state), showsGalaxies: !GalaxyDrawing.scenes(from: here, in: state).isEmpty, currentSpeed: flight.currentSpeed,
                           journey: progress, message: shipMessage, updated: now)
    }

    private func surroundings(of place: ShipPlace, in state: SolarSystemState) -> String {
        if place.reference != .sun { return "Near \(place.reference.nameInText) and moving along with it" }
        let position = place.position(in: state)
        // The outer planets end at about 50 astronomical units.
        if simd_length(position) < 1.5e10 { return "Between the planets, at rest relative to the Sun" }
        let centre = simd_distance(position, state.position(of: .milkyWay)) / DistantPlace.kilometresPerLightYear
        return "\(centre < 60_000 ? "Between the stars of the Milky Way" : "Outside the Milky Way"), at rest relative to the Sun"
    }

    /// Where to look at a distant place from: kilometres from it. `side` is where the ship comes from.
    static func viewpoint(of place: DistantPlace, from side: SIMD3<Double>) -> SIMD3<Double> {
        let side = simd_length(side) > 0 ? simd_normalize(side) : SIMD3(0, 0, 1)
        switch place {
        case .proximaCentauri: return side * place.radius! * 5
        case .sagittariusA: return side * place.radius! * 8
        case .milkyWay:
            // From above its north side and a little towards the Sun, whose half of the arms is measured.
            return GalaxyModel.milkyWay.toDisc.transpose * simd_normalize(SIMD3(-0.75, 0, 1)) * 130_000 * DistantPlace.kilometresPerLightYear
        case .andromeda:
            // The way we see it from Earth, but raised above the disc, or it would be almost a line.
            let up = GalaxyModel.andromeda.toDisc.transpose * SIMD3(0, 0, 1)
            return simd_normalize(side + up * (simd_dot(up, side) < 0 ? -0.5 : 0.5)) * 190_000 * DistantPlace.kilometresPerLightYear
        }
    }

    // MARK: Travel information

    struct TravelFacts {
        let position: [ObjectInfo.Row]
        let destination: [ObjectInfo.Row]
        let times: [ObjectInfo.Row]
    }

    /// Coordinates, and how long the way to a body takes at real speeds.
    func travelFacts(to landmark: Landmark?, at now: Date) throws -> TravelFacts? {
        guard let flight else { return nil }
        let state = try state(at: now), here = flight.place.position(in: state)
        func coordinates(_ position: SIMD3<Double>) -> [ObjectInfo.Row] {
            let angles = SkyCamera.angles(AstronomyEngine.toEcliptic * position)
            func text(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(3))) }
            return [.init(label: "Longitude", value: "\(text(angles.longitude < 0 ? angles.longitude + 360 : angles.longitude))°"),
                    .init(label: "Latitude", value: "\(text(angles.latitude))°"),
                    .init(label: "Distance from Sun", value: PositionText.length(simd_length(position)))]
        }
        guard let landmark else { return TravelFacts(position: coordinates(here), destination: [], times: []) }
        let distance = landmark == flight.place.reference ? simd_length(flight.place.offset) : simd_distance(here, state.position(of: landmark))
        return TravelFacts(
            position: coordinates(here),
            destination: (landmark == .sun ? [] : coordinates(state.position(of: landmark))) + [.init(label: "Distance from ship", value: PositionText.length(distance))],
            times: TravelTime.references.map { .init(label: $0.title, value: PositionText.travelTime(distance / $0.kilometresPerSecond)) })
    }
}
