import CoreGraphics
import CosmosRendering
import CosmosScience
import Foundation
import simd
import Testing

private let shaders = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources/Shaders")
private let size = CGSize(width: 900, height: 600)

@MainActor private func makeRenderer() throws -> SpinningStarRenderer {
    let source = try ["Science.metal", "ScienceStars.metal"].map { try String(contentsOf: shaders.appending(path: $0), encoding: .utf8) }.joined()
    return try SpinningStarRenderer(context: MetalContext(shaderSource: source))
}

private func save(_ pixels: [UInt8], _ name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] else { return }
    try Data(pixels).write(to: URL(filePath: folder).appending(path: "sci-\(name).bgra"))
}

private func picture(_ star: NeutronStar, _ spin: SpinGeometry, turn: Double, bends: Bool = true) -> NeutronStarPicture {
    NeutronStarPicture(axis: spin.axis, meridian: spin.meridian(at: turn), pole: spin.pole(at: turn), radius: star.radius, apparentRadius: bends ? star.apparentRadius : star.radius,
                       anglesAround: bends ? star.anglesAround() : (0..<257).map { .pi / 2 * Double($0) / 256 })
}

private func picture(_ beam: PulsarBeam, turn: Double) -> PulsarPicture {
    PulsarPicture(axis: beam.spin.axis, meridian: beam.spin.meridian(at: turn), pole: beam.spin.pole(at: turn), side: beam.spin.side(at: turn),
                  beamRadius: beam.radius * .pi / 180, brightness: beam.brightness(at: turn))
}

@MainActor @Suite struct NeutronStarPictureTests {
    private let star = NeutronStar(mass: 2.073, radius: 12.49), pixels = 1_200 / NeutronStarPicture.height

    /// The least blue-tinted, brightest places are the hot spots. Returns the middle of those pixels, in km from the centre.
    private func spotPlace(_ image: [UInt8]) -> (place: SIMD2<Double>, count: Int) {
        var sum = SIMD2<Double>.zero, count = 0
        for y in 0..<1_200 { for x in 0..<1_800 where image[(y * 1_800 + x) * 4 + 2] > 225 { sum += SIMD2(Double(x) + 0.5 - 900, 600 - Double(y) - 0.5); count += 1 } }
        return (count == 0 ? .zero : sum / Double(count) / pixels, count)
    }

    @Test(arguments: [true, false]) func discHasItsCalculatedSize(bends: Bool) throws {
        var picture = picture(star, SpinGeometry(tilt: 40, view: 60), turn: 0.1, bends: bends)
        picture.showsSpots = false
        let image = try makeRenderer().render(picture, size: size, scale: 2).pixels
        let lit = (0..<1_200).filter { image[($0 * 1_800 + 900) * 4] > 40 }.count
        #expect(abs(Double(lit) / pixels / 2 - (bends ? star.apparentRadius : star.radius)) < 0.06)
    }

    /// A small spot 110° around the star, on its far side, shows where the step-by-step path of light says, and only with gravity.
    @Test func aSpotOnTheFarSideIsSeen() throws {
        let renderer = try makeRenderer(), around = 110 * Double.pi / 180
        var bent = picture(star, SpinGeometry(tilt: 90, view: 90), turn: 110 / 360.0)
        bent.spot = 0.06
        // The opposite spot is 70° around, to the left; compare only the right half.
        func right(_ image: [UInt8]) -> [UInt8] { image.indices.map { $0 / 4 % 1_800 < 900 ? 0 : image[$0] } }
        let seen = spotPlace(right(try renderer.render(bent, size: size, scale: 2).pixels))
        var low = 0.0, high = Double.pi / 2
        for _ in 0..<40 {
            let middle = (low + high) / 2
            guard case .escaped(let angle) = LightPath(from: 2 / star.compactness, angle: middle).end else { Issue.record("captured"); return }
            if angle < around { low = middle } else { high = middle }
        }
        #expect(seen.count > 100 && abs(seen.place.x - star.apparentRadius * sin(low)) < 0.12 && abs(seen.place.y) < 0.1, "\(seen.place.x) \(seen.place.y) \(seen.count), \(star.apparentRadius * sin(low))")
        var straight = picture(star, SpinGeometry(tilt: 90, view: 90), turn: 110 / 360.0, bends: false)
        straight.spot = 0.06
        #expect(spotPlace(right(try renderer.render(straight, size: size, scale: 2).pixels)).count == 0)
    }

    @Test func pictures() throws {
        let renderer = try makeRenderer(), spin = SpinGeometry(tilt: 50, view: 70)
        var seen = picture(star, spin, turn: 0.12)
        seen.showsTrueSize = true
        try save(try renderer.render(seen, size: size, scale: 2).pixels, "neutron")
        try save(try renderer.render(picture(star, spin, turn: 0.12, bends: false), size: size, scale: 2).pixels, "neutron-flat")
        let time = try (0..<4).map { _ in try renderer.render(seen, size: size, scale: 2).gpuTime }.min()!
        print("GPU neutron star \(time * 1_000) ms")
        #expect(time < 0.008)
    }
}

@MainActor @Suite struct PulsarPictureTests {
    private func light(_ image: [UInt8], _ x: Int, _ y: Int) -> Int { (0..<3).reduce(0) { $0 + Int(image[(y * 1_800 + x) * 4 + $1]) } }

    /// Seen from the side, the beam is brightest along the magnetic axis and has its stated width.
    @Test func beamLiesAlongTheMagneticAxis() throws {
        let beam = PulsarBeam(spin: SpinGeometry(tilt: 90, view: 90), radius: 12)
        var side = picture(beam, turn: 0.25)
        (side.showsField, side.showsAxis) = (false, false)
        let image = try makeRenderer().render(side, size: size, scale: 2).pixels
        // 3 star radii to the right of the middle, along a column.
        let perRadius = 1_200 / PulsarPicture.height, column = 900 + Int(3 * perRadius), values = (0..<1_200).map { light(image, column, $0) }
        let top = values.max()!, flat = values.indices.filter { values[$0] >= top - 3 }, peak = flat.reduce(0, +) / flat.count
        #expect(abs(peak - 600) < 4 && values[600] > 150 && values[600 - Int(3 * perRadius * tan(24 * .pi / 180))] < 40, "\(peak) \(values[600]) \(values[600 - Int(3 * perRadius * tan(24 * .pi / 180))])")
    }

    /// The picture flashes when, and only when, the calculated signal does.
    @Test func flashesTogetherWithTheSignal() throws {
        let renderer = try makeRenderer(), beam = PulsarBeam(spin: SpinGeometry(tilt: 45, view: 50), radius: 10)
        func whole(_ turn: Double) throws -> Double {
            let image = try renderer.render(picture(beam, turn: turn), size: CGSize(width: 300, height: 200), scale: 1).pixels
            return Double(image.reduce(0) { $0 + Int($1) })
        }
        let peak = try whole(0), others = try [0.1, 0.25, 0.5, 0.75].map(whole)
        #expect(peak > 1.25 * others.max()!, "\(peak) \(others)")
    }

    @Test func pictures() throws {
        let renderer = try makeRenderer(), beam = PulsarBeam(spin: SpinGeometry(tilt: 45, view: 60), radius: 10)
        for (name, turn) in [("side", 0.3), ("flash", 0.01), ("back", 0.55)] { try save(try renderer.render(picture(beam, turn: turn), size: size, scale: 2).pixels, "pulsar-\(name)") }
        let time = try (0..<4).map { _ in try renderer.render(picture(beam, turn: 0.3), size: size, scale: 2).gpuTime }.min()!
        print("GPU pulsar \(time * 1_000) ms")
        #expect(time < 0.012)
    }
}

@Suite struct SpinClockTests {
    @Test func runsStopsAndContinues() {
        let start = Date(timeIntervalSince1970: 1_000)
        var clock = SpinClock()
        clock.run(true, at: start)
        #expect(abs(clock.turn(at: start + 1) - 0.25) < 1e-9 && abs(clock.turn(at: start + 9) - 0.25) < 1e-9)
        clock.run(false, at: start + 1)
        #expect(!clock.isRunning && abs(clock.turn(at: start + 100) - 0.25) < 1e-9)
        clock.set(turn: 1.75)
        clock.run(true, at: start)
        #expect(abs(clock.turn(at: start + 2) - 0.25) < 1e-9)
    }
}
