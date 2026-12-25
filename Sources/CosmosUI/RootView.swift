import CosmosCore
import SwiftUI

public struct RootView: View {
    private let coordinator: AppCoordinator
    @State private var showsSources = true

    public init(coordinator: AppCoordinator) { self.coordinator = coordinator }

    public var body: some View {
        NavigationSplitView {
            List(AppSection.allCases, selection: selection) { section in
                Label(section.title, systemImage: section.symbolName)
                    .badge(section.isAvailable ? nil : Text("Planned"))
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) { noticeBar }
                .safeAreaInset(edge: .bottom, spacing: 0) { timeBar }
                .background(Theme.background)
                .inspector(isPresented: inspectorShown) {
                    inspector
                        .inspectorColumnWidth(min: 220, ideal: 260, max: 340)
                }
                .toolbar {
                    Button("Data Sources", systemImage: "sidebar.trailing") { showsSources.toggle() }
                        .disabled(!hasSources)
                        .help("Show or hide details and data sources")
                }
        }
        .navigationTitle(coordinator.section.title)
        .frame(minWidth: 820, minHeight: 520)
        .tint(Theme.accent)
        .preferredColorScheme(coordinator.settings.appearance.colorScheme)
        .task { await coordinator.start() }
    }

    private var selection: Binding<AppSection?> {
        Binding { coordinator.section } set: { if let section = $0 { coordinator.open(section) } }
    }

    private var hasSources: Bool { !DataProvider.providers(for: coordinator.section).isEmpty }

    private var inspectorShown: Binding<Bool> {
        Binding { showsSources && hasSources } set: { if hasSources { showsSources = $0 } }
    }

    @ViewBuilder private var inspector: some View {
        if coordinator.section == .liveUniverse, let model = coordinator.skyMap {
            SkyInspector(model: model, pictureFile: coordinator.environment.pictureFile)
        } else if coordinator.section == .cosmicJourney, let model = coordinator.solarSystem {
            SolarSystemInspector(model: model)
        } else {
            SourcesInspector(section: coordinator.section)
        }
    }

    @ViewBuilder private var timeBar: some View {
        if coordinator.section == .liveUniverse, let model = coordinator.skyMap {
            TimeControlBar(model: model, timeZone: coordinator.location.timeZone)
        } else if coordinator.section == .cosmicJourney, let model = coordinator.solarSystem {
            TimeControlBar(model: model, timeZone: coordinator.location.timeZone)
        } else {
            ClockBar(timeZone: coordinator.location.timeZone)
        }
    }

    @ViewBuilder private var detail: some View {
        if !coordinator.isReady {
            ProgressView()
        } else if let phase = coordinator.section.plannedPhase {
            PlannedSectionView(section: coordinator.section, phase: phase)
        } else if coordinator.section == .settings {
            SettingsView(coordinator: coordinator)
        } else if coordinator.section == .liveUniverse {
            if let model = coordinator.skyMap {
                LiveUniverseView(model: model, coordinator: coordinator)
            } else {
                ContentUnavailableView("The Sky Map Is Unavailable", systemImage: "exclamationmark.triangle",
                                       description: Text("The planet or star data could not be opened."))
            }
        } else if coordinator.section == .cosmicJourney {
            if let model = coordinator.solarSystem {
                SolarSystemView(model: model, coordinator: coordinator)
            } else {
                ContentUnavailableView("The 3D View Is Unavailable", systemImage: "exclamationmark.triangle",
                                       description: Text("The planet or star data could not be opened."))
            }
        } else if coordinator.section == .cosmicScience {
            CosmicScienceView(coordinator: coordinator)
        } else {
            OverviewView(coordinator: coordinator)
        }
    }

    @ViewBuilder private var noticeBar: some View {
        if let notice = coordinator.notice {
            HStack {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                Spacer()
                Button("Dismiss") { coordinator.dismissNotice() }
            }
            .padding(12)
            .background(.orange.opacity(0.2))
        }
    }
}

public struct NavigationCommands: Commands {
    private let coordinator: AppCoordinator

    public init(coordinator: AppCoordinator) { self.coordinator = coordinator }

    public var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { coordinator.open(.settings) }.keyboardShortcut(",")
        }
        CommandMenu("Sky") { SkyMenu(coordinator: coordinator) }
        CommandMenu("Solar System") { SolarSystemMenu(coordinator: coordinator) }
        CommandMenu("Go") {
            ForEach(Array(AppSection.allCases.dropLast().enumerated()), id: \.element) { index, section in
                Button(section.title) { coordinator.open(section) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
            }
        }
    }
}
