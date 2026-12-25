import Foundation
import simd

/// How Earth's air colours and brightens the sky, calculated from the scattering of sunlight.
///
/// Light is followed through a curved atmosphere of air molecules, haze and ozone, for three wavelengths that match the red, green and blue of a screen. Light scattered more than
/// once is added with the method of Hillaire (2020), "A Scalable and Production Ready Sky and Atmosphere Rendering Technique",
/// Computer Graphics Forum 39, 13, which also gives the shape of the ozone layer. After sunset that method loses light, so
/// each sky is scaled to the illuminance at the ground given by Janiczek and DeYoung (1987), US Naval Observatory Circular 171.
///
/// Limits: clear weather, an observer at sea level, an average amount of haze and no volcanic dust.
public struct SkyAtmosphere: Sendable {
    /// Sun altitudes, altitudes in the sky and angles around the horizon away from the Sun.
    public static let size = (sun: 64, altitude: 48, azimuth: 48)
    /// Lux from the Sun outside the air.
    public static let solarIlluminance = 128_000.0

    /// The natural logarithm of the sky's luminance in cd/m² per colour, sun by sun, altitude by altitude, azimuth by azimuth.
    public let logLuminance: [SIMD4<Float>]
    /// The share of starlight that arrives, from the horizon to the zenith, at the altitudes of `altitude(ofRow:)`.
    public let transmittance: [SIMD4<Float>]
    /// Lux on level ground from the whole sky, without direct sunlight, for each Sun altitude.
    public let skyIlluminance: [SIMD3<Double>]
    /// What each sky was multiplied by to agree with the US Naval Observatory. For tests.
    let corrections: [Double]

    /// Calculated once, at first use. Never ask for it first on the main thread.
    public static let shared = SkyAtmosphere()

    // MARK: Places in the table

    /// Closer together around sunset, where the sky changes fastest.
    static func sunAltitude(ofSlice slice: Double) -> Double { -18 + 108 * pow(slice / Double(size.sun - 1), 1.6) }
    static func slice(ofSunAltitude altitude: Double) -> Double { pow(min(1, max(0, (altitude + 18) / 108)), 1 / 1.6) * Double(size.sun - 1) }
    static func altitude(ofRow row: Double) -> Double { 90 * pow(row / Double(size.altitude - 1), 2) }
    static func row(ofAltitude altitude: Double) -> Double { (min(90, max(0, altitude)) / 90).squareRoot() * Double(size.altitude - 1) }
    static func azimuth(ofColumn column: Double) -> Double { 180 * pow(column / Double(size.azimuth - 1), 2) }
    static func column(ofAzimuth azimuth: Double) -> Double { (min(180, max(0, azimuth)) / 180).squareRoot() * Double(size.azimuth - 1) }

    // MARK: Reading it

    /// cd/m² per colour for a Sun without anything in front of it. Below −18° the Sun adds nothing.
    /// - Parameters: degrees; `azimuth` counts from the Sun.
    public func luminance(sunAltitude: Double, altitude: Double, azimuth: Double) -> SIMD3<Double> {
        guard sunAltitude > -18 else { return .zero }
        let s = Self.slice(ofSunAltitude: sunAltitude), r = Self.row(ofAltitude: altitude), c = Self.column(ofAzimuth: azimuth)
        var sum = SIMD4<Float>.zero
        for (i, u) in Self.neighbours(s, Self.size.sun) {
            for (j, v) in Self.neighbours(r, Self.size.altitude) {
                for (k, w) in Self.neighbours(c, Self.size.azimuth) { sum += logLuminance[Self.index(i, j, k)] * Float(u * v * w) }
            }
        }
        return SIMD3(exp(Double(sum.x)), exp(Double(sum.y)), exp(Double(sum.z)))
    }

    public func transmittance(altitude: Double) -> SIMD3<Double> {
        let sum = Self.neighbours(Self.row(ofAltitude: altitude), Self.size.altitude).reduce(SIMD4<Float>.zero) { $0 + transmittance[$1.0] * Float($1.1) }
        return SIMD3(Double(sum.x), Double(sum.y), Double(sum.z))
    }

    /// Lux per colour on level ground, from the sky alone.
    public func skyIlluminance(sunAltitude: Double) -> SIMD3<Double> {
        guard sunAltitude > -18 else { return .zero }
        let logarithm = Self.neighbours(Self.slice(ofSunAltitude: sunAltitude), Self.size.sun).reduce(SIMD3<Double>.zero) { sum, next in
            sum + SIMD3(log(skyIlluminance[next.0].x), log(skyIlluminance[next.0].y), log(skyIlluminance[next.0].z)) * next.1
        }
        return SIMD3(exp(logarithm.x), exp(logarithm.y), exp(logarithm.z))
    }

    /// Lux on level ground from Sun and sky together, from the formula of Janiczek and DeYoung. Degrees; valid from −18° up.
    public static func measuredIlluminance(sunAltitude: Double) -> Double {
        let terms: [Double] = switch sunAltitude {
        case 20...: [3.74, 3.97, -4.07, 1.47]
        case 5..<20: [3.05, 13.28, -45.98, 64.33]
        case -0.8..<5: [2.88, 22.26, -207.64, 1_034.30]
        case -5 ..< -0.8: [2.88, 21.81, -258.11, -858.36]
        case -12 ..< -5: [2.70, 12.17, -431.69, -1_899.83]
        default: [13.84, 262.72, 1_447.42, 2_797.93]
        }
        let x = max(-18, sunAltitude) / 90
        return pow(10, terms[0] + x * (terms[1] + x * (terms[2] + x * terms[3])))
    }

    public static func brightness(_ colour: SIMD3<Double>) -> Double { simd_dot(colour, SIMD3(0.2126, 0.7152, 0.0722)) }

    private static func index(_ sun: Int, _ altitude: Int, _ azimuth: Int) -> Int { (sun * size.altitude + altitude) * size.azimuth + azimuth }

    private static func neighbours(_ place: Double, _ count: Int) -> [(Int, Double)] {
        let low = min(count - 2, max(0, Int(place))), share = place - Double(low)
        return [(low, 1 - share), (low + 1, share)]
    }

    // MARK: Calculating it

    /// Takes a few tenths of a second on several processor cores.
    init() {
        let air = Air()
        let size = Self.size
        var skies = [[SIMD3<Double>]](repeating: [], count: size.sun)
        skies.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let buffer = buffer
            DispatchQueue.concurrentPerform(iterations: size.sun) { slice in
                let sun = Self.sunAltitude(ofSlice: Double(slice))
                buffer[slice] = (0..<size.altitude).flatMap { row in
                    (0..<size.azimuth).map { air.luminance(sun: sun, altitude: Self.altitude(ofRow: Double(row)), azimuth: Self.azimuth(ofColumn: Double($0))) }
                }
            }
        }
        var illuminance: [SIMD3<Double>] = [], corrections: [Double] = [], table: [SIMD4<Float>] = []
        table.reserveCapacity(size.sun * size.altitude * size.azimuth)
        for (slice, sky) in skies.enumerated() {
            let sun = Self.sunAltitude(ofSlice: Double(slice)), ground = Self.illuminance(of: sky)
            // With the Sun up most light is direct, and the formula says nothing about the sky alone.
            let wanted = Self.measuredIlluminance(sunAltitude: min(sun, -0.8)), factor = wanted / max(Self.brightness(ground), 1e-12)
            let share = min(1, max(0, (2 - sun) / 2.8)), correction = pow(sun <= -0.8 ? factor : corrections.last ?? 1, share)
            corrections.append(correction)
            illuminance.append(Self.onScreen(ground) * correction)
            table += sky.map { colour in
                let c = simd_max(Self.onScreen(colour) * correction, SIMD3(repeating: 1e-9))
                return SIMD4(Float(log(c.x)), Float(log(c.y)), Float(log(c.z)), 0)
            }
        }
        logLuminance = table
        skyIlluminance = illuminance
        self.corrections = corrections
        transmittance = (0..<size.altitude).map { row in
            let t = Self.onScreen(air.transmittance(height: 0, up: sin(Self.altitude(ofRow: Double(row)) * .pi / 180)))
            return SIMD4(Float(t.x), Float(t.y), Float(t.z), 1)
        }
    }

    /// The colours of a screen mix wide parts of the spectrum, partly with negative weights, so light at three single wavelengths looks paler
    /// than the full spectrum would. For bodies of 6,500 and 10,000 K, the ratio of blue to red differs by a factor of 1.43 at 465 and 610 nm but
    /// 1.66 in sRGB, and green to red by 1.13 and 1.17: the power 1.4 brings them together.
    static func onScreen(_ light: SIMD3<Double>) -> SIMD3<Double> {
        let strength = brightness(light)
        guard strength > 0 else { return light }
        let share = simd_max(light / strength, SIMD3(repeating: 1e-6)), wide = SIMD3(pow(share.x, 1.4), pow(share.y, 1.4), pow(share.z, 1.4))
        return wide * (strength / brightness(wide))
    }

    /// Adds up the light on level ground.
    private static func illuminance(of sky: [SIMD3<Double>]) -> SIMD3<Double> {
        var sum = SIMD3<Double>.zero
        for row in 0..<size.altitude - 1 {
            let low = altitude(ofRow: Double(row)) * .pi / 180, high = altitude(ofRow: Double(row + 1)) * .pi / 180, middle = (low + high) / 2
            for column in 0..<size.azimuth - 1 {
                let width = (azimuth(ofColumn: Double(column + 1)) - azimuth(ofColumn: Double(column))) * .pi / 180 * 2 // both sides of the Sun
                let first = row * size.azimuth + column, second = first + size.azimuth
                let mean: SIMD3<Double> = (sky[first] + sky[first + 1] + sky[second] + sky[second + 1]) / 4
                sum += mean * (sin(middle) * cos(middle) * (high - low) * width)
            }
        }
        return sum
    }
}

/// The scattering itself. Lengths in kilometres, wavelengths of 610, 550 and 465 nm, the dominant ones of the
/// sRGB colours. Air follows Bruneton and Neyret, 1.24062e-3 / km times the fourth power of 1 µm / wavelength. Ozone absorbs orange light the
/// most, which keeps the sky blue after sunset; its values are for a layer of 300 Dobson units.
private struct Air: Sendable {
    static let ground = 6_371.0, top = 100.0
    static let rayleigh = SIMD3(8.960e-3, 13.558e-3, 26.535e-3), ozone = SIMD3(2.314e-3, 1.881e-3, 0.231e-3)
    /// Haze with an optical depth of 0.1 at 550 nm, as in ordinary country air, bluer light being scattered a little more.
    static let haze = SIMD3(0.87, 1, 1.24) * (0.1 / 1.2)
    static let hazeAlbedo = 0.92, hazeForward = 0.78
    static let groundAlbedo = 0.2
    /// The Sun's light outside the air as linear RGB with a brightness of 1.
    static let sunlight = SIMD3(1.05, 0.99, 0.94) / SkyAtmosphere.brightness(SIMD3(1.05, 0.99, 0.94))

    /// Columns by the cosine of the zenith angle, rows by height.
    private static let columns = 256, rows = 64, coarse = 32
    private var through: [SIMD3<Double>] = []
    private var repeated: [SIMD3<Double>] = []

    init() {
        through = (0..<Self.rows).flatMap { row in
            (0..<Self.columns).map { column in Self.follow(height: Self.height(row, Self.rows), up: Self.cosine(column, Self.columns)) }
        }
        repeated = (0..<Self.coarse).flatMap { row in
            (0..<Self.coarse).map { column in manyTimes(height: max(0.01, Self.height(row, Self.coarse)), sunUp: Self.cosine(column, Self.coarse)) }
        }
    }

    // More rows near the ground and more columns near the horizon.
    private static func height(_ row: Int, _ rows: Int) -> Double { top * pow(Double(row) / Double(rows - 1), 2) }
    private static func cosine(_ column: Int, _ columns: Int) -> Double {
        let x = Double(column) / Double(columns - 1) * 2 - 1
        return x * abs(x)
    }

    private static func read(_ table: [SIMD3<Double>], _ rows: Int, _ columns: Int, height: Double, up: Double) -> SIMD3<Double> {
        let r = (min(1, max(0, height / top))).squareRoot() * Double(rows - 1), x = max(-1, min(1, up))
        let c = ((x < 0 ? -(-x).squareRoot() : x.squareRoot()) + 1) / 2 * Double(columns - 1)
        let i = min(rows - 2, Int(r)), j = min(columns - 2, Int(c)), a = r - Double(i), b = c - Double(j)
        return table.withUnsafeBufferPointer { t in
            let first = i * columns + j, second = first + columns
            let low: SIMD3<Double> = t[first] * (1 - b) + t[first + 1] * b
            let high: SIMD3<Double> = t[second] * (1 - b) + t[second + 1] * b
            return low * (1 - a) + high * a
        }
    }

    private static func densities(_ height: Double) -> (air: Double, haze: Double, ozone: Double) {
        (exp(-height / 8), exp(-height / 1.2), max(0, 1 - abs(height - 25) / 15))
    }

    private static func extinction(_ height: Double) -> SIMD3<Double> {
        let d = densities(height)
        return rayleigh * d.air + haze * d.haze + ozone * d.ozone
    }

    /// Kilometres to the ground or to the edge of the air.
    private static func distance(radius: Double, up: Double) -> (length: Double, hitsGround: Bool) {
        let b = radius * up, toGround = b * b - (radius * radius - ground * ground)
        if up < 0, toGround >= 0 { return (max(0, -b - toGround.squareRoot()), true) }
        let edge = ground + top
        return (max(0, -b + max(0, b * b - (radius * radius - edge * edge)).squareRoot()), false)
    }

    /// The share of light that crosses the air in a direction. Zero when the ground is in the way.
    private static func follow(height: Double, up: Double) -> SIMD3<Double> {
        let radius = ground + height, path = distance(radius: radius, up: up)
        if path.hitsGround { return .zero }
        var depth = SIMD3<Double>.zero
        let steps = 60
        for step in 0..<steps { // closer together at the start, where the air is thickest
            let from = pow(Double(step) / Double(steps), 2) * path.length, to = pow(Double(step + 1) / Double(steps), 2) * path.length, t = (from + to) / 2
            depth += extinction((radius * radius + t * t + 2 * radius * t * up).squareRoot() - ground) * (to - from)
        }
        return SIMD3(exp(-depth.x), exp(-depth.y), exp(-depth.z))
    }

    func transmittance(height: Double, up: Double) -> SIMD3<Double> { Self.read(through, Self.rows, Self.columns, height: height, up: up) }

    /// Light scattered at least twice, for sunlight of strength 1 (Hillaire, section 5.5).
    private func manyTimes(height: Double, sunUp: Double) -> SIMD3<Double> {
        let sun = SIMD3((1 - sunUp * sunUp).squareRoot(), 0, sunUp), radius = Self.ground + height
        var second = SIMD3<Double>.zero, passed = SIMD3<Double>.zero
        let directions = 8
        for i in 0..<directions { for j in 0..<directions {
            let up = 1 - 2 * (Double(i) + 0.5) / Double(directions), around = 2 * .pi * (Double(j) + 0.5) / Double(directions), across = (1 - up * up).squareRoot()
            let way = SIMD3(across * cos(around), across * sin(around), up), path = Self.distance(radius: radius, up: up), steps = 20
            var share = SIMD3<Double>(repeating: 1)
            for step in 0..<steps {
                let length = path.length / Double(steps), point = SIMD3(0, 0, radius) + way * (Double(step) + 0.5) * length, far = simd_length(point), h = far - Self.ground
                let d = Self.densities(h), scattered = Self.rayleigh * d.air + Self.haze * (d.haze * Self.hazeAlbedo), lost = Self.extinction(h)
                let kept = SIMD3(exp(-lost.x * length), exp(-lost.y * length), exp(-lost.z * length)), gained = (SIMD3(repeating: 1) - kept) / simd_max(lost, SIMD3(repeating: 1e-12))
                second += share * scattered * transmittance(height: h, up: simd_dot(point, sun) / far) * gained / (4 * .pi)
                passed += share * scattered * gained
                share *= kept
            }
            if path.hitsGround {
                let point = SIMD3(0, 0, radius) + way * path.length, normal = simd_normalize(point), lit = max(0, simd_dot(normal, sun))
                second += share * transmittance(height: 0, up: lit) * lit * Self.groundAlbedo / .pi
            }
        } }
        let count = Double(directions * directions)
        return second / count / simd_max(SIMD3(repeating: 1) - passed / count, SIMD3(repeating: 0.05))
    }

    /// cd/m² per colour, seen from the ground. Degrees.
    func luminance(sun altitude: Double, altitude view: Double, azimuth: Double) -> SIMD3<Double> {
        let s = altitude * .pi / 180, v = view * .pi / 180, a = azimuth * .pi / 180
        let sun = SIMD3(cos(s), 0, sin(s)), way = SIMD3(cos(v) * cos(a), cos(v) * sin(a), sin(v)), cosine = simd_dot(sun, way)
        let rayleighPhase = 3 / (16 * .pi) * (1 + cosine * cosine), g = Self.hazeForward
        let hazePhase = 3 / (8 * .pi) * (1 - g * g) * (1 + cosine * cosine) / ((2 + g * g) * pow(1 + g * g - 2 * g * cosine, 1.5))
        let radius = Self.ground + 0.002, length = Self.distance(radius: radius, up: max(0, sin(v))).length, steps = 40
        var light = SIMD3<Double>.zero, share = SIMD3<Double>(repeating: 1)
        for step in 0..<steps {
            let from = pow(Double(step) / Double(steps), 2) * length, to = pow(Double(step + 1) / Double(steps), 2) * length
            let point = SIMD3(0, 0, radius) + way * ((from + to) / 2), far = simd_length(point), h = far - Self.ground, up = simd_dot(point, sun) / far
            let d = Self.densities(h), air = Self.rayleigh * d.air, haze = Self.haze * (d.haze * Self.hazeAlbedo), lost = Self.extinction(h), size = to - from
            let kept = SIMD3(exp(-lost.x * size), exp(-lost.y * size), exp(-lost.z * size))
            let direct = transmittance(height: h, up: up) * (air * rayleighPhase + haze * hazePhase)
            let indirect = Self.read(repeated, Self.coarse, Self.coarse, height: h, up: up) * (air + haze)
            light += share * (direct + indirect) * (SIMD3(repeating: 1) - kept) / simd_max(lost, SIMD3(repeating: 1e-12))
            share *= kept
        }
        return light * Self.sunlight * SkyAtmosphere.solarIlluminance
    }
}
