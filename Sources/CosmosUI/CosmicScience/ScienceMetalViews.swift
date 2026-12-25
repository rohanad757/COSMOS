import CosmosAstronomy
import CosmosRendering
import MetalKit
import SwiftUI

/// The simulated black hole. Drag to move around it, pinch to come closer.
struct BlackHoleSimulation: NSViewRepresentable {
    @Binding var scene: BlackHoleScene
    let stars: StarCatalogue?
    let shaderSource: () throws -> String
    let failed: (String) -> Void

    func makeNSView(context: Context) -> BlackHoleMetalView {
        let view = BlackHoleMetalView(scene: scene, failed: failed)
        let sky = (stars?.stars(brighterThan: 7) ?? []).map { star in
            (direction: SkyCamera.direction(longitude: star.rightAscension, latitude: star.declination),
             appearance: SIMD4(StarColour.linearRGB(colourIndex: star.colourIndex), Float(star.magnitude)))
        }
        do {
            view.start(try ScienceRenderer(context: MetalContext(shaderSource: shaderSource()), stars: sky))
        } catch {
            Task { failed("The simulation could not start. \(error)") }
        }
        return view
    }

    func updateNSView(_ view: BlackHoleMetalView, context: Context) {
        view.changed = { scene = $0 }
        view.scene = scene
    }

    static func dismantleNSView(_ view: BlackHoleMetalView, coordinator: ()) { view.stop() }
}

final class BlackHoleMetalView: OnDemandMetalView {
    var changed: (BlackHoleScene) -> Void = { _ in }
    var scene: BlackHoleScene {
        didSet {
            guard scene != oldValue else { return }
            isFine = false
            needsDisplay = true
        }
    }
    private let failed: (String) -> Void
    private var renderer: ScienceRenderer?
    private var last: CGPoint?
    /// Quick pictures while something moves, and one with smooth edges afterwards.
    private var isFine = false

    init(scene: BlackHoleScene, failed: @escaping (String) -> Void) {
        self.scene = scene
        self.failed = failed
        super.init(label: "Simulated black hole", help: "Drag to move around the black hole. The sliders below do the same.")
        colorPixelFormat = ScienceRenderer.pixelFormat
    }

    func start(_ renderer: ScienceRenderer) {
        self.renderer = renderer
        start(on: renderer.device)
    }

    override func makeCommandBuffer() -> (any MTLCommandBuffer)? { renderer?.makeCommandBuffer() }
    override func render(at now: Date, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) throws {
        renderer?.draw(scene, samples: isFine ? 4 : 1, size: bounds.size, scale: scale, into: pass, commands: commands)
        wasFine = isFine
        isFine = true
    }
    private var wasFine = false
    override var secondsUntilNextPicture: TimeInterval { wasFine ? 3_600 : 0.2 }
    override func renderingFailed(_ error: any Error) { failed("The simulation could not be drawn. \(error)") }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        last = point(event)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let last else { return }
        let now = point(event)
        change { $0.turn(right: (last.x - now.x) * 0.3, up: (now.y - last.y) * 0.3) }
        self.last = now
    }
    override func mouseUp(with event: NSEvent) { last = nil }
    override func magnify(with event: NSEvent) { change { $0.zoom(by: 1 + event.magnification) } }
    /// The page scrolls, not the simulation.
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow: change { $0.turn(right: -4, up: 0) }
        case .rightArrow: change { $0.turn(right: 4, up: 0) }
        case .upArrow: change { $0.turn(right: 0, up: 4) }
        case .downArrow: change { $0.turn(right: 0, up: -4) }
        default: super.keyDown(with: event)
        }
    }

    private func change(_ edit: (inout BlackHoleScene) -> Void) {
        edit(&scene)
        changed(scene)
    }
}

/// The simulated lens. Drag to move the source behind it.
struct LensSimulation: NSViewRepresentable {
    @Binding var scene: LensScene
    let shaderSource: () throws -> String
    let failed: (String) -> Void

    func makeNSView(context: Context) -> LensMetalView {
        let view = LensMetalView(scene: scene, failed: failed)
        do {
            view.start(try ScienceRenderer(context: MetalContext(shaderSource: shaderSource()), stars: []))
        } catch {
            Task { failed("The simulation could not start. \(error)") }
        }
        return view
    }

    func updateNSView(_ view: LensMetalView, context: Context) {
        view.changed = { scene = $0 }
        view.scene = scene
    }

    static func dismantleNSView(_ view: LensMetalView, coordinator: ()) { view.stop() }
}

final class LensMetalView: OnDemandMetalView {
    var changed: (LensScene) -> Void = { _ in }
    var scene: LensScene { didSet { if scene != oldValue { needsDisplay = true } } }
    private let failed: (String) -> Void
    private var renderer: ScienceRenderer?

    init(scene: LensScene, failed: @escaping (String) -> Void) {
        self.scene = scene
        self.failed = failed
        super.init(label: "Simulated gravitational lens", help: "Drag to move the light source behind the lens.")
        colorPixelFormat = ScienceRenderer.pixelFormat
    }

    func start(_ renderer: ScienceRenderer) {
        self.renderer = renderer
        start(on: renderer.device)
    }

    override func makeCommandBuffer() -> (any MTLCommandBuffer)? { renderer?.makeCommandBuffer() }
    override func render(at now: Date, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) throws {
        renderer?.draw(scene, size: bounds.size, scale: scale, into: pass, commands: commands)
    }
    override func renderingFailed(_ error: any Error) { failed("The simulation could not be drawn. \(error)") }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        moveSource(to: point(event))
    }
    override func mouseDragged(with event: NSEvent) { moveSource(to: point(event)) }
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow: change { $0.source.x -= 0.02 }
        case .rightArrow: change { $0.source.x += 0.02 }
        case .upArrow: change { $0.source.y += 0.02 }
        case .downArrow: change { $0.source.y -= 0.02 }
        default: super.keyDown(with: event)
        }
    }

    private func moveSource(to place: CGPoint) {
        let scale = bounds.height / scene.height
        change { $0.source = SIMD2((place.x - bounds.midX) / scale, (bounds.midY - place.y) / scale) }
    }

    private func change(_ edit: (inout LensScene) -> Void) {
        edit(&scene)
        let limit = SIMD2(bounds.width, bounds.height) / bounds.height * scene.height / 2
        scene.source = scene.source.clamped(lowerBound: -limit, upperBound: limit)
        changed(scene)
    }
}
