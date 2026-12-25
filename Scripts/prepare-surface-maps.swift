// Makes the app's surface maps from the original downloads. See Resources/Maps/SOURCE.md.
// Usage: swift Scripts/prepare-surface-maps.swift <folder with the four originals> <output folder>
//
// The giant planets are made by prepare-deep-sky-and-giants.swift. Earth is copied unchanged. The Moon is only converted to JPEG. Mars is made smaller, because its original is
// wider than a GPU texture can be. In Pluto's map, black means "never photographed" and becomes flat grey.
import CoreGraphics
import Foundation
import ImageIO

let input = URL(filePath: CommandLine.arguments[1]), output = URL(filePath: CommandLine.arguments[2])

func draw(_ name: String, width: Int?) -> CGContext {
    let source = CGImageSourceCreateWithURL(input.appending(path: name) as CFURL, nil)!
    let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    let width = width ?? image.width
    let context = CGContext(data: nil, width: width, height: width / 2, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: width / 2))
    return context
}

func save(_ context: CGContext, as name: String, quality: Double) {
    let destination = CGImageDestinationCreateWithURL(output.appending(path: name) as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(name)") }
}

for (original, name) in [("world.200408.3x5400x2700.jpg", "earth.jpg")] {
    try? FileManager.default.removeItem(at: output.appending(path: name))
    try FileManager.default.copyItem(at: input.appending(path: original).resolvingSymlinksInPath(), to: output.appending(path: name))
}
save(draw("lroc_color_poles_4k.tif", width: nil), as: "moon.jpg", quality: 0.92)
save(draw("mars_viking_mdim21_clrmosaic_1km.jpg", width: 8_192), as: "mars.jpg", quality: 0.85)

let pluto = draw("PIA11707.jpg", width: nil), width = pluto.width, height = pluto.height
let pixels = pluto.data!.bindMemory(to: UInt8.self, capacity: width * height * 4)
// Everything black that is connected to the bottom edge.
var unseen = [Bool](repeating: false, count: width * height)
var queue: [Int] = []
func visit(_ index: Int) {
    guard !unseen[index], max(pixels[index * 4], pixels[index * 4 + 1], pixels[index * 4 + 2]) <= 10 else { return }
    unseen[index] = true
    queue.append(index)
}
for x in 0..<width { visit((height - 1) * width + x) }
while let index = queue.popLast() {
    let x = index % width, y = index / width
    if x > 0 { visit(index - 1) }
    if x < width - 1 { visit(index + 1) }
    if y > 0 { visit(index - width) }
    if y < height - 1 { visit(index + width) }
}
// A few pixels more, because JPEG blurs the edge.
let reach = 4
for index in 0..<width * height where unseen[index] {
    let x = index % width, y = index / width
    for v in max(0, y - reach)...min(height - 1, y + reach) {
        for u in max(0, x - reach)...min(width - 1, x + reach) where v == y || u == x {
            for channel in 0..<3 { pixels[(v * width + u) * 4 + channel] = 110 }
        }
    }
}
print("Pluto: \(unseen.count { $0 } * 100 / unseen.count) % of the map was never photographed")
save(pluto, as: "pluto.jpg", quality: 0.88)
