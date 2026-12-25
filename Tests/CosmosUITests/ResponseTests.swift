import AppKit
import CosmosCore
@testable import CosmosUI
import SwiftUI
import Testing

/// A picture must follow its controls at once, whichever section was open before.
@MainActor @Suite struct ResponseTests {
    enum Picture: CaseIterable { case cosmicJourney, liveUniverse, satellites, deepSpace }

    /// While the Mac is locked or its display sleeps, macOS stops the clock that drives continuous drawing, so a flight cannot run.
    private nonisolated static var screenIsInUse: Bool {
        CGDisplayIsAsleep(CGMainDisplayID()) == 0 && (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool != true
    }

    @Test(.enabled(if: screenIsInUse, "needs an unlocked Mac with its display on"), arguments: Picture.allCases)
    func picturesFollowTheirControls(picture: Picture) async throws {
        let section: AppSection = switch picture {
        case .cosmicJourney: .cosmicJourney
        case .liveUniverse: .liveUniverse
        case .satellites, .deepSpace: .spaceMissions
        }
        let coordinator = AppCoordinator(environment: try RealFiles.environment())
        await coordinator.start()
        let controller = NSHostingController(rootView: RootView(coordinator: coordinator))
        controller.sceneBridgingOptions = .all
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .resizable, .closable, .fullSizeContentView]
        window.setFrame(CGRect(x: -20_000, y: -20_000, width: 1_180, height: 760), display: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        func settle(_ rounds: Int) async throws {
            for _ in 0..<rounds {
                window.layoutIfNeeded()
                window.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(20))
            }
        }
        func views(in view: NSView) -> [OnDemandMetalView] { (view as? OnDemandMetalView).map { [$0] } ?? view.subviews.flatMap(views) }

        let solarSystem = try #require(coordinator.solarSystem), sky = try #require(coordinator.skyMap), missions = try #require(coordinator.missions)
        // With time standing still, nothing is drawn unless something asks for it.
        solarSystem.setRate(0)
        sky.setRate(0)
        missions.tracker.setRate(0)
        missions.probes.setRate(0)
        for before in AppSection.allCases where before != section {
            missions.page = .satellites
            coordinator.open(before)
            try await settle(4)
            coordinator.open(section)
            try await settle(4)
            if picture == .deepSpace { missions.page = .deepSpace }
            try await settle(12)
            let shown = views(in: try #require(window.contentView))
            try #require(shown.count == 1, "after \(before)")
            // Large files that arrive late also ask for pictures, so wait for quiet.
            var count = -1
            for _ in 0..<100 where count != shown[0].pictureCount { count = shown[0].pictureCount; try await settle(6) }
            #expect(count > 0 && count == shown[0].pictureCount, "never quiet after \(before)")
            switch picture {
            case .cosmicJourney: solarSystem.turn(x: 40, y: 10)
            case .liveUniverse: sky.drag(from: CGPoint(x: 300, y: 300), to: CGPoint(x: 340, y: 310), in: shown[0].bounds.size)
            case .satellites: missions.tracker.turn(x: 40, y: 10)
            case .deepSpace: missions.probes.turn(x: 40, y: 10)
            }
            try await settle(6)
            #expect(shown[0].pictureCount > count, "\(picture) does not follow its controls after \(before)")
            guard picture == .cosmicJourney else { continue }
            solarSystem.board()
            try await settle(4)
            #expect(solarSystem.ship != nil && window.firstResponder === shown[0], "the ship has no keyboard after \(before)")
            solarSystem.launch(to: .body(.saturn))
            count = shown[0].pictureCount
            try await settle(6)
            #expect(solarSystem.ship?.journey != nil && shown[0].pictureCount > count + 2, "the flight does not run after \(before)")
            solarSystem.leaveShip()
            solarSystem.setRate(0)
        }
    }
}
