// Draws COSMOS's logo, a ringed planet at first light, and writes every size macOS needs.
// Usage: swift Scripts/make-icon.swift Resources/AppIcon.icns [preview.png]
import AppKit

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, alpha])!
}
func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient { CGGradient(colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))! }

func draw(_ pixels: Int) -> CGImage {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(pixels) / 1_024, y: CGFloat(pixels) / 1_024)
    c.interpolationQuality = .high
    // Apple's grid: a rounded square of 824 points with a soft shadow.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824), shape = CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -CGFloat(pixels) / 100), blur: CGFloat(pixels) / 50, color: color(0, 0.45))
    c.addPath(shape); c.setFillColor(color(0x060A1C)); c.fillPath()
    c.restoreGState()
    c.addPath(shape); c.clip()
    c.drawLinearGradient(gradient([(0, color(0x03040D)), (0.55, color(0x0A1236)), (1, color(0x1C2A6B))]), start: CGPoint(x: 700, y: 100), end: CGPoint(x: 330, y: 924), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    // Nebula glow.
    for (x, y, r, hex, a) in [(300.0, 760.0, 420.0, 0x4B5BE0, 0.42), (800, 330, 400, 0x7A2FB8, 0.34), (512, 500, 380, 0x2AA8E0, 0.20)] as [(CGFloat, CGFloat, CGFloat, UInt32, CGFloat)] {
        c.drawRadialGradient(gradient([(0, color(hex, a)), (1, color(hex, 0))]), startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
    }
    // Stars, always in the same places. Small sizes get only the large ones.
    var seed: UInt64 = 20_261_225
    func random() -> CGFloat { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return CGFloat(seed >> 40) / CGFloat(1 << 24) }
    for _ in 0..<110 {
        let x = 110 + random() * 804, y = 110 + random() * 804, size = 1.2 + pow(random(), 4) * 5, a = 0.35 + random() * 0.6
        if pixels >= 128 || size > 4 { c.setFillColor(color(0xEAF1FF, a)); c.fillEllipse(in: CGRect(x: x - size, y: y - size, width: size * 2, height: size * 2)) }
    }

    let middle = CGPoint(x: 512, y: 500), radius: CGFloat = 212
    // Half of the ring, behind or in front of the planet.
    func ring(front: Bool) {
        c.saveGState()
        c.translateBy(x: middle.x, y: middle.y); c.rotate(by: 0.42)
        c.clip(to: CGRect(x: -600, y: front ? -600 : 0, width: 1_200, height: 600))
        c.scaleBy(x: 1, y: 0.27)
        let bands: [(CGFloat, CGFloat, UInt32, CGFloat)] = pixels < 64 ? [(330, 66, 0xFFD79A, 1)] : [(290, 22, 0xB98A5A, 0.8), (322, 34, 0xFFE2B0, 0.98), (353, 18, 0xF2BE7C, 0.95), (381, 22, 0xD79A62, 0.85)]
        for (r, width, hex, a) in bands {
            c.setStrokeColor(color(hex, front ? a : a * 0.72)); c.setLineWidth(width)
            c.strokeEllipse(in: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r))
        }
        c.restoreGState()
    }
    ring(front: false)
    // Air around the planet, then the planet lit from the upper left.
    c.drawRadialGradient(gradient([(0, color(0x6CC8FF, 0.55)), (1, color(0x6CC8FF, 0))]), startCenter: middle, startRadius: radius * 0.9, endCenter: CGPoint(x: 496, y: 516), endRadius: radius * 1.35, options: [])
    c.saveGState()
    c.addEllipse(in: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius)); c.clip()
    c.drawRadialGradient(gradient([(0, color(0xDDF6FF)), (0.22, color(0x7FD0FF)), (0.5, color(0x3B78E8)), (0.76, color(0x2A2C96)), (1, color(0x0B0A2C))]),
                         startCenter: CGPoint(x: 420, y: 610), startRadius: 0, endCenter: CGPoint(x: 470, y: 545), endRadius: 335, options: [.drawsAfterEndLocation])
    if pixels >= 64 { // cloud bands along the ring's plane
        c.translateBy(x: middle.x, y: middle.y); c.rotate(by: 0.42)
        for (y, h, a) in [(120, 26, 0.16), (62, 40, 0.12), (-20, 22, 0.14), (-84, 34, 0.10), (-140, 20, 0.10)] as [(CGFloat, CGFloat, CGFloat)] {
            c.setFillColor(color(0xFFFFFF, a)); c.fillEllipse(in: CGRect(x: -radius * 1.15, y: y - h / 2, width: radius * 2.3, height: h))
        }
    }
    c.restoreGState()
    ring(front: true)

    // A bright star.
    let star = CGPoint(x: 742, y: 758), reach: CGFloat = pixels < 64 ? 92 : 78
    c.drawRadialGradient(gradient([(0, color(0xFFF6DA, 0.75)), (1, color(0xFFF6DA, 0))]), startCenter: star, startRadius: 0, endCenter: star, endRadius: 105, options: [])
    let sparkle = CGMutablePath()
    sparkle.move(to: CGPoint(x: star.x, y: star.y + reach))
    for (x, y) in [(1, 0), (0, -1), (-1, 0), (0, 1)] as [(CGFloat, CGFloat)] { sparkle.addQuadCurve(to: CGPoint(x: star.x + x * reach, y: star.y + y * reach), control: star) }
    c.addPath(sparkle); c.setFillColor(color(0xFFFBEF)); c.fillPath()
    // A thin light edge.
    c.addPath(shape); c.setStrokeColor(color(0xFFFFFF, 0.16)); c.setLineWidth(5); c.strokePath()
    return c.makeImage()!
}

func write(_ image: CGImage, to url: URL) throws { try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: url) }

let target = CommandLine.arguments[1], folder = FileManager.default.temporaryDirectory.appending(path: "Cosmos-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try write(draw(size), to: folder.appending(path: "icon_\(size)x\(size).png"))
    try write(draw(size * 2), to: folder.appending(path: "icon_\(size)x\(size)@2x.png"))
}
if CommandLine.arguments.count > 2 { try write(draw(1_024), to: URL(filePath: CommandLine.arguments[2])) }
let tool = Process()
tool.executableURL = URL(filePath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", folder.path, "-o", target]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: folder)
exit(tool.terminationStatus)
