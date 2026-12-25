import CoreGraphics
import CosmosRendering
import CosmosScience
import Foundation
import simd
import Testing

private let shader = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Resources/Shaders/Science.metal")
private let size = CGSize(width: 900, height: 600)
private let flux = stride(from: 6.0, to: 20, by: 0.01).map(BlackHole.discFlux).max()!

@MainActor private func makeRenderer(_ stars: [(direction: SIMD3<Double>, appearance: SIMD4<Float>)] = []) throws -> ScienceRenderer {
    try ScienceRenderer(context: MetalContext(shaderSource: String(contentsOf: shader, encoding: .utf8)), stars: stars)
}

private func save(_ pixels: [UInt8], _ name: String) throws {
    guard let folder = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] else { return }
    try Data(pixels).write(to: URL(filePath: folder).appending(path: "sci-\(name).bgra"))
}

@MainActor @Suite struct BlackHoleRendererTests {
    /// Red + green + blue along the middle row, from the centre to the right.
    private func middleRow(_ pixels: [UInt8]) -> [Int] {
        let width = Int(size.width) * 2, row = Int(size.height)
        return (width / 2..<width).map { x in (0..<3).reduce(0) { $0 + Int(pixels[(row * width + x) * 4 + $1]) } }
    }

    /// The dark disc on the picture has the size of Synge's formula. Without bending it is the plain horizon.
    @Test(arguments: [6.0, 15, 50])
    func darkDiscHasItsCalculatedSize(distance: Double) throws {
        let renderer = try makeRenderer()
        var scene = BlackHoleScene(greatestFlux: flux)
        scene.distance = distance
        scene.showsDisc = false
        scene.showsGrid = true
        scene.fieldOfView = 100
        let focal = size.height / tan(50 * .pi / 180)
        for bends in [true, false] {
            scene.bendsLight = bends
            let row = middleRow(try renderer.render(scene, samples: 1, size: size, scale: 2).pixels)
            let edge = Double(try #require(row.firstIndex { $0 > 0 }))
            let expected = tan(bends ? BlackHole.shadowAngle(from: distance) : asin(2 / distance)) * focal
            #expect(abs(edge - expected) < 1.5, "\(distance), \(bends): \(edge), \(expected)")
        }
    }

    /// A star behind the hole appears where the reference calculation in Swift bends its light to, on both sides.
    @Test(arguments: [0.25, 0.5, 0.8])
    func starsAppearWhereTheReferenceSays(offset: Double) throws {
        var scene = BlackHoleScene(greatestFlux: flux)
        scene.longitude = 0
        scene.latitude = 0
        scene.distance = 30
        scene.showsDisc = false
        scene.fieldOfView = 90
        // The observer is on the x axis, so the star lies almost along -x, turned towards the right-hand side (+y).
        let star = SIMD3(-cos(offset), sin(offset), 0)
        let renderer = try makeRenderer([(star, SIMD4(1, 1, 1, -1))])
        let row = middleRow(try renderer.render(scene, samples: 1, size: size, scale: 2).pixels)
        let peak = Double(try #require(row.indices.max { row[$0] < row[$1] })) + 0.5
        let sight = atan(peak / (size.height / tan(45 * .pi / 180)))
        guard case .escaped(let angle) = LightPath(from: 30, angle: .pi - sight).end else { Issue.record("captured"); return }
        #expect(row.max()! > 300 && abs(angle - (.pi - offset)) < 0.006, "\(angle), \(Double.pi - offset)")
        #expect(sight > offset) // pushed outwards
    }

    /// The upper side of the far half of the disc shows above the hole, and the side that turns towards us is brighter.
    @Test func discLooksAsPredicted() throws {
        let renderer = try makeRenderer()
        var scene = BlackHoleScene(greatestFlux: flux)
        scene.latitude = 8
        func halves(_ scene: BlackHoleScene) throws -> (left: Double, right: Double, above: Int) {
            let pixels = try renderer.render(scene, samples: 1, size: size, scale: 1).pixels, width = Int(size.width), height = Int(size.height)
            func light(_ x: Int, _ y: Int) -> Int { (0..<3).reduce(0) { $0 + Int(pixels[(y * width + x) * 4 + $1]) } }
            var sides = (0.0, 0.0)
            for y in 0..<height { for x in 0..<width { if x < width / 2 { sides.0 += Double(light(x, y)) } else { sides.1 += Double(light(x, y)) } } }
            // Just outside the dark disc, straight above the hole.
            let edge = Int(tan(BlackHole.shadowAngle(from: scene.distance)) * Double(height) / 2 / tan(30 * .pi / 180))
            return (sides.0, sides.1, light(width / 2, height / 2 - edge - 25))
        }
        let shifted = try halves(scene)
        #expect(shifted.left > shifted.right * 1.3 && shifted.above > 60)
        scene.showsShift = false
        let plain = try halves(scene)
        #expect(abs(plain.left / plain.right - 1) < 0.02)
        scene.bendsLight = false
        #expect(try halves(scene).above < 60)
    }

    @Test func isFastEnough() throws {
        let renderer = try makeRenderer()
        var scene = BlackHoleScene(greatestFlux: flux)
        for name in ["edge", "tilted", "near", "grid", "straight"] {
            switch name {
            case "edge": scene.latitude = 6
            case "tilted": scene.latitude = 25
            case "near": scene.distance = 8
            case "grid": (scene.distance, scene.showsDisc, scene.showsGrid) = (28, false, true)
            default: (scene.showsDisc, scene.showsGrid, scene.bendsLight) = (true, false, false)
            }
            // The best of four, because the graphics chip starts at a low clock speed and other tests share it.
            let quick = try (0..<4).map { _ in try renderer.render(scene, samples: 1, size: size, scale: 2).gpuTime }.min()!, fine = try renderer.render(scene, size: size, scale: 2)
            print("HOLE \(name) 1 sample \(quick * 1_000) ms, 4 samples \(fine.gpuTime * 1_000) ms")
            #expect(quick < 0.014)
            try save(fine.pixels, "hole-\(name)")
        }
    }
}

@MainActor @Suite struct LensRendererTests {
    private func light(_ scene: LensScene) throws -> [Double] {
        let pixels = try makeRenderer().render(scene, size: size, scale: 1).pixels
        return stride(from: 0, to: pixels.count, by: 4).map { (i: Int) -> Double in
            let sum: Int = Int(pixels[i]) + Int(pixels[i + 1]) + Int(pixels[i + 2])
            return Double(sum)
        }
    }

    /// A small star behind a point mass shows its two images at the calculated places.
    @Test func imagesAppearAtTheirCalculatedPlaces() throws {
        var scene = LensScene()
        scene.isGalaxy = false
        scene.showsLens = false
        scene.marksSource = false
        scene.source = SIMD2(0.5, 0)
        scene.sourceSize = 0.06
        let half = 550.0 // the brightness of half-covered pixels
        let pixels = try light(scene), width = Int(size.width), scale = size.height / scene.height, images = GravitationalLens.pointImages(offset: 0.5)
        let row = (0..<width).filter { pixels[Int(size.height) / 2 * width + $0] > half }.map { (Double($0) + 0.5 - size.width / 2) / scale }
        let right = row.filter { $0 > 0 }, left = row.filter { $0 < 0 }
        #expect(abs(right.reduce(0, +) / Double(right.count) - images.outer) < 0.02 && abs(left.reduce(0, +) / Double(left.count) - images.inner) < 0.02)
        // An evenly bright star keeps its brightness, so the area grows as the light does.
        let area = Double(pixels.count { $0 > half }) / (.pi * pow(scene.sourceSize * scale, 2))
        #expect(abs(area / images.magnification - 1) < 0.1, "\(area), \(images.magnification)")
        scene.bendsLight = false
        #expect(abs(Double(try light(scene).count { $0 > half }) / (.pi * pow(scene.sourceSize * scale, 2)) - 1) < 0.15)
    }

    /// Exactly behind a round galaxy: a full ring at one Einstein radius. Behind a long one: four separate images.
    @Test func ringAndCross() throws {
        var scene = LensScene()
        scene.showsLens = false
        scene.marksSource = false
        scene.source = .zero
        scene.sourceSize = 0.05
        func around(_ scene: LensScene) throws -> [Bool] {
            let pixels = try light(scene), scale = size.height / scene.height, width = Int(size.width)
            return (0..<360).map { degree in
                let angle = Double(degree) * .pi / 180
                return stride(from: 0.6, to: 1.5, by: 0.01).contains { (r: Double) -> Bool in
                    let y = Int(size.height / 2 - r * sin(angle) * scale), x = Int(size.width / 2 + r * cos(angle) * scale)
                    return pixels[y * width + x] > 350
                }
            }
        }
        scene.roundness = 1
        #expect(try around(scene).allSatisfy { $0 })
        scene.roundness = 0.6
        let cross = try around(scene)
        #expect(zip(cross, cross[1...] + cross[..<1]).count { !$0 && $1 } == 4)
    }

    @Test func drawsSnapshots() throws {
        let renderer = try makeRenderer()
        var scene = LensScene()
        for name in ["arcs", "ring", "cross", "star"] {
            switch name {
            case "arcs": scene.source = SIMD2(0.25, 0.1)
            case "ring": (scene.source, scene.roundness) = (.zero, 1)
            case "cross": (scene.roundness, scene.sourceSize) = (0.65, 0.05)
            default: (scene.isGalaxy, scene.source, scene.sourceSize, scene.showsRing) = (false, SIMD2(0.3, 0.1), 0.08, true)
            }
            let result = try renderer.render(scene, size: size, scale: 2)
            print("LENS \(name) \(result.gpuTime * 1_000) ms")
            #expect(result.gpuTime < 0.01)
            try save(result.pixels, "lens-\(name)")
        }
    }
}
