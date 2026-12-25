import CosmosUI
import SwiftUI

@main
struct CosmosApp: App {
    @State private var coordinator = AppCoordinator(environment: .live())

    var body: some Scene {
        Window("COSMOS", id: "main") {
            RootView(coordinator: coordinator)
        }
        .defaultSize(width: 1_180, height: 760)
        .commands { NavigationCommands(coordinator: coordinator) }
    }
}
