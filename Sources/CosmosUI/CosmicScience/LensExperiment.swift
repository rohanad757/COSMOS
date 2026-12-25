import CosmosRendering
import CosmosScience
import SwiftUI

/// The lens simulation with its controls.
struct LensExperiment: View {
    let shaderSource: () throws -> String
    @State private var scene = LensScene()
    @State private var magnification: Double?
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SimulationFrame(problem: problem) {
                LensSimulation(scene: $scene, shaderSource: shaderSource) { problem = $0 }
            }
            Text("Drag to move the light source. The green cross marks where it really is.").font(.callout).foregroundStyle(.secondary)
            HStack {
                Text("Show").frame(width: 60, alignment: .leading)
                Button("Full Ring") { show(galaxy: true, roundness: 1, source: .zero, size: 0.12) }
                Button("Arcs") { show(galaxy: true, roundness: 0.8, source: SIMD2(0.25, 0.1), size: 0.16) }
                Button("Four Images") { show(galaxy: true, roundness: 0.65, source: .zero, size: 0.05) }
                Button("Microlensing") { show(galaxy: false, roundness: scene.roundness, source: SIMD2(0.3, 0.1), size: 0.08) }
            }
            Picker("Lens", selection: $scene.isGalaxy) {
                Text("Galaxy").tag(true)
                Text("Star or black hole").tag(false)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            LabeledSlider("Roundness of the galaxy", value: $scene.roundness, in: 0.4...1, text: "\(Int((scene.roundness * 100).rounded()))%").disabled(!scene.isGalaxy)
            LabeledSlider("Size of the source", value: $scene.sourceSize, in: 0.03...0.4, text: "\(scene.sourceSize.formatted(.number.precision(.fractionLength(2)))) Einstein radii")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), alignment: .leading)], alignment: .leading, spacing: 8) {
                Toggle("Gravity bends light", isOn: $scene.bendsLight)
                Toggle("Show the lens", isOn: $scene.showsLens)
                Toggle("Show the Einstein radius", isOn: $scene.showsRing)
                Toggle("Mark the source", isOn: $scene.marksSource)
            }
            .toggleStyle(.checkbox)
            Divider()
            DetailRows(rows: [
                .init(label: "Source is off centre by", value: "\(offset.formatted(.number.precision(.fractionLength(2)))) Einstein radii"),
                .init(label: "Light received", value: Self.text(magnification: scene.bendsLight ? magnification : 1)),
            ])
        }
        .task(id: scene) {
            // Only once the source rests for a moment.
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let result = await Self.magnification(of: scene)
            if !Task.isCancelled { magnification = result }
        }
    }

    private var offset: Double { (scene.source.x * scene.source.x + scene.source.y * scene.source.y).squareRoot() }

    private func show(galaxy: Bool, roundness: Double, source: SIMD2<Double>, size: Double) {
        (scene.isGalaxy, scene.roundness, scene.source, scene.sourceSize, scene.bendsLight) = (galaxy, roundness, source, size, true)
    }

    /// The galaxy in the picture has arms; a smooth round one of about the same size stands in for it.
    @concurrent static func magnification(of scene: LensScene) async -> Double {
        let lens = scene.isGalaxy ? GravitationalLens.galaxy(roundness: scene.roundness) : .point
        return lens.magnification(ofSourceAt: scene.source, size: scene.sourceSize, source: scene.isGalaxy ? .smooth : .disc)
    }

    static func text(magnification: Double?) -> String {
        guard let magnification else { return "…" }
        return abs(magnification - 1) < 0.005 ? "As much as without the lens" : "About \(magnification.formatted(.number.precision(.significantDigits(2)))) times as much as without the lens"
    }
}
