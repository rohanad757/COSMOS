import AppKit
import MetalKit
import os

/// A Metal view that draws only when something changes: continuously during movement, otherwise just often enough to
/// stay accurate. Subclasses say what to draw and handle input.
class OnDemandMetalView: MTKView, MTKViewDelegate {
    private var timer: Timer?
    private(set) var pictureCount = 0
    private var frames: (count: Int, since: Date, cpu: Double) = (0, .now, 0)
    private let gpu = GPUTime()
    /// Holds only frame rates and whether the window is visible, and only while the readout is on.
    private static let log = Logger(subsystem: "app.cosmos.explorer", category: "frames")

    init(label: String, help: String) {
        super.init(frame: .zero, device: nil)
        framebufferOnly = true
        preferredFramesPerSecond = 60
        isPaused = true
        enableSetNeedsDisplay = true
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel(label)
        setAccessibilityHelp(help)
    }

    @available(*, unavailable) required init(coder: NSCoder) { fatalError("not used") }

    // MARK: For subclasses

    func makeCommandBuffer() -> (any MTLCommandBuffer)? { nil }
    func render(at now: Date, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) throws {}
    var secondsUntilNextPicture: TimeInterval { 3_600 }
    var showsFrameRate: Bool { false }
    func show(frameReport: String) {}
    func renderingFailed(_ error: any Error) {}
    /// Take over the model. SwiftUI sometimes builds a view that it never shows and closes at once. Such a view must not cut off the one on screen,
    /// so this is called only when the view becomes part of a window, and `stop` lets go only of what is still this view's.
    func connect() {}

    // MARK: Drawing

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    /// Selecting something is harmless, so a click works even when another app is in front.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func start(on device: any MTLDevice) {
        self.device = device
        delegate = self
        if window != nil { connect() }
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, delegate != nil else { return }
        connect()
        needsDisplay = true
    }

    func stop() {
        timer?.invalidate()
        isPaused = true
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) { needsDisplay = true }

    func draw(in view: MTKView) {
        guard bounds.width > 0, let pass = currentRenderPassDescriptor, let drawable = currentDrawable, let commands = makeCommandBuffer() else { return }
        let started = Date.now
        do {
            try render(at: started, scale: drawableSize.width / bounds.width, into: pass, commands: commands)
            commands.present(drawable)
            commands.addCompletedHandler { [gpu] in gpu.add($0.gpuEndTime - $0.gpuStartTime) }
            commands.commit()
            pictureCount += 1
        } catch {
            renderingFailed(error)
        }
        report(since: started)
        schedule()
    }

    private func schedule() {
        timer?.invalidate()
        let wait = secondsUntilNextPicture
        let isContinuous = wait < 1 / 30
        if isPaused == isContinuous {
            enableSetNeedsDisplay = !isContinuous
            isPaused = !isContinuous
        }
        guard !isContinuous else { return }
        timer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsDisplay = true }
        }
    }

    private func report(since started: Date) {
        guard showsFrameRate else { return }
        frames.count += 1
        frames.cpu += Date.now.timeIntervalSince(started)
        let elapsed = Date.now.timeIntervalSince(frames.since)
        guard elapsed > 1 else { return }
        let report = String(format: "%.0f frames per second, CPU %.1f ms, GPU %.1f ms per frame", Double(frames.count) / elapsed,
                            frames.cpu / Double(frames.count) * 1_000, gpu.takeAverage() * 1_000)
        show(frameReport: report)
        // macOS may slow down a window that nobody can see, so a low rate means little without this.
        let isVisible = window?.occlusionState.contains(.visible) == true
        Self.log.info("\(report, privacy: .public), \(isVisible ? "visible" : "hidden", privacy: .public)")
        frames = (0, .now, 0)
    }

    func point(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    /// How much a scroll event zooms.
    func zoomFactor(_ event: NSEvent) -> Double {
        exp(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.006 : event.scrollingDeltaY * 0.08)
    }
}

/// Collects GPU times from Metal's completion thread.
private final class GPUTime: @unchecked Sendable {
    private let lock = NSLock()
    private var total = 0.0, count = 0

    func add(_ seconds: Double) { lock.withLock { total += seconds; count += 1 } }

    func takeAverage() -> Double {
        lock.withLock {
            defer { (total, count) = (0, 0) }
            return count == 0 ? 0 : total / Double(count)
        }
    }
}
