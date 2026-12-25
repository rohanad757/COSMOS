import CosmosCore
import SwiftUI

struct OverviewView: View {
    let coordinator: AppCoordinator

    var body: some View {
        Page(section: .overview) {
            if let engine = coordinator.astronomy {
                SkyNowPanel(engine: engine, location: coordinator.location) { coordinator.open(.settings) }
                if let stars = coordinator.stars, let place = coordinator.location.place {
                    BrightStarsPanel(engine: engine, catalogue: stars, place: place)
                }
            }
            Panel(title: "Development progress") {
                ForEach(DevelopmentPhase.allCases) { phase in
                    HStack {
                        Text("\(phase.rawValue)").monospacedDigit().foregroundStyle(.secondary).frame(width: 20, alignment: .trailing)
                        Text(phase.title)
                        Spacer()
                        Text(status(of: phase)).foregroundStyle(phase.status == .inProgress ? Theme.accent : .secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Panel(title: "How COSMOS labels what you see") {
                ForEach(DataClassification.allCases, id: \.self) { classification in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(classification.label)
                        Text(classification.explanation).font(.callout).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private func status(of phase: DevelopmentPhase) -> String {
        switch phase.status {
        case .done: "Done"
        case .inProgress: "In progress"
        case .planned: "Planned"
        }
    }
}

/// Shown for sections that do not exist yet, so nothing looks finished when it is not.
struct PlannedSectionView: View {
    let section: AppSection
    let phase: DevelopmentPhase

    var body: some View {
        ContentUnavailableView {
            Label(section.title, systemImage: section.symbolName)
        } description: {
            Text(section.summary)
            Text("Not built yet. Planned for phase \(phase.rawValue), \(phase.title).")
        }
    }
}

struct SourcesInspector<Details: View>: View {
    let section: AppSection
    /// Shown above the sources.
    @ViewBuilder var details: Details

    var body: some View {
        // Not a List: its rows keep their old height when the details grow, which cuts off text.
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if Details.self != EmptyView.self {
                    details
                    Divider()
                }
                Text("Data sources").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 6)
                    .accessibilityAddTraits(.isHeader)
                ForEach(DataProvider.providers(for: section)) { provider in
                    Divider()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(provider.name).font(.headline)
                        Text(provider.isInUse ? "In use" : "Planned").foregroundStyle(.secondary)
                        Text(provider.purpose)
                        Text(provider.classification.label).foregroundStyle(Theme.accent)
                        Text(provider.terms).foregroundStyle(.secondary)
                        Text(provider.host.map { "Online: \($0)" } ?? "Works offline").foregroundStyle(.secondary)
                    }
                    .font(.callout)
                    .accessibilityElement(children: .combine)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
    }
}

extension SourcesInspector where Details == EmptyView {
    init(section: AppSection) { self.init(section: section) { EmptyView() } }
}

/// Current time in the scales available so far.
struct ClockBar: View {
    let timeZone: TimeZone

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            HStack(spacing: 24) {
                reading("Local", ClockText.local(context.date, in: timeZone))
                reading("UTC", ClockText.utc(context.date))
                reading("Julian Date (UTC)", ClockText.julianDate(context.date))
                Spacer(minLength: 0)
            }
            .font(.callout)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .background(Theme.panel)
    }

    private func reading(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

enum ClockText {
    static func local(_ date: Date, in zone: TimeZone) -> String {
        date.formatted(Date.FormatStyle(date: .abbreviated, time: .standard, timeZone: zone).timeZone())
    }

    static func utc(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day().dateTimeSeparator(.space).time(includingFractionalSeconds: false))
    }

    static func julianDate(_ date: Date) -> String {
        String(format: "%.5f", JulianDateUTC(date).value)
    }
}
