import CosmosRendering
import MetalKit
import SwiftUI

/// A turning star that is drawn on the GPU. The scene says how it looks at a moment.
protocol SpinScene: Equatable {
    var clock: SpinClock { get set }
    /// Moves the observer (degrees) and the star (turns), for dragging and the arrow keys.
    mutating func turn(observer: Double, star: Double, at now: Date)
    @MainActor func draw(at now: Date, with renderer: SpinningStarRenderer, size: CGSize, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer)
}

struct SpinSimulation<Scene: SpinScene>: NSViewRepresentable {
    @Binding var scene: Scene
    let label: String
    let shaderSource: () throws -> String
    let failed: (String) -> Void

    func makeNSView(context: Context) -> SpinMetalView<Scene> {
        let view = SpinMetalView(scene: scene, label: label, failed: failed)
        do {
            view.start(try SpinningStarRenderer(context: MetalContext(shaderSource: shaderSource())))
        } catch {
            Task { failed("The simulation could not start. \(error)") }
        }
        return view
    }

    func updateNSView(_ view: SpinMetalView<Scene>, context: Context) {
        view.changed = { scene = $0 }
        view.scene = scene
    }

    static func dismantleNSView(_ view: SpinMetalView<Scene>, coordinator: ()) { view.stop() }
}

final class SpinMetalView<Scene: SpinScene>: OnDemandMetalView {
    var changed: (Scene) -> Void = { _ in }
    var scene: Scene { didSet { if scene != oldValue { needsDisplay = true } } }
    private let failed: (String) -> Void
    private var renderer: SpinningStarRenderer?
    private var last: CGPoint?

    init(scene: Scene, label: String, failed: @escaping (String) -> Void) {
        self.scene = scene
        self.failed = failed
        super.init(label: label, help: "Drag up or down to look from another angle, and sideways to turn the star. The sliders below do the same.")
        colorPixelFormat = SpinningStarRenderer.pixelFormat
    }

    func start(_ renderer: SpinningStarRenderer) {
        self.renderer = renderer
        start(on: renderer.device)
    }

    override func makeCommandBuffer() -> (any MTLCommandBuffer)? { renderer?.makeCommandBuffer() }
    override func render(at now: Date, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) throws {
        guard let renderer else { return }
        scene.draw(at: now, with: renderer, size: bounds.size, scale: scale, into: pass, commands: commands)
    }
    /// Saves power while it is scrolled out of sight.
    override var secondsUntilNextPicture: TimeInterval { !scene.clock.isRunning ? 3_600 : visibleRect.isEmpty ? 0.25 : 0 }
    override func renderingFailed(_ error: any Error) { failed("The simulation could not be drawn. \(error)") }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        last = point(event)
    }
    override func mouseDragged(with event: NSEvent) {
        guard let last else { return }
        let now = point(event)
        change(observer: (last.y - now.y) * 0.3, star: (now.x - last.x) / 900)
        self.last = now
    }
    override func mouseUp(with event: NSEvent) { last = nil }
    /// The page scrolls, not the simulation.
    override func scrollWheel(with event: NSEvent) { nextResponder?.scrollWheel(with: event) }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow: change(observer: 0, star: -0.01)
        case .rightArrow: change(observer: 0, star: 0.01)
        case .upArrow: change(observer: 2, star: 0)
        case .downArrow: change(observer: -2, star: 0)
        default: super.keyDown(with: event)
        }
    }

    private func change(observer: Double, star: Double) {
        scene.turn(observer: observer, star: star, at: .now)
        changed(scene)
    }
}

extension SpinClock {
    /// Curves and sliders begin a quarter turn early, so that what faces the observer at turn 0 is not cut in two.
    static let lead = 0.25
    func shown(at now: Date) -> Double { (turn(at: now) + Self.lead).truncatingRemainder(dividingBy: 1) }

    mutating func move(by turns: Double, at now: Date) {
        let runs = isRunning
        set(turn: turn(at: now) + turns)
        run(runs, at: now)
    }

    /// Turning, unless the person asked macOS for less motion.
    @MainActor static var automatic: SpinClock { SpinClock(started: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .now) }
}

/// What is received during one turn, with a marker that moves along with the picture.
struct SignalPlot: View {
    struct Curve { let values: [Double]; let colour: Color; var isDashed = false }

    let curves: [Curve]
    let clock: SpinClock
    /// For people who cannot see it.
    let description: String

    var body: some View {
        VStack(spacing: 4) {
            Canvas { context, size in
                for part in 0...4 {
                    let x = size.width * Double(part) / 4
                    context.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) }, with: .color(.white.opacity(0.08)))
                }
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: size.height - 0.5)); $0.addLine(to: CGPoint(x: size.width, y: size.height - 0.5)) }, with: .color(.white.opacity(0.25)))
                for curve in curves where !curve.values.isEmpty {
                    let path = Path { path in
                        let count = curve.values.count, first = Int((Double(count) * (1 - SpinClock.lead)).rounded())
                        for index in 0...count {
                            // The end of a turn is its beginning.
                            let value = curve.values[(first + index) % count]
                            let place = CGPoint(x: size.width * Double(index) / Double(count), y: 4 + (size.height - 6) * (1 - value))
                            index == 0 ? path.move(to: place) : path.addLine(to: place)
                        }
                    }
                    context.stroke(path, with: .color(curve.colour), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round, dash: curve.isDashed ? [4, 4] : []))
                }
            }
            .overlay { TurnMarker(clock: clock) }
            .frame(height: 84)
            .accessibilityElement()
            .accessibilityLabel(description)
            HStack {
                Text("Start of a turn")
                Spacer()
                Text("Half")
                Spacer()
                Text("End of the turn")
            }
            .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
        }
    }
}

/// Starts and stops the star, and turns it by hand while it stands still.
struct SpinControls: View {
    @Binding var clock: SpinClock

    var body: some View {
        HStack(spacing: 12) {
            Button(clock.isRunning ? "Stop" : "Turn", systemImage: clock.isRunning ? "pause.fill" : "play.fill") { clock.run(!clock.isRunning, at: .now) }.frame(width: 160, alignment: .leading)
            if clock.isRunning {
                Text("One turn takes \(Int(SpinClock.secondsPerTurn)) seconds here. Stop the star to turn it by hand.").font(.callout).foregroundStyle(.secondary)
            } else {
                Slider(value: Binding { clock.shown(at: .now) } set: { clock.set(turn: min(0.9999, $0) - SpinClock.lead) }, in: 0...1) { Text("Position in the turn") }.labelsHidden()
            }
        }
    }
}

/// The line that moves over a curve. Core Animation moves it, which costs the app nothing while the star turns.
struct TurnMarker: NSViewRepresentable {
    let clock: SpinClock

    func makeNSView(context: Context) -> MarkerView { MarkerView() }
    func updateNSView(_ view: MarkerView, context: Context) { view.clock = clock }

    final class MarkerView: NSView {
        var clock = SpinClock() { didSet { if clock != oldValue { place() } } }
        let line = CALayer()

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            line.backgroundColor = NSColor.white.withAlphaComponent(0.75).cgColor
            line.anchorPoint = .zero
            layer?.addSublayer(line)
            setAccessibilityElement(false)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout()
            place()
        }
        // Animations end when a view leaves its window.
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            place()
        }

        func place() {
            let shown = clock.shown(at: .now), last = bounds.width - 1.5
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            line.bounds = CGRect(x: 0, y: 0, width: 1.5, height: bounds.height)
            line.position = CGPoint(x: last * shown, y: 0)
            line.removeAllAnimations()
            if clock.isRunning, last > 0 {
                let move = CABasicAnimation(keyPath: "position.x")
                (move.fromValue, move.toValue, move.duration, move.repeatCount) = (0, last, SpinClock.secondsPerTurn, .infinity)
                move.timingFunction = CAMediaTimingFunction(name: .linear)
                move.timeOffset = shown * SpinClock.secondsPerTurn
                line.add(move, forKey: "turn")
            }
            CATransaction.commit()
        }
    }
}
