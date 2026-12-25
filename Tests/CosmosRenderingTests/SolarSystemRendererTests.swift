import CoreGraphics
import CosmosRendering
import Foundation
import simd
import Testing

private let shader = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Resources/Shaders/SolarSystem.metal")
private let size = CGSize(width: 600, height: 400)
private let focal = OrbitCamera.focalLength(in: size)
private let axes = simd_double3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)])

@Suite struct OrbitCameraTests {
    @Test func looksAtTheCentreWithNorthUp() throws {
        let camera = OrbitCamera(longitude: 30, latitude: 20, distance: 1_000)
        let centre = camera.toView * -camera.offset
        #expect(simd_distance(centre, SIMD3(0, 0, 1_000)) < 1e-9)
        #expect((camera.toView * SIMD3(0, 0, 1)).y > 0.9)
        #expect(abs(camera.toView.determinant + 1) < 1e-12) // right, up, forward is a left-handed set
        var tilted = camera
        tilted.look(longitude: 400, latitude: 120)
        #expect(tilted.latitude == 89 && abs(tilted.longitude - 40) < 1e-9)
    }

    /// Every point on the ball must project inside the rectangle, and the rectangle must not be too large.
    @Test func boundsOfABallAreExact() throws {
        for centre in [SIMD3(0, 0, 50.0), SIMD3(12, -9, 50), SIMD3(-14, 13, 50)] {
            let bounds = try #require(OrbitCamera.bounds(ofBallAt: centre, radius: 3, in: CGSize(width: 4_000, height: 4_000)))
            var seen = CGRect.null
            for i in 0..<200 { for j in 0...100 {
                let (a, b) = (Double(i) / 100 * .pi, Double(j) / 100 * .pi)
                let point = try #require(OrbitCamera.project(centre + 3 * SIMD3(sin(b) * cos(a), sin(b) * sin(a), cos(b)), in: CGSize(width: 4_000, height: 4_000)))
                seen = seen.union(CGRect(origin: point, size: .zero))
            } }
            #expect(abs(seen.minX - bounds.minX) < 1 && abs(seen.maxX - bounds.maxX) < 1 && abs(seen.minY - bounds.minY) < 1 && abs(seen.maxY - bounds.maxY) < 1)
        }
        #expect(OrbitCamera.bounds(ofBallAt: SIMD3(0, 0, -50), radius: 3, in: size) == nil)
        #expect(OrbitCamera.bounds(ofBallAt: SIMD3(500, 0, 50), radius: 3, in: size) == nil)
        #expect(OrbitCamera.bounds(ofBallAt: SIMD3(0, 0, -1), radius: 3, in: size) == CGRect(origin: .zero, size: size))
    }
}

@MainActor @Suite struct SolarSystemRendererTests {
    private struct Picture {
        let pixels: [UInt8]
        /// Average of red, green and blue, at a position in points from the middle, y up.
        func light(_ x: Double, _ y: Double) -> Int {
            let index = (Int((200 - y) * 2) * 1_200 + Int((300 + x) * 2)) * 4
            return (Int(pixels[index]) + Int(pixels[index + 1]) + Int(pixels[index + 2])) / 3
        }
    }

    private func picture(_ bodies: [SolarSystemScene.Body], paths: [SolarSystemScene.Path] = []) throws -> Picture {
        let context = try MetalContext(shaderSource: String(contentsOf: shader, encoding: .utf8))
        let renderer = try SolarSystemRenderer(context: context, stars: [SIMD4(1, 1, 1, 1)])
        var scene = SolarSystemScene(toView: axes, solarRadius: 695_700)
        scene.bodies = bodies
        scene.paths = paths
        return Picture(pixels: try renderer.render(scene, size: size, scale: 2).pixels)
    }

    /// One star of magnitude 1 straight ahead at 10 light-years, seen from somewhere else.
    @Test func starsShiftAndChangeBrightnessWithTheShip() throws {
        let context = try MetalContext(shaderSource: String(contentsOf: shader, encoding: .utf8))
        func picture(from ship: SIMD3<Double>, distance: Float = 10, magnitude: Float = 1, unplaced: Double = 1) throws -> Picture {
            let renderer = try SolarSystemRenderer(context: context, stars: [SIMD4(1, 1, 1, magnitude)], distances: [distance])
            renderer.setDirections([SIMD3(0, 0, 1)])
            var scene = SolarSystemScene(toView: axes, solarRadius: 695_700)
            scene.fromSun = ship
            scene.unplacedStars = unplaced
            return Picture(pixels: try renderer.render(scene, size: size, scale: 2).pixels)
        }
        #expect(try picture(from: .zero).light(0, 0) > 150)
        // Two light-years to the left and five ahead: the star stands at 2 / 5 to the right.
        let moved = try picture(from: SIMD3(-2, 0, 5))
        #expect(moved.light(focal * 0.4 , 0) > 150 && moved.light(0, 0) < 20)
        // Ten times further away it is five magnitudes fainter, too faint to be drawn from a magnitude of 2; ten times nearer it is brighter.
        #expect(try picture(from: SIMD3(0, 0, -90), magnitude: 2.1).light(0, 0) < 20)
        #expect(try picture(from: SIMD3(0, 0, 9), magnitude: 8).light(0, 0) > 150 && picture(from: .zero, magnitude: 8).light(0, 0) < 20)
        // Unknown distance: it stays in place and can be faded out.
        #expect(try picture(from: SIMD3(-2, 0, 5), distance: 0).light(0, 0) > 150 && picture(from: SIMD3(-2, 0, 5), distance: 0, unplaced: 0).light(0, 0) < 20)
    }

    /// Five magnitudes are a factor of 100 in light, until the middle of the star is overexposed.
    @Test func brighterStarsGiveMoreLight() throws {
        let context = try MetalContext(shaderSource: String(contentsOf: shader, encoding: .utf8))
        func total(_ magnitude: Float) throws -> Double {
            let renderer = try SolarSystemRenderer(context: context, stars: [SIMD4(1, 1, 1, magnitude)])
            renderer.setDirections([SIMD3(0, 0, 1)])
            var scene = SolarSystemScene(toView: axes, solarRadius: 695_700)
            scene.faintestStar = 10
            return try renderer.render(scene, size: size, scale: 2).pixels.enumerated().reduce(0) { sum, byte in
                let value = Double(byte.element) / 255
                return byte.offset % 4 == 1 ? sum + (value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)) : sum
            }
        }
        let faint = try total(9), brighter = try total(7.5), bright = try total(0)
        #expect(abs(brighter / faint / 3.98 - 1) < 0.15, "\(brighter / faint)")
        #expect(bright > brighter * 8 && bright < brighter * 600)
    }

    @Test func theSunsGlareVanishesBehindAPlanet() throws {
        func scene(moonAt offset: Double) -> SolarSystemScene {
            var scene = SolarSystemScene(toView: axes, solarRadius: 695_700)
            var sun = SolarSystemScene.Body(centre: SIMD3(0, 0, 1.5e8), radius: 695_700, polarRadius: 695_700, toFixed: axes, colour: SIMD3(1, 1, 1), toSun: .zero)
            sun.magnitude = -26.75
            var moon = planet(at: SIMD3(offset, 0, 100_000), toSun: SIMD3(0, 0, 1.5e8))
            moon.radius = 3_000
            moon.polarRadius = 3_000
            scene.bodies = [sun, moon]
            return scene
        }
        #expect(SolarSystemRenderer.visibleSun(in: scene(moonAt: 20_000)) == 1 && SolarSystemRenderer.visibleSun(in: scene(moonAt: 0)) == 0)
        #expect((0.3...0.7).contains(SolarSystemRenderer.visibleSun(in: scene(moonAt: 3_000))))
        let context = try MetalContext(shaderSource: String(contentsOf: shader, encoding: .utf8))
        let renderer = try SolarSystemRenderer(context: context, stars: [SIMD4(1, 1, 1, 1)])
        let free = Picture(pixels: try renderer.render(scene(moonAt: 60_000), size: size, scale: 2).pixels)
        let covered = Picture(pixels: try renderer.render(scene(moonAt: 0), size: size, scale: 2).pixels)
        #expect(free.light(0, 0) > 240 && free.light(16, 0) > 60 && free.light(16, 0) > free.light(40, 0))
        #expect(covered.light(0, 0) < 12 && covered.light(24, 0) < 3)
    }

    @Test func aBlackHoleIsDarkWithAGlowingRing() throws {
        var hole = planet()
        hole.isBlackHole = true
        hole.colour = SIMD3(1, 0.4, 0.1)
        let picture = try picture([hole]), radius = focal * 0.1
        #expect(picture.light(0, 0) == 0 && picture.light(radius * 0.9, 0) == 0)
        #expect(picture.light(radius * 1.12, 0) > 100 && picture.light(0, -radius * 1.12) > 100)
        #expect(picture.light(radius * 2.9, 0) < 20)
    }

    private func planet(at centre: SIMD3<Double> = SIMD3(0, 0, 100_000), polar: Double = 10_000, toSun: SIMD3<Double> = SIMD3(0, 0, -1.5e8),
                        toFixed: simd_double3x3 = axes) -> SolarSystemScene.Body {
        .init(centre: centre, radius: 10_000, polarRadius: polar, toFixed: toFixed, colour: SIMD3(1, 1, 1), toSun: toSun)
    }

    /// Turns the pole up, towards the top of the picture, with the prime meridian facing the camera.
    private let upright = simd_double3x3(rows: [SIMD3(0, 0, -1), SIMD3(1, 0, 0), SIMD3(0, 1, 0)])

    @Test func outlineAndFlatteningAreExact() throws {
        // A ball of radius r at distance d covers the angle asin(r / d).
        let edge = tan(asin(0.1)) * focal
        let round = try picture([planet()])
        #expect(round.light(0, 0) > 240 && round.light(edge - 2, 0) > 40 && round.light(edge + 1.5, 0) < 20)
        #expect(round.light(0, edge + 1.5) < 20)
        let flat = try picture([planet(polar: 8_000, toFixed: upright)])
        #expect(flat.light(edge - 2, 0) > 40 && flat.light(0, edge * 0.8 - 2) > 40 && flat.light(0, edge * 0.8 + 1.5) < 20)
    }

    @Test func theSideFacingTheSunIsLit() throws {
        let half = try picture([planet(toSun: SIMD3(1.5e8, 0, 0))]), r = 0.1 * focal
        #expect(half.light(r * 0.8, 0) > 200)
        #expect(half.light(-r * 0.5, 0) < 40)
    }

    @Test func nearerBodiesHideFurtherOnes() throws {
        let far = planet(at: SIMD3(0, 0, 200_000), toSun: SIMD3(0, 0, 1.5e8)) // its night side faces the camera
        let small = SolarSystemScene.Body(centre: SIMD3(0, 0, 100_000), radius: 1_000, polarRadius: 1_000, toFixed: axes, colour: SIMD3(1, 1, 1), toSun: SIMD3(0, 0, -1.5e8))
        for order in [[far, small], [small, far]] {
            let image = try picture(order)
            #expect(image.light(0, 0) > 200)
            #expect(image.light(0.03 * focal, 0) < 40)
        }
    }

    @Test func linesPassBehindAndInFrontOfBodies() throws {
        func line(_ z: Float) -> SolarSystemScene.Path { .init(points: [SIMD4(-1e5, 0, z, 1), SIMD4(1e5, 0, z, 1)], colour: SIMD3(1, 1, 1)) }
        let dark = planet(toSun: SIMD3(0, 0, 1.5e8))
        let behind = try picture([dark], paths: [line(150_000)]), front = try picture([dark], paths: [line(80_000)])
        #expect(behind.light(0, 0) < 40 && behind.light(0.15 * focal, 0) > 100)
        #expect(front.light(0, 0) > 100 && front.light(0.15 * focal, 0) > 100)
    }

    /// A line that starts behind the camera must still be drawn in front of it.
    @Test func linesThroughTheCameraAreCut() throws {
        let image = try picture([], paths: [.init(points: [SIMD4(0, -1_000, -1e6, 1), SIMD4(0, 1e5, 1e6, 1)], colour: SIMD3(1, 1, 1))])
        // At depth z the line is at height y = -1000 + 101000 * (z + 1e6) / 2e6.
        let z = 5e5, y = -1_000 + 101_000 * (z + 1e6) / 2e6
        #expect(image.light(0.25, y / z * focal) > 100)
    }

    @Test func ringsAreWhereTheyShouldBeAndCastShadows() throws {
        // The camera and the Sun are 30° above the ring plane; the Sun shines from behind the camera.
        let tilt = 30.0 * .pi / 180
        let toFixed = simd_double3x3(rows: [SIMD3(1, 0, 0), SIMD3(0, sin(tilt), cos(tilt)), SIMD3(0, cos(tilt), -sin(tilt))])
        var body = planet(toSun: SIMD3(0, 0, -1.4e9), toFixed: toFixed)
        body.rings = [.init(inner: 1.5, outer: 2.0, opticalDepth: 2)]
        let image = try picture([body]), r = 0.1 * focal
        #expect(image.light(1.75 * r, 0) > 100)
        #expect(image.light(1.3 * r, 0) < 20 && image.light(2.1 * r, 0) < 20)
        // In front, the ring passes across the planet's lower half: 1.75 radii towards the camera, 30° down.
        #expect(image.light(0, -1.75 * 0.5 * r) > 60)
        // The Sun from the side: the planet's shadow falls on the ring opposite it.
        body.toSun = SIMD3(1.4e9, 0, 0) + toFixed.transpose * SIMD3(0, 0, 4e8)
        let shadow = try picture([body])
        #expect(shadow.light(-1.75 * r, 0) < 40 && shadow.light(1.75 * r, 0) > 80)
        // And the ring's shadow falls on the side of the planet away from the Sun's side of the ring.
        var bare = body
        bare.rings = []
        let without = try picture([bare])
        let darker = (1..<9).contains { step in
            let y = -Double(step) / 10 * r
            return without.light(0.45 * r, y) - shadow.light(0.45 * r, y) > 40
        }
        #expect(darker)
    }

    @Test func aBallBeforeTheSunCastsAShadow() throws {
        var body = planet(toSun: SIMD3(0, 0, -1.5e8))
        // As large as the Moon seen from Earth, straight towards the Sun: total in the middle, partial around it.
        body.shadowCaster = (SIMD3(0, 0, -400_000), 1_950)
        let image = try picture([body]), r = 0.1 * focal
        #expect(image.light(0, 0) < 40)
        let near = image.light(0.15 * r, 0), further = image.light(0.6 * r, 0)
        #expect(near > 40 && further > near)
    }

    @Test func tinyBodiesBecomeDots() throws {
        let image = try picture([planet(at: SIMD3(0, 0, 1e9))])
        #expect(image.light(0, 0) > 200 && image.light(8, 0) < 20)
    }
}
