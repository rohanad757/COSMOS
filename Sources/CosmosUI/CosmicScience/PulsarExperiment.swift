import CosmosRendering
import CosmosScience
import MetalKit
import SwiftUI

struct PulsarScene: SpinScene {
    var beam = PulsarBeam(spin: SpinGeometry(tilt: 45, view: 50), radius: 10)
    var clock = SpinClock()
    var showsBeams = true
    var showsField = true
    var showsAxis = true

    mutating func turn(observer: Double, star: Double, at now: Date) {
        beam.spin.view = min(180, max(0, beam.spin.view + observer))
        clock.move(by: star, at: now)
    }

    func picture(at turn: Double) -> PulsarPicture {
        let spin = beam.spin
        var picture = PulsarPicture(axis: spin.axis, meridian: spin.meridian(at: turn), pole: spin.pole(at: turn), side: spin.side(at: turn),
                                    beamRadius: beam.radius * .pi / 180, brightness: min(1, beam.brightness(at: turn)))
        (picture.showsBeams, picture.showsField, picture.showsAxis) = (showsBeams, showsField, showsAxis)
        return picture
    }

    func draw(at now: Date, with renderer: SpinningStarRenderer, size: CGSize, scale: Double, into pass: MTLRenderPassDescriptor, commands: any MTLCommandBuffer) {
        renderer.draw(picture(at: clock.turn(at: now)), size: size, scale: scale, into: pass, commands: commands)
    }
}

/// The pulsar simulation with its controls and what they mean for a real pulsar.
struct PulsarExperiment: View {
    /// For speeds at the equator. Measured radii lie around it.
    static let assumedRadius = 12.0

    let shaderSource: () throws -> String
    @State private var scene = PulsarScene()
    @State private var known = KnownPulsar.crab
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SimulationFrame(problem: problem) {
                SpinSimulation(scene: $scene, label: "Simulated pulsar", shaderSource: shaderSource) { problem = $0 }
            }
            Text("Drag up or down to look from another angle. You receive a pulse whenever a beam sweeps over you.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SpinControls(clock: $scene.clock)
            HStack {
                Text("Show").frame(width: 160, alignment: .leading)
                Button("One Pulse") { show(tilt: 45, view: 50, radius: 10) }
                Button("Two Pulses") { show(tilt: 85, view: 88, radius: 10) }
                Button("Always On") { show(tilt: 8, view: 6, radius: 20) }
                Button("Missed") { show(tilt: 30, view: 80, radius: 10) }
            }
            LabeledSlider("Tilt of the magnet", value: $scene.beam.spin.tilt, in: 0...90, text: "\(Int(scene.beam.spin.tilt.rounded()))° from the axis")
            LabeledSlider("You look from", value: $scene.beam.spin.view, in: 0...180, text: "\(Int(scene.beam.spin.view.rounded()))° from the axis")
            LabeledSlider("Width of a beam", value: $scene.beam.radius, in: 5...30, text: "\(Int((2 * scene.beam.radius).rounded()))°")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), alignment: .leading)], alignment: .leading, spacing: 8) {
                Toggle("Radio beams", isOn: $scene.showsBeams)
                Toggle("Magnetic field", isOn: $scene.showsField)
                Toggle("Spin axis", isOn: $scene.showsAxis)
            }
            .toggleStyle(.checkbox)
            Text("Radio waves received").fontWeight(.medium)
            SignalPlot(curves: [.init(values: (0..<360).map { min(1, scene.beam.brightness(at: Double($0) / 360)) }, colour: Theme.accent)], clock: scene.clock, description: Self.pulses(scene.beam))
            Text(Self.pulses(scene.beam)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Picker("If it were", selection: $known) {
                ForEach(KnownPulsar.all) { Text($0.name).tag($0) }
            }
            .fixedSize()
            Text("The angles above are not those of this pulsar. Only these numbers belong to it.").font(.callout).foregroundStyle(.secondary)
            DetailRows(rows: Self.rows(known))
        }
        .onAppear { scene.clock = .automatic }
    }

    private func show(tilt: Double, view: Double, radius: Double) { scene.beam = PulsarBeam(spin: SpinGeometry(tilt: tilt, view: view), radius: radius) }

    static func pulses(_ beam: PulsarBeam) -> String {
        let (near, far) = beam.durations
        func percent(_ part: Double) -> String { "\((part * 100).formatted(.number.precision(.significantDigits(1...2))))%" }
        if near >= 1 || far >= 1 { return "A beam always points at you, so the signal never stops." }
        return switch (near > 0, far > 0) {
        case (true, true): "Two pulses per turn, one from each pole. They last \(percent(near)) and \(percent(far)) of a turn."
        case (true, false), (false, true): "One pulse per turn, lasting \(percent(max(near, far))) of it. The other beam misses you."
        case (false, false): "No pulses: both beams miss you. Many real pulsars escape notice this way."
        }
    }

    static func rows(_ known: KnownPulsar) -> [ObjectInfo.Row] {
        let pulsar = known.pulsar, slower = SpinClock.secondsPerTurn / pulsar.period
        func number(_ value: Double) -> String { PositionText.large(value) }
        let speed = pulsar.equatorSpeed(radius: assumedRadius)
        return [
            .init(label: "One turn takes", value: period(pulsar.period)),
            .init(label: "This picture is", value: slower >= 1 ? "\(slower.formatted(.number.precision(.significantDigits(2)))) times slower" : "\((1 / slower).formatted(.number.precision(.significantDigits(2)))) times faster"),
            .init(label: "Equator moves at", value: "about \(number(speed.rounded(toDigits: 2))) km/s, if the radius is \(Int(assumedRadius)) km"),
            .init(label: "Magnetic field", value: pulsar.magneticField.map { "about \(number($0.rounded(toDigits: 2))) tesla" } ?? "not known"),
            .init(label: "Age from slowing", value: pulsar.age.map { "about \(number($0.rounded(toDigits: 2))) years" } ?? "not known"),
            .init(label: "Power set free", value: pulsar.power.map { power in
                let suns = power / Physics.sunPower
                return suns >= 0.1 ? "\(number(suns.rounded(toDigits: 2))) times the Sun’s light" : "\((suns * 100).formatted(.number.precision(.significantDigits(2))))% of the Sun’s light"
            } ?? "not known"),
        ]
    }

    static func period(_ seconds: Double) -> String {
        seconds < 1 ? "\((seconds * 1_000).formatted(.number.precision(.significantDigits(4)))) thousandths of a second" : "\(seconds.formatted(.number.precision(.significantDigits(4)))) seconds"
    }
}

extension Double {
    /// For estimates that are good to a few digits at most.
    func rounded(toDigits digits: Int) -> Double {
        guard self != 0 else { return 0 }
        let size = pow(10, Double(digits - 1) - log10(abs(self)).rounded(.down))
        return (self * size).rounded() / size
    }
}
