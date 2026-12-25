import Foundation
import simd

/// Mass in front of a more distant light source. Angles are in units of the Einstein radius unless they say otherwise.
public enum GravitationalLens: Equatable, Sendable {
    /// Everything in one point, such as a star or a black hole.
    case point
    /// A galaxy whose stars and dark matter move equally fast everywhere (singular isothermal). `roundness` is the ratio of its axes,
    /// up to 1; the long axis points up. Kormann, Schneider & Bartelmann 1994.
    case galaxy(roundness: Double)

    /// By how much light seen at `place` was turned.
    public func deflection(at place: SIMD2<Double>) -> SIMD2<Double> {
        let distance = simd_length(place)
        guard distance > 1e-12 else { return .zero }
        switch self {
        case .point: return place / (distance * distance)
        case .galaxy(let q):
            guard q < 0.999 else { return place / distance }
            let f = (1 - q * q).squareRoot(), direction = place / distance
            return q.squareRoot() / f * SIMD2(asinh(f / q * direction.x), asin(f * direction.y))
        }
    }

    /// Where the source really is, for light seen at `place`.
    public func source(of place: SIMD2<Double>) -> SIMD2<Double> { place - deflection(at: place) }

    public enum Source: Sendable {
        /// A star: evenly bright, `size` is its radius.
        case disc
        /// A smooth galaxy with a Gaussian profile, `size` is its standard deviation.
        case smooth
    }

    /// How much more light arrives from a round source than without the lens.
    public func magnification(ofSourceAt centre: SIMD2<Double>, size: Double, source kind: Source = .smooth) -> Double {
        // Everything that is bent onto the source lies within this distance.
        let reach = simd_length(centre) + 2.6 + 5 * size, count = min(800, max(160, Int(2 * reach / (size * 0.2))))
        let cell = 2 * reach / Double(count)
        var light = 0.0
        for row in 0..<count {
            for column in 0..<count {
                let place = SIMD2((Double(column) + 0.5) * cell - reach, (Double(row) + 0.5) * cell - reach)
                let miss = simd_length_squared(source(of: place) - centre) / (size * size)
                switch kind {
                case .disc: if miss < 1 { light += 2 }
                case .smooth: if miss < 40 { light += exp(-miss / 2) }
                }
            }
        }
        return light * cell * cell / (2 * .pi * size * size)
    }

    /// For a point source `offset` away from exact alignment behind a point lens: the two images and the total magnification.
    public static func pointImages(offset: Double) -> (outer: Double, inner: Double, magnification: Double) {
        let root = (offset * offset + 4).squareRoot()
        return ((offset + root) / 2, (offset - root) / 2, (offset * offset + 2) / (offset * root))
    }

    /// The Einstein radius of a point mass in arcseconds. Distances in parsecs, for places inside the Milky Way.
    public static func einsteinRadius(mass: Double, lensAt near: Double, sourceAt far: Double) -> Double {
        (4 * BlackHole(mass: mass).unit / Physics.parsec * (1 / near - 1 / far)).squareRoot() * Physics.radiansToArcseconds
    }

    /// The Einstein radius of a galaxy in arcseconds. `speed` is the spread of its stars' speeds (velocity dispersion) in km/s.
    public static func einsteinRadius(speed: Double, lensRedshift near: Double, sourceRedshift far: Double) -> Double {
        let ratio = speed * 1_000 / Physics.lightSpeed
        return 4 * .pi * ratio * ratio * Universe.distance(from: near, to: far) / Universe.distance(from: 0, to: far) * Physics.radiansToArcseconds
    }

    /// The mass inside an Einstein radius in arcseconds, in Suns.
    public static func mass(insideRadius radius: Double, lensRedshift near: Double, sourceRedshift far: Double) -> Double {
        let angle = radius / Physics.radiansToArcseconds, c = Physics.lightSpeed
        let distance = Universe.distance(from: 0, to: near) * Universe.distance(from: 0, to: far) / Universe.distance(from: near, to: far) * 1e6 * Physics.parsec
        return angle * angle * c * c * distance / (4 * Physics.sunGM)
    }

    /// How far light is turned that just misses a body, in arcseconds: 4GM/(c²·distance). Metres from the centre.
    public static func deflection(mass: Double, passingAt distance: Double) -> Double {
        4 * BlackHole(mass: mass).unit / distance * Physics.radiansToArcseconds
    }
}

/// Distances in an expanding, flat universe with the values of the Planck Collaboration (2018).
public enum Universe {
    /// km/s per megaparsec.
    public static let hubbleConstant = 67.4
    public static let matter = 0.315

    /// The angular diameter distance between two redshifts in megaparsecs: true size divided by apparent size.
    public static func distance(from near: Double, to far: Double) -> Double {
        guard far > near else { return 0 }
        func value(_ z: Double) -> Double { 1 / (matter * pow(1 + z, 3) + 1 - matter).squareRoot() }
        let steps = 200, step = (far - near) / Double(steps)
        var sum = value(near) + value(far)
        for i in 1..<steps { sum += value(near + Double(i) * step) * (i % 2 == 1 ? 4 : 2) }
        return Physics.lightSpeed / 1_000 / hubbleConstant * sum * step / 3 / (1 + far)
    }
}
