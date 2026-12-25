import SwiftUI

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
