import CosmosCore
import SwiftUI

struct SkyOptionToggles: View {
    let coordinator: AppCoordinator

    var body: some View {
        toggle("Daylight and Twilight", .atmosphere)
        toggle("Landscape", .ground)
        toggle("Milky Way", .milkyWay)
        toggle("Twinkling Stars", .twinkling)
        Divider()
        toggle("Compass Points", .cardinalPoints)
        toggle("Planet Names", .planetLabels)
        toggle("Space Stations and Satellites", .satellites)
        toggle("Star Names", .starNames)
        Divider()
        toggle("Real Sky with Nebulae and Galaxies", .skySurvey)
        toggle("Names of Nebulae and Galaxies", .deepSky)
        Divider()
        toggle("Constellation Lines", .constellationLines)
        toggle("Constellation Names", .constellationNames)
        toggle("Constellation Drawings", .artwork)
        toggle("Constellation Borders", .constellationBorders)
        Divider()
        toggle("Celestial Coordinates", .equatorialGrid)
        toggle("Altitude and Azimuth", .horizontalGrid)
        Divider()
        toggle("Red Night Light", .redLight)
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
            Button("Zoom In") { model.glide(by: 1.6) }.keyboardShortcut("+")
            Button("Zoom Out") { model.glide(by: 1 / 1.6) }.keyboardShortcut("-")
            Button("Centre and Follow Selection") { if let selection = model.selection { model.follow(selection) } }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(model.selection == nil)
            Button("Go Closer to Selection") { if let selection = model.selection { model.approach(selection) } }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(model.selection == nil)
            Divider()
            TimeMenuItems(model: model)
            Divider()
            Menu("Show") { SkyOptionToggles(coordinator: coordinator) }
            if coordinator.music.title == nil { Button("Choose Music…") { coordinator.music.isChoosing = true } } else {
                Toggle("Play Music", isOn: coordinator.setting(\.playsMusic)).keyboardShortcut("m", modifiers: [.command, .shift])
            }
            Picker("Landscape", selection: coordinator.setting(\.landscape)) { ForEach(Landscape.allCases, id: \.self) { Text($0.title) } }
            Picker("Artificial Light", selection: coordinator.setting(\.skyDarkness)) { ForEach(SkyDarkness.allCases, id: \.self) { Text($0.title) } }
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

extension AppCoordinator {
    /// A saved setting for a control.
    func setting<Value>(_ path: WritableKeyPath<AppSettings, Value> & Sendable) -> Binding<Value> {
        Binding { self.settings[keyPath: path] } set: { value in self.update { $0[keyPath: path] = value } }
    }
}
