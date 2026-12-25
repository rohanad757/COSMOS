import CERFA
import CosmosCore
import Foundation
import simd

/// Calculates where solar system bodies and stars appear, from JPL DE440s, Hipparcos and IAU 2006/2000A Earth orientation (ERFA).
///
/// Accuracy limits: outside the Earth-orientation table UT1 is approximated by UTC (see `AstronomicalTime`),
/// and only the Sun's gravity bends light.
public struct AstronomyEngine: Sendable {
    static let kilometresPerAU = 149_597_870.7
    static let speedOfLight = 299_792.458 // km/s

    let kernel: SPKKernel
    public let earthOrientation: EarthOrientationTable

    public init(kernel: SPKKernel, earthOrientation: EarthOrientationTable) {
        self.kernel = kernel
        self.earthOrientation = earthOrientation
    }

    /// The instant on every time scale, with Earth's measured or predicted rotation.
    public func time(at date: Date) -> AstronomicalTime {
        AstronomicalTime(date, orientation: earthOrientation.orientation(at: date))
    }

    /// Positions seen from `location`, or from Earth's centre when it is nil.
    public func positions(of bodies: [SolarSystemBody] = SolarSystemBody.seenFromEarth, at time: AstronomicalTime,
                          from location: GeographicLocation?) throws -> [BodyPosition] {
        let observer = try Observer(kernel: kernel, time: time, location: location)
        return try bodies.map { try position(of: $0, from: observer) }
    }

    /// The solar system and the sky's rotation at one instant. Fast enough to call for every frame of an animation.
    public func snapshot(at time: AstronomicalTime, from location: GeographicLocation?) throws -> SkySnapshot {
        let observer = try Observer(kernel: kernel, time: time, location: location)
        return SkySnapshot(frame: observer.frame, bodies: try SolarSystemBody.seenFromEarth.map { try position(of: $0, from: observer) }, observerVelocity: observer.velocity)
    }

    func snapshotFrame(at time: AstronomicalTime, from location: GeographicLocation?) throws -> SkyFrame {
        try Observer(kernel: kernel, time: time, location: location).frame
    }

    /// Unit vectors on ICRS axes, with proper motion, parallax, light deflection and aberration, for use with `SkyFrame`.
    /// They change by less than 0.1 arcseconds in 0.1 days, so a map does not need them for every frame.
    public func directions(of stars: some Sequence<CatalogueStar>, at time: AstronomicalTime,
                           from location: GeographicLocation?) throws -> [SIMD3<Float>] {
        let observer = try Observer(kernel: kernel, time: time, location: location)
        let place = observer.position / Self.kilometresPerAU
        return stars.map { star in
            let direction = star.direction(at: time.tdb, from: place)
            return SIMD3<Float>(observer.aberrate(observer.deflect(direction, fromSun: direction)))
        }
    }

    /// The same for fixed ICRS directions far outside the solar system, such as constellation borders.
    public func directions(of points: [SIMD3<Double>], at time: AstronomicalTime, from location: GeographicLocation?) throws -> [SIMD3<Float>] {
        let observer = try Observer(kernel: kernel, time: time, location: location)
        return points.map { SIMD3<Float>(observer.aberrate(observer.deflect($0, fromSun: $0))) }
    }

    /// Positions of catalogue stars seen from `location`, or from Earth's centre when it is nil.
    public func positions(of stars: some Sequence<CatalogueStar>, at time: AstronomicalTime,
                          from location: GeographicLocation?) throws -> [StarPosition] {
        let observer = try Observer(kernel: kernel, time: time, location: location)
        let place = observer.position / Self.kilometresPerAU
        return stars.map { star in
            let direction = star.direction(at: time.tdb, from: place)
            // At a star's distance, the directions from the Sun and from the observer are the same.
            let intermediate = observer.toIntermediateFrame(observer.aberrate(observer.deflect(direction, fromSun: direction)))
            return StarPosition(star: star, astrometric: direction.equatorial,
                                apparent: intermediate.equatorial(rotatedBy: -observer.equationOfOrigins),
                                horizontal: observer.horizontal(intermediate))
        }
    }

    private func position(of body: SolarSystemBody, from observer: Observer) throws -> BodyPosition {
        // Light time: find where the body was when the light now arriving left it.
        var emitted = observer.seconds
        var target = SIMD3<Double>.zero, distance = 0.0
        for _ in 0..<4 {
            target = try kernel.state(of: body.naifID, at: emitted).position
            distance = (target - observer.position).length
            emitted = observer.seconds - distance / Self.speedOfLight
        }
        let direction = (target - observer.position) / distance

        // The Sun cannot bend its own light on the way out radially, and the formula is undefined there.
        let fromSun = body == .sun ? .zero : target - (try kernel.state(of: SolarSystemBody.sun.naifID, at: emitted).position)
        let seen = observer.aberrate(body == .sun ? direction : observer.deflect(direction, fromSun: fromSun))
        let intermediate = observer.toIntermediateFrame(seen)
        let toSun = body == .sun ? .zero : -fromSun / fromSun.length

        return BodyPosition(
            body: body,
            astrometric: direction.equatorial,
            apparent: intermediate.equatorial(rotatedBy: -observer.equationOfOrigins),
            horizontal: observer.horizontal(intermediate),
            distance: distance,
            direction: seen,
            toSun: toSun,
            sunDistance: fromSun.length,
            phaseAngle: body == .sun ? 0 : acos(min(1, max(-1, -(toSun * direction).sum()))) * 180 / .pi
        )
    }
}

/// Everything about the observer that is shared by all bodies at one instant.
private struct Observer {
    let seconds: Double                 // TDB since J2000
    let position: SIMD3<Double>         // km from the solar system barycentre
    let equationOfOrigins: Double       // radians
    private let hasLocation: Bool
    private var context = eraASTROM()
    private let toIntermediate: [(Double, Double, Double)]

    init(kernel: SPKKernel, time: AstronomicalTime, location: GeographicLocation?) throws {
        seconds = time.tdb.secondsSinceJ2000
        hasLocation = location != nil
        let earth = try kernel.state(of: 399, at: seconds)
        let sun = try kernel.state(of: SolarSystemBody.sun.naifID, at: seconds)

        let position = earth.position / AstronomyEngine.kilometresPerAU
        let velocity = earth.velocity * 86_400 / AstronomyEngine.kilometresPerAU
        var barycentric = [position.tuple, velocity.tuple]
        var heliocentric = ((earth.position - sun.position) / AstronomyEngine.kilometresPerAU).array

        // Bias, precession and nutation, then the celestial intermediate frame.
        let tt = time.tt
        var matrix = [(Double, Double, Double)](repeating: (0, 0, 0), count: 3)
        eraPnm06a(tt.day, tt.fraction, &matrix)
        var x = 0.0, y = 0.0
        eraBpn2xy(&matrix, &x, &y)
        let locator = eraS06(tt.day, tt.fraction, x, y)
        equationOfOrigins = eraEors(&matrix, locator)
        var intermediate = [(Double, Double, Double)](repeating: (0, 0, 0), count: 3)
        eraC2ixys(x, y, locator, &intermediate)
        toIntermediate = intermediate

        let tdb = time.tdb
        if let location {
            eraApco(tdb.day, tdb.fraction, &barycentric, &heliocentric, x, y, locator,
                    eraEra00(time.ut1.day, time.ut1.fraction),
                    location.longitude * .pi / 180, location.latitude * .pi / 180, location.elevation,
                    time.orientation.poleX * .pi / 648_000, time.orientation.poleY * .pi / 648_000,
                    eraSp00(tt.day, tt.fraction), 0, 0, &context)
        } else {
            eraApci(tdb.day, tdb.fraction, &barycentric, &heliocentric, x, y, locator, &context)
        }
        self.position = SIMD3(context.eb.0, context.eb.1, context.eb.2) * AstronomyEngine.kilometresPerAU
    }

    func deflect(_ direction: SIMD3<Double>, fromSun: SIMD3<Double>) -> SIMD3<Double> {
        var p = direction.array, q = (fromSun / fromSun.length).array
        var e = [context.eh.0, context.eh.1, context.eh.2], result = [0.0, 0, 0]
        eraLd(1, &p, &q, &e, context.em, 1e-6 / max(context.em * context.em, 1), &result)
        return SIMD3(result)
    }

    /// In units of the speed of light, relative to the solar system.
    var velocity: SIMD3<Double> { SIMD3(context.v.0, context.v.1, context.v.2) }

    func aberrate(_ direction: SIMD3<Double>) -> SIMD3<Double> {
        var natural = direction.array, velocity = [context.v.0, context.v.1, context.v.2], result = [0.0, 0, 0]
        eraAb(&natural, &velocity, context.em, context.bm1, &result)
        return SIMD3(result)
    }

    func toIntermediateFrame(_ direction: SIMD3<Double>) -> SIMD3<Double> {
        var matrix = toIntermediate, vector = direction.array, result = [0.0, 0, 0]
        eraRxp(&matrix, &vector, &result)
        return SIMD3(result)
    }

    /// The same steps as `toIntermediateFrame` and `horizontal`, as matrices. `eraApco` already puts the observer's
    /// rotation into the aberration step, so nothing but rotations is left.
    var frame: SkyFrame {
        let m = toIntermediate
        let intermediate = simd_double3x3(rows: [SIMD3(m[0].0, m[0].1, m[0].2), SIMD3(m[1].0, m[1].1, m[1].2), SIMD3(m[2].0, m[2].1, m[2].2)])
        func aboutPole(_ angle: Double) -> simd_double3x3 {
            simd_double3x3(rows: [SIMD3(cos(angle), sin(angle), 0), SIMD3(-sin(angle), cos(angle), 0), SIMD3(0, 0, 1)])
        }
        let equatorial = aboutPole(equationOfOrigins) * intermediate
        guard hasLocation else { return SkyFrame(toEquatorial: equatorial, toHorizontal: nil) }

        let (sx, cx, sy, cy) = (sin(context.xpl), cos(context.xpl), sin(context.ypl), cos(context.ypl))
        let polarMotion = simd_double3x3(rows: [SIMD3(cx, 0, sx), SIMD3(sx * sy, cy, -cx * sy), SIMD3(-sx * cy, sy, cx * cy)])
        let horizon = simd_double3x3(rows: [SIMD3(-context.sphi, 0, context.cphi), SIMD3(0, -1, 0), SIMD3(context.cphi, 0, context.sphi)])
        return SkyFrame(toEquatorial: equatorial, toHorizontal: horizon * polarMotion * aboutPole(context.eral) * intermediate)
    }

    func horizontal(_ direction: SIMD3<Double>) -> HorizontalCoordinates? {
        guard hasLocation else { return nil }
        var vector = direction.array, rightAscension = 0.0, declination = 0.0
        eraC2s(&vector, &rightAscension, &declination)
        var context = context
        var azimuth = 0.0, zenith = 0.0, hourAngle = 0.0, observedDeclination = 0.0, observedRightAscension = 0.0
        eraAtioq(rightAscension, declination, &context, &azimuth, &zenith, &hourAngle, &observedDeclination, &observedRightAscension)
        return HorizontalCoordinates(azimuth: azimuth * 180 / .pi, altitude: 90 - zenith * 180 / .pi)
    }
}

extension SIMD3<Double> {
    var length: Double { (self * self).sum().squareRoot() }
    var array: [Double] { [x, y, z] }
    var tuple: (Double, Double, Double) { (x, y, z) }
    var equatorial: EquatorialCoordinates { equatorial(rotatedBy: 0) }

    /// `angle` is added to the right ascension, in radians.
    func equatorial(rotatedBy angle: Double) -> EquatorialCoordinates {
        EquatorialCoordinates(rightAscension: eraAnp(atan2(y, x) + angle) * 180 / .pi,
                              declination: atan2(z, (x * x + y * y).squareRoot()) * 180 / .pi)
    }
}
