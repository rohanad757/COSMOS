import CosmosAstronomy
import CosmosCore
import CosmosJourney
import SwiftUI

/// Speed, place and progress, over the picture.
struct ShipInstruments: View {
    let ship: ShipReadout
    let timeRuns: Bool
    let timeZone: TimeZone

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let message = ship.message { Text(message).foregroundStyle(Theme.accent) }
            if let journey = ship.journey {
                Text("To \(journey.destination.nameInText)").font(.title3.weight(.semibold)).foregroundStyle(.primary)
                ProgressView(value: min(1, journey.covered / max(journey.total, 1))).frame(width: 300)
                    .accessibilityLabel("Journey progress")
                Text("\(PositionText.length(journey.total - journey.covered)) to go of \(PositionText.length(journey.total)), \((journey.covered / max(journey.total, 1)).formatted(.percent.precision(.fractionLength(0))))")
                if let arrival = journey.arrival { Text("Arrives \(ClockText.local(arrival, in: timeZone))") }
            } else {
                Text(ship.surroundings)
            }
            Text("\(PositionText.length(ship.height)) \(ship.height < 100 * (ship.nearest.radius ?? 0) ? "above" : "from") \(ship.nearest.radius == nil ? "the centre of " : "")\(ship.nearest.nameInText)")
            Text(speed)
            Text(ship.style == .scientific ? "Distances, speed and time are true to each other. Gravity is not simulated." : "Cinematic: distances are true, but nothing can travel like this.")
        }
        .font(.callout)
        .monospacedDigit()
        .foregroundStyle(.secondary)
    }

    private var speed: String {
        if ship.isPaused { return "Paused" }
        if ship.style == .scientific, !timeRuns { return "The ship waits, because time is not running forwards." }
        guard ship.currentSpeed > 0.05 else { return "Not moving" }
        return "Speed \(PositionText.speed(ship.currentSpeed))"
    }
}

/// Shown while the ship is paused.
struct ShipPauseMenu: View {
    let model: SolarSystemModel
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text("Paused").font(.title2.weight(.semibold))
            Button("Continue") { model.setShipPaused(false) }.keyboardShortcut(.defaultAction)
            Menu("Fly To") { ShipDestinations(model: model) }.fixedSize()
            Button("Return to Earth") { model.launch(to: .earth) }
            Button("Change Keys…") { openSettings() }
            Button("Leave Spaceship") { model.leaveShip() }
        }
        .controlSize(.large)
        .padding(24)
        .background(Theme.panel, in: .rect(cornerRadius: 14))
    }
}

struct ShipDestinations: View {
    let model: SolarSystemModel

    var body: some View {
        ForEach([SolarSystemBody.sun, .mercury, .venus, .earth, .moon, .mars, .jupiter, .saturn, .uranus, .neptune, .pluto]) { body in
            Button(body.name) { model.launch(to: .body(body)) }
        }
        Divider()
        ForEach(DistantPlace.allCases) { place in
            Button(place == .milkyWay ? "Milky Way from Outside" : place.name) { model.launch(to: .distant(place)) }
        }
    }
}

/// The ship's part of the details panel.
struct ShipPanel: View {
    let model: SolarSystemModel
    let ship: ShipReadout
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Spaceship").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Picker("Flight", selection: Binding { ship.style } set: { model.setStyle($0) }) {
                ForEach(Flight.Style.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if ship.style == .scientific {
                Picker("Speed", selection: Binding { ship.speed } set: { model.setSpeed($0) }) {
                    ForEach(TravelTime.speeds, id: \.kilometresPerSecond) { Text($0.title).tag($0.kilometresPerSecond) }
                }
                .labelsHidden()
            } else {
                Picker("Pace", selection: Binding { ship.pace } set: { model.setPace($0) }) {
                    ForEach(SolarSystemModel.paces, id: \.value) { Text($0.title).tag($0.value) }
                }
                .labelsHidden()
            }
            buttons
            if let journey = ship.journey, let arrival = journey.arrival { scientific(journey, arrival) }
            if let facts = try? model.travelFacts(to: model.selection, at: now) { travel(facts) }
        }
    }

    @ViewBuilder private var buttons: some View {
        if ship.journey != nil {
            Button("End Journey Here", systemImage: "stop.fill") { model.stopJourney() }
        } else if let selection = model.selection {
            Button("Fly to \(selection.nameInText)", systemImage: "paperplane.fill") { model.launch(to: selection) }.buttonStyle(.borderedProminent)
        } else {
            Text("Click a planet or star, or choose Fly To in the toolbar.").foregroundStyle(.secondary)
        }
        if let selection = model.selection {
            Toggle("Keep \(selection.nameInText) in view", isOn: Binding { ship.follows == selection } set: { model.follow($0 ? selection : nil) })
        }
    }

    @ViewBuilder private func scientific(_ journey: ShipReadout.Progress, _ arrival: Date) -> some View {
        let duration = journey.total / ship.speed
        DetailRows(rows: [
            .init(label: "Travel time", value: PositionText.travelTime(duration)),
        ] + (ship.speed > 0.05 * TravelTime.lightSpeed ? [
            .init(label: "Time on board", value: PositionText.travelTime(TravelTime.onBoard(duration, at: ship.speed))),
        ] : []))
        Text("At a constant speed, without the time to speed up and brake. No engine that exists could do this\(ship.speed > 200 ? "" : " at will: this speed was reached only by falling towards the Sun").")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if ship.speed > 0.4 * TravelTime.lightSpeed {
            Text("So close to light speed, the sky ahead would look squeezed together and bluer. That is not shown.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func travel(_ facts: SolarSystemModel.TravelFacts) -> some View {
        heading("Ship’s position")
        DetailRows(rows: facts.position)
        if let selection = model.selection {
            heading("Position of \(selection.nameInText)")
            DetailRows(rows: facts.destination)
            heading("Travel time from here")
            DetailRows(rows: facts.times)
            Text("In a straight line at a constant speed. Real spacecraft follow long curves around the Sun and take longer.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Text("Longitude and latitude are ecliptic, seen from the Sun (J2000).")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func heading(_ text: String) -> some View { Text(text).fontWeight(.semibold).padding(.top, 4).accessibilityAddTraits(.isHeader) }
}

// MARK: Keys

/// Lets the user choose the ship's keys.
struct FlightControlsPanel: View {
    let coordinator: AppCoordinator
    @State private var waiting: FlightAction?

    var body: some View {
        Panel(title: "Spaceship keys") {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(FlightAction.allCases) { action in
                    GridRow {
                        Text(action.label)
                        Button(waiting == action ? "Press a key…" : coordinator.settings.flightControls[action].label) {
                            waiting = waiting == action ? nil : action
                        }
                        .background { if waiting == action { KeyCatcher { finish($0, for: action) } } }
                        .accessibilityLabel("\(action.label): \(coordinator.settings.flightControls[action].label)")
                        .accessibilityHint("Press to choose another key")
                    }
                }
            }
            Text("Click a key to change it; Escape cancels. A key that is already in use is swapped. The arrow keys look around unless you use them here. In the ship, Escape pauses the flight.")
                .font(.callout).foregroundStyle(.secondary)
            Button("Use Standard Keys") { coordinator.update { $0.flightControls = .standard } }
                .disabled(coordinator.settings.flightControls == .standard)
        }
    }

    private func finish(_ key: FlightKey?, for action: FlightAction) {
        waiting = nil
        if let key { coordinator.update { $0.flightControls.assign(key, to: action) } }
    }
}

/// Receives the next key pressed in this window, and only while it is waiting for one.
private struct KeyCatcher: NSViewRepresentable {
    let done: (FlightKey?) -> Void

    final class Catcher: NSView {
        var done: ((FlightKey?) -> Void)?
        override var acceptsFirstResponder: Bool { true }
        override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
        override func keyDown(with event: NSEvent) { finish(event.charactersIgnoringModifiers.flatMap(FlightKey.init(character:))) }
        override func flagsChanged(with event: NSEvent) { if let key = ShipKeys.modifiers(event.modifierFlags).first { finish(key) } }
        override func resignFirstResponder() -> Bool { finish(nil); return true }
        private func finish(_ key: FlightKey?) {
            let done = done
            self.done = nil
            DispatchQueue.main.async { done?(key) }
        }
    }

    func makeNSView(context: Context) -> Catcher { let view = Catcher(); view.done = done; return view }
    func updateNSView(_ view: Catcher, context: Context) {}
}

enum ShipKeys {
    /// The modifier keys that can steer the ship.
    static func modifiers(_ flags: NSEvent.ModifierFlags) -> [FlightKey] {
        [(NSEvent.ModifierFlags.shift, FlightKey.shift), (.control, .control), (.option, .option)].filter { flags.contains($0.0) }.map(\.1)
    }
}
