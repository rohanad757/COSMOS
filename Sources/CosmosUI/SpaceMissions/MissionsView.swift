import CosmosAstronomy
import CosmosCore
import CosmosMissions
import SwiftUI

/// Space Missions: a row of pages and the open one below it.
struct MissionsView: View {
    @Bindable var model: MissionsModel
    let coordinator: AppCoordinator

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                ViewThatFits(in: .horizontal) {
                    pages.pickerStyle(.segmented).fixedSize()
                    pages.pickerStyle(.menu).fixedSize()
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Theme.panel)
            switch model.page {
            case .satellites: TrackerView(model: model, tracker: model.tracker, coordinator: coordinator)
            case .passes: PassesView(model: model, passes: model.passes, coordinator: coordinator)
            case .deepSpace: DeepSpaceView(model: model, probes: model.probes, coordinator: coordinator)
            case .launches: LaunchesView(model: model, coordinator: coordinator)
            case .people: CrewView(model: model, coordinator: coordinator)
            }
        }
        // Runs only while this section is on screen, and starts again when any of these change.
        .task(id: [model.page, model.group, coordinator.settings.usesInternet] as [AnyHashable]) {
            await model.keepFresh(model.page, usesInternet: coordinator.settings.usesInternet)
        }
        .onAppear { model.tracker.place = coordinator.location.place }
        .onChange(of: coordinator.location.place) { model.tracker.place = $1 }
    }

    private var pages: some View {
        Picker("Page", selection: $model.page) { ForEach(MissionsModel.Page.allCases) { Text($0.rawValue).tag($0) } }.labelsHidden()
    }
}

/// Where data come from, how old they are and why they could not be renewed.
struct FreshnessLine: View {
    let status: DataStatus
    let source: String
    /// Older data are marked as out of date.
    let staleAfter: TimeInterval

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 2) {
                if let fetched = status.fetched {
                    let isStale = context.date.timeIntervalSince(fetched) > staleAfter
                    Label("\(source), downloaded \(MissionText.ago(fetched, now: context.date))\(isStale ? ": out of date" : "")", systemImage: isStale ? "clock.badge.exclamationmark" : "checkmark.circle")
                        .foregroundStyle(isStale ? .orange : .secondary)
                } else if status.isLoading {
                    HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Downloading from \(source)…") }.foregroundStyle(.secondary)
                } else {
                    Text("Nothing from \(source) yet").foregroundStyle(.secondary)
                }
                if let problem = status.problem { Label(problem, systemImage: "wifi.exclamationmark").foregroundStyle(.orange) }
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Shown where nothing has been downloaded yet.
struct NoDataView: View {
    let title: String
    let status: DataStatus
    let coordinator: AppCoordinator

    var body: some View {
        if status.isLoading { ProgressView("Downloading…") } else { unavailable }
    }

    private var unavailable: some View {
        ContentUnavailableView {
            Label(title, systemImage: "antenna.radiowaves.left.and.right.slash")
        } description: {
            Text(status.problem ?? "Nothing has been downloaded yet.")
        } actions: {
            if !coordinator.settings.usesInternet { Button("Allow Downloads") { coordinator.update { $0.usesInternet = true } } }
        }
    }
}

struct MissionsInspector: View {
    let model: MissionsModel
    let coordinator: AppCoordinator

    var body: some View {
        SourcesInspector(section: .spaceMissions) {
            Group {
                switch model.page {
                case .satellites: SatelliteDetails(model: model, tracker: model.tracker, coordinator: coordinator)
                case .deepSpace: ProbeDetails(model: model, probes: model.probes)
                case .passes:
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Passes are calculated on this Mac. Your location is not sent to anyone.")
                        Text("A satellite can be seen when the Sun lights it while your sky is dark. COSMOS counts it as visible from 10° above the horizon, with the Sun at least 6° below it.").foregroundStyle(.secondary)
                        Text("Clouds are not considered. Times shift when a satellite fires its engines, so look again shortly before a pass that is days away.").foregroundStyle(.secondary)
                    }
                case .launches:
                    Text("Launches are often moved at short notice. The time is as exact as the source states it.").foregroundStyle(.secondary)
                case .people:
                    Text("From the start of the current flight. The source does not say which station each person is on.").foregroundStyle(.secondary)
                }
            }
            .font(.callout)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
        }
    }
}

/// Every control that does not need a pointer, for the menu bar.
struct MissionsMenu: View {
    let coordinator: AppCoordinator

    var body: some View {
        if coordinator.section == .spaceMissions, let model = coordinator.missions {
            ForEach(MissionsModel.Page.allCases) { page in Button(page.rawValue) { model.page = page }.disabled(page == model.page) }
            if model.page == .satellites {
                Divider()
                Menu("Show Satellites") { GroupChoices(model: model) }
                TrackerPlaces(tracker: model.tracker, place: coordinator.location.place)
                Divider()
                ForEach(TrackerModel.Viewpoint.allCases) { view in
                    Button(view.rawValue) { model.tracker.setViewpoint(view) }.disabled(view == model.tracker.viewpoint || view != .globe && model.tracker.selection == nil)
                }
                Button("Zoom In") { model.tracker.zoom(by: 1.6) }.keyboardShortcut("+")
                Button("Zoom Out") { model.tracker.zoom(by: 1 / 1.6) }.keyboardShortcut("-")
                Divider()
                TimeMenuItems(model: model.tracker)
            } else if model.page == .deepSpace {
                Divider()
                Menu("Go To") { ProbeDestinations(probes: model.probes) }
                Button("Zoom In") { model.probes.zoom(by: 1.6) }.keyboardShortcut("+")
                Button("Zoom Out") { model.probes.zoom(by: 1 / 1.6) }.keyboardShortcut("-")
                Divider()
                TimeMenuItems(model: model.probes)
            }
        } else {
            Button("Open Space Missions") { coordinator.open(.spaceMissions) }
        }
    }
}

struct InternetPanel: View {
    let coordinator: AppCoordinator
    @State private var isDeleting = false
    @State private var message: String?

    var body: some View {
        Panel(title: "Internet") {
            Toggle("Download satellite orbits, launches and spacecraft paths", isOn: Binding { coordinator.settings.usesInternet } set: { value in coordinator.update { $0.usesInternet = value } })
            Toggle("Load sharper images of the sky while zooming in", isOn: Binding { coordinator.settings.loadsSurveyDetail } set: { value in coordinator.update { $0.loadsSurveyDetail = value } })
            Text("COSMOS contacts these services over HTTPS, and only while Space Missions or Live Universe is open. It sends no location and nothing about you. As with any website, they can see your internet address, and the data centre with the images also sees which part of the sky you look at.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(DataProvider.all.filter { $0.isInUse && $0.host != nil }) { provider in
                Text("\(provider.host ?? ""): \(provider.purpose.lowercasedFirst)").font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("Delete Downloaded Data…") { isDeleting = true }.disabled(coordinator.missions == nil)
                if let message { Text(message).font(.callout).foregroundStyle(.secondary) }
            }
            .confirmationDialog("Delete the downloaded orbits, launches, spacecraft paths and sky images?", isPresented: $isDeleting) {
                Button("Delete", role: .destructive) {
                    Task {
                        do { try await coordinator.missions?.deleteDownloads(); try await coordinator.skyMap?.surveyDetail?.deleteKept(); message = "Deleted." } catch { message = "Could not be deleted. \(error)" }
                    }
                }
            } message: { Text("COSMOS downloads them again when they are needed and the services allow it, which can take a few hours.") }
        }
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
