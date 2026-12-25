import CosmosAstronomy
import CosmosCore
import SwiftUI

/// What is selected: the most important facts first, tonight's path, and everything else on demand.
struct SkyObjectCard: View {
    let model: SkyMapModel
    let planner: SkyPlanner
    let object: SkyObject
    let zone: TimeZone
    @State private var height = 0.0

    var body: some View {
        ScrollView {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let date = model.clock.date(at: context.date)
                VStack(alignment: .leading, spacing: 14) {
                    switch Result(catching: { try model.info(on: object, at: date) }) {
                    case .success(let info): content(info, at: date)
                    case .failure(let error): Text("Details could not be calculated. \(String(describing: error))")
                    }
                }
                .padding(16)
            }
            .onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 308)
        .frame(maxHeight: max(80, height))
        .skyGlass()
    }

    @ViewBuilder private func content(_ info: ObjectInfo, at date: Date) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(info.name).font(.title2.weight(.semibold)).textSelection(.enabled)
                Text(info.kind).foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            Button("Close", systemImage: "xmark") { model.select(nil) }
                .labelStyle(.iconOnly).font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary).buttonStyle(.plain).padding(4).help("Close")
        }
        .fixedSize(horizontal: false, vertical: true)

        Label(info.visibility, systemImage: info.isUp == true ? "eye.fill" : info.isUp == false ? "arrow.down.to.line" : "location.slash")
            .font(.callout).foregroundStyle(info.isUp == true ? .primary : .secondary).fixedSize(horizontal: false, vertical: true)
        if let warning = info.warning { Label(warning, systemImage: "exclamationmark.triangle.fill").font(.callout).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }

        HStack(spacing: 8) {
            Button(model.isFollowing ? "Following" : "Centre", systemImage: model.isFollowing ? "scope" : "dot.scope") { if model.isFollowing { model.stopFollowing() } else { model.follow(object) } }
                .help(model.isFollowing ? "Stop following" : "Bring it to the middle and keep it there")
                .disabled(isSatellite && info.isUp == false && !model.isFollowing)
            if isSatellite {
                Button("Next Visible Pass", systemImage: "forward.end") { planner.showNextPass(model) }.disabled(planner.isSearching || model.place == nil)
                    .help("Go to the next time it can be seen from here")
            } else {
                Button("Go Closer", systemImage: "plus.magnifyingglass") { model.approach(object) }.help("Zoom in until it fills the view")
            }
        }
        .controlSize(.regular)

        Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 10) {
            ForEach(Array(stride(from: 0, to: info.facts.count, by: 2)), id: \.self) { index in
                GridRow {
                    fact(info.facts[index])
                    if index + 1 < info.facts.count { fact(info.facts[index + 1]) }
                }
            }
        }

        if let day = planner.day, let track = planner.track { NightChart(day: day, track: track, date: date, zone: zone) }
        if info.isUp == false, !isSatellite {
            Button("Show When It Is Up", systemImage: "clock.arrow.circlepath") { planner.showWhenUp(model) }.disabled(planner.isSearching)
        }
        if let message = planner.message, !message.isEmpty { Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }

        DisclosureGroup("Coordinates and Details") { DetailRows(rows: info.rows).padding(.top, 8) }.font(.callout)
        DisclosureGroup("About This Data") {
            VStack(alignment: .leading, spacing: 6) {
                Text(info.classification.label).foregroundStyle(Theme.accent)
                Text(isSatellite ? "\(info.source)." : "\(info.source). Clouds are not considered. The sky’s brightness is calculated for clear air. Right ascension and declination are for the equator of date unless marked J2000.")
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        }
        .font(.callout)
    }

    private var isSatellite: Bool { if case .satellite = object { true } else { false } }

    private func fact(_ row: ObjectInfo.Row) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(row.label).font(.caption).foregroundStyle(.secondary)
            Text(row.value).font(.callout.weight(.medium)).monospacedDigit().fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// How high the object stands from noon to noon, over the light of the sky.
struct NightChart: View {
    let day: SkyDay
    let track: SkyTrack
    let date: Date
    let zone: TimeZone

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Canvas { context, size in
                func x(_ date: Date) -> Double { day.share(date) * size.width }
                func y(_ altitude: Double) -> Double { size.height * (1 - max(0, altitude) / 90) }
                for part in day.light {
                    context.fill(Path(CGRect(x: x(part.range.lowerBound), y: 0, width: x(part.range.upperBound) - x(part.range.lowerBound) + 0.5, height: size.height)), with: .color(Self.shade(part.light)))
                }
                for altitude in [30.0, 60] { context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y(altitude))); $0.addLine(to: CGPoint(x: size.width, y: y(altitude))) }, with: .color(.white.opacity(0.14)), lineWidth: 0.5) }
                func curve(_ track: SkyTrack) -> Path {
                    Path { path in
                        var isDrawing = false
                        for point in track.points {
                            guard point.altitude > -0.5 else { isDrawing = false; continue }
                            let place = CGPoint(x: x(point.date), y: y(point.altitude))
                            if isDrawing { path.addLine(to: place) } else { path.move(to: place) }
                            isDrawing = true
                        }
                    }
                }
                if track.target != .body(.moon) { context.stroke(curve(day.moon), with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 3])) }
                context.stroke(curve(track), with: .color(Theme.accent), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                if day.interval.contains(date) { context.fill(Path(CGRect(x: x(date) - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.white.opacity(0.9))) }
            }
            .frame(height: 78)
            .clipShape(.rect(cornerRadius: 8))
            .accessibilityElement()
            .accessibilityLabel("Altitude during the night of \(day.interval.start.formatted(Date.FormatStyle(date: .abbreviated, timeZone: zone)))")
            .accessibilityValue(times.map { "\($0.label) \($0.value)" }.joined(separator: ", "))
            HStack {
                ForEach(times) { time in
                    VStack(spacing: 1) {
                        Text(time.label).font(.caption).foregroundStyle(.secondary)
                        Text(time.value).font(.callout.weight(.medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text(track.target == .body(.moon) ? "Noon to noon" : "Noon to noon. Dashed: the Moon").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var times: [ObjectInfo.Row] {
        if track.rises.isEmpty, track.sets.isEmpty, track.highest.altitude < track.target.horizonAltitude { return [.init(label: "This night", value: "Does not rise")] }
        let highest = ObjectInfo.Row(label: "Highest", value: "\(PositionText.shortTime(track.highest.date, in: zone)) · \(Int(track.highest.altitude.rounded()))°")
        if track.rises.isEmpty, track.sets.isEmpty { return [highest, .init(label: "This night", value: "Never sets")] }
        func text(_ date: Date?) -> String { date.map { PositionText.shortTime($0, in: zone) } ?? "–" }
        return [.init(label: "Rises", value: text(track.rises.first)), highest, .init(label: "Sets", value: text(track.sets.first))]
    }

    private static func shade(_ light: SkyDay.Light) -> Color {
        switch light {
        case .day: Color(SIMD3(0.30, 0.47, 0.68)).opacity(0.75)
        case .civil: Color(SIMD3(0.42, 0.33, 0.44)).opacity(0.8)
        case .nautical: Color(SIMD3(0.17, 0.19, 0.38)).opacity(0.85)
        case .astronomical: Color(SIMD3(0.09, 0.11, 0.25)).opacity(0.9)
        case .night: Color(SIMD3(0.03, 0.04, 0.10)).opacity(0.95)
        }
    }
}
