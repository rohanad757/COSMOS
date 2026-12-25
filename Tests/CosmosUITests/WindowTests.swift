import AppKit
import CosmosCore
@testable import CosmosUI
import SwiftUI
import Testing

/// The whole window with its real toolbar. A toolbar that gets the same item twice ends the app, and that depends on the order of the sections.
@MainActor @Suite struct WindowTests {
    @Test func everySectionCanFollowEveryOther() async throws {
        let coordinator = AppCoordinator(environment: try RealFiles.environment())
        await coordinator.start()
        let controller = NSHostingController(rootView: RootView(coordinator: coordinator))
        controller.sceneBridgingOptions = .all
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .resizable, .closable, .fullSizeContentView]
        window.setFrame(CGRect(x: -20_000, y: -20_000, width: 1_180, height: 760), display: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        func settle() async throws {
            for _ in 0..<3 {
                window.layoutIfNeeded()
                window.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(15))
            }
        }
        try await settle()
        var searchFields = 0
        // Visits a, b, a, c, … b, c, b, … so that each section follows each other one exactly once.
        let all = AppSection.allCases, order = all.indices.flatMap { a in all.indices.dropFirst(a + 1).flatMap { [all[a], all[$0]] } }
        for section in order {
            coordinator.open(section)
            try await settle()
            if window.toolbar?.items.contains(where: { $0 is NSSearchToolbarItem }) == true { searchFields += 1 }
        }
        let missions = try #require(coordinator.missions)
        for page in MissionsModel.Page.allCases { for section in [AppSection.liveUniverse] {
            coordinator.open(.spaceMissions)
            missions.page = .satellites
            try await settle()
            missions.page = page
            try await settle()
            coordinator.open(section)
            try await settle()
        } }
        #expect(searchFields > 0) // otherwise this test would not test the toolbar at all
    }
}
