import CosmosAstronomy
import CosmosRendering
import CosmosScience
import SwiftUI

/// The black hole simulation with its controls and what they mean for a real black hole.
struct BlackHoleExperiment: View {
    let stars: StarCatalogue?
    let shaderSource: () throws -> String
    @State private var scene = BlackHoleScene(greatestFlux: stride(from: 6.0, to: 20, by: 0.01).map(BlackHole.discFlux).max()!)
    @State private var known = KnownBlackHole.sagittariusA
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SimulationFrame(problem: problem) {
                BlackHoleSimulation(scene: $scene, stars: stars, shaderSource: shaderSource) { problem = $0 }
            }
            Text("Drag to move around. Pinch or use the slider to come closer.").font(.callout).foregroundStyle(.secondary)
            LabeledSlider("Distance", value: $scene.distance, in: BlackHoleScene.distances, text: "\((scene.distance / BlackHole.horizon).formatted(.number.precision(.fractionLength(1)))) horizon radii")
            LabeledSlider("Height above the disc", value: $scene.latitude, in: -89...89, text: "\(Int(scene.latitude.rounded()))°")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), alignment: .leading)], alignment: .leading, spacing: 8) {
                Toggle("Gravity bends light", isOn: $scene.bendsLight)
                Toggle("Disc of hot gas", isOn: $scene.showsDisc)
                Toggle("Motion changes its light", isOn: $scene.showsShift).disabled(!scene.showsDisc)
                Toggle("Grid instead of stars", isOn: $scene.showsGrid)
            }
            .toggleStyle(.checkbox)
            Divider()
            Picker("At the scale of", selection: $known) {
                ForEach(KnownBlackHole.all) { Text($0.name).tag($0) }
            }
            .fixedSize()
            Text("The picture is the same for every mass. Only these numbers change.").font(.callout).foregroundStyle(.secondary)
            DetailRows(rows: Self.rows(known, distance: scene.distance))
        }
    }

    /// What someone hovering at `distance` (in GM/c²) from this black hole would find, if it did not spin.
    static func rows(_ known: KnownBlackHole, distance: Double) -> [ObjectInfo.Row] {
        let hole = known.hole
        func number(_ value: Double, _ digits: Int) -> String { value.formatted(.number.precision(.fractionLength(digits))) }
        let pull = hole.stretchAtHorizon / 9.80665
        return [
            .init(label: "You hover at", value: PositionText.length(distance * hole.unit / 1_000)),
            .init(label: "Horizon radius", value: PositionText.length(hole.horizonRadius / 1_000)),
            .init(label: "Dark disc covers", value: "\(number(BlackHole.shadowAngle(from: distance) * 360 / .pi, 1))° of your view"),
            .init(label: "Your clock runs", value: "\(number((1 - BlackHole.clockRate(at: distance)) * 100, 1))% slower than far away"),
            .init(label: "Gas at the inner edge", value: "goes around in \(period(hole.orbitalPeriod(at: BlackHole.innermostOrbit)))"),
            .init(label: "Stretch at the horizon", value: pull < 0.01 ? "far too weak to feel" : "\(PositionText.large(pull)) times Earth’s gravity, head to feet"),
        ]
    }

    private static func period(_ seconds: Double) -> String {
        seconds < 1 ? "\((seconds * 1_000).formatted(.number.precision(.fractionLength(1)))) thousandths of a second" : PositionText.travelTime(seconds)
    }
}

/// The frame around a simulation, which always says that it is one.
struct SimulationFrame<Content: View>: View {
    let problem: String?
    @ViewBuilder let content: Content

    var body: some View {
        content
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay {
                if let problem {
                    ContentUnavailableView("The Simulation Is Unavailable", systemImage: "exclamationmark.triangle", description: Text(problem)).background(Theme.background)
                }
            }
            .overlay(alignment: .topLeading) {
                Text("Simulation, not a photograph")
                    .font(.callout.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.black.opacity(0.55), in: .capsule)
                    .padding(10)
                    .allowsHitTesting(false)
            }
            .clipShape(.rect(cornerRadius: 8))
    }
}

struct LabeledSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let text: String

    init(_ title: String, value: Binding<Double>, in range: ClosedRange<Double>, text: String) {
        (self.title, _value, self.range, self.text) = (title, value, range, text)
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title).frame(width: 160, alignment: .leading)
            Slider(value: $value, in: range) { Text(title) }.labelsHidden().accessibilityValue(text)
            Text(text).monospacedDigit().foregroundStyle(.secondary).frame(width: 130, alignment: .trailing)
        }
    }
}
