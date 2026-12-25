import AppKit
import CosmosRendering
import MetalKit
import SwiftUI

/// Shows the Metal picture and turns mouse, trackpad and keyboard input into model changes.
struct SkyMapView: NSViewRepresentable {
    let model: SkyMapModel
    let shaderSource: () throws -> String
    let pictureFile: (String) throws -> URL

    func makeNSView(context: Context) -> SkyMetalView {
        let view = SkyMetalView(model: model)
        do {
            let metal = try MetalContext(shaderSource: shaderSource())
            let stars = model.catalogue.stars.map { SIMD4(StarColour.linearRGB(colourIndex: $0.colourIndex), Float($0.magnitude)) }
            let pictures = SurfaceMapStore(context: metal, smallWidth: 512, locate: pictureFile)
            pictures.changed = { [weak model] in model?.requestDraw() }
            pictures.failed = { [weak model] name, error in model?.problem = "The picture \(name) could not be opened. \(error)" }
            view.start(try SkyRenderer(context: metal, stars: stars, pictures: pictures))
        } catch {
            // Not during the view update that is running now.
            Task { model.problem = "The sky map could not start. \(error)" }
        }
        return view
    }

    func updateNSView(_ view: SkyMetalView, context: Context) {}

    static func dismantleNSView(_ view: SkyMetalView, coordinator: ()) { view.stop() }
}

/// Drag to look around, scroll or pinch to zoom, click to select.
final class SkyMetalView: OnDemandMetalView {
    private let model: SkyMapModel
    private var renderer: SkyRenderer?
    private var pressed: (start: CGPoint, last: CGPoint, moved: Bool)?

    init(model: SkyMapModel) {
        self.model = model
        super.init(label: "Sky map", help: "Use the search field to find an object. Its details appear in the inspector.")
        colorPixelFormat = SkyRenderer.pixelFormat
    }

    func start(_ renderer: SkyRenderer) {
        self.renderer = renderer
        func show(_ directions: SkyDirections) {
            renderer.setDirections(directions.stars)
            renderer.setLines(figures: directions.figures, borders: directions.borders)
            renderer.setPictureGrids(directions.pictures)
        }
        if !model.directions.stars.isEmpty { show(model.directions) }
        model.directionsChanged = { show($0) }
        model.requestDraw = { [weak self] in self?.needsDisplay = true }
        start(on: renderer.device)
    }

    override func stop() {
        super.stop()
        model.requestDraw = {}
        model.directionsChanged = { _ in }
    }

    override func makeCommandBuffer() -> (any MTLCommandBuffer)? { renderer?.makeCommandBuffer() }
    override func render(at now: Date, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) throws {
        renderer?.draw(try model.scene(size: bounds.size, now: now), size: bounds.size, scale: scale, into: pass, commands: commands)
    }
    override var secondsUntilNextPicture: TimeInterval { model.timeUntilNextFrame(size: bounds.size) }
    override var showsFrameRate: Bool { model.options.contains(.frameRate) }
    override func show(frameReport: String) { model.frameReport = frameReport }
    override func renderingFailed(_ error: any Error) { model.problem = "The sky could not be drawn. \(error)" }

    // MARK: Input

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        pressed = (point(event), point(event), false)
    }

    override func mouseDragged(with event: NSEvent) {
        guard var pressed else { return }
        let now = point(event)
        // A click may wobble by a few points without becoming a drag.
        if !pressed.moved, hypot(now.x - pressed.start.x, now.y - pressed.start.y) < 4 { return }
        model.drag(from: pressed.last, to: now, in: bounds.size)
        pressed.last = now
        pressed.moved = true
        self.pressed = pressed
    }

    override func mouseUp(with event: NSEvent) {
        if let pressed, !pressed.moved { model.select(model.object(at: pressed.start)) }
        pressed = nil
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
        case "+", "=": model.zoom(by: 1.25)
        case "-": model.zoom(by: 0.8)
        case " ": model.setRate(model.clock.isPaused ? 1 : 0)
        case "\u{1B}": model.select(nil)
        default: super.keyDown(with: event)
        }
    }
}
