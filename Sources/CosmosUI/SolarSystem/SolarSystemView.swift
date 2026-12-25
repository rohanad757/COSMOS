import AppKit
import CosmosAstronomy
import CosmosCore
import CosmosJourney
import CosmosRendering
import MetalKit
import SwiftUI

struct SolarSystemView: View {
    let model: SolarSystemModel
    let coordinator: AppCoordinator

    var body: some View {
        SolarSystemPicture(model: model, shaderSource: coordinator.environment.solarSystemShaderSource, surfaceMap: coordinator.environment.surfaceMap,
                           spaceFile: coordinator.environment.spaceFile)
            .overlay(alignment: .topLeading) {
                if let problem = model.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).padding(14)
                }
            }
            .overlay(alignment: .bottomLeading) { readout }
            .overlay {
                if model.ship?.isPaused == true { ShipPauseMenu(model: model) { coordinator.open(.settings) } }
            }
            .onAppear { model.options = options; model.controls = coordinator.settings.flightControls }
            .onChange(of: options) { model.options = $1 }
            .onChange(of: coordinator.settings.flightControls) { model.controls = $1 }
            .toolbar {
                if let ship = model.ship {
                    Menu("Fly To", systemImage: "scope") { ShipDestinations(model: model) }.help("Fly to a planet")
                    Button(ship.isPaused ? "Continue" : "Pause", systemImage: ship.isPaused ? "play.fill" : "pause.fill") { model.setShipPaused(!ship.isPaused) }
                        .help(ship.isPaused ? "Continue the flight" : "Pause the flight")
                    Button("Leave Spaceship", systemImage: "xmark.circle") { model.leaveShip() }.help("Go back to circling a planet")
                } else {
                    Button("Board Spaceship", systemImage: "paperplane") { model.board() }.help("Fly through the solar system")
                    Menu("Go To", systemImage: "scope") { SolarSystemDestinations(model: model) }.help("Move to a planet")
                    Button("Zoom Out", systemImage: "minus.magnifyingglass") { model.zoom(by: 1 / 1.6) }.help("Zoom out")
                    Button("Zoom In", systemImage: "plus.magnifyingglass") { model.zoom(by: 1.6) }.help("Zoom in")
                }
                Menu("Show", systemImage: "eye") { SolarSystemToggles(coordinator: coordinator) }.help("Choose what the view shows")
            }
    }

    private var options: SkyOptions { coordinator.settings.skyOptions }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 2) {
            if options.contains(.frameRate) { Text(model.frameReport) }
            Text(model.ship?.showsGalaxies == true
                ? "Galaxies are scientific reconstructions, not photographs, and far brighter than your eyes would see them."
                : "Sizes and distances are to scale. Bodies too small to have a size are points of light.")
            if let ship = model.ship {
                ShipInstruments(ship: ship, timeRuns: model.clock.rate > 0, timeZone: coordinator.location.timeZone).padding(.top, 6)
            } else {
                Text("\(PositionText.length(model.camera.distance)) from the centre of \(model.centre == .sun ? "the Sun" : model.centre == .moon ? "the Moon" : model.centre.name)")
            }
        }
        .font(.callout)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(14)
        .environment(\.colorScheme, .dark) // space behind it is always dark
        .allowsHitTesting(false)
    }
}

struct SolarSystemDestinations: View {
    let model: SolarSystemModel

    var body: some View {
        ForEach(SolarSystemModel.Overview.allCases) { overview in Button(overview.rawValue) { model.show(overview) } }
        Divider()
        ForEach([SolarSystemBody.sun, .mercury, .venus, .earth, .moon, .mars, .jupiter, .saturn, .uranus, .neptune, .pluto]) { body in
            Button(body.name) { model.go(to: body) }
        }
    }
}

struct SolarSystemToggles: View {
    let coordinator: AppCoordinator

    var body: some View {
        OptionToggle(coordinator: coordinator, title: "Orbits", option: .orbits)
        OptionToggle(coordinator: coordinator, title: "Stars Too Faint for the Eye", option: .longExposure)
        OptionToggle(coordinator: coordinator, title: "Milky Way", option: .milkyWay)
        OptionToggle(coordinator: coordinator, title: "Names", option: .planetLabels)
        OptionToggle(coordinator: coordinator, title: "Latitude and Longitude", option: .surfaceGrid)
        Divider()
        OptionToggle(coordinator: coordinator, title: "Frame Rate", option: .frameRate)
    }
}

/// Every control that does not need a pointer, for the menu bar.
struct SolarSystemMenu: View {
    let coordinator: AppCoordinator

    var body: some View {
        if coordinator.section == .cosmicJourney, let model = coordinator.solarSystem {
            if let ship = model.ship {
                Menu("Fly To") { ShipDestinations(model: model) }
                Button("Return to Earth") { model.launch(to: .earth) }
                Button("End Journey") { model.stopJourney() }.disabled(ship.journey == nil)
                Button(ship.isPaused ? "Continue Flight" : "Pause Flight") { model.setShipPaused(!ship.isPaused) }
                Menu("Flight") {
                    ForEach(Flight.Style.allCases) { style in Button(style.rawValue) { model.setStyle(style) }.disabled(style == ship.style) }
                    Divider()
                    ForEach(TravelTime.speeds, id: \.kilometresPerSecond) { speed in Button(speed.title) { model.setSpeed(speed.kilometresPerSecond) } }
                        .disabled(ship.style != .scientific)
                }
                Button("Leave Spaceship") { model.leaveShip() }.keyboardShortcut("b", modifiers: [.command, .shift])
            } else {
                Button("Board Spaceship") { model.board() }.keyboardShortcut("b", modifiers: [.command, .shift])
                Divider()
                Button("Zoom In") { model.zoom(by: 1.6) }.keyboardShortcut("+")
                Button("Zoom Out") { model.zoom(by: 1 / 1.6) }.keyboardShortcut("-")
                Menu("Go To") { SolarSystemDestinations(model: model) }
            }
            Divider()
            TimeMenuItems(model: model)
            Divider()
            Menu("Show") { SolarSystemToggles(coordinator: coordinator) }
        } else {
            Button("Open Cosmic Journey") { coordinator.open(.cosmicJourney) }
        }
    }
}

/// Details of the selected body, then the data sources.
struct SolarSystemInspector: View {
    let model: SolarSystemModel

    var body: some View {
        SourcesInspector(section: .cosmicJourney) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 12) {
                    if let ship = model.ship {
                        ShipPanel(model: model, ship: ship, now: context.date)
                        Divider()
                    }
                    if let selection = model.selection {
                        switch Result(catching: { try model.facts(about: selection, at: model.clock.date(at: context.date)) }) {
                        case .success(let facts): details(facts, of: selection)
                        case .failure(let error): Text("Details could not be calculated. \(String(describing: error))")
                        }
                    } else {
                        Text("Click a planet to see its details. Double-click to go there.")
                        Text("The Milky Way and the clouds and surfaces of planets come from real observations; click a planet to see their date. Mercury and Venus are plain. Night sides are drawn slightly brighter than they are, so that they can be seen.").foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
                .padding(.vertical, 4)
            }
        }
    }

    @ViewBuilder private func details(_ facts: SolarSystemModel.Facts, of landmark: Landmark) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(facts.name).font(.title2.weight(.semibold))
            Text(facts.kind).foregroundStyle(.secondary)
        }
        // The ship has its own button.
        if model.ship == nil, landmark != .body(model.centre) { Button("Go There") { model.visit(landmark) } }
        DetailRows(rows: facts.rows)
        if let note = facts.note { Text(note).fixedSize(horizontal: false, vertical: true) }
        if let map = landmark.body?.surfaceMap {
            VStack(alignment: .leading, spacing: 2) {
                Text("Surface: \(DataClassification.directObservation.label.lowercased())").foregroundStyle(Theme.accent)
                Text(map.description).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        if case .distant(let place) = landmark {
            VStack(alignment: .leading, spacing: 2) {
                Text(DataClassification.scientificReconstruction.label).foregroundStyle(Theme.accent)
                Text(place.source).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        if let body = landmark.body { VStack(alignment: .leading, spacing: 2) {
            Text(DataClassification.calculatedPosition.label).foregroundStyle(Theme.accent)
            Text("""
                Positions: JPL DE440s, for the same instant everywhere, without the time light takes. Size, tilt and rotation: IAU 2015.\
                \(body.surfaceMap == nil ? " The colour is approximate, and the surface is not shown." : "")
                """)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } }
    }
}

// MARK: Metal view

private struct SolarSystemPicture: NSViewRepresentable {
    let model: SolarSystemModel
    let shaderSource: () throws -> String
    let surfaceMap: (String) throws -> URL
    let spaceFile: (String) throws -> URL

    func makeNSView(context: Context) -> SolarSystemMetalView {
        let view = SolarSystemMetalView(model: model)
        do {
            let metal = try MetalContext(shaderSource: shaderSource())
            let stars = model.catalogue.stars
            let maps = SurfaceMapStore(context: metal, locate: surfaceMap)
            maps.changed = { [weak model] in model?.requestDraw() }
            maps.failed = { [weak model] name, error in model?.problem = "The surface map “\(name)” could not be opened, so the body is plain. \(error)" }
            let renderer = try SolarSystemRenderer(context: metal, stars: GalaxyDrawing.appearance(of: stars), distances: GalaxyDrawing.distances(of: stars), maps: maps,
                                               galaxies: GalaxyDrawing.shapes())
            view.start(renderer)
            // Without these two files the view still works, so a problem is only reported.
            let locate = spaceFile
            Task { [weak model] in
                do {
                    renderer.ringScan = try SpaceTextures.ringScan(contentsOf: locate("saturn-rings.png"), context: metal)
                    renderer.skyMap = try await SpaceTextures.milkyWay(contentsOf: locate("milky-way.astc"), device: metal.device)
                    model?.requestDraw()
                } catch {
                    model?.problem = "The picture of the Milky Way or of Saturn’s rings could not be opened. \(error)"
                }
            }
        } catch {
            // Not during the view update that is running now.
            Task { model.problem = "The 3D view could not start. \(error)" }
        }
        return view
    }

    func updateNSView(_ view: SolarSystemMetalView, context: Context) {}

    static func dismantleNSView(_ view: SolarSystemMetalView, coordinator: ()) { view.stop() }
}

/// Drag to look around, scroll or pinch to zoom, click to select, double-click to go there.
final class SolarSystemMetalView: OnDemandMetalView {
    private let model: SolarSystemModel
    private var renderer: SolarSystemRenderer?
    private var pressed: (start: CGPoint, last: CGPoint, moved: Bool)?

    init(model: SolarSystemModel) {
        self.model = model
        super.init(label: "Solar system in 3D", help: "Use the Go To menu to move to a planet. Its details appear in the inspector.")
        colorPixelFormat = SolarSystemRenderer.pixelFormat
        depthStencilPixelFormat = SolarSystemRenderer.depthFormat
    }

    func start(_ renderer: SolarSystemRenderer) {
        self.renderer = renderer
        if !model.stars.isEmpty { renderer.setDirections(model.stars) }
        model.starsChanged = { renderer.setDirections($0) }
        model.requestDraw = { [weak self] in self?.needsDisplay = true }
        model.takeKeyboard = { [weak self] in self.map { _ = $0.window?.makeFirstResponder($0) } }
        // While a menu is open or another window is in front, this view does not learn that a key was let go.
        for name in [NSWindow.didResignKeyNotification, NSMenu.didBeginTrackingNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(releaseKeys), name: name, object: nil)
        }
        start(on: renderer.device)
    }

    override func stop() {
        super.stop()
        model.requestDraw = {}
        model.starsChanged = { _ in }
        model.takeKeyboard = {}
        model.releaseKeys()
        NotificationCenter.default.removeObserver(self)
    }

    @objc private func releaseKeys() { model.releaseKeys() }

    override func resignFirstResponder() -> Bool { model.releaseKeys(); return super.resignFirstResponder() }

    override func makeCommandBuffer() -> (any MTLCommandBuffer)? { renderer?.makeCommandBuffer() }
    override func render(at now: Date, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) throws {
        renderer?.draw(try model.scene(size: bounds.size, now: now), size: bounds.size, scale: scale, into: pass, commands: commands)
    }
    override var secondsUntilNextPicture: TimeInterval { model.timeUntilNextFrame }
    override var showsFrameRate: Bool { model.options.contains(.frameRate) }
    override func show(frameReport: String) { model.frameReport = frameReport }
    override func renderingFailed(_ error: any Error) { model.problem = "The solar system could not be drawn. \(error)" }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        pressed = (point(event), point(event), false)
    }

    override func mouseDragged(with event: NSEvent) {
        guard var pressed else { return }
        let now = point(event)
        // A click may wobble by a few points without becoming a drag.
        if !pressed.moved, hypot(now.x - pressed.start.x, now.y - pressed.start.y) < 4 { return }
        model.turn(x: now.x - pressed.last.x, y: now.y - pressed.last.y)
        pressed.last = now
        pressed.moved = true
        self.pressed = pressed
    }

    override func mouseUp(with event: NSEvent) {
        if let pressed, !pressed.moved {
            let landmark = model.landmark(at: pressed.start)
            if event.clickCount == 2, let landmark { model.visit(landmark) } else { model.select(landmark) }
        }
        pressed = nil
    }

    override func scrollWheel(with event: NSEvent) { model.zoom(by: zoomFactor(event)) }
    override func magnify(with event: NSEvent) { model.zoom(by: 1 + event.magnification) }

    override func keyUp(with event: NSEvent) {
        guard let action = shipAction(event) else { return super.keyUp(with: event) }
        model.hold(action, false)
    }

    override func flagsChanged(with event: NSEvent) {
        guard model.ship != nil else { return super.flagsChanged(with: event) }
        // Command starts shortcuts, after which macOS does not report that other keys were let go.
        if event.modifierFlags.contains(.command) { return model.releaseKeys() }
        let down = ShipKeys.modifiers(event.modifierFlags)
        for key in [FlightKey.shift, .control, .option] { if let action = model.controls.action(for: key) { model.hold(action, down.contains(key)) } }
    }

    private func shipAction(_ event: NSEvent) -> FlightAction? {
        guard model.ship != nil, let key = event.charactersIgnoringModifiers.flatMap(FlightKey.init(character:)) else { return nil }
        return model.controls.action(for: key)
    }

    override func keyDown(with event: NSEvent) {
        if let action = shipAction(event) {
            if !event.isARepeat { model.hold(action, true) }
            return
        }
        if let ship = model.ship, event.charactersIgnoringModifiers == "\u{1B}" { return model.setShipPaused(!ship.isPaused) }
        switch event.specialKey {
        case .leftArrow: return model.turn(x: 30, y: 0)
        case .rightArrow: return model.turn(x: -30, y: 0)
        case .upArrow: return model.turn(x: 0, y: 30)
        case .downArrow: return model.turn(x: 0, y: -30)
        default: break
        }
        switch event.charactersIgnoringModifiers {
        case "+", "=": model.zoom(by: 1.25)
        case "-": model.zoom(by: 0.8)
        case " ": model.setRate(model.clock.isPaused ? 1 : 0)
        case "\u{1B}": model.select(nil)
        default: super.keyDown(with: event)
        }
    }
}
