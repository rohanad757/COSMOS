import CosmosAstronomy
import CosmosCore
import CosmosMissions
import simd
import SwiftUI

struct DeepSpaceView: View {
    let model: MissionsModel
    let probes: ProbesModel
    let coordinator: AppCoordinator

    var body: some View {
        SpacePictureView(picture: probes, engine: probes.engine, stars: coordinator.stars?.stars ?? [], files: coordinator.environment,
                         label: "Spacecraft in the solar system in 3D", help: "Use the Go To menu to move to a spacecraft. Its details appear in the inspector.")
            .overlay(alignment: .topLeading) {
                if let problem = probes.problem { Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).padding(14) }
            }
            .overlay(alignment: .bottomLeading) { readout }
            .onAppear { probes.options = coordinator.settings.skyOptions }
            .onChange(of: coordinator.settings.skyOptions) { probes.options = $1 }
            .toolbar {
                Menu("Go To", systemImage: "scope") { ProbeDestinations(probes: probes) }.help("Move to a spacecraft")
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { probes.zoom(by: 1 / 1.6) }.help("Zoom out")
                Button("Zoom In", systemImage: "plus.magnifyingglass") { probes.zoom(by: 1.6) }.help("Zoom in")
            }
    }

    private var readout: some View {
        VStack(alignment: .leading, spacing: 3) {
            if probes.options.contains(.frameRate) { Text(probes.frameReport) }
            Text("\(probes.routes.count) of \(Probe.all.count) spacecraft. Lines show the way flown and, fainter, the way planned. Select one to see it all.")
            Text("Paths calculated by mission navigators, not live telemetry. Points are not to scale.")
            FreshnessLine(status: model.probeStatus, source: "JPL Horizons", staleAfter: 14 * 86_400)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(8)
        .background(.black.opacity(0.55), in: .rect(cornerRadius: 8)) // stays readable over bright ice and clouds
        .frame(maxWidth: 580, alignment: .leading)
        .padding(8)
        .environment(\.colorScheme, .dark) // space behind it is always dark
        .allowsHitTesting(false)
    }
}

struct ProbeDestinations: View {
    let probes: ProbesModel

    var body: some View {
        Button("Inner Planets") { probes.showInner() }
        Button("All Planets") { probes.showPlanets() }
        Button("Out to the Voyagers") { probes.showAll() }
        Divider()
        ForEach(Probe.all) { probe in Button(probe.name) { probes.go(to: probe.id) }.disabled(probes.routes[probe.id] == nil) }
    }
}

struct ProbeDetails: View {
    let model: MissionsModel
    let probes: ProbesModel

    var body: some View {
        if let probe = Probe.all.first(where: { $0.id == probes.selection }) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(probe.name).font(.title2.weight(.semibold))
                    Text(probe.agency).foregroundStyle(.secondary)
                }
                Text(probe.purpose)
                HStack {
                    Button("Go There") { probes.go(to: probe.id) }.disabled(probes.routes[probe.id] == nil)
                    Link("Mission Website", destination: probe.website)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    DetailRows(rows: Self.rows(probe, probes: probes, at: probes.clock.date(at: context.date)))
                }
                contact(probe)
                VStack(alignment: .leading, spacing: 5) {
                    Text("Milestones").font(.headline)
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 5) {
                        ForEach(probe.milestones, id: \.text.hashValue) { milestone in
                            GridRow { Text(MissionText.date(milestone)).foregroundStyle(.secondary); Text(milestone.text).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(DataClassification.predictedTrajectory.label).foregroundStyle(Theme.accent)
                    Text(Self.note(probe, solution: probes.routes[probe.id]?.trajectory.solution)).foregroundStyle(.secondary)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("Click a spacecraft to see how far away it is. Double-click to go there.")
                antennas
            }
        }
    }

    /// Radio contact right now, which has nothing to do with the simulated time.
    @ViewBuilder private func contact(_ probe: Probe) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Radio contact now").font(.headline)
            if let network = model.network {
                let contacts = network.contacts(with: probe.signalNames)
                if contacts.isEmpty { Text("None of NASA’s Deep Space Network antennas is in contact.").foregroundStyle(.secondary) }
                ForEach(contacts, id: \.dish.name) { contact in
                    Label("\(contact.dish.name), \(contact.dish.station): \(MissionText.signal(contact.signals))", systemImage: "antenna.radiowaves.left.and.right").foregroundStyle(.green)
                }
            }
            networkAge
        }
    }

    @ViewBuilder private var antennas: some View {
        Text("On the radio now").font(.headline)
        if let network = model.network {
            Text("NASA’s Deep Space Network, the antennas that talk to distant spacecraft.").foregroundStyle(.secondary)
            ForEach(network.dishes.filter { !$0.signals.isEmpty }) { dish in
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(dish.name), \(dish.station)").foregroundStyle(.secondary)
                    ForEach(Array(Set(dish.signals.map(\.spacecraft))).sorted(), id: \.self) { name in
                        Text("\(DeepSpaceNetworkStatus.fullName(of: name)): \(MissionText.signal(dish.signals.filter { $0.spacecraft == name }))")
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        networkAge
    }

    private var networkAge: some View {
        TimelineView(.periodic(from: .now, by: 10)) { context in
            if let date = model.network?.date {
                Text("Status of \(MissionText.ago(date, now: context.date)), from NASA.").foregroundStyle(.secondary)
            } else {
                Text(model.networkStatus.problem ?? (model.networkStatus.isLoading ? "Asking NASA…" : "NASA’s status is out of date or missing.")).foregroundStyle(.secondary)
            }
        }
    }

    static func rows(_ probe: Probe, probes: ProbesModel, at date: Date) -> [ObjectInfo.Row] {
        guard let state = probes.state(of: probe.id, at: date), let system = try? probes.engine.solarSystem(at: probes.engine.time(at: date), rotation: false) else {
            return [.init(label: "Position", value: probes.routes[probe.id] == nil ? "Not downloaded yet" : "No path for this date")]
        }
        let fromEarth = simd_distance(state.position, system[.earth].position)
        var rows: [ObjectInfo.Row] = [.init(label: "From Earth", value: PositionText.length(fromEarth)),
                                      .init(label: "Light and radio take", value: PositionText.duration(fromEarth / 299_792.458)),
                                      .init(label: "From the Sun", value: PositionText.length(simd_length(state.position)))]
        if let body = probe.orbits {
            rows.append(.init(label: "Orbits", value: body.name))
        } else {
            rows.append(.init(label: "Speed seen from Sun", value: "\(simd_length(state.velocity).formatted(.number.precision(.fractionLength(2)))) km/s"))
        }
        return rows
    }

    static func note(_ probe: Probe, solution: String?) -> String {
        let source = "From JPL Horizons\(solution.map { $0.isEmpty ? "" : ", solution \($0)" } ?? "")."
        return switch probe.id {
        case -31, -32: "\(source) COSMOS connects positions 20 days apart. Its place is exact enough for this view, but not a measurement of today."
        case _ where probe.orbits != nil: "\(source) COSMOS connects positions \(probe.id == -61 ? "one hour" : "a few hours") apart, so its exact place in its orbit is only approximate."
        default: "\(source) Between the positions that JPL gives, COSMOS connects smoothly."
        }
    }
}
