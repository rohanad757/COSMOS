import AppKit
import CosmosRendering
import MetalKit
import SwiftUI

/// Shows the Metal picture and turns mouse, trackpad and keyboard input into model changes.
struct SkyMapView: NSViewRepresentable {
    let model: SkyMapModel
    let files: AppEnvironment

    func makeNSView(context: Context) -> SkyMetalView {
        let view = SkyMetalView(model: model)
        do {
            let (renderer, scenery) = try SkyMapRenderer.make(model: model, files: files)
            view.start(renderer, scenery: scenery)
        } catch {
            // Not during the view update that is running now.
            Task { model.problem = "The sky map could not start. \(error)" }
        }
        return view
    }

    func updateNSView(_ view: SkyMetalView, context: Context) {}

    static func dismantleNSView(_ view: SkyMetalView, coordinator: ()) { view.stop() }
}

/// Drag to look around, scroll or pinch to zoom, click to select, double-click to go there.
final class SkyMetalView: OnDemandMetalView {
    private let model: SkyMapModel
    private var renderer: SkyRenderer?
    private var scenery: SkyMapRenderer.SceneryUpdates?
    private var pressed: (start: CGPoint, last: CGPoint, moved: Bool)?
    /// The last places of a drag, for its speed.
    private var trail: [(point: CGPoint, time: TimeInterval)] = []
    /// The last scene, and until when it is accurate. Between two scenes only the twinkling changes.
    private var current: (scene: SkyScene, until: Date, size: CGSize)?

    init(model: SkyMapModel) {
        self.model = model
        super.init(label: "Sky map", help: "Use the search field to find an object. Its details appear in the inspector.")
        colorPixelFormat = SkyRenderer.pixelFormat
    }

    func start(_ renderer: SkyRenderer, scenery: SkyMapRenderer.SceneryUpdates) {
        self.renderer = renderer
        self.scenery = scenery
        start(on: renderer.device)
    }

    override func connect() {
        guard let renderer, let scenery else { return }
        model.viewer = self
        model.landscapeChanged = scenery.landscape
        model.atmosphereChanged = scenery.air
        func show(_ directions: SkyDirections) {
            renderer.setDirections(directions.stars)
            renderer.setLines(figures: directions.figures, borders: directions.borders)
            renderer.setPictureGrids(directions.pictures)
            renderer.setArtGrids(directions.artwork)
        }
        if !model.directions.stars.isEmpty { show(model.directions) }
        model.directionsChanged = { show($0) }
        model.deepStarsChanged = { renderer.setDeepStars($1, cell: $0) }
        for (cell, stars) in model.deepStars { renderer.setDeepStars(stars, cell: cell) }
        model.requestDraw = { [weak self] in
            self?.current = nil
            self?.needsDisplay = true
        }
    }

    override func stop() {
        super.stop()
        guard model.viewer === self else { return }
        model.requestDraw = {}
        model.directionsChanged = { _ in }
        model.deepStarsChanged = { _, _ in }
        model.landscapeChanged = { _ in }
        model.atmosphereChanged = {}
    }

    override func makeCommandBuffer() -> (any MTLCommandBuffer)? { renderer?.makeCommandBuffer() }
    override func render(at now: Date, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) throws {
        let size = bounds.size
        if var current, now < current.until, current.size == size {
            current.scene.seconds = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1_000)
            renderer?.draw(current.scene, size: size, scale: scale, into: pass, commands: commands)
            return
        }
        let scene = try model.scene(size: size, now: now)
        current = (scene, now.addingTimeInterval(model.timeUntilNextFrame(size: size)), size)
        renderer?.draw(scene, size: size, scale: scale, into: pass, commands: commands)
    }

    override var secondsUntilNextPicture: TimeInterval {
        let wait = model.isMoving ? 0 : max(0, current?.until.timeIntervalSinceNow ?? 0)
        return isTwinkling ? min(wait, 1.0 / 24) : wait
    }

    /// Only while somebody can see it, and not when macOS saves power or avoids movement.
    private var isTwinkling: Bool {
        guard let scene = current?.scene, scene.twinkling > 0, scene.air != nil, model.shown?.conditions?.starlight ?? 0 > 0.05 else { return false }
        return NSApp.isActive && window?.occlusionState.contains(.visible) == true && !ProcessInfo.processInfo.isLowPowerModeEnabled
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    override var showsFrameRate: Bool { model.options.contains(.frameRate) }
    override func show(frameReport: String) { model.frameReport = frameReport }
    override func renderingFailed(_ error: any Error) { model.problem = "The sky could not be drawn. \(error)" }

    // MARK: Input

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        model.holdStill()
        pressed = (point(event), point(event), false)
        trail = []
    }

    override func mouseDragged(with event: NSEvent) {
        guard var pressed else { return }
        let now = point(event)
        // A click may wobble by a few points without becoming a drag.
        if !pressed.moved, hypot(now.x - pressed.start.x, now.y - pressed.start.y) < 4 { return }
        model.drag(from: pressed.last, to: now, in: bounds.size)
        trail = trail.suffix(4) + [(now, event.timestamp)]
        pressed.last = now
        pressed.moved = true
        self.pressed = pressed
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressed = nil }
        guard let pressed else { return }
        if !pressed.moved {
            let object = model.object(at: pressed.start)
            if event.clickCount == 2, let object { model.approach(object) } else if event.clickCount == 1 { model.select(object) }
        } else if let first = trail.first, let last = trail.last, last.time - first.time > 0.005, event.timestamp - last.time < 0.06 {
            model.release(velocity: CGVector(dx: (last.point.x - first.point.x) / (last.time - first.time), dy: (last.point.y - first.point.y) / (last.time - first.time)))
        }
    }

    override func scrollWheel(with event: NSEvent) {
        model.zoom(by: zoomFactor(event), around: point(event), in: bounds.size)
    }

    override func magnify(with event: NSEvent) {
        model.zoom(by: 1 + event.magnification, around: point(event), in: bounds.size)
    }

    override func keyDown(with event: NSEvent) {
        let middle = CGPoint(x: bounds.midX, y: bounds.midY), step = bounds.height * 0.06
        func pan(_ x: Double, _ y: Double) { model.drag(from: middle, to: CGPoint(x: middle.x + x, y: middle.y + y), in: bounds.size) }
        switch event.specialKey {
        case .leftArrow: return pan(step, 0)
        case .rightArrow: return pan(-step, 0)
        case .upArrow: return pan(0, step)
        case .downArrow: return pan(0, -step)
        default: break
        }
        switch event.charactersIgnoringModifiers {
        case "+", "=": model.glide(by: 1.5)
        case "-": model.glide(by: 1 / 1.5)
        case " ": model.setRate(model.clock.isPaused ? 1 : 0)
        case "\u{1B}": model.select(nil)
        default: super.keyDown(with: event)
        }
    }
}
