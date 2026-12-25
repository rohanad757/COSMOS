import CosmosAstronomy
import CosmosCore
import CosmosOrbits
import SwiftUI

enum PassText {
    static func time(_ date: Date, in zone: TimeZone) -> String {
        date.formatted(Date.FormatStyle(timeZone: zone).weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    static func clock(_ date: Date, in zone: TimeZone) -> String { date.formatted(Date.FormatStyle(date: .omitted, time: .standard, timeZone: zone)) }

    static func compass(_ azimuth: Double) -> String {
        ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"][Int((azimuth / 45).rounded()) % 8]
    }

    static func way(_ pass: SatellitePass) -> String {
        let (from, until) = pass.visible.map { ($0.from, $0.until) } ?? (pass.rise, pass.set)
        let (start, end) = (compass(from.direction.azimuth), compass(until.direction.azimuth))
        return start == end ? "In the \(start)" : "From the \(start) to the \(end)"
    }
}

struct PassesView: View {
    let model: MissionsModel
    @Bindable var passes: PassesModel
    let coordinator: AppCoordinator

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("When to Look Up").font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    Text(summary).foregroundStyle(.secondary)
                }
                HStack(spacing: 16) {
                    Picker("Satellites", selection: $passes.subject) {
                        ForEach(PassesModel.Subject.allCases) { subject in
                            if subject != .selection || model.tracker.selection != nil || passes.subject == .selection {
                                Text(subject == .selection ? model.tracker.selected?.title ?? subject.rawValue : subject.rawValue).tag(subject)
                            }
                        }
                    }
                    .fixedSize()
                    Toggle("Also passes you cannot see", isOn: $passes.showsAll).disabled(passes.subject == .brightest)
                    if passes.isSearching { ProgressView().controlSize(.small) }
                }
                FreshnessLine(status: model.orbitStatus, source: "CelesTrak", staleAfter: 3 * 86_400)
                if let problem = passes.problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                if let place = coordinator.location.place { list(place) } else { noPlace }
            }
            .padding(28)
            .frame(maxWidth: 820, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .task(id: model.passKey + [coordinator.location.place.map { "\($0.latitude) \($0.longitude) \($0.elevation)" }]) {
            guard let place = coordinator.location.place else { return }
            if passes.subject == .brightest, passes.showsAll { passes.showsAll = false }
            await passes.search(among: model.satellitesForPasses, from: place)
        }
    }

    private var summary: String {
        switch passes.subject {
        case .stations: "Visible flights of the International and Tiangong space stations over your location in the next 10 days."
        case .brightest: "Satellites from CelesTrak’s list of the brightest that climb at least 30° high in the next 24 hours. How bright each one gets is not known."
        case .selection: "Flights of the satellite you selected over your location in the next 10 days."
        }
    }

    private var noPlace: some View {
        ContentUnavailableView {
            Label("Where Are You?", systemImage: "location.slash")
        } description: {
            Text("Passes depend on your location. It stays on this Mac.")
            if coordinator.location.preference == .current { Text(coordinator.location.statusText) }
        } actions: { Button("Set Location…") { coordinator.open(.settings) } }
    }

    @ViewBuilder private func list(_ place: GeographicLocation) -> some View {
        if passes.passes.isEmpty, !passes.isSearching {
            ContentUnavailableView {
                Label(model.satellitesForPasses.isEmpty ? "No Satellite Orbits" : "Nothing to See", systemImage: "moon.zzz")
            } description: {
                Text(model.satellitesForPasses.isEmpty ? model.orbitStatus.problem ?? "Waiting for data." : "No visible passes in this time. In some weeks a satellite only crosses by day or in Earth’s shadow.")
            }
        }
        LazyVStack(spacing: 10) {
            ForEach(passes.passes) { pass in
                PassRow(pass: pass, isOpen: passes.open == pass.id, zone: coordinator.location.timeZone) {
                    passes.open = passes.open == pass.id ? nil : pass.id
                } show: {
                    model.show(pass.elements.catalogueNumber, at: (pass.visible?.from ?? pass.rise).date)
                } chart: { await passes.chart(for: pass, from: place) }
            }
        }
    }
}

private struct PassRow: View {
    let pass: SatellitePass
    let isOpen: Bool
    let zone: TimeZone
    let toggle: () -> Void
    let show: () -> Void
    let chart: () async -> PassesModel.Chart?
    @State private var sky: PassesModel.Chart?
    /// Air drag and engine firings make low orbits uncertain by then.
    private var isFarOff: Bool { pass.elements.orbitClass == .low && pass.rise.date.timeIntervalSince(pass.elements.epoch) > 4 * 86_400 }

    var body: some View {
        let from = pass.visible?.from ?? pass.rise, highest = pass.visible?.highest ?? pass.highest, until = pass.visible?.until ?? pass.set
        VStack(alignment: .leading, spacing: 12) {
            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text((isFarOff ? "About " : "") + PassText.time(from.date, in: zone)).font(.headline).monospacedDigit()
                        Text(pass.elements.title).foregroundStyle(.secondary)
                    }
                    .frame(width: 210, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PassText.way(pass))
                        Text("\(PositionText.duration(until.date.timeIntervalSince(from.date)))\(pass.visible == nil ? ", not visible" : pass.endsInShadow ? ", fades in Earth’s shadow" : "")").foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(Int(highest.direction.altitude.rounded()))°").font(.title3.weight(.semibold)).monospacedDigit().foregroundStyle(highest.direction.altitude >= 40 && pass.visible != nil ? Theme.accent : .primary)
                        Text("highest").font(.callout).foregroundStyle(.secondary)
                    }
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Closes the sky chart" : "Opens the sky chart")
            if isOpen {
                HStack(alignment: .top, spacing: 20) {
                    SkyChart(pass: pass, chart: sky, zone: zone).frame(width: 300, height: 300)
                    VStack(alignment: .leading, spacing: 10) {
                        moment("Appears", from)
                        moment("Highest", highest)
                        moment(pass.endsInShadow ? "Fades into shadow" : "Disappears", until)
                        if isFarOff { Text("Times may shift by minutes. Look again shortly before.").font(.callout).foregroundStyle(.secondary) }
                        Button("Show in 3D", action: show)
                    }
                }
                .task { sky = await chart() }
            }
        }
        .padding(14)
        .background(Theme.panel, in: .rect(cornerRadius: 10))
    }

    private func moment(_ title: String, _ moment: SatellitePass.Moment) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).foregroundStyle(.secondary)
            Text(PassText.clock(moment.date, in: zone)).font(.headline).monospacedDigit()
            Text("\(Int(moment.direction.altitude.rounded()))° high in the \(PassText.compass(moment.direction.azimuth)), \(MissionText.kilometres(moment.distance)) away").font(.callout)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The whole sky as seen when lying on one's back with the head to the north: the middle is overhead, the rim is the horizon.
struct SkyChart: View {
    let pass: SatellitePass
    let chart: PassesModel.Chart?
    let zone: TimeZone

    /// East is on the left, because the chart is held overhead.
    nonisolated static func point(_ direction: HorizontalCoordinates, in size: CGSize) -> CGPoint {
        let radius = min(size.width, size.height) / 2 - 16, away = (90 - max(0, direction.altitude)) / 90 * radius, angle = direction.azimuth * .pi / 180
        return CGPoint(x: size.width / 2 - away * sin(angle), y: size.height / 2 - away * cos(angle))
    }

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2 - 16, middle = CGPoint(x: size.width / 2, y: size.height / 2)
            func circle(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: middle.x - r, y: middle.y - r, width: 2 * r, height: 2 * r)) }
            context.fill(circle(radius), with: .color(Color(red: 0.02, green: 0.04, blue: 0.10)))
            for altitude in [0.0, 30, 60] { context.stroke(circle(radius * (90 - altitude) / 90), with: .color(.white.opacity(altitude == 0 ? 0.5 : 0.15)), lineWidth: 1) }
            for (name, x, y) in [("N", 0.0, -1.0), ("E", -1, 0), ("S", 0, 1), ("W", 1, 0)] {
                context.draw(Text(name).font(.caption.weight(.semibold)).foregroundStyle(.secondary), at: CGPoint(x: middle.x + x * (radius + 9), y: middle.y + y * (radius + 9)))
            }
            guard let chart else { return }
            for star in chart.stars {
                let point = Self.point(star.direction, in: size), r = max(0.6, 2.4 - star.magnitude * 0.45)
                context.fill(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: 2 * r, height: 2 * r)), with: .color(.white.opacity(0.8)))
            }
            for planet in chart.planets {
                let point = Self.point(planet.direction, in: size)
                context.fill(Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)), with: .color(.yellow))
                context.draw(Text(planet.name).font(.caption).foregroundStyle(.yellow), at: CGPoint(x: point.x, y: point.y + 11))
            }
            func line(_ moments: [SatellitePass.Moment]) -> Path { Path { $0.addLines(moments.map { Self.point($0.direction, in: size) }) } }
            context.stroke(line(chart.track), with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            if let visible = pass.visible {
                let inside = [visible.from] + chart.track.filter { $0.date > visible.from.date && $0.date < visible.until.date } + [visible.until]
                context.stroke(line(inside), with: .color(.orange), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                // An arrow head shows the direction of flight.
                if inside.count > 3 {
                    let a = Self.point(inside[inside.count - 3].direction, in: size), b = Self.point(visible.until.direction, in: size), turn = atan2(b.y - a.y, b.x - a.x)
                    context.fill(Path { path in
                        path.move(to: CGPoint(x: b.x + 7 * cos(turn), y: b.y + 7 * sin(turn)))
                        for side in [2.5, -2.5] { path.addLine(to: CGPoint(x: b.x + 7 * cos(turn + side), y: b.y + 7 * sin(turn + side))) }
                        path.closeSubpath()
                    }, with: .color(.orange))
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement()
        .accessibilityLabel("Sky chart. \(PassText.way(pass)), \(Int((pass.visible?.highest ?? pass.highest).direction.altitude.rounded())) degrees high.")
    }
}
