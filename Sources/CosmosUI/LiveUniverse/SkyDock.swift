import CosmosAstronomy
import CosmosCore
import SwiftUI

/// The most used switches as a row of symbols.
struct SkyDock: View {
    let model: SkyMapModel
    let coordinator: AppCoordinator

    var body: some View {
        HStack(spacing: 2) {
            toggle("Constellation Lines", "point.3.connected.trianglepath.dotted", .constellationLines)
            toggle("Constellation Names", "textformat", .constellationNames)
            toggle("Constellation Drawings", "scribble.variable", .artwork)
            line
            toggle("Galaxies, Nebulae and Clusters", "hurricane", .deepSky)
            toggle("Milky Way", "sparkles", .milkyWay)
            toggle("Space Stations and Satellites", "antenna.radiowaves.left.and.right", .satellites)
            toggle("Celestial Coordinates", "globe", .equatorialGrid)
            toggle("Altitude and Azimuth", "scope", .horizontalGrid)
            line
            toggle("Daylight and Twilight", "sun.horizon.fill", .atmosphere)
            toggle("Landscape", "mountain.2.fill", .ground)
            toggle("Red Night Light", "eye.fill", .redLight, tint: .red)
            line
            Button { model.glide(by: 1 / 1.6) } label: { symbol("minus.magnifyingglass") }.help("Zoom out").accessibilityLabel("Zoom Out")
            Button { model.glide(by: 1.6) } label: { symbol("plus.magnifyingglass") }.help("Zoom in").accessibilityLabel("Zoom In")
            MusicButton(coordinator: coordinator) { highlighted("music.note", $0) }
            Menu {
                SkyOptionToggles(coordinator: coordinator)
                Divider()
                Picker("Landscape", selection: coordinator.setting(\.landscape)) { ForEach(Landscape.allCases, id: \.self) { Text($0.title) } }
                Picker("Artificial Light", selection: coordinator.setting(\.skyDarkness)) { ForEach(SkyDarkness.allCases, id: \.self) { Text($0.title) } }
            } label: { symbol("slider.horizontal.3") }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Everything the map can show")
            .accessibilityLabel("More Options")
        }
        .buttonStyle(.plain)
        .padding(5)
        .skyGlass(cornerRadius: 22)
    }

    private var line: some View { Divider().frame(height: 18).padding(.horizontal, 5) }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.system(size: 14, weight: .medium)).frame(width: 32, height: 32).contentShape(.rect)
    }

    private func highlighted(_ name: String, _ isOn: Bool, tint: Color = Theme.accent) -> some View {
        symbol(name).foregroundStyle(.white.opacity(isOn ? 1 : 0.6)).background(isOn ? tint.opacity(0.5) : .clear, in: .rect(cornerRadius: 9))
    }

    private func toggle(_ title: String, _ name: String, _ option: SkyOptions, tint: Color = Theme.accent) -> some View {
        let isOn = coordinator.settings.skyOptions.contains(option)
        return Button {
            coordinator.update { if isOn { $0.skyOptions.remove(option) } else { $0.skyOptions.insert(option) } }
        } label: {
            highlighted(name, isOn, tint: tint)
        }
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// What the sky is like at the shown time, and where the map looks.
struct SkyConditionsPanel: View {
    let model: SkyMapModel
    let planner: SkyPlanner
    let coordinator: AppCoordinator

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let date = model.clock.date(at: context.date)
            VStack(alignment: .leading, spacing: 8) {
                if let day = planner.day, model.place != nil, day.interval.contains(date) {
                    let light = day.changes.last { $0.date <= date }?.light ?? .night
                    HStack(spacing: 8) {
                        Image(systemName: Self.symbol(light)).font(.title3).foregroundStyle(light == .day ? .yellow : light == .night ? Theme.accent : .orange).frame(width: 24)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(Self.title(light)).font(.headline)
                            if let next = Self.next(day, after: date) { Text("\(next.title) at \(PositionText.shortTime(next.date, in: coordinator.location.timeZone))").font(.callout).foregroundStyle(.secondary) }
                        }
                    }
                    if light == .day || light == .civil {
                        HStack(spacing: 8) {
                            Button("Show Tonight", systemImage: "moon.stars.fill") { planner.showTonight(model, zone: coordinator.location.timeZone) }.disabled(planner.isSearching)
                            let isShown = coordinator.settings.skyOptions.contains(.atmosphere)
                            Button(isShown ? "Hide Daylight" : "Show Daylight") {
                                coordinator.update { if isShown { $0.skyOptions.remove(.atmosphere) } else { $0.skyOptions.insert(.atmosphere) } }
                            }
                        }
                        .controlSize(.small)
                    }
                }
                Text(direction).font(.caption).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(minWidth: 200, alignment: .leading)
        }
        .fixedSize()
        .skyGlass()
        .accessibilityElement(children: .contain)
    }

    private var direction: String {
        let camera = model.camera, field = "\(PositionText.fieldOfView(camera.fieldOfView)) field of view"
        guard model.place != nil else { return "RA \(PositionText.shortRightAscension(camera.longitude)), Dec \(PositionText.shortDeclination(camera.latitude)) · \(field)" }
        let azimuth = (360 - camera.longitude).truncatingRemainder(dividingBy: 360)
        return "Looking \(CompassText.point(azimuth)), \(Int(camera.latitude.rounded()))° \(camera.latitude < -0.5 ? "down" : "up") · \(field)"
    }

    private static func symbol(_ light: SkyDay.Light) -> String {
        switch light {
        case .day: "sun.max.fill"
        case .civil, .nautical: "sun.horizon.fill"
        case .astronomical: "moon.haze.fill"
        case .night: "moon.stars.fill"
        }
    }

    private static func title(_ light: SkyDay.Light) -> String {
        switch light {
        case .day: "Daylight"
        case .civil: "Bright twilight"
        case .nautical: "Twilight"
        case .astronomical: "Last twilight"
        case .night: "Dark night"
        }
    }

    private static func next(_ day: SkyDay, after date: Date) -> (title: String, date: Date)? {
        guard let change = day.changes.first(where: { $0.date > date }), let before = day.changes.last(where: { $0.date <= date })?.light else { return nil }
        let isDarker = change.light.rawValue > before.rawValue
        let title = switch (change.light, isDarker) {
        case (.day, _): "Sunrise"
        case (.civil, true): "Sunset"
        case (.night, _): "Fully dark"
        case (_, true): "Darker"
        case (.astronomical, false): "First light"
        case (_, false): "Brighter"
        }
        return (title, change.date)
    }
}

enum CompassText {
    static func point(_ azimuth: Double) -> String {
        ["north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west"][Int((azimuth / 45).rounded()) % 8]
    }
    static func short(_ azimuth: Double) -> String { ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][Int((azimuth / 45).rounded()) % 8] }
}
