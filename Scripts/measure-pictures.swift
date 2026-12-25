// Compares telescope pictures with Gaia stars and measures where each picture really lies on the sky.
// Use: swiftc -O Scripts/measure-pictures.swift -o measure && ./measure <chosen.json> <star folder> <picture folder>... > measured.json
// Not part of the app. The stated centre, field and angle come from each observatory's page.
import CoreGraphics
import Foundation
import ImageIO

struct Stated: Decodable { let id: String, ra: Double, dec: Double, fov: [Double], north: Double }
struct Star { let ra: Double, dec: Double, magnitude: Double }
struct Peak { let x: Double, y: Double, light: Float, size: Float }
/// Pixel = middle + (a, b; c, d) x (east, north) in degrees on the tangent plane.
struct Fit { var a: Double, b: Double, c: Double, d: Double, x: Double, y: Double }

let arguments = CommandLine.arguments
let pictures = try JSONDecoder().decode([Stated].self, from: Data(contentsOf: URL(filePath: arguments[1])))

func stars(_ id: String) -> [Star] {
    guard let text = try? String(contentsOfFile: "\(arguments[2])/\(id).csv", encoding: .utf8) else { return [] }
    return text.split(separator: "\n").dropFirst().compactMap { line in
        let f = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard f.count > 4, let ra = Double(f[0]), let dec = Double(f[1]), let g = Double(f[4]) else { return nil }
        return Star(ra: ra, dec: dec, magnitude: g)
    }.sorted { $0.magnitude < $1.magnitude }
}

func tangent(_ s: Star, _ p: Stated) -> (Double, Double) {
    let r = Double.pi / 180, d0 = p.dec * r, d1 = s.dec * r, l = (s.ra - p.ra) * r
    let den = sin(d0) * sin(d1) + cos(d0) * cos(d1) * cos(l)
    return (cos(d1) * sin(l) / den / r, (cos(d0) * sin(d1) - sin(d0) * cos(d1) * cos(l)) / den / r)
}

/// Compact bright spots: where a narrow average stands out against a wide one.
func peaks(_ url: URL, limit: Int) -> (width: Int, height: Int, [Peak])? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    let w = image.width, h = image.height
    var grey = [UInt8](repeating: 0, count: w * h)
    grey.withUnsafeMutableBytes { bytes in
        CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            .draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    var sum = [Float](repeating: 0, count: (w + 1) * (h + 1)), total = [Double](repeating: 0, count: w + 1)
    // Sums are kept relative to a middle grey, so that Float is precise enough.
    for y in 0..<h { var row = 0.0; for x in 0..<w { row += Double(grey[y * w + x]) - 60; total[x + 1] += row; sum[(y + 1) * (w + 1) + x + 1] = Float(total[x + 1]) } }
    func box(_ x: Int, _ y: Int, _ r: Int) -> Float {
        let x0 = max(0, x - r), x1 = min(w, x + r + 1), y0 = max(0, y - r), y1 = min(h, y + r + 1)
        return (sum[y1 * (w + 1) + x1] - sum[y0 * (w + 1) + x1] - sum[y1 * (w + 1) + x0] + sum[y0 * (w + 1) + x0]) / Float((x1 - x0) * (y1 - y0))
    }
    var found: [Peak] = []
    // Faint stars are small spots, bright ones large.
    for (narrow, wide, share) in [(2, 12, 0.7), (7, 30, 0.3)] {
    var response = [Float](repeating: 0, count: w * h), some: [Peak] = []
    for y in 0..<h { for x in 0..<w { response[y * w + x] = box(x, y, narrow) - box(x, y, wide) } }
    for y in 4..<(h - 4) { for x in 4..<(w - 4) {
        let v = response[y * w + x]
        guard v > 12 else { continue }
        var isHighest = true
        search: for j in -4...4 { for i in -4...4 where (i, j) != (0, 0) {
            let o = response[(y + j) * w + x + i]
            if o > v || (o == v && (j < 0 || (j == 0 && i < 0))) { isHighest = false; break search }
        } }
        guard isHighest else { continue }
        // The centre of the light around it.
        var sx = 0.0, sy = 0.0, s = 0.0
        for j in -3...3 { for i in -3...3 { let q = Double(max(0, response[(y + j) * w + x + i])); sx += q * Double(i); sy += q * Double(j); s += q } }
        some.append(Peak(x: Double(x) + 0.5 + sx / s, y: Double(y) + 0.5 + sy / s, light: v, size: box(x, y, 9) - box(x, y, 40)))
    } }
    found += some.sorted { $0.light > $1.light }.prefix(Int(Double(limit) * share))
    }
    return (w, h, found)
}

struct Grid {
    var cells: [Int: [Peak]] = [:]
    init(_ peaks: [Peak]) { for p in peaks { cells[Self.key(p.x, p.y), default: []].append(p) } }
    static func key(_ x: Double, _ y: Double) -> Int { Int(x / 32) * 100_000 + Int(y / 32) }
    func nearest(_ x: Double, _ y: Double, within r: Double) -> Peak? {
        var best: Peak?, distance = r
        for i in Int((x - r) / 32)...Int((x + r) / 32) { for j in Int((y - r) / 32)...Int((y + r) / 32) {
            for p in cells[i * 100_000 + j] ?? [] { let d = hypot(p.x - x, p.y - y); if d < distance { best = p; distance = d } }
        } }
        return best
    }
}

func solve(_ rows: [([Double], Double)]) -> [Double]? { // least squares, three unknowns
    var m = [[Double]](repeating: [Double](repeating: 0, count: 4), count: 3)
    for (r, v) in rows { for i in 0..<3 { for j in 0..<3 { m[i][j] += r[i] * r[j] }; m[i][3] += r[i] * v } }
    for i in 0..<3 {
        guard let p = (i..<3).max(by: { abs(m[$0][i]) < abs(m[$1][i]) }), abs(m[p][i]) > 1e-12 else { return nil }
        m.swapAt(i, p)
        for k in 0..<3 where k != i { let f = m[k][i] / m[i][i]; for j in i..<4 { m[k][j] -= f * m[i][j] } }
    }
    return (0..<3).map { m[$0][3] / m[$0][$0] }
}

struct Result { var matched = 0, inside = 0, rms = 0.0, chance = 0.0, fit = Fit(a: 0, b: 0, c: 0, d: 0, x: 0, y: 0) }

/// `wide` also tries stated angles, sizes and centres that are further off.
func match(_ p: Stated, _ list: [Star], _ grid: Grid, _ all: [Peak], w: Double, h: Double, mirrored: Bool, wide: Bool) -> Result {
    let scale = w / (p.fov[0] / 60), n = p.north * .pi / 180, sign = mirrored ? -1.0 : 1.0
    let places = list.map { tangent($0, p) }
    func pixel(_ t: (Double, Double), _ f: Fit) -> (Double, Double) { (f.x + f.a * t.0 + f.b * t.1, f.y + f.c * t.0 + f.d * t.1) }
    // First the shift that most stars agree on.
    let reach = max(60, w * (wide ? 0.14 : 0.03)), bin = 10.0, side = Int(2 * reach / bin) + 1
    var best = (-1.0, Fit(a: 0, b: 0, c: 0, d: 0, x: 0, y: 0))
    for turn in wide ? Array(stride(from: -2.0, through: 2, by: 0.25)) : [0] {
        for size in wide ? Array(stride(from: 0.98, through: 1.021, by: 0.005)) : [1] {
            // y runs down. North is turned anticlockwise by `angle`, and east is 90 degrees further.
            let angle = n + turn * .pi / 180, k = scale * size
            var fit = Fit(a: -cos(angle) * k * sign, b: -sin(angle) * k * sign, c: sin(angle) * k, d: -cos(angle) * k, x: w / 2, y: h / 2)
            var votes = [Double](repeating: 0, count: side * side), count = 0
            for t in places {
                let q = pixel(t, fit)
                guard q.0 > 0, q.1 > 0, q.0 < w, q.1 < h, count < (wide ? 90 : 250) else { continue }
                count += 1
                for peak in all where abs(peak.x - q.0) < reach && abs(peak.y - q.1) < reach {
                    votes[Int((peak.y - q.1 + reach) / bin) * side + Int((peak.x - q.0 + reach) / bin)] += 1
                }
            }
            var top = (-1.0, 0, 0)
            for j in 1..<(side - 1) { for i in 1..<(side - 1) {
                let v = votes[j * side + i] + max(votes[j * side + i + 1], votes[j * side + i - 1], votes[(j + 1) * side + i], votes[(j - 1) * side + i])
                if v > top.0 { top = (v, i, j) }
            } }
            fit.x += (Double(top.1) + 0.5) * bin - reach; fit.y += (Double(top.2) + 0.5) * bin - reach
            if top.0 > best.0 { best = (top.0, fit) }
        }
    }
    return refine(best.1, places, grid, all, w: w, h: h)
}

/// Recognises the pattern of the brightest stars at any angle, up to 8 % away from the stated size: a pair of stars and a pair
/// of spots suggest a placement, and the other stars confirm or reject it.
func recognise(_ p: Stated, _ list: [Star], _ grid: Grid, _ all: [Peak], w: Double, h: Double, mirrored: Bool) -> Result {
    let scale = w / (p.fov[0] / 60), sign = mirrored ? 1.0 : -1.0
    let places = list.map { tangent($0, p) }, spots = Array(all.sorted { $0.size > $1.size }.prefix(90)), near = Grid(Array(all.sorted { $0.size > $1.size }.prefix(400)))
    let seen = Array(places.prefix(130)), first = Array(places.prefix(55))
    var best = (0, Fit(a: 0, b: 0, c: 0, d: 0, x: 0, y: 0))
    for i in first.indices { for j in first.indices where i != j {
        let u = ((first[j].0 - first[i].0) * sign * scale, -(first[j].1 - first[i].1) * scale), length = hypot(u.0, u.1)
        guard length > w * 0.15, length < w else { continue }
        for k in spots { for l in spots {
            let v = (l.x - k.x, l.y - k.y), ratio = hypot(v.0, v.1) / length
            guard abs(ratio - 1) < 0.08 else { continue }
            // The turn that takes u to v, as a complex number.
            let q = length * length, t = ((v.0 * u.0 + v.1 * u.1) / q, (v.1 * u.0 - v.0 * u.1) / q)
            let a = sign * scale * t.0, b = scale * t.1, c = sign * scale * t.1, d = -scale * t.0
            let fit = Fit(a: a, b: b, c: c, d: d, x: k.x - a * first[i].0 - b * first[i].1, y: k.y - c * first[i].0 - d * first[i].1)
            var hits = 0, inside = 0
            for (n, s) in seen.enumerated() {
                let x = fit.x + a * s.0 + b * s.1, y = fit.y + c * s.0 + d * s.1
                guard x > 40, y > 40, x < w - 40, y < h - 40 else { continue }
                inside += 1
                if near.nearest(x, y, within: 7) != nil { hits += 1 }
                if n == 14, hits < 4 { break }
            }
            if hits > best.0, inside >= 8 { best = (hits, fit) }
        } }
    } }
    return refine(best.1, places, grid, all, w: w, h: h)
}

func refine(_ start: Fit, _ places: [(Double, Double)], _ grid: Grid, _ all: [Peak], w: Double, h: Double) -> Result {
    func pixel(_ t: (Double, Double), _ f: Fit) -> (Double, Double) { (f.x + f.a * t.0 + f.b * t.1, f.y + f.c * t.0 + f.d * t.1) }
    var fit = start
    var result = Result(fit: fit)
    for tolerance in [22.0, 16, 11, 8, 6, 5, 5, 5] {
        var rows: [((Double, Double), Peak)] = [], inside = 0, square = 0.0
        for t in places {
            let q = pixel(t, fit)
            guard q.0 > 8, q.1 > 8, q.0 < w - 8, q.1 < h - 8 else { continue }
            inside += 1
            if let peak = grid.nearest(q.0, q.1, within: tolerance) { rows.append((t, peak)); square += pow(peak.x - q.0, 2) + pow(peak.y - q.1, 2) }
        }
        result = Result(matched: rows.count, inside: inside, rms: rows.isEmpty ? 0 : (square / Double(rows.count)).squareRoot(),
                        chance: Double(inside) * min(1, Double(all.count) * .pi * tolerance * tolerance / (w * h)), fit: fit)
        guard rows.count >= 6, let x = solve(rows.map { ([$0.0.0, $0.0.1, 1], $0.1.x) }), let y = solve(rows.map { ([$0.0.0, $0.0.1, 1], $0.1.y) }) else { break }
        fit = Fit(a: x[0], b: x[1], c: y[0], d: y[1], x: x[2], y: y[2])
    }
    return result
}

/// Powers of two coordinates up to a degree: 1, x, y, x2, xy, y2, ...
func powers(_ x: Double, _ y: Double, _ degree: Int) -> [Double] {
    (0...degree).flatMap { n in (0...n).map { k in pow(x, Double(n - k)) * pow(y, Double(k)) } }
}

func leastSquares(_ rows: [[Double]], _ values: [Double]) -> [Double]? {
    let n = rows[0].count
    var m = [[Double]](repeating: [Double](repeating: 0, count: n + 1), count: n)
    for (r, v) in zip(rows, values) { for i in 0..<n { for j in 0..<n { m[i][j] += r[i] * r[j] }; m[i][n] += r[i] * v } }
    for i in 0..<n {
        guard let p = (i..<n).max(by: { abs(m[$0][i]) < abs(m[$1][i]) }), abs(m[p][i]) > 1e-12 else { return nil }
        m.swapAt(i, p)
        for k in 0..<n where k != i { let f = m[k][i] / m[i][i]; if f != 0 { for j in i...n { m[k][j] -= f * m[i][j] } } }
    }
    return (0..<n).map { m[$0][n] / m[$0][$0] }
}

struct Check: Encodable { let ra, dec, u, v: Double }
struct Output: Encodable {
    let id: String, width: Int, height: Int, stars: Int, matched: Int, chance: Double, mirroredMatched: Int, degree: Int
    let rms: Double, heldOut: Int, heldOutRms: Double, heldOutWorst: Double, shift: Double
    /// Tangent point, and the place on the tangent plane in degrees (east, north) as polynomials of u and v, which run from
    /// -1 to 1: u to the right, v down.
    let ra, dec: Double, east: [Double], north: [Double], checks: [Check]
}

final class Box: @unchecked Sendable { var list: [Output] = []; let lock = NSLock() }
let box = Box()
DispatchQueue.concurrentPerform(iterations: pictures.count) { index in
    let p = pictures[index], list = stars(p.id)
    guard !list.isEmpty, let file = arguments[3...].map({ "\($0)/\(p.id).jpg" }).first(where: { FileManager.default.fileExists(atPath: $0) }),
          let (w, h, all) = peaks(URL(filePath: file), limit: max(600, list.count * 4)) else { return }
    let grid = Grid(all), width = Double(w), height = Double(h), isWide = p.fov[0] > 200
    func search(_ mirrored: Bool) -> Result {
        let near = match(p, list, grid, all, w: width, h: height, mirrored: mirrored, wide: false)
        if Double(near.matched) > 10 + 3 * near.chance { return near }
        let far = match(p, list, grid, all, w: width, h: height, mirrored: mirrored, wide: true)
        if Double(far.matched) > 10 + 3 * far.chance { return far }
        let any = recognise(p, list, grid, all, w: width, h: height, mirrored: mirrored)
        return [near, far, any].max { $0.matched < $1.matched }!
    }
    let straight = search(false), mirror = search(true)
    let places = list.map { tangent($0, p) }, half = p.fov[0] / 120
    let f = straight.fit
    // Sky to picture, first straight and for wide fields then curved. Every sixth star is kept out of the fit.
    var x = [f.x, f.a * half, f.b * half], y = [f.y, f.c * half, f.d * half], degree = 1
    var pairs: [(star: Int, t: (Double, Double), peak: Peak, off: Double)] = [], inside = 0
    let plan: [(Int, Double)] = isWide ? [(1, 40), (1, 30), (2, 25), (2, 16), (3, 12), (3, 8), (3, 6), (3, 6)] : [(1, 8), (1, 6), (1, 5), (1, 5)]
    for (next, tolerance) in plan {
        pairs = []; inside = 0
        for (n, t) in places.enumerated() {
            let q = powers(t.0 / half, t.1 / half, degree), px = zip(q, x).reduce(0) { $0 + $1.0 * $1.1 }, py = zip(q, y).reduce(0) { $0 + $1.0 * $1.1 }
            guard px > 8, py > 8, px < width - 8, py < height - 8 else { continue }
            inside += 1
            if let peak = grid.nearest(px, py, within: tolerance) { pairs.append((n, t, peak, hypot(peak.x - px, peak.y - py))) }
        }
        let used = pairs.filter { $0.star % 6 != 5 }
        guard used.count >= 8 else { break }
        let rows = used.map { powers($0.t.0 / half, $0.t.1 / half, next) }
        guard let a = leastSquares(rows, used.map(\.peak.x)), let b = leastSquares(rows, used.map(\.peak.y)) else { break }
        x = a; y = b; degree = next
    }
    // Picture to sky, from the same stars.
    let used = pairs.filter { $0.star % 6 != 5 }, held = pairs.filter { $0.star % 6 == 5 }
    func uv(_ k: Peak) -> (Double, Double) { (k.x / width * 2 - 1, k.y / height * 2 - 1) }
    guard used.count >= 6, let east = leastSquares(used.map { powers(uv($0.peak).0, uv($0.peak).1, degree) }, used.map(\.t.0)),
          let north = leastSquares(used.map { powers(uv($0.peak).0, uv($0.peak).1, degree) }, used.map(\.t.1)) else { return }
    func miss(_ k: (star: Int, t: (Double, Double), peak: Peak, off: Double)) -> Double {
        let q = powers(uv(k.peak).0, uv(k.peak).1, degree)
        return hypot(zip(q, east).reduce(0) { $0 + $1.0 * $1.1 } - k.t.0, zip(q, north).reduce(0) { $0 + $1.0 * $1.1 } - k.t.1) * 3_600
    }
    func rms(_ v: [Double]) -> Double { v.isEmpty ? 0 : (v.reduce(0) { $0 + $1 * $1 } / Double(v.count)).squareRoot() }
    let tolerance = plan.last!.1
    let out = Output(id: p.id, width: w, height: h, stars: inside, matched: pairs.count,
                     chance: Double(inside) * min(1, Double(all.count) * .pi * tolerance * tolerance / (width * height)), mirroredMatched: mirror.matched, degree: degree,
                     rms: rms(used.map(miss)), heldOut: held.count, heldOutRms: rms(held.map(miss)), heldOutWorst: held.map(miss).max() ?? 0,
                     shift: hypot(east[0], north[0]) * 3_600, ra: p.ra, dec: p.dec, east: east, north: north,
                     checks: held.sorted { $0.star < $1.star }.prefix(6).map { Check(ra: list[$0.star].ra, dec: list[$0.star].dec, u: uv($0.peak).0, v: uv($0.peak).1) })
    box.lock.withLock { box.list.append(out) }
}
let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
let order = pictures.map(\.id)
FileHandle.standardOutput.write(try encoder.encode(box.list.sorted { order.firstIndex(of: $0.id)! < order.firstIndex(of: $1.id)! }))
