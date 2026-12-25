import AppKit
import CosmosRendering
import CosmosScience
@testable import CosmosUI
import SwiftUI
import Testing

private let shader = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources/Shaders/Science.metal")

@MainActor @Suite struct CosmicScienceTests {
    /// Lays a view out off screen at the narrowest page width. The Metal picture itself stays empty here.
    private func layOut(_ view: some View, name: String, width: Double = 580) throws -> CGSize {
        let host = NSHostingView(rootView: view.padding(16).frame(width: width).background(Theme.background).environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [], backing: .buffered, defer: true)
        window.appearance = host.appearance
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        if let snapshots = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] {
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: snapshots).appending(path: "science-\(name).png"))
        }
        return host.fittingSize
    }

    @Test(arguments: [ScienceTopic.blackHoles, .gravitationalLensing, .neutronStars, .pulsars])
    func pagesHaveAllPartsAndFit(topic: ScienceTopic) throws {
        let content = try #require(topic.content)
        #expect(content.explanation.count >= 4 && content.observations.count >= 4 && content.measurements.count >= 8 && content.references.count >= 8)
        #expect(content.references.allSatisfy { $0.link.scheme == "https" })
        #expect(Set(content.measurements.map(\.name)).count == content.measurements.count)
        // Every measured value names its paper.
        #expect(content.measurements.allSatisfy { $0.kind == .calculated || !$0.references.isEmpty })
        #expect(content.observations.allSatisfy { !$0.references.isEmpty })
        let size = try layOut(TopicText(content: content), name: "\(topic.rawValue)-text")
        #expect(size.width <= 580 && size.height > 1_000)
    }

    /// Every picture is there in its stated shape, with all that its licence asks for, and is shown in the page.
    @Test(arguments: [ScienceTopic.blackHoles, .gravitationalLensing])
    func picturesAreShownWithTheirCredit(topic: ScienceTopic) async throws {
        let folder = shader.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Science")
        let notice = try String(contentsOf: folder.appending(path: "SOURCE.md"), encoding: .utf8)
        let pictures = try #require(topic.content).pictures
        #expect(!pictures.isEmpty)
        for picture in pictures {
            let image = try #require(NSImage(contentsOf: folder.appending(path: "\(picture.id).jpg"))?.representations.first)
            #expect(abs(Double(image.pixelsWide) / Double(image.pixelsHigh) / picture.shape - 1) < 0.002)
            #expect(notice.contains(picture.credit) && notice.contains(picture.page.absoluteString))
        }
        let host = NSHostingView(rootView: SciencePictures(pictures: pictures) { folder.appending(path: "\($0).jpg") }
            .padding(16).frame(width: 580).background(.black).environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        host.frame = CGRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [], backing: .buffered, defer: true)
        window.contentView = host
        // Read in the background: wait until colours show up in the middle of the first picture.
        var colours = 0
        for _ in 0..<40 where colours <= 20 {
            try await Task.sleep(for: .milliseconds(50))
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            colours = Set((0..<200).compactMap { bitmap.colorAt(x: 480 + $0, y: 300)?.redComponent }).count
            if colours > 20, let snapshots = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] {
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: snapshots).appending(path: "science-\(topic.rawValue)-pictures.png"))
            }
        }
        #expect(colours > 20 && host.fittingSize.width <= 580)
    }

    @Test func experimentsFit() throws {
        let source: () throws -> String = { try ["Science", "ScienceStars"].map { try String(contentsOf: shader.deletingLastPathComponent().appending(path: "\($0).metal"), encoding: .utf8) }.joined() }
        #expect(try layOut(BlackHoleExperiment(stars: nil, shaderSource: source), name: "hole-controls").width <= 580)
        #expect(try layOut(LensExperiment(shaderSource: source), name: "lens-controls").width <= 580)
        #expect(try layOut(NeutronStarExperiment(shaderSource: source), name: "neutron-controls").width <= 580)
        #expect(try layOut(PulsarExperiment(shaderSource: source), name: "pulsar-controls").width <= 580)
    }

    @Test func onlyWrittenTopicsAreOffered() {
        #expect(ScienceTopic.allCases.filter { $0.content != nil } == [.blackHoles, .gravitationalLensing, .neutronStars, .pulsars])
        #expect(ScienceTopic.allCases.count == 10)
    }

    private func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    private func arrow(_ key: Int) throws -> NSEvent {
        let text = String(UnicodeScalar(key)!)
        return try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: 0))
    }

    /// The same events that macOS sends for the mouse and the keyboard. Window coordinates grow upwards.
    @Test func draggingAndArrowKeysMoveTheSimulations() throws {
        let hole = BlackHoleMetalView(scene: BlackHoleScene(greatestFlux: 1)) { _ in }
        var turned = hole.scene
        hole.changed = { turned = $0 }
        hole.frame = CGRect(x: 0, y: 0, width: 800, height: 450)
        hole.mouseDown(with: try mouse(.leftMouseDown, 400, 200))
        hole.mouseDragged(with: try mouse(.leftMouseDragged, 300, 150))
        hole.mouseUp(with: try mouse(.leftMouseUp, 300, 150))
        #expect(abs(turned.longitude - 50) < 1e-9 && abs(turned.latitude - 25) < 1e-9 && turned == hole.scene)
        hole.keyDown(with: try arrow(NSRightArrowFunctionKey))
        #expect(abs(turned.longitude - 54) < 1e-9)

        let lens = LensMetalView(scene: LensScene()) { _ in }
        var moved = lens.scene
        lens.changed = { moved = $0 }
        lens.frame = CGRect(x: 0, y: 0, width: 800, height: 450)
        // An Einstein radius right of the middle and half of one above it.
        let radius = 450 / lens.scene.height
        lens.mouseDown(with: try mouse(.leftMouseDown, 400 + radius, 225 + radius / 2))
        #expect(abs(moved.source.x - 1) < 1e-9 && abs(moved.source.y - 0.5) < 1e-9)
        lens.mouseDragged(with: try mouse(.leftMouseDragged, 5_000, 225))
        #expect(moved.source.x < 4.2 && abs(moved.source.y) < 1e-9) // stays in the picture
    }

    @Test func draggingAndArrowKeysTurnTheStars() throws {
        let view = SpinMetalView(scene: PulsarScene(), label: "Test") { _ in }
        var moved = view.scene
        view.changed = { moved = $0 }
        view.frame = CGRect(x: 0, y: 0, width: 800, height: 450)
        view.mouseDown(with: try mouse(.leftMouseDown, 400, 200))
        view.mouseDragged(with: try mouse(.leftMouseDragged, 490, 250))
        #expect(abs(moved.beam.spin.view - 65) < 1e-9 && abs(moved.clock.turn(at: .now) - 0.1) < 1e-9 && moved == view.scene)
        view.keyDown(with: try arrow(NSDownArrowFunctionKey))
        #expect(abs(moved.beam.spin.view - 63) < 1e-9)
        // Stands still until it is started, and saves power while it is out of sight.
        #expect(view.secondsUntilNextPicture > 60)
        view.scene.clock.run(true, at: .now)
        #expect(view.secondsUntilNextPicture < 1)
    }

    /// Core Animation starts the marker where the star is at that moment.
    @Test func markerFollowsTheClock() throws {
        let marker = TurnMarker.MarkerView()
        marker.frame = CGRect(x: 0, y: 0, width: 401.5, height: 80)
        marker.clock = SpinClock(offset: 0.25)
        marker.layout()
        #expect(abs(marker.line.position.x - 200) < 1e-6 && marker.line.animationKeys() == nil)
        marker.clock = SpinClock(offset: 0, started: .now.addingTimeInterval(-1))
        let move = try #require(marker.line.animation(forKey: "turn") as? CABasicAnimation)
        #expect(abs(move.timeOffset - 2) < 0.05 && move.duration == SpinClock.secondsPerTurn && move.repeatCount == .infinity)
    }

    @Test func pulsesInWords() {
        func text(_ tilt: Double, _ view: Double, _ radius: Double) -> String { PulsarExperiment.pulses(PulsarBeam(spin: SpinGeometry(tilt: tilt, view: view), radius: radius)) }
        #expect(text(45, 50, 10).hasPrefix("One pulse") && text(85, 88, 10).hasPrefix("Two pulses"))
        #expect(text(8, 6, 20).hasPrefix("A beam always") && text(30, 80, 10).hasPrefix("No pulses"))
    }

    @Test func numbersForRealNeutronStars() {
        for known in KnownNeutronStar.measured { for row in NeutronStarExperiment.rows(known.star) { print("ROW \(known.name) \(row.label): \(row.value)") } }
        for known in KnownPulsar.all { for row in PulsarExperiment.rows(known) { print("ROW \(known.name) \(row.label): \(row.value)") } }
        #expect(PulsarExperiment.rows(.crab)[4].value == "about 1,300 years" && PulsarExperiment.rows(.fastest)[4].value == "not known")
        #expect(NeutronStarExperiment.rows(KnownNeutronStar.j0740.star)[0].value.hasPrefix("93%"))
    }

    @Test func numbersForARealBlackHole() {
        let rows = BlackHoleExperiment.rows(.cygnusX1, distance: 20)
        for row in rows { print("ROW \(row.label): \(row.value)") }
        for row in BlackHoleExperiment.rows(.m87, distance: 20) { print("ROW M87 \(row.label): \(row.value)") }
        #expect(rows[1].value == "63 km" && rows[4].value.contains("thousandths"))
        #expect(BlackHoleExperiment.rows(.m87, distance: 20)[5].value == "far too weak to feel")
    }

    @Test func lensText() async {
        #expect(LensExperiment.text(magnification: 1) == "As much as without the lens")
        #expect(LensExperiment.text(magnification: 3.42).hasPrefix("About 3.4 times"))
    }
}
