// Makes the landscapes and the constellation artwork of Live Universe from the original downloads.
// See Resources/Landscapes/SOURCE.md and Resources/Artwork/SOURCE.md. Compile it, because it is slow otherwise:
//   swiftc -O Scripts/prepare-sky-scenery.swift -o prepare
//   ./prepare landscape <panorama.jpg> <highest degrees> <lowest degrees> <width> <name.astc> <name.json> [skyline.json]
//   ./prepare artwork <index.json> <folder with drawings> <artwork.json> <folder for drawings>
import CoreGraphics
import Foundation
import ImageIO

func fail(_ text: String) -> Never { print(text); exit(1) }

/// 8 bits per channel, with straight alpha.
struct Picture {
    let width: Int, height: Int
    var bytes: [UInt8]

    init(width: Int, height: Int) { (self.width, self.height, bytes) = (width, height, [UInt8](repeating: 0, count: width * height * 4)) }

    init(_ path: String, width: Int, height: Int) {
        guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { fail("cannot read \(path)") }
        self.init(width: width, height: height)
        bytes.withUnsafeMutableBytes { bytes in
            let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    func value(_ x: Int, _ y: Int, _ channel: Int) -> Double { Double(bytes[(y * width + (x + width) % width) * 4 + channel]) }

    /// Averages colour by how much of it is there, so that the sky's colour does not creep in along the horizon.
    var half: Picture {
        var small = Picture(width: width / 2, height: height / 2)
        for y in 0..<small.height { for x in 0..<small.width {
            var sum = [0.0, 0, 0], alpha = 0.0, weight = 0.0
            for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                let a = value(2 * x + i, 2 * y + j, 3)
                alpha += a
                weight += max(a, 0.01)
                for k in 0..<3 { sum[k] += value(2 * x + i, 2 * y + j, k) * max(a, 0.01) }
            }
            for k in 0..<3 { small.bytes[(y * small.width + x) * 4 + k] = UInt8(min(255, (sum[k] / weight).rounded())) }
            small.bytes[(y * small.width + x) * 4 + 3] = UInt8((alpha / 4).rounded())
        } }
        return small
    }

    /// An ASTC file with blocks of 4 x 4 pixels. ImageIO writes the lowest row first, but a GPU expects the highest.
    var astc: Data {
        var turned = [UInt8]()
        turned.reserveCapacity(bytes.count)
        for y in (0..<height).reversed() { turned += bytes[(y * width * 4)..<((y + 1) * width * 4)] }
        let provider = CGDataProvider(data: Data(turned) as CFData)!
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        let data = NSMutableData(), destination = CGImageDestinationCreateWithData(data, "org.khronos.astc" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, ["kCGImagePropertyASTCBlockSize" as CFString: 0x44] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { fail("could not write ASTC") }
        return data as Data
    }
}

// MARK: Landscapes

func landscape(_ paths: [String]) throws {
    guard let highest = Double(paths[1]), let lowest = Double(paths[2]), let width = Int(paths[3]) else { fail("numbers expected") }
    let all = Picture(paths[0], width: width, height: width / 2), perDegree = Double(width) / 360
    // The skyline is the path around the whole picture that crosses the strongest steps from bright, blue sky to darker ground
    // with the fewest jumps up and down. Found with dynamic programming, on a copy of half the width.
    let small = Picture(paths[0], width: width / 2, height: width / 4), scale = perDegree / 2
    let top = Int((90 - highest) * scale), bottom = Int((90 + 1.2) * scale), rows = bottom - top
    func step(_ x: Int, _ y: Int) -> Double {
        func sky(_ y: Int) -> Double { small.value(x, y, 2) * 1.0 + small.value(x, y, 1) * 0.3 - small.value(x, y, 0) * 0.3 }
        return (sky(y - 2) + sky(y - 1) - sky(y) - sky(y + 1)) / 2
    }
    // Haze and a sunset can hide the edge. Then a line read by eye tells where to look.
    var guide: [Double]?, raise = 0.0
    if paths.count > 6 {
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(filePath: paths[6]))) as! [String: Any], points = file["points"] as! [[Double]]
        raise = file["raise"] as! Double
        guide = (0..<small.width).map { x in
            let degrees = Double(x) / scale, next = points.firstIndex { $0[0] > degrees } ?? points.count - 1, a = points[max(0, next - 1)], b = points[next]
            return a[1] + (b[1] - a[1]) * min(1, max(0, (degrees - a[0]) / max(0.01, b[0] - a[0])))
        }
    }
    func shade(_ x: Int, _ y: Int) -> Double { log(small.value(x, y, 0) + small.value(x, y, 1) + small.value(x, y, 2) + 20) }
    func gain(_ x: Int, _ row: Int) -> Double {
        guard let guide else { return min(step(x, row), 60) }
        let away = (90 - Double(row) / scale - guide[x]) / 0.10
        return min(150 * (shade(x, row - 1) - shade(x, row + 1)), 30) - 4 * away * away
    }
    let columns = small.width + small.width / 4 // further than once around, so that the ends meet
    var cost = [Double](repeating: 0, count: rows), from = [[Int16]]()
    for x in 0..<columns {
        var next = [Double](repeating: 0, count: rows), way = [Int16](repeating: 0, count: rows)
        for r in 0..<rows {
            var best = -Double.infinity
            for d in -12...12 where r + d >= 0 && r + d < rows {
                let c = cost[r + d] - Double(abs(d)) * 1.2
                if c > best { (best, way[r]) = (c, Int16(d)) }
            }
            next[r] = best + gain(x % small.width, top + r)
        }
        (cost, _) = (next, from.append(way))
    }
    var row = cost.indices.max { cost[$0] < cost[$1] }!, line = [Int](repeating: 0, count: columns)
    for x in (0..<columns).reversed() {
        line[x] = row
        row += Int(from[x][row])
    }
    // Rows of the full picture. Nothing below the true horizon can be seen from a level place, so the ground always reaches up to it.
    let skyline = (0..<small.width).map { x in min(Double(top + line[x < small.width / 8 ? x + small.width : x]) * 2, (90 + raise) * perDegree) }

    let first = Int((90 - highest) * perDegree) / 4 * 4, height = Int((highest - lowest) * perDegree) / 256 * 256
    var part = Picture(width: width, height: height)
    for y in 0..<height { for x in 0..<width {
        // Never use the colour of the sky, not even below a soft edge.
        let edge = skyline[x / 2] * 0.5 + skyline[(x + 1) / 2 % small.width] * 0.5
        let source = max(y + first, Int(Double(top + line[x / 2 < small.width / 8 ? x / 2 + small.width : x / 2]) * 2) + 3)
        for k in 0..<3 { part.bytes[(y * width + x) * 4 + k] = UInt8(all.value(x, min(source, all.height - 1), k)) }
        part.bytes[(y * width + x) * 4 + 3] = UInt8(min(1, max(0, (Double(y + first) + 0.5 - edge) / 2 + 0.5)) * 255)
    } }
    if guide != nil { // taken at dusk, in violet light; this gives the dry ground the colours it has by day
        let gains = [1.0, 1.10, 0.74].map { pow($0, 1 / 2.2) }
        for i in stride(from: 0, to: part.bytes.count, by: 4) { for k in 0..<3 { part.bytes[i + k] = UInt8(min(255, Double(part.bytes[i + k]) * gains[k])) } }
        evenOut(&part, skyline: skyline.map { $0 - Double(first) }, perDegree: perDegree)
    }
    // The mean colour as linear light, to know how much light the ground returns.
    var mean = [0.0, 0, 0], count = 0.0
    for i in stride(from: 0, to: part.bytes.count, by: 4 * 37) where part.bytes[i + 3] == 255 {
        for k in 0..<3 { mean[k] += pow(Double(part.bytes[i + k]) / 255, 2.2) }
        count += 1
    }
    var file = Data(), level = part
    while true {
        file += level.astc
        guard level.width % 8 == 0, level.height % 8 == 0, level.width > 32 else { break }
        level = level.half
    }
    try file.write(to: URL(filePath: paths[4]))
    let profile = (0..<360).map { degree -> Double in
        let range = Int(Double(degree) / 360 * Double(small.width))..<Int(Double(degree + 1) / 360 * Double(small.width))
        return ((90 - range.map { skyline[$0] }.min()! / perDegree + raise) * 100).rounded() / 100
    }
    let json: [String: Any] = ["highest": 90 - Double(first) / perDegree + raise, "lowest": 90 - Double(first + height) / perDegree + raise, "skyline": profile, "mean": mean.map { ($0 / count * 1e4).rounded() / 1e4 }]
    try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys]).write(to: URL(filePath: paths[5]))
    print(width, height, "skyline", profile.min()!, "to", profile.max()!, "degrees; mean", mean.map { $0 / count }, "file", file.count)
}

/// Takes the glow of the sunset out of the distant land, so that it does not shine at night or in the wrong direction: along the horizon,
/// every part gets the average colour of the land there, fading out six degrees below.
func evenOut(_ part: inout Picture, skyline: [Double], perDegree: Double) {
    let width = part.width, bins = 180, band = Int(1.6 * perDegree)
    var sums = [[Double]](repeating: [0, 0, 0], count: bins)
    for x in stride(from: 0, to: width, by: 2) {
        let from = Int(skyline[x / 2]) + 3
        for y in stride(from: from, to: from + band, by: 3) { for k in 0..<3 { sums[x * bins / width][k] += pow(part.value(x, y, k) / 255, 2.2) } }
    }
    let smooth = (0..<bins).map { bin in (0..<3).map { k in (-6...6).reduce(0) { $0 + sums[(bin + $1 + bins) % bins][k] } } }
    // Distant land is a little bluish; the photo's dusk made it violet.
    let usual = (0..<3).map { k in smooth.map { $0[k] }.sorted()[bins * 3 / 10] }, light = 0.2126 * usual[0] + 0.7152 * usual[1] + 0.0722 * usual[2]
    let sorted = [0.92, 1.0, 1.10].map { $0 * light * 0.85 }
    for x in 0..<width {
        let place = Double(x) / Double(width) * Double(bins) - 0.5, bin = Int(floor(place)), share = place - floor(place)
        let factors = (0..<3).map { k in min(1.6, max(0.12, sorted[k] / (smooth[(bin + bins) % bins][k] * (1 - share) + smooth[(bin + 1) % bins][k] * share))) }
        for y in 0..<min(part.height, Int(skyline[x / 2] + 7 * perDegree)) {
            let below = (Double(y) - skyline[x / 2]) / perDegree, strength = 1 - min(1, max(0, (below - 1.5) / 4.5))
            for k in 0..<3 { part.bytes[(y * width + x) * 4 + k] = UInt8(min(255, part.value(x, y, k) * pow(pow(factors[k], strength), 1 / 2.2))) }
        }
    }
}

// MARK: Constellation artwork

func artwork(_ paths: [String]) throws {
    let index = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(filePath: paths[0]))) as! [String: Any]
    var result = [[String: Any]]()
    for constellation in index["constellations"] as! [[String: Any]] {
        guard let image = constellation["image"] as? [String: Any], let size = image["size"] as? [Int], let anchors = image["anchors"] as? [[String: Any]], anchors.count == 3,
              let file = image["file"] as? String, let id = (constellation["id"] as? String)?.split(separator: " ").last else { continue }
        let name = (file as NSString).lastPathComponent
        guard name.allSatisfy({ $0.isLetter || $0.isNumber || "-_.".contains($0) }) else { fail("unexpected name") }
        let from = URL(filePath: paths[1]).appending(path: name), to = URL(filePath: paths[3]).appending(path: name)
        guard let source = CGImageSourceCreateWithURL(from as CFURL, nil), let picture = CGImageSourceCreateImageAtIndex(source, 0, nil), [picture.width, picture.height] == size else { fail("size of \(name)") }
        try? FileManager.default.removeItem(at: to)
        try FileManager.default.copyItem(at: from, to: to)
        result.append(["constellation": String(id), "file": (name as NSString).deletingPathExtension,
                       // 0 to 1 from the top left, with the Hipparcos star that belongs there.
                       "anchors": anchors.map { anchor -> [String: Any] in
                           let place = anchor["pos"] as! [Int]
                           return ["star": anchor["hip"] as! Int, "x": Double(place[0]) / Double(size[0]), "y": Double(place[1]) / Double(size[1])]
                       }])
    }
    try JSONSerialization.data(withJSONObject: ["artwork": result.sorted { ($0["constellation"] as! String) < ($1["constellation"] as! String) }], options: [.sortedKeys, .prettyPrinted]).write(to: URL(filePath: paths[2]))
    print(result.count, "drawings")
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch (arguments.first, arguments.count) {
case ("landscape", 7), ("landscape", 8): try landscape(Array(arguments.dropFirst()))
case ("artwork", 5): try artwork(Array(arguments.dropFirst()))
default: fail("see the top of the script")
}
