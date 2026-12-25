import CosmosCore
import CosmosRendering
import SwiftUI

struct LiveUniverseView: View {
    let model: SkyMapModel
    let coordinator: AppCoordinator
    @State private var query = ""

    var body: some View {
        SkyMapView(model: model, shaderSource: coordinator.environment.skyShaderSource, pictureFile: coordinator.environment.pictureFile)
            .overlay(alignment: .topLeading) { messages }
            .overlay(alignment: .bottomLeading) { ViewReadout(model: model, showsFrameRate: options.contains(.frameRate)) }
            .onAppear { model.options = options; model.place = coordinator.location.place }
            .onChange(of: options) { model.options = $1 }
            .onChange(of: coordinator.location.place) { model.place = $1 }
            .searchable(text: $query, placement: .toolbar, prompt: "Planet, star, constellation, galaxy or number")
            .searchSuggestions {
                ForEach(model.search(query).prefix(12), id: \.self) { object in
                    Text(model.name(of: object)).searchCompletion(model.name(of: object))
                }
            }
            .onSubmit(of: .search) { if let object = model.search(query).first { model.follow(object) } }
            .toolbar {
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { model.zoom(by: 1 / 1.6) }.help("Zoom out")
                Button("Zoom In", systemImage: "plus.magnifyingglass") { model.zoom(by: 1.6) }.help("Zoom in")
                Menu("Show", systemImage: "eye") { SkyOptionToggles(coordinator: coordinator) }
                    .help("Choose what the map shows")
            }
    }

    private var options: SkyOptions { coordinator.settings.skyOptions }

    private var messages: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 8) {
                if let problem = model.problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                if let caveat = model.caveat(at: model.clock.date(at: context.date)) { Text(caveat) }
                if coordinator.location.place == nil {
                    // macOS can take a while to answer, or refuse; say which.
                    if coordinator.location.preference == .current { Text(coordinator.location.statusText) }
                    Button(coordinator.location.preference == .current ? "Location Settings…" : "Set Location…") { coordinator.open(.settings) }
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: 360, alignment: .leading)
            .padding(14)
        }
        .environment(\.colorScheme, .dark) // the sky behind it is always dark
    }
}

struct SkyOptionToggles: View {
    let coordinator: AppCoordinator

    var body: some View {
        toggle("Ground", .ground)
        toggle("Compass Points", .cardinalPoints)
        toggle("Planet Names", .planetLabels)
        toggle("Star Names", .starNames)
        Divider()
        toggle("Galaxies, Nebulae and Clusters", .deepSky)
        toggle("Telescope Pictures", .telescopePictures)
        Divider()
        toggle("Constellation Lines", .constellationLines)
        toggle("Constellation Names", .constellationNames)
        toggle("Constellation Borders", .constellationBorders)
        Divider()
        toggle("Celestial Coordinates", .equatorialGrid)
        toggle("Altitude and Azimuth", .horizontalGrid)
        Divider()
        toggle("Frame Rate", .frameRate)
    }

    private func toggle(_ title: String, _ option: SkyOptions) -> some View { OptionToggle(coordinator: coordinator, title: title, option: option) }
}

/// Switches one saved option on or off.
struct OptionToggle: View {
    let coordinator: AppCoordinator
    let title: String
    let option: SkyOptions

    var body: some View {
        Toggle(title, isOn: Binding { coordinator.settings.skyOptions.contains(option) } set: { isOn in
            coordinator.update { if isOn { $0.skyOptions.insert(option) } else { $0.skyOptions.remove(option) } }
        })
    }
}

/// Every map control that does not need a pointer, for the menu bar.
struct SkyMenu: View {
    let coordinator: AppCoordinator

    var body: some View {
        if coordinator.section == .liveUniverse, let model = coordinator.skyMap {
            Button("Zoom In") { model.zoom(by: 1.6) }.keyboardShortcut("+")
            Button("Zoom Out") { model.zoom(by: 1 / 1.6) }.keyboardShortcut("-")
            Button("Centre and Follow Selection") { if let selection = model.selection { model.follow(selection) } }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(model.selection == nil)
            Divider()
            TimeMenuItems(model: model)
            Divider()
            Menu("Show") { SkyOptionToggles(coordinator: coordinator) }
        } else {
            Button("Open Live Universe") { coordinator.open(.liveUniverse) }
        }
    }
}

struct TimeMenuItems: View {
    let model: any TimeControlled

    var body: some View {
        Button(model.clock.isPaused ? "Run Time" : "Pause Time") { model.setRate(model.clock.isPaused ? 1 : 0) }
            .keyboardShortcut("p", modifiers: [.command, .shift])
        Button("Return to Now") { model.returnToNow() }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(model.clock.isLive)
        Menu("Speed") {
            ForEach(model.speeds, id: \.rate) { speed in Button(speed.title) { model.setRate(speed.rate) } }
            Divider()
            Button("Reverse") { model.setRate(-(model.clock.isPaused ? 1 : model.clock.rate)) }
        }
    }
}

/// Where the map looks and how wide the view is.
private struct ViewReadout: View {
    let model: SkyMapModel
    let showsFrameRate: Bool

    var body: some View {
        let camera = model.camera
        VStack(alignment: .leading, spacing: 2) {
            if showsFrameRate { Text(model.frameReport) }
            if !model.pictureCredits.isEmpty {
                Text("Telescope picture\(model.pictureCredits.count == 1 ? "" : "s"): \(model.pictureCredits.joined(separator: "; "))")
                    .font(.caption)
                    .frame(maxWidth: 520, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("""
                \(model.place == nil
                    ? "RA \(PositionText.rightAscension(camera.longitude)), Dec \(PositionText.declination(camera.latitude))"
                    : "Azimuth \(PositionText.azimuth((360 - camera.longitude).truncatingRemainder(dividingBy: 360))), altitude \(PositionText.altitude(camera.latitude))") \
                · \(PositionText.fieldOfView(camera.fieldOfView)) field of view
                """)
        }
        .font(.callout)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(14)
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
    }
}

/// Pause, speed, date and return to the present.
struct TimeControlBar: View {
    let model: any TimeControlled
    let timeZone: TimeZone
    @State private var showsDatePicker = false

    var body: some View {
        // Each change of the text makes SwiftUI lay out the window again, which costs more than drawing the sky.
        TimelineView(.periodic(from: .now, by: abs(model.clock.rate) > 1 ? 0.25 : 1)) { context in
            let date = model.clock.date(at: context.date)
            HStack(spacing: 14) {
                Button("Reverse", systemImage: "backward.fill") { model.setRate(-max(1, abs(model.clock.rate))) }
                    .foregroundStyle(model.clock.rate < 0 ? Theme.accent : .primary)
                    .help("Run time backwards")
                Button(model.clock.isPaused ? "Play" : "Pause", systemImage: model.clock.isPaused ? "play.fill" : "pause.fill") {
                    model.setRate(model.clock.isPaused ? 1 : 0)
                }
                .help(model.clock.isPaused ? "Run time forwards" : "Stop time")
                Button("Forward", systemImage: "forward.fill") { model.setRate(max(1, abs(model.clock.rate))) }
                    .help("Run time forwards")
                Menu(speedTitle) {
                    ForEach(model.speeds, id: \.rate) { speed in
                        Button(speed.title) { model.setRate(model.clock.rate < 0 ? -speed.rate : speed.rate) }
                    }
                }
                .fixedSize()
                Divider().frame(height: 16)
                Button(ClockText.local(date, in: timeZone)) { showsDatePicker = true }
                    .help("Choose a date and time")
                    .popover(isPresented: $showsDatePicker, arrowEdge: .top) { datePicker(date) }
                Text("UTC \(ClockText.utc(date))").foregroundStyle(.secondary)
                Text("JD \(ClockText.julianDate(date))").foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(model.clock.isLive ? "Now" : "Simulated time").foregroundStyle(model.clock.isLive ? .green : .orange)
                Button("Return to Now") { model.returnToNow() }.disabled(model.clock.isLive)
            }
            .labelStyle(.iconOnly)
            .monospacedDigit()
            .font(.callout)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .buttonStyle(.borderless)
        .background(Theme.panel)
    }

    private var speedTitle: String {
        if model.clock.isPaused { return "Paused" }
        let title = model.speeds.first { $0.rate == abs(model.clock.rate) }?.title ?? "Speed"
        return model.clock.rate < 0 ? "\(title), Reversed" : title
    }

    private func datePicker(_ date: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker("Date and time", selection: Binding { date } set: { model.setDate($0) }, in: SimulationClock.range)
                .datePickerStyle(.stepperField)
                .labelsHidden()
                .environment(\.timeZone, timeZone)
            Text("From 1850 to 2149, the years covered by the planetary data.").font(.callout).foregroundStyle(.secondary)
        }
        .padding(16)
    }
}

/// Details of the selected object, then the data sources.
struct SkyInspector: View {
    let model: SkyMapModel
    let pictureFile: (String) throws -> URL

    var body: some View {
        SourcesInspector(section: .liveUniverse) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 12) {
                    if let selection = model.selection {
                        switch Result(catching: { try model.info(on: selection, at: model.clock.date(at: context.date)) }) {
                        case .success(let info): details(info, of: selection)
                        case .failure(let error): Text("Details could not be calculated. \(String(describing: error))")
                        }
                    } else {
                        Text("Click an object to see its details, or use the search field.")
                        Text("The map draws \(model.catalogue.stars.count.formatted()) stars. The catalogue is complete only for the brighter ones, so close views look emptier than the real sky.")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
                .padding(.vertical, 4)
            }
        }
    }

    @ViewBuilder private func details(_ info: ObjectInfo, of selection: SkyObject) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(info.name).font(.title2.weight(.semibold))
            Text(info.kind).foregroundStyle(.secondary)
        }
        Text(info.visibility).fixedSize(horizontal: false, vertical: true)
        if let warning = info.warning { Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
        Button(model.isFollowing ? "Stop Following" : "Centre and Follow") {
            if model.isFollowing { model.stopFollowing() } else { model.follow(selection) }
        }
        if let picture = model.picture(of: selection) { PictureDetails(picture: picture, file: try? pictureFile(picture.id)) }
        DetailRows(rows: info.rows)
        VStack(alignment: .leading, spacing: 2) {
            Text(info.classification.label).foregroundStyle(Theme.accent)
            Text("\(info.source). Weather and light pollution are not considered. Right ascension and declination are for the equator of date unless marked J2000.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Labels and values, one pair per line.
struct DetailRows: View {
    let rows: [ObjectInfo.Row]

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 6) {
            ForEach(rows) { row in
                GridRow {
                    Text(row.label).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Text(row.value).monospacedDigit().textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
