import AppKit
import CosmosAstronomy
import CosmosRendering
import MetalKit
import SwiftUI

/// Shows a `SpacePicture`. Drag to look around, scroll or pinch to zoom, click to select, double-click to go there.
struct SpacePictureView: NSViewRepresentable {
    let picture: any SpacePicture
    let engine: AstronomyEngine
    let stars: [CatalogueStar]
    let files: AppEnvironment
    let label: String, help: String

    func makeNSView(context: Context) -> SpaceMetalView {
        let view = SpaceMetalView(picture: picture, label: label, help: help), picture = picture
        do {
            let renderer = try SpaceRenderer.make(files: files, stars: stars, redraw: { [weak picture] in picture?.requestDraw() },
                                                  report: { [weak picture] in picture?.problem = $0 })
            view.start(renderer)
            Task { [engine, stars, weak picture] in
                renderer.setDirections(await Self.directions(engine, stars))
                picture?.requestDraw()
            }
        } catch {
            // Not during the view update that is running now.
            Task { picture.problem = "The 3D view could not start. \(error)" }
        }
        return view
    }

    func updateNSView(_ view: SpaceMetalView, context: Context) {}
    static func dismantleNSView(_ view: SpaceMetalView, coordinator: ()) { view.stop() }

    /// For today. The stars move by at most 10 arcseconds a year, and these views stay near the present.
    @concurrent private static func directions(_ engine: AstronomyEngine, _ stars: [CatalogueStar]) async -> [SIMD3<Float>] {
        engine.directions(ofStarsAround: stars, at: engine.time(at: .now))
    }
}

final class SpaceMetalView: OnDemandMetalView {
    private let picture: any SpacePicture
    private var renderer: SolarSystemRenderer?
    private var pressed: (start: CGPoint, last: CGPoint, moved: Bool)?

    init(picture: any SpacePicture, label: String, help: String) {
        self.picture = picture
        super.init(label: label, help: help)
        colorPixelFormat = SolarSystemRenderer.pixelFormat
        depthStencilPixelFormat = SolarSystemRenderer.depthFormat
    }

    func start(_ renderer: SolarSystemRenderer) {
        self.renderer = renderer
        start(on: renderer.device)
    }

    override func connect() {
        picture.viewer = self
        picture.requestDraw = { [weak self] in self?.needsDisplay = true }
    }

    override func stop() {
        super.stop()
        guard picture.viewer === self else { return }
        picture.requestDraw = {}
    }

    override func makeCommandBuffer() -> (any MTLCommandBuffer)? { renderer?.makeCommandBuffer() }
    override func render(at now: Date, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) throws {
        renderer?.draw(try picture.scene(size: bounds.size, now: now), size: bounds.size, scale: scale, into: pass, commands: commands)
    }
    override var secondsUntilNextPicture: TimeInterval { picture.timeUntilNextFrame }
    override var showsFrameRate: Bool { picture.options.contains(.frameRate) }
    override func show(frameReport: String) { picture.frameReport = frameReport }
    override func renderingFailed(_ error: any Error) { picture.problem = "The picture could not be drawn. \(error)" }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        pressed = (point(event), point(event), false)
    }

    override func mouseDragged(with event: NSEvent) {
        guard var pressed else { return }
        let now = point(event)
        // A click may wobble by a few points without becoming a drag.
        if !pressed.moved, hypot(now.x - pressed.start.x, now.y - pressed.start.y) < 4 { return }
        picture.turn(x: now.x - pressed.last.x, y: now.y - pressed.last.y)
        (pressed.last, pressed.moved) = (now, true)
        self.pressed = pressed
    }

    override func mouseUp(with event: NSEvent) {
        if let pressed, !pressed.moved { picture.click(at: pressed.start, twice: event.clickCount == 2) }
        pressed = nil
    }

    override func scrollWheel(with event: NSEvent) { picture.zoom(by: zoomFactor(event)) }
    override func magnify(with event: NSEvent) { picture.zoom(by: 1 + event.magnification) }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow: return picture.turn(x: 30, y: 0)
        case .rightArrow: return picture.turn(x: -30, y: 0)
        case .upArrow: return picture.turn(x: 0, y: 30)
        case .downArrow: return picture.turn(x: 0, y: -30)
        default: break
        }
        switch event.charactersIgnoringModifiers {
        case "+", "=": picture.zoom(by: 1.25)
        case "-": picture.zoom(by: 0.8)
        case " ": picture.setRate(picture.clock.isPaused ? 1 : 0)
        case "\u{1B}": picture.clearSelection()
        default: super.keyDown(with: event)
        }
    }
}
