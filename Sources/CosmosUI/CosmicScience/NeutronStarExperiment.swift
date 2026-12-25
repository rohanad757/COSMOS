import CosmosRendering
import CosmosScience
import MetalKit
import SwiftUI

struct NeutronStarScene: SpinScene {
    static let spot = 0.25

    var star = KnownNeutronStar.j0437.star { didSet { if star != oldValue { angles = star.anglesAround() } } }
    var spin = SpinGeometry(tilt: 50, view: 70)
    var clock = SpinClock()
    var bendsLight = true
    var marksHidden = true
    var showsSpots = true
    var showsTrueSize = false
    private var angles = KnownNeutronStar.j0437.star.anglesAround()

    mutating func turn(observer: Double, star: Double, at now: Date) {
        spin.view = min(180, max(0, spin.view + observer))
        clock.move(by: star, at: now)
    }

    func picture(at turn: Double) -> NeutronStarPicture {
        var picture = NeutronStarPicture(axis: spin.axis, meridian: spin.meridian(at: turn), pole: spin.pole(at: turn), radius: star.radius,
                                         apparentRadius: bendsLight ? star.apparentRadius : star.radius,
                                         anglesAround: bendsLight ? angles : angles.indices.map { .pi / 2 * Double($0) / Double(angles.count - 1) })
        (picture.spot, picture.marksHidden, picture.showsSpots, picture.showsTrueSize) = (Self.spot, marksHidden, showsSpots, showsTrueSize)
        return picture
    }

    func draw(at now: Date, with renderer: SpinningStarRenderer, size: CGSize, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) {
        renderer.draw(picture(at: clock.turn(at: now)), size: size, scale: scale, into: pass, commands: commands)
    }
}

/// The neutron star simulation with its controls.
struct NeutronStarExperiment: View {
    let shaderSource: () throws -> String
    @State private var scene = NeutronStarScene()
    @State private var curves: (bent: [Double], straight: [Double]) = ([], [])
    @State private var problem: String?

    /// Everything that changes the curves.
    private struct Setting: Equatable { let star: NeutronStar, spin: SpinGeometry }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SimulationFrame(problem: problem) {
                SpinSimulation(scene: $scene, label: "Simulated neutron star", shaderSource: shaderSource) { problem = $0 }
            }
            Text("Drag up or down to look from another angle. Orange marks the part of the surface that would be hidden behind the edge if gravity did not bend light.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SpinControls(clock: $scene.clock)
            HStack {
                Text("Measured stars").frame(width: 160, alignment: .leading)
                ForEach(KnownNeutronStar.measured) { known in Button(known.shortName) { scene.star = known.star }.help(known.name) }
            }
            LabeledSlider("Mass", value: $scene.star.mass, in: NeutronStar.masses, text: "\(scene.star.mass.formatted(.number.precision(.fractionLength(2)))) Suns")
            LabeledSlider("Radius", value: $scene.star.radius, in: NeutronStar.radii, text: "\(scene.star.radius.formatted(.number.precision(.fractionLength(1)))) km")
            LabeledSlider("You look from", value: $scene.spin.view, in: 0...180, text: "\(Int(scene.spin.view.rounded()))° from the pole")
            LabeledSlider("Hot spots", value: $scene.spin.tilt, in: 0...90, text: "\(Int(scene.spin.tilt.rounded()))° from the pole").disabled(!scene.showsSpots)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), alignment: .leading)], alignment: .leading, spacing: 8) {
                Toggle("Gravity bends light", isOn: $scene.bendsLight)
                Toggle("Mark the hidden part", isOn: $scene.marksHidden)
                Toggle("Hot spots", isOn: $scene.showsSpots)
                Toggle("Outline of the true size", isOn: $scene.showsTrueSize)
            }
            .toggleStyle(.checkbox)
            if scene.showsSpots, !curves.bent.isEmpty {
                Text("X-rays received from the hot spots").fontWeight(.medium)
                SignalPlot(curves: [.init(values: curves.straight, colour: .secondary, isDashed: true), .init(values: curves.bent, colour: Theme.accent)], clock: scene.clock,
                           description: "X-ray brightness during one turn. It falls to \(Self.least(curves.bent)) of its maximum, and to \(Self.least(curves.straight)) without gravity.")
                Text("Solid: with gravity, falling to \(Self.least(curves.bent)) of the maximum. Dashed: without, falling to \(Self.least(curves.straight)). Astronomers fit such curves to find a star’s size.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            DetailRows(rows: Self.rows(scene.star))
        }
        .onAppear { scene.clock = .automatic }
        .task(id: Setting(star: scene.star, spin: scene.spin)) {
            // Only once the sliders rest for a moment.
            if !curves.bent.isEmpty { try? await Task.sleep(for: .milliseconds(60)) }
            guard !Task.isCancelled else { return }
            let result = await Self.curves(scene.star, scene.spin)
            if !Task.isCancelled { curves = result }
        }
    }

    /// Each relative to its own maximum.
    @concurrent private static func curves(_ star: NeutronStar, _ spin: SpinGeometry) async -> (bent: [Double], straight: [Double]) {
        func scaled(_ values: [Double]) -> [Double] { values.max().map { most in most > 0 ? values.map { $0 / most } : values } ?? [] }
        return (scaled(star.lightCurve(of: spin, spot: NeutronStarScene.spot)), scaled(star.lightCurve(of: spin, spot: NeutronStarScene.spot, bendsLight: false)))
    }

    private static func least(_ values: [Double]) -> String { "\(Int(((values.min() ?? 1) * 100).rounded()))%" }

    static func rows(_ star: NeutronStar) -> [ObjectInfo.Row] {
        func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
        // A teaspoon holds 5 ml.
        return [
            .init(label: "You see at once", value: "\(percent(star.visibleShare)) of the surface, instead of 50%"),
            .init(label: "Radius looks like", value: "\(star.apparentRadius.formatted(.number.precision(.fractionLength(1)))) km from far away"),
            .init(label: "Gravity on the surface", value: "\(PositionText.large(star.surfaceGravity / 9.80665)) times Earth’s"),
            .init(label: "Speed to escape", value: "\(percent(star.escapeSpeed)) of the speed of light"),
            .init(label: "A clock there runs", value: "\(percent(1 - star.clockRate)) slower than far away"),
            .init(label: "A teaspoon of it", value: "\(PositionText.large(star.density * 5e-6 / 1_000)) tonnes, on average"),
        ]
    }
}
