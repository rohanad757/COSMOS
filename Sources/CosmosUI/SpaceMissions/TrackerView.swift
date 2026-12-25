import CosmosAstronomy
import CosmosCore
import CosmosMissions
import CosmosOrbits
import simd
import SwiftUI

struct TrackerView: View {
    let model: MissionsModel
    let tracker: TrackerModel
    let coordinator: AppCoordinator

    var body: some View {
        SpacePictureView(picture: tracker, engine: tracker.engine, stars: coordinator.stars?.stars ?? [], files: coordinator.environment,
                         label: "Earth with satellites in 3D", help: "Search for a satellite by name. Its details appear in the inspector.")
            .overlay(alignment: .topLeading) { controls }
            .overlay(alignment: .bottomLeading) { readout }
            .overlay { if tracker.satellites.isEmpty { empty } }
            .onAppear { tracker.options = coordinator.settings.skyOptions }
            .onChange(of: coordinator.settings.skyOptions) { tracker.options = $1 }
            .toolbar {
                Menu(model.group.title, systemImage: "line.3.horizontal.decrease.circle") { GroupChoices(model: model) }.help("Choose which satellites to show")
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { tracker.zoom(by: 1 / 1.6) }.help("Zoom out")
                Button("Zoom In", systemImage: "plus.magnifyingglass") { tracker.zoom(by: 1.6) }.help("Zoom in")
                Menu("Show", systemImage: "eye") {
                    TrackerPlaces(tracker: tracker, place: coordinator.location.place)
                    Divider()
                    Toggle("Turn With Earth", isOn: Binding { tracker.turnsWithEarth } set: { tracker.setTurnsWithEarth($0) })
                    OptionToggle(coordinator: coordinator, title: "Latitude and Longitude", option: .surfaceGrid)
                    OptionToggle(coordinator: coordinator, title: "Milky Way", option: .milkyWay)
                    OptionToggle(coordinator: coordinator, title: "Frame Rate", option: .frameRate)
                }
                .help("Choose what the view shows")
            }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 8) {
            if tracker.selection != nil {
                Picker("View", selection: Binding { tracker.viewpoint } set: { tracker.setViewpoint($0) }) {
                    ForEach(TrackerModel.Viewpoint.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .help("Look at Earth, follow the satellite, or look out from it")
            }
            if let problem = tracker.problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.callout) }
        }
        .padding(14)
        .environment(\.colorScheme, .dark)
    }

    private var empty: some View {
        NoDataView(title: "No Satellite Orbits", status: model.orbitStatus, coordinator: coordinator).environment(\.colorScheme, .dark).allowsHitTesting(!coordinator.settings.usesInternet)
    }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 3) {
            if tracker.options.contains(.frameRate) { Text(tracker.frameReport) }
            if !tracker.satellites.isEmpty {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\((tracker.satellites.count - tracker.swarm.hidden).formatted()) satellites. Gold: in sunlight. Blue: in Earth’s shadow. Points are not to scale.")
                        Text("Predicted positions, not live telemetry.")
                        if tracker.swarm.hidden > 0 {
                            Text("\(tracker.swarm.hidden.formatted()) more are not shown, because orbit data cannot tell where they are at \(tracker.clock.isLive ? "this" : "the chosen") time.").foregroundStyle(.orange)
                        }
                        let _ = context.date
                    }
                }
            }
            FreshnessLine(status: model.orbitStatus, source: "CelesTrak", staleAfter: 3 * 86_400)
        }
        .font(.callout)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(8)
        .background(.black.opacity(0.55), in: .rect(cornerRadius: 8)) // stays readable over bright ice and clouds
        .frame(maxWidth: 580, alignment: .leading)
        .padding(8)
        .environment(\.colorScheme, .dark) // space behind it is always dark
        .allowsHitTesting(false)
    }
}

struct TrackerPlaces: View {
    let tracker: TrackerModel
    let place: GeographicLocation?

    var body: some View {
        Button("Whole Earth and Distant Orbits") { tracker.showAll() }
        if let place { Button("Above Your Location") { tracker.look(at: place) } }
        Button("Follow the Space Station") { tracker.select(25_544); tracker.setViewpoint(.follow) }.disabled(tracker.swarm[25_544] == nil)
    }
}

struct GroupChoices: View {
    @Bindable var model: MissionsModel

    var body: some View {
        Picker("Satellites", selection: $model.group) { ForEach(SatelliteGroup.allCases) { Text($0.title).tag($0) } }.pickerStyle(.inline).labelsHidden()
    }
}

/// The selected satellite, at the moment that the view shows.
struct SatelliteDetails: View {
    let model: MissionsModel
    let tracker: TrackerModel
    let coordinator: AppCoordinator

    var body: some View {
        if let satellite = tracker.selected {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(satellite.title).font(.title2.weight(.semibold))
                    Text(satellite.orbitClass.rawValue).foregroundStyle(.secondary)
                }
                if let story = Self.stories[satellite.catalogueNumber] { Text(story) }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let date = tracker.clock.date(at: context.date)
                    VStack(alignment: .leading, spacing: 10) {
                        DetailRows(rows: Self.rows(satellite, tracker: tracker, place: coordinator.location.place, at: date))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(DataClassification.predictedTrajectory.label).foregroundStyle(Theme.accent)
                            Text("Calculated with SGP4 from orbit data of \(ClockText.utc(satellite.epoch)) UTC, \(MissionText.ago(satellite.epoch, now: context.date)). Not live telemetry.").foregroundStyle(.secondary)
                            Text("Expected error: \(MissionText.uncertainty(of: satellite, at: date).prefix(1).lowercased() + MissionText.uncertainty(of: satellite, at: date).dropFirst()).").foregroundStyle(.secondary)
                        }
                    }
                }
                nextPass(satellite)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text(model.group.title).font(.title2.weight(.semibold))
                Text(model.group.summary)
                Text("Click a satellite to see its orbit, height and speed. Double-click to follow it.").foregroundStyle(.secondary)
                if let skipped = model.skipped[model.group], skipped > 0 { Text("\(skipped.formatted()) entries could not be used.").foregroundStyle(.secondary) }
            }
        }
    }

    @ViewBuilder private func nextPass(_ satellite: MeanElements) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Next chance to see it").font(.headline)
            if coordinator.location.place == nil {
                Button("Set Location…") { coordinator.open(.settings) }
            } else if tracker.isSearchingPass {
                ProgressView().controlSize(.small)
            } else if let pass = tracker.nextPass, let visible = pass.visible {
                Text(PassText.time(visible.from.date, in: coordinator.location.timeZone))
                Text("\(PassText.way(pass)). Highest at \(Int(visible.highest.direction.altitude.rounded()))°.").foregroundStyle(.secondary)
                Button("All Passes") { model.passes.subject = .selection; model.page = .passes }
            } else {
                Text("Not visible from your location in the next 10 days.").foregroundStyle(.secondary)
            }
        }
    }

    static func rows(_ satellite: MeanElements, tracker: TrackerModel, place: GeographicLocation?, at date: Date) -> [ObjectInfo.Row] {
        var rows: [ObjectInfo.Row] = []
        if abs(date.timeIntervalSince(satellite.epoch)) < SatelliteSwarm.oldest, let state = try? tracker.swarm[satellite.catalogueNumber]?.state(at: date),
           let frame = try? tracker.engine.earthFrame(at: tracker.engine.time(at: date)) {
            let fixed = frame.fromTEME * state.position, ground = GroundPoint(below: fixed)
            let light = switch Sunlight(at: fixed, sun: frame.sun) {
            case .full: "In sunlight"
            case .partial: "Entering or leaving shadow"
            case .none: "In Earth’s shadow"
            }
            rows += [.init(label: "Height", value: MissionText.kilometres(ground.altitude)),
                     .init(label: "Speed", value: "\(simd_length(state.velocity).formatted(.number.precision(.fractionLength(2)))) km/s"),
                     .init(label: "Above", value: MissionText.coordinates(ground)),
                     .init(label: "Light", value: light)]
            if let place {
                let look = GroundStation(place).look(at: fixed)
                rows += [.init(label: "Distance from you", value: MissionText.kilometres(look.distance)),
                         .init(label: "In your sky", value: look.direction.altitude > 0 ? "\(PositionText.altitude(look.direction.altitude)) high, \(PositionText.azimuth(look.direction.azimuth))" : "Below the horizon")]
            }
        } else {
            rows.append(.init(label: "Position", value: "Unknown at this time"))
        }
        rows += [.init(label: "One orbit takes", value: PositionText.travelTime(satellite.period * 60)),
                 .init(label: "Tilt to equator", value: "\(satellite.inclination.formatted(.number.precision(.fractionLength(1))))°")]
        if let year = MissionText.launchYear(satellite.designator) { rows.append(.init(label: "Launched", value: year)) }
        rows += [.init(label: "Designator", value: satellite.designator.isEmpty ? "–" : satellite.designator), .init(label: "Catalogue number", value: String(satellite.catalogueNumber))]
        return rows
    }

    private static let stories = [
        25_544: "A laboratory the size of a football field. People have lived there without a break since November 2000.",
        48_274: "China’s space station. Its first piece was launched in April 2021.",
        20_580: "Has observed the universe from above the air since April 1990.",
    ]
}
