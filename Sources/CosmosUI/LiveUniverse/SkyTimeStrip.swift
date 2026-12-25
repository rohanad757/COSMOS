import CosmosAstronomy
import CosmosCore
import SwiftUI

/// Time controls with the whole night to drag through, coloured like its sky.
struct SkyTimeStrip: View {
    let model: SkyMapModel
    let planner: SkyPlanner
    let zone: TimeZone
    @State private var showsDatePicker = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: abs(model.clock.rate) > 1 ? 0.25 : 1)) { context in
            let date = model.clock.date(at: context.date)
            VStack(spacing: 8) {
                HStack(spacing: 14) {
                    HStack(spacing: 12) {
                        Button("Reverse", systemImage: "backward.fill") { model.setRate(-max(1, abs(model.clock.rate))) }
                            .foregroundStyle(model.clock.rate < 0 ? Theme.accent : .primary).help("Run time backwards")
                        Button(model.clock.isPaused ? "Play" : "Pause", systemImage: model.clock.isPaused ? "play.fill" : "pause.fill") { model.setRate(model.clock.isPaused ? 1 : 0) }
                            .font(.title3).help(model.clock.isPaused ? "Run time forwards" : "Stop time")
                        Button("Forward", systemImage: "forward.fill") { model.setRate(max(1, abs(model.clock.rate))) }.help("Run time forwards")
                    }
                    .labelStyle(.iconOnly)
                    Menu(speedTitle) {
                        ForEach(model.speeds, id: \.rate) { speed in Button(speed.title) { model.setRate(model.clock.rate < 0 ? -speed.rate : speed.rate) } }
                    }
                    .fixedSize()
                    Spacer(minLength: 0)
                    Button("Day Before", systemImage: "chevron.left") { model.setDate(date.addingTimeInterval(-86_400)) }.labelStyle(.iconOnly).help("One day back")
                    Button(ClockText.local(date, in: zone)) { showsDatePicker = true }
                        .font(.headline).help("Choose a date and time. \(ClockText.utc(date)) UTC, JD \(ClockText.julianDate(date))")
                        .popover(isPresented: $showsDatePicker, arrowEdge: .top) { SkyDatePicker(model: model, date: date, zone: zone) }
                    Button("Day After", systemImage: "chevron.right") { model.setDate(date.addingTimeInterval(86_400)) }.labelStyle(.iconOnly).help("One day on")
                    Spacer(minLength: 0)
                    if model.clock.isLive {
                        Label("Now", systemImage: "circle.fill").labelStyle(NowLabel()).foregroundStyle(.green)
                    } else {
                        Button("Return to Now", systemImage: "arrow.uturn.backward") { model.returnToNow() }.foregroundStyle(.orange)
                    }
                }
                .monospacedDigit()
                .lineLimit(1)
                if let day = planner.day { NightScrubber(day: day, date: date, zone: zone, selected: planner.track) { model.setDate($0) } }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
        .frame(maxWidth: 820)
        .skyGlass(cornerRadius: 22)
    }

    private var speedTitle: String {
        if model.clock.isPaused { return "Paused" }
        let title = model.speeds.first { $0.rate == abs(model.clock.rate) }?.title ?? "Speed"
        return model.clock.rate < 0 ? "\(title), Reversed" : title
    }

    private struct NowLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View { HStack(spacing: 5) { configuration.icon.font(.system(size: 7)); configuration.title } }
    }
}

struct SkyDatePicker: View {
    let model: any TimeControlled
    let date: Date
    let zone: TimeZone

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker("Date and time", selection: Binding { date } set: { model.setDate($0) }, in: SimulationClock.range)
                .datePickerStyle(.stepperField)
                .labelsHidden()
                .environment(\.timeZone, zone)
            Text("From 1850 to 2149, the years covered by the planetary data.").font(.callout).foregroundStyle(.secondary)
        }
        .padding(16)
    }
}

/// From noon to noon. Shows when it is dark and when the Moon and the selected object are up.
private struct NightScrubber: View {
    let day: SkyDay
    let date: Date
    let zone: TimeZone
    let selected: SkyTrack?
    let change: (Date) -> Void

    var body: some View {
        VStack(spacing: 3) {
            GeometryReader { geometry in
                let width = geometry.size.width
                ZStack(alignment: .topLeading) {
                    LinearGradient(stops: day.sun.points.map { .init(color: Self.colour(sunAltitude: $0.altitude), location: day.share($0.date)) }, startPoint: .leading, endPoint: .trailing)
                        .clipShape(.capsule)
                    if let selected { path(selected, in: geometry.size).stroke(.white.opacity(0.85), lineWidth: 1.5) }
                    Capsule().fill(.white).frame(width: 3, height: geometry.size.height + 6).shadow(color: .black.opacity(0.6), radius: 2)
                        .offset(x: day.share(date) * width - 1.5, y: -3)
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    change(day.interval.start.addingTimeInterval(min(1, max(0, value.location.x / width)) * (day.interval.duration - 1)))
                })
            }
            .frame(height: 18)
            HStack {
                ForEach(Array(stride(from: 0, through: 24, by: 4)), id: \.self) { hour in
                    if hour > 0 { Spacer(minLength: 0) }
                    // Written out here, because Text would put its own time zone in place of this one.
                    Text(verbatim: day.interval.start.addingTimeInterval(day.interval.duration * Double(hour) / 24).formatted(Date.FormatStyle(timeZone: zone).hour()))
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement()
        .accessibilityLabel("Time of day")
        .accessibilityValue(PositionText.time(date, in: zone))
        .accessibilityAdjustableAction { change(date.addingTimeInterval($0 == .increment ? 900 : -900)) }
        .help("Drag to move through the day. The line shows how high the selected object stands.")
    }

    private func path(_ track: SkyTrack, in size: CGSize) -> Path {
        Path { path in
            var isDrawing = false
            for point in track.points {
                guard point.altitude > 0 else { isDrawing = false; continue }
                let place = CGPoint(x: day.share(point.date) * size.width, y: size.height * (1 - 0.92 * point.altitude / 90) - 1)
                if isDrawing { path.addLine(to: place) } else { path.move(to: place) }
                isDrawing = true
            }
        }
    }

    /// The colour of the sky, simplified.
    static func colour(sunAltitude: Double) -> Color {
        let stops: [(Double, SIMD3<Double>)] = [(-18, SIMD3(0.03, 0.05, 0.13)), (-12, SIMD3(0.06, 0.10, 0.26)), (-6, SIMD3(0.20, 0.22, 0.46)), (-1, SIMD3(0.85, 0.47, 0.30)),
                                                (4, SIMD3(0.62, 0.68, 0.78)), (14, SIMD3(0.36, 0.60, 0.90))]
        guard let next = stops.firstIndex(where: { $0.0 > sunAltitude }) else { return Color(stops.last!.1) }
        guard next > 0 else { return Color(stops[0].1) }
        let (a, b) = (stops[next - 1], stops[next]), t = (sunAltitude - a.0) / (b.0 - a.0)
        return Color(a.1 + (b.1 - a.1) * t)
    }
}

extension Color {
    init(_ value: SIMD3<Double>) { self.init(red: value.x, green: value.y, blue: value.z) }
}
