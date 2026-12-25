import CoreGraphics
import CosmosRendering
import Foundation
import simd
import Testing

private let skyShader = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Resources/Shaders")
private let size = CGSize(width: 640, height: 400)

private func angle(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { 2 * asin(simd_length(a - b) / 2) * 180 / .pi }

@Suite struct SkyCameraTests {
    @Test(arguments: [0.1, 5, 60, 130])
    func projectionCanBeReversed(fieldOfView: Double) throws {
        let camera = SkyCamera(longitude: 200, latitude: 35, fieldOfView: fieldOfView)
        for point in [CGPoint(x: 0, y: 0), CGPoint(x: 320, y: 200), CGPoint(x: 639, y: 13)] {
            let back = try #require(camera.project(camera.direction(at: point, in: size), in: size))
            #expect(hypot(back.x - point.x, back.y - point.y) < 1e-6)
        }
        let top = camera.direction(at: CGPoint(x: 320, y: 0), in: size), bottom = camera.direction(at: CGPoint(x: 320, y: 400), in: size)
        #expect(abs(angle(top, bottom) - fieldOfView) < 1e-9)
    }

    /// Seen from inside the sky with north up, right ascension grows to the left.
    @Test func directionsAreNotMirrored() throws {
        let camera = SkyCamera(longitude: 10, latitude: 0, fieldOfView: 60)
        #expect(try #require(camera.project(SkyCamera.direction(longitude: 20, latitude: 0), in: size)).x < 320)
        #expect(try #require(camera.project(SkyCamera.direction(longitude: 10, latitude: 10), in: size)).y < 200)
        #expect(camera.project(SkyCamera.direction(longitude: 190, latitude: 0), in: size) == nil)
    }

    @Test func draggingAndZoomingHoldThePointUnderThePointer() throws {
        let start = CGPoint(x: 300, y: 210), end = CGPoint(x: 330, y: 190)
        var camera = SkyCamera(longitude: 50, latitude: 20, fieldOfView: 40)
        var held = camera.direction(at: start, in: size)
        camera.drag(from: start, to: end, in: size)
        var now = try #require(camera.project(held, in: size))
        #expect(hypot(now.x - end.x, now.y - end.y) < 1.5)
        held = camera.direction(at: end, in: size)
        camera.zoom(by: 1.1, around: end, in: size)
        now = try #require(camera.project(held, in: size))
        #expect(hypot(now.x - end.x, now.y - end.y) < 1)
    }

    @Test func staysWithinItsLimits() {
        var camera = SkyCamera(longitude: -30, latitude: 120, fieldOfView: 1_000)
        #expect(camera.longitude == 330 && camera.latitude == 90 && camera.fieldOfView == 130)
        camera.setFieldOfView(0)
        #expect(camera.fieldOfView == 0.1)
    }
}

@Suite struct StarColourTests {
    /// The Sun's B - V of 0.65 should give roughly its 5,772 K; hot stars are blue, cool ones red.
    @Test func followsTemperature() {
        #expect(abs(StarColour.temperature(colourIndex: 0.65) - 5_772) < 100)
        let hot = StarColour.linearRGB(colourIndex: -0.2), cool = StarColour.linearRGB(colourIndex: 1.8)
        #expect(hot.z > hot.x && cool.x > cool.z)
        #expect(StarColour.linearRGB(colourIndex: nil) == SIMD3(1, 1, 1))
    }
}

@MainActor @Suite struct SkyRendererTests {
    private func renderer(_ stars: [(SIMD3<Double>, magnitude: Float)]) throws -> SkyRenderer {
        let context = try MetalContext(shaderSource: ShaderSource.sky.text(in: skyShader))
        let renderer = try SkyRenderer(context: context, stars: stars.map { SIMD4(1, 1, 1, $0.magnitude) })
        renderer.setDirections(stars.map { SIMD3<Float>($0.0) })
        return renderer
    }

    private func scene(_ camera: SkyCamera, horizontal: Bool = false, ground: Bool = false) -> SkyScene {
        SkyScene(camera: camera, fromICRS: matrix_identity_double3x3, toEquatorial: matrix_identity_double3x3,
                 isHorizontal: horizontal, showsGround: ground, faintestMagnitude: 6)
    }

    /// Green values, row by row.
    private func green(_ renderer: SkyRenderer, _ scene: SkyScene, scale: Double = 2) throws -> (values: [Double], width: Int) {
        let pixels = try renderer.render(scene, size: size, scale: scale).pixels
        return (stride(from: 1, to: pixels.count, by: 4).map { Double(pixels[$0]) }, Int(size.width * scale))
    }

    /// The centre of light in points.
    private func centroid(_ image: (values: [Double], width: Int), scale: Double = 2) -> CGPoint {
        var x = 0.0, y = 0.0, total = 0.0
        for (index, value) in image.values.enumerated() where value > 60 {
            x += (Double(index % image.width) + 0.5) * value
            y += (Double(index / image.width) + 0.5) * value
            total += value
        }
        return CGPoint(x: x / total / scale, y: y / total / scale)
    }

    /// The GPU and the CPU must agree on where a star is, from the widest view to the closest.
    @Test(arguments: [0.1, 1, 30, 130])
    func starsAppearWhereTheCameraSaysTheyAre(fieldOfView: Double) throws {
        let camera = SkyCamera(longitude: 123.4, latitude: 41, fieldOfView: fieldOfView)
        let star = camera.direction(at: CGPoint(x: 170.3, y: 310.1), in: size)
        let found = centroid(try green(renderer([(star, magnitude: 1)]), scene(camera)))
        #expect(hypot(found.x - 170.3, found.y - 310.1) < 0.1)
    }

    /// A line must pass through the points the camera gives for its ends and middle, and only when it is switched on.
    @Test(arguments: [2, 60])
    func linesJoinTheirEnds(fieldOfView: Double) throws {
        let camera = SkyCamera(longitude: 200, latitude: 50, fieldOfView: fieldOfView)
        let points = [CGPoint(x: 200, y: 100), CGPoint(x: 440, y: 300)]
        let renderer = try renderer([(SIMD3(-1, 0, 0), magnitude: 9)])
        renderer.setLines(figures: points.map { SIMD3<Float>(camera.direction(at: $0, in: size)) }, borders: [])
        var scene = scene(camera)
        let dark = try green(renderer, scene).values
        scene.figureOpacity = 1
        let image = try green(renderer, scene)
        func light(_ x: Double, _ y: Double) -> Double { image.values[Int(y * 2) * image.width + Int(x * 2)] - dark[Int(y * 2) * image.width + Int(x * 2)] }
        #expect(light(320, 200) > 40 && light(260, 150) > 40 && light(380, 250) > 40)
        #expect(light(320, 190) == 0 && light(190, 92) == 0 && light(450, 308) == 0)
    }

    /// Outline on the ellipse, nothing inside or outside it; a cross inside and ticks outside where the symbol has them.
    @Test func outlinesFollowTheEllipse() throws {
        let renderer = try renderer([(SIMD3(-1, 0, 0), magnitude: 9)]), camera = SkyCamera(longitude: 0, latitude: 0, fieldOfView: 60)
        let empty = try green(renderer, scene(camera)).values
        func light(_ style: SkyScene.Mark.Style, _ along: Double, _ across: Double) throws -> Double {
            var picture = scene(camera)
            let angle = 30.0 * .pi / 180
            picture.marks = [.init(style: style, centre: CGPoint(x: 320, y: 200), semiMajor: 80, semiMinor: 30, angle: angle, colour: SIMD3(1, 1, 1))]
            let image = try green(renderer, picture)
            let x = 320 + along * cos(angle) - across * sin(angle), y = 200 - along * sin(angle) - across * cos(angle)
            let index = Int(y * 2) * image.width + Int(x * 2)
            return image.values[index] - empty[index]
        }
        for (x, y) in [(80.0, 0.0), (0, 30), (-80, 0)] { #expect(try light(.outline, x, y) > 100) }
        for (x, y) in [(40.0, 0.0), (0, 80), (84, 0)] { #expect(try light(.outline, x, y) == 0) }
        #expect(try light(.crossed, 40, 0) > 100)
        #expect(try light(.crossed, 40, 8) == 0)
        #expect(try light(.ticked, 83, 0) > 100)
        #expect(try light(.ticked, 40, 0) == 0)
    }

    @Test func faintStarsAreLeftOut() throws {
        let camera = SkyCamera(longitude: 0, latitude: 0, fieldOfView: 60)
        let image = try green(renderer([(SIMD3(1, 0, 0), magnitude: 6.5)]), scene(camera))
        #expect(image.values.max()! < 60)
    }

    @Test func groundHidesWhatHasSet() throws {
        let camera = SkyCamera(longitude: 0, latitude: 0, fieldOfView: 60)
        let set = SkyCamera.direction(longitude: 0, latitude: -10)
        let renderer = try renderer([(set, magnitude: 0)])
        let below = Int(try #require(camera.project(set, in: size)).y * 2) * Int(size.width) * 2 + Int(size.width)
        #expect(try green(renderer, scene(camera, horizontal: true, ground: true)).values[below] < 40)
        #expect(try green(renderer, scene(camera, horizontal: true, ground: false)).values[below] > 200)
    }

    /// The lit side must face the light, and a new Moon must be dark.
    @Test func phasesFaceTheLight() throws {
        let renderer = try renderer([(SIMD3(-1, 0, 0), magnitude: 9)])
        // The camera looks along +x in its frame; the globe's own camera has x to the right, y up and z ahead.
        func brightness(_ toSun: SIMD3<Double>, x: Int) throws -> Double {
            var scene = scene(SkyCamera(longitude: 0, latitude: 0, fieldOfView: 60))
            let body = SolarSystemScene.Body(centre: SIMD3(0, 0, 400_000), radius: 1_737, polarRadius: 1_737, toFixed: matrix_identity_double3x3,
                                             colour: SIMD3(1, 1, 1), toSun: toSun * 1.5e8, shadowCaster: nil, rings: [], surface: nil)
            scene.globes = [.init(body: body, toView: matrix_identity_double3x3, centre: CGPoint(x: 320, y: 200), focal: 50 / tan(asin(1_737 / 400_000)),
                                  tint: SIMD3(2, 2, 2), vertical: SIMD2(0, 1), flattening: 0)]
            return try green(renderer, scene).values[400 * 1_280 + x * 2]
        }
        #expect(try brightness(SIMD3(1, 0, 0), x: 350) > 150)
        #expect(try brightness(SIMD3(1, 0, 0), x: 290) < 60)
        #expect(try brightness(SIMD3(0, 0, 1), x: 320) < 60)
        #expect(try brightness(SIMD3(0, 0, -1), x: 320) > 180)
    }

    @Test func labelsDoNotOverlap() throws {
        let renderer = try renderer([(SIMD3(-1, 0, 0), magnitude: 0)])
        func light(_ count: Int) throws -> Double {
            var scene = scene(SkyCamera(longitude: 0, latitude: 0, fieldOfView: 60))
            scene.labels = (0..<count).map { .init("Jupiter", at: CGPoint(x: 300 + $0, y: 200), placement: .centred, size: 13, colour: SIMD4(1, 1, 1, 1)) }
            return try green(renderer, scene).values.filter { $0 > 100 }.reduce(0, +)
        }
        let one = try light(1)
        #expect(one > 0)
        #expect(try light(3) == one)

        // One that may move finds room beside the first.
        var picture = scene(SkyCamera(longitude: 0, latitude: 0, fieldOfView: 60))
        picture.labels = [.init("Jupiter", at: CGPoint(x: 300, y: 200), placement: .centred, size: 13, colour: SIMD4(1, 1, 1, 1)),
                        .init("Jupiter", at: CGPoint(x: 300, y: 200), placement: .near, size: 13, colour: SIMD4(1, 1, 1, 1))]
        let both = try green(renderer, picture).values.filter { $0 > 100 }.reduce(0, +)
        #expect(abs(both - 2 * one) < 0.02 * one)
    }
}
