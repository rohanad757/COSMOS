import CosmosCore
import CosmosOrbits
import SwiftUI

/// When the Space Station flies over next, or why there are no satellites.
struct SatellitePanel: View {
    let model: SkyMapModel
    let planner: SkyPlanner
    let coordinator: AppCoordinator

    private var satellites: SkySatellites { model.satellites }

    var body: some View {
        // Once a minute is enough to notice that a pass is over or that the data have grown old.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 8) { content(now: context.date) }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .frame(width: 262, alignment: .leading)
                .onChange(of: context.date, initial: true) { satellites.findNextPass(from: coordinator.location.place) }
        }
        .onChange(of: coordinator.location.place) { satellites.findNextPass(from: $1) }
        .onChange(of: satellites.newest) { satellites.findNextPass(from: coordinator.location.place) }
        .skyGlass()
        .accessibilityElement(children: .contain)
        .opacity(satellites.isLoaded ? 1 : 0)
    }

    @ViewBuilder private func content(now: Date) -> some View {
        if let newest = satellites.newest {
            let age = now.timeIntervalSince(newest) / 86_400
            if let pass = satellites.nextPass, let visible = pass.visible {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(visible.from.date <= now ? "Space Station overhead now" : "Next Space Station pass").font(.headline)
                        Text("\(pass.isFarOff ? "About " : "")\(PassText.time(visible.from.date, in: coordinator.location.timeZone)), up to \(Int(visible.highest.direction.altitude.rounded()))° high").foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Button("Show") { planner.show(pass, in: model) }.controlSize(.small).help("Go to the start of this pass and follow the station")
                }
            } else if age <= SkySatellites.usableDays {
                Text("The Space Station cannot be seen from here in the days its orbit is known for.").foregroundStyle(.secondary)
            }
            if age > SkySatellites.freshDays {
                Text(age > SkySatellites.usableDays ? "The satellite orbits are \(Int(age)) days old, too old to show satellites now." : "The satellite orbits are \(Int(age)) days old, so times may be off by minutes.")
                    .foregroundStyle(.orange)
                update("Update in Space Missions")
            }
        } else {
            Text("Satellites need orbit data").font(.headline)
            Text("Open Space Missions once with internet access. COSMOS saves the orbits and shows the satellites here.").foregroundStyle(.secondary)
            update("Open Space Missions")
        }
    }

    private func update(_ title: String) -> some View {
        Button(title) {
            coordinator.missions?.page = .satellites
            coordinator.missions?.group = .brightest
            coordinator.open(.spaceMissions)
        }
        .controlSize(.small)
    }
}
