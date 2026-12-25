import CosmosCore
import CosmosMissions
import SwiftUI

struct LaunchesView: View {
    let model: MissionsModel
    let coordinator: AppCoordinator

    var body: some View {
        if model.launches.isEmpty {
            NoDataView(title: "No Launch Schedule", status: model.launchStatus, coordinator: coordinator).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Next Launches").font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        Text("Rocket launches around the world, in your local time.").foregroundStyle(.secondary)
                    }
                    FreshnessLine(status: model.launchStatus, source: "Launch Library 2 by The Space Devs", staleAfter: 6 * 3_600)
                    LazyVStack(spacing: 10) {
                        ForEach(model.launches) { LaunchRow(launch: $0, zone: coordinator.location.timeZone) }
                    }
                }
                .padding(28)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }
}

private struct LaunchRow: View {
    let launch: Launch
    let zone: TimeZone
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { isOpen.toggle() } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(launch.mission ?? launch.name).font(.headline)
                        Text(launch.operatorName.isEmpty ? launch.rocket : "\(launch.rocket), \(launch.operatorName)").foregroundStyle(.secondary)
                        Text(MissionText.time(of: launch, in: zone))
                    }
                    Spacer(minLength: 12)
                    VStack(alignment: .trailing, spacing: 3) {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            if let countdown = MissionText.countdown(to: launch, now: context.date) {
                                Text(countdown).font(.headline).monospacedDigit().foregroundStyle(Theme.accent)
                            } else if launch.hasClockTime {
                                Text("Time has passed, waiting for news").foregroundStyle(.secondary)
                            }
                        }
                        Text(launch.status).foregroundStyle(launch.status == "Go for Launch" ? .green : .secondary)
                    }
                    Image(systemName: isOpen ? "chevron.down" : "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if isOpen {
                VStack(alignment: .leading, spacing: 8) {
                    if let purpose = launch.purpose { Text(purpose).textSelection(.enabled) }
                    DetailRows(rows: rows)
                    if !launch.statusMeaning.isEmpty { Text(launch.statusMeaning).foregroundStyle(.secondary) }
                }
                .font(.callout)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: .rect(cornerRadius: 10))
    }

    private var rows: [ObjectInfo.Row] {
        var rows = [ObjectInfo.Row(label: "Launch pad", value: [launch.pad, launch.site].filter { !$0.isEmpty }.joined(separator: ", "))]
        if let orbit = launch.orbit { rows.append(.init(label: "Orbit", value: orbit)) }
        if launch.hasClockTime { rows.append(.init(label: "UTC", value: ClockText.utc(launch.time))) }
        if let updated = launch.updated { rows.append(.init(label: "Entry changed", value: "\(ClockText.utc(updated)) UTC")) }
        return rows
    }
}

struct CrewView: View {
    let model: MissionsModel
    let coordinator: AppCoordinator

    var body: some View {
        if model.crew.isEmpty {
            NoDataView(title: "No Crew List", status: model.crewStatus, coordinator: coordinator).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(model.crew.count) People in Space").font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        Text("Listed by how long they have been there.").foregroundStyle(.secondary)
                    }
                    FreshnessLine(status: model.crewStatus, source: "Launch Library 2 by The Space Devs", staleAfter: 2 * 86_400)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12, alignment: .top)], spacing: 12) {
                        ForEach(model.crew) { person in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(person.name).font(.headline)
                                Text(person.agency).foregroundStyle(.secondary)
                                if !person.country.isEmpty { Text(person.country).foregroundStyle(.secondary) }
                                if let since = person.since { Text("In space for \(MissionText.age(Date.now.timeIntervalSince(since)))") }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                            .background(Theme.panel, in: .rect(cornerRadius: 10))
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                .padding(28)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }
}
