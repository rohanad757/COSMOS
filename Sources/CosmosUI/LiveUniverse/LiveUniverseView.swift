import CosmosCore
import CosmosRendering
import SwiftUI

/// The sky fills the window. Controls float over it and can be hidden.
struct LiveUniverseView: View {
    let model: SkyMapModel
    let coordinator: AppCoordinator
    @State private var planner = SkyPlanner()
    @State private var showsControls = true

    var body: some View {
        SkyMapView(model: model, files: coordinator.environment)
            .ignoresSafeArea(edges: .top)
            .overlay { if showsControls { SkyControls(model: model, coordinator: coordinator, planner: planner) } }
            .overlay(alignment: .bottomTrailing) { if !showsControls { showButton } }
            .animation(.easeInOut(duration: 0.2), value: showsControls)
            .onAppear {
                model.options = options
                model.landscape = coordinator.settings.landscape
                model.darkness = coordinator.settings.skyDarkness
                model.timeZone = coordinator.location.timeZone
                model.place = coordinator.location.place
            }
            .task(id: coordinator.settings.loadsSurveyDetail) { await model.allowSurveyDetail(coordinator.settings.loadsSurveyDetail) }
            .task {
                // Space Missions may have saved newer orbits since the last visit.
                await model.satellites.load()
                model.requestDraw()
            }
            .onChange(of: options) { model.options = $1 }
            .onChange(of: coordinator.settings.landscape) { model.landscape = $1 }
            .onChange(of: coordinator.settings.skyDarkness) { model.darkness = $1 }
            .onChange(of: coordinator.location.place) { model.place = $1 }
            .onChange(of: coordinator.location.timeZone) { model.timeZone = $1 }
            .task(id: PlanKey(place: coordinator.location.place, selection: model.selection)) {
                // Follows the shown time from night to night. Does nothing while the night stays the same.
                while !Task.isCancelled {
                    planner.update(model, zone: coordinator.location.timeZone, at: model.clock.date(at: .now))
                    try? await Task.sleep(for: .milliseconds(400))
                }
            }
            .toolbarBackground(.hidden, for: .windowToolbar)
            .toolbar {
                Button(showsControls ? "Hide Controls" : "Show Controls", systemImage: showsControls ? "rectangle.dashed" : "rectangle.inset.filled") { showsControls.toggle() }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                    .help(showsControls ? "Show only the sky" : "Show the controls again")
            }
    }

    private struct PlanKey: Equatable { let place: GeographicLocation?, selection: SkyObject? }

    private var options: SkyOptions { coordinator.settings.skyOptions }

    private var showButton: some View {
        Button("Show Controls", systemImage: "rectangle.inset.filled") { showsControls = true }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .padding(10)
            .skyGlass(cornerRadius: 12)
            .opacity(0.6)
            .padding(14)
            .environment(\.colorScheme, .dark)
    }
}

/// Everything that floats over the sky.
struct SkyControls: View {
    let model: SkyMapModel
    let coordinator: AppCoordinator
    let planner: SkyPlanner

    var body: some View {
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    SkyConditionsPanel(model: model, planner: planner, coordinator: coordinator)
                    if options.contains(.satellites), coordinator.location.place != nil { SatellitePanel(model: model, planner: planner, coordinator: coordinator) }
                    messages
                }
                Spacer(minLength: 0)
                if let selection = model.selection {
                    SkyObjectCard(model: model, planner: planner, object: selection, zone: coordinator.location.timeZone)
                        .id(selection) // measures its height anew
                        .transition(.opacity)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            credits
            VStack(spacing: 10) {
                SkyDock(model: model, coordinator: coordinator)
                SkyTimeStrip(model: model, planner: planner, zone: coordinator.location.timeZone)
            }
        }
        .padding(14)
        .animation(.easeOut(duration: 0.22), value: model.selection)
        .environment(\.colorScheme, .dark) // the sky behind is dark or a deep blue
    }

    private var options: SkyOptions { coordinator.settings.skyOptions }

    @ViewBuilder private var messages: some View {
        if let problem = model.problem {
            Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout).padding(12).frame(maxWidth: 320, alignment: .leading).skyGlass()
        }
        if coordinator.location.place == nil {
            VStack(alignment: .leading, spacing: 8) {
                Text("The whole sky, as seen from Earth’s centre. Set a location for daylight, a horizon and rising times.")
                // macOS can take a while to answer, or refuse; say which.
                if coordinator.location.preference == .current { Text(coordinator.location.statusText).foregroundStyle(.secondary) }
                Button(coordinator.location.preference == .current ? "Location Settings…" : "Set Location…") { coordinator.open(.settings) }
            }
            .font(.callout).fixedSize(horizontal: false, vertical: true).padding(14).frame(width: 290, alignment: .leading).skyGlass()
        }
        if options.contains(.frameRate) { Text(model.frameReport).font(.caption).monospacedDigit().foregroundStyle(.secondary).padding(.horizontal, 6) }
    }

    @ViewBuilder private var credits: some View {
        if model.showsSurvey {
            Text([SkySurvey.credit, model.surveyProblem].compactMap { $0 }.joined(separator: ". "))
                .font(.caption)
                .foregroundStyle(.white.opacity(0.75))
                .shadow(color: .black, radius: 3)
                .lineLimit(3)
                .frame(maxWidth: 620)
                .allowsHitTesting(false)
        }
    }
}

/// A search result with what it is and whether it is up.
struct SkySearchResult: View {
    let model: SkyMapModel
    let object: SkyObject

    var body: some View {
        HStack {
            Image(systemName: object.symbol).frame(width: 18).foregroundStyle(Theme.accent)
            Text(model.name(of: object))
            Text(kind).foregroundStyle(.secondary)
            Spacer()
            if let altitude = model.altitude(of: object) { Text(altitude > 0 ? "Up now" : "Below horizon").font(.caption).foregroundStyle(altitude > 0 ? .green : .secondary) }
        }
    }

    private var kind: String {
        switch object {
        case .body(let body): body == .sun ? "Star" : body == .moon ? "Moon" : body.kind
        case .star, .deepStar: "Star"
        case .satellite(let number): model.satellites[number]?.elements.kind ?? "Satellite"
        case .constellation: "Constellation"
        case .deepSky(let index): model.deepSky?.objects[index].kind.title ?? ""
        }
    }
}

extension SkyObject {
    var symbol: String {
        switch self {
        case .body(.sun): "sun.max.fill"
        case .body(.moon): "moon.fill"
        case .body: "circle.fill"
        case .star, .deepStar: "star.fill"
        case .satellite: "antenna.radiowaves.left.and.right"
        case .constellation: "point.3.connected.trianglepath.dotted"
        case .deepSky: "hurricane"
        }
    }
}
