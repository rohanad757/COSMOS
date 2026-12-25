// Makes the Milky Way, the cloud maps of the giant planets and the scan of Saturn's rings from the original downloads.
// See Resources/Sky/SOURCE.md and Resources/Maps/SOURCE.md. Compile it, because it is slow otherwise:
//   swiftc -O Scripts/prepare-deep-sky-and-giants.swift -o prepare
//   ./prepare sky <milkyway_2020_8k.exr> <hiptyc_2020_4k.exr> <hipparcos.stars> <milky-way.astc>
//   ./prepare giant <name> <OPAL map.tif> <name.jpg>
//   ./prepare rings <PIA11142.jpg> <saturn-rings.png>
import CoreGraphics
import Foundation
import ImageIO
import simd

struct Picture {
    let width: Int, height: Int
    var pixels: [SIMD4<Float>]

    init(width: Int, height: Int, pixels: [SIMD4<Float>]? = nil) {
        self.width = width
        self.height = height
        self.pixels = pixels ?? Array(repeating: .zero, count: width * height)
    }

    /// Linear values for EXR files, and the numbers in the file divided by 255 for others.
    init(_ path: String, isLinear: Bool) {
        let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil)!
        let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldAllowFloat: true] as CFDictionary)!
        self.init(width: image.width, height: image.height)
        let space = CGColorSpace(name: isLinear ? CGColorSpace.extendedLinearSRGB : CGColorSpace.sRGB)!
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 32, bytesPerRow: width * 16, space: space,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    subscript(x: Int, y: Int) -> SIMD4<Float> {
        get { pixels[min(max(y, 0), height - 1) * width + (x % width + width) % width] }
        set { pixels[min(max(y, 0), height - 1) * width + (x % width + width) % width] = newValue }
    }

    var half: Picture {
        var small = Picture(width: width / 2, height: height / 2)
        for y in 0..<small.height { for x in 0..<small.width {
            small.pixels[y * small.width + x] = (self[2 * x, 2 * y] + self[2 * x + 1, 2 * y] + self[2 * x, 2 * y + 1] + self[2 * x + 1, 2 * y + 1]) / 4
        } }
        return small
    }

    /// 8 bits per channel with the sRGB curve.
    var image: CGImage {
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        for i in pixels.indices { for k in 0..<3 {
            let v = min(max(pixels[i][k], 0), 1)
            bytes[i * 4 + k] = UInt8(((v <= 0.003_130_8 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055) * 255).rounded())
        } }
        return CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    }
}

func encoded(_ image: CGImage, as type: String, _ options: [CFString: Any] = [:]) -> Data {
    let data = NSMutableData(), destination = CGImageDestinationCreateWithData(data, type as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, options as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(type)") }
    return data as Data
}

// MARK: Milky Way

/// Stored values are the original's times this. Only the cores of a few star clusters are brighter than 1 then.
let gain: Float = 4

func sky(_ paths: [String]) throws {
    var sky = Picture(paths[0], isLinear: true), bright = Picture(paths[1], isLinear: true)
    // The second map holds the stars that the first leaves out. Those that the app draws as points are taken out of it.
    let data = try Data(contentsOf: URL(filePath: paths[2])), before = bright.pixels.reduce(SIMD4.zero, +) / Float(bright.pixels.count)
    data.withUnsafeBytes { bytes in
        for index in 0..<Int(bytes.loadUnaligned(fromByteOffset: 12, as: UInt32.self)) {
            let start = 16 + index * 64, magnitude = bytes.loadUnaligned(fromByteOffset: start + 32, as: Float.self)
            guard magnitude <= 10 else { continue }
            let ascension = bytes.loadUnaligned(fromByteOffset: start, as: Double.self), declination = bytes.loadUnaligned(fromByteOffset: start + 8, as: Double.self)
            let x = Double(bright.width) * (0.5 - ascension / 360), y = Double(bright.height) * (90 - declination) / 180
            let reach = magnitude > 7 ? 2.0 : magnitude > 5 ? 3 : magnitude > 3 ? 5 : 9, wide = min(reach / max(cos(declination * .pi / 180), 0.02), 400)
            for v in Int(y - reach)...Int(y + reach) where v >= 0 && v < bright.height {
                for u in Int((x - wide).rounded(.down))...Int(x + wide) {
                    let across = (Double(u) + 0.5 - x) / wide * reach, down = Double(v) + 0.5 - y
                    if across * across + down * down <= reach * reach { bright[u, v] = .zero }
                }
            }
        }
    }
    let after = bright.pixels.reduce(SIMD4.zero, +) / Float(bright.pixels.count)
    print("bright stars, mean light before \(before.y), after \(after.y); Milky Way \(sky.pixels.reduce(SIMD4.zero, +).y / Float(sky.pixels.count))")
    let scale = Float(bright.width) / Float(sky.width)
    for y in 0..<sky.height { for x in 0..<sky.width {
        let u = (Float(x) + 0.5) * scale - 0.5, v = (Float(y) + 0.5) * scale - 0.5, i = Int(u.rounded(.down)), j = Int(v.rounded(.down)), a = u - Float(i), b = v - Float(j)
        let top = bright[i, j] * (1 - a) + bright[i + 1, j] * a, bottom = bright[i, j + 1] * (1 - a) + bright[i + 1, j + 1] * a
        sky.pixels[y * sky.width + x] = (sky.pixels[y * sky.width + x] + top * (1 - b) + bottom * b) * gain
    } }
    // ImageIO writes the lowest row of an ASTC file first, but a GPU expects the highest.
    for y in 0..<sky.height / 2 { for x in 0..<sky.width { sky.pixels.swapAt(y * sky.width + x, (sky.height - 1 - y) * sky.width + x) } }
    // Every size down to 16 pixels, one ASTC file after the other.
    var file = Data(), level = sky
    while true {
        file += encoded(level.image, as: "org.khronos.astc", ["kCGImagePropertyASTCBlockSize" as CFString: 0x44])
        guard level.width > 16 else { break }
        level = level.half
    }
    try file.write(to: URL(filePath: paths[3]))
}

// MARK: Giant planets

/// The result is relative: 0.5 is the planet's mean, and the app multiplies it by the planet's measured colour.
func giant(_ name: String, _ from: String, _ to: String) throws {
    var map = Picture(from, isLinear: false)
    let width = map.width, height = map.height
    func latitude(_ y: Int) -> Double { 90 - (Double(y) + 0.5) / Double(height) * 180 }
    func row(_ latitude: Double) -> Int { min(max(Int((90 - latitude) / 180 * Double(height)), 0), height - 1) }
    // Saturn, Uranus and Neptune come in strongly exaggerated colours, of which only the brightness is used.
    if name != "jupiter" {
        for i in map.pixels.indices { map.pixels[i] = SIMD4(repeating: simd_dot(map.pixels[i], SIMD4(0.299, 0.587, 0.114, 0))) }
    }
    /// The seen part next to `edge` is continued to `end`: at first as it is there, further on as the mean of its latitude.
    func fill(from edge: Int, to end: Int) {
        let step = end > edge ? 1 : -1
        var near = [SIMD4<Float>](repeating: .zero, count: width), mean = SIMD4<Float>.zero
        for x in 0..<width { for k in 0..<4 { near[x] += map[x, edge - step * k] / 4 } }
        for x in 0..<width { mean += near[x] / Float(width) }
        for y in stride(from: edge + step, through: end, by: step) {
            let share = min(1, Float(abs(y - edge)) / Float(height) * 180 / 5)
            for x in 0..<width { map[x, y] = near[x] * (1 - share) + mean * share }
        }
    }
    switch name {
    case "jupiter":
        fill(from: row(82), to: 0)
        fill(from: row(-79), to: height - 1)
    case "saturn":
        fill(from: row(67), to: 0)
        // The rings and their shadow hid the equator. The gap is bridged evenly from edge to edge.
        let top = row(17), bottom = row(0)
        for x in 0..<width {
            let above = (0..<4).reduce(SIMD4<Float>.zero) { $0 + map[x, top - $1] } / 4, below = (0..<4).reduce(SIMD4<Float>.zero) { $0 + map[x, bottom + $1] } / 4
            for y in top...bottom { map[x, y] = above + (below - above) * Float(y - top) / Float(bottom - top) }
        }
    case "uranus":
        // Nothing stands out in it but the change with latitude.
        for y in 0..<height {
            let mean = (0..<width).reduce(SIMD4<Float>.zero) { $0 + map[$1, y] } / Float(width)
            for x in 0..<width { map[x, y] = mean }
        }
        fill(from: row(2), to: height - 1)
    case "neptune":
        // How far north the pictures reach differs with longitude; beyond that are streaks of single colours.
        fill(from: row(36), to: 0)
    default: fatalError("unknown planet")
    }
    var sum = SIMD4<Double>.zero, weight = 0.0, low = SIMD4<Float>(repeating: 9), high = SIMD4<Float>.zero
    for y in 0..<height { let w = cos(latitude(y) * .pi / 180); for x in 0..<width { sum += SIMD4<Double>(map[x, y]) * w; weight += w } }
    let mean = SIMD4<Float>(sum / weight)
    for i in map.pixels.indices { map.pixels[i] = map.pixels[i] / mean * 0.5; low = min(low, map.pixels[i]); high = max(high, map.pixels[i]) }
    print(name, width, height, "from", low * 2, "to", high * 2, "times the mean")
    try encoded(map.image, as: "public.jpeg", [kCGImageDestinationLossyCompressionQuality: 0.92]).write(to: URL(filePath: to))
}

// MARK: Saturn's rings

/// Radius in km at a column of the scan. Fitted to the middles or edges of narrow gaps and ringlets with known radii
/// (PDS Ring-Moon Systems Node, Saturn's Ring System).
let anchors: [(name: String, column: Double, radius: Double)] = [
    ("Titan Ringlet", 1_693.5, 77_878.5), ("Maxwell Ringlet", 3_306, 87_509.5), ("Dawes Gap", 3_755, 90_210.5), ("B ring edge", 8_102, 117_570),
    ("Encke Gap", 10_583, 133_584), ("Keeler Gap", 11_026, 136_504.5), ("A ring edge", 11_065, 136_770)
]

func rings(_ from: String, _ to: String) throws {
    // A curve of the second degree through the anchors, by least squares.
    var matrix = simd_double3x3(0), right = SIMD3<Double>.zero
    for anchor in anchors {
        let u = anchor.column / 10_000, basis = SIMD3(1, u, u * u)
        matrix += simd_double3x3(basis * basis.x, basis * basis.y, basis * basis.z)
        right += basis * anchor.radius
    }
    let curve = matrix.inverse * right
    func smooth(_ column: Double) -> Double { let u = column / 10_000; return curve.x + curve.y * u + curve.z * u * u }
    // What remains, less than 80 km, is taken away in straight lines from anchor to anchor.
    let errors = anchors.map { smooth($0.column) - $0.radius }
    print("errors of the smooth curve in km:", errors.map { $0.rounded() })
    func radius(_ column: Double) -> Double {
        let next = anchors.firstIndex { $0.column > column } ?? anchors.count
        guard next > 0, next < anchors.count else { return smooth(column) - errors[next > 0 ? next - 1 : 0] }
        let share = (column - anchors[next - 1].column) / (anchors[next].column - anchors[next - 1].column)
        return smooth(column) - errors[next - 1] * (1 - share) - errors[next] * share
    }

    let scan = Picture(from, isLinear: false), middle = 730
    let line = (0..<scan.width).map { x in (-20...20).reduce(SIMD4<Float>.zero) { $0 + scan[x, middle + $1] } / 41 }
    // Equal steps of radius over the C, B and A rings.
    let inner = 74_491.0, outer = 136_770.0, count = 8_192
    var result = [UInt8](), column = 1
    for i in 0..<count {
        let wanted = inner + (Double(i) + 0.5) / Double(count) * (outer - inner)
        while column < scan.width - 1, radius(Double(column) + 0.5) < wanted { column += 1 }
        let a = radius(Double(column) - 0.5), share = Float(min(max((wanted - a) / (radius(Double(column) + 0.5) - a), 0), 1))
        let value = line[column - 1] * (1 - share) + line[column] * share
        // Where the scan is black there is a gap, which also lets light through.
        let filled = min(1, max(0, (max(value.x, value.y, value.z) * 255 - 14) / 16))
        result += (0..<3).map { UInt8((value[$0] * 255).rounded()) } + [UInt8((filled * 255).rounded())]
    }
    // Not premultiplied: the last channel is not a transparency but the share of the band's particles.
    let image = CGImage(width: count, height: 1, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: count * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: CGDataProvider(data: Data(result) as CFData)!, decode: nil,
                        shouldInterpolate: false, intent: .defaultIntent)!
    try encoded(image, as: "public.png").write(to: URL(filePath: to))
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "sky": try sky(Array(arguments[1...]))
case "giant": try giant(arguments[1], arguments[2], arguments[3])
case "rings": try rings(arguments[1], arguments[2])
default: fatalError("sky, giant or rings")
}
