// Packs the 768 tiles of order 3 of "DSS colored" (CDS/P/DSS2/color) unchanged into one file, with orders 1 and 2 made from them.
// Four pixels become one by averaging their light, so faint and bright places keep their brightness.
import CoreGraphics
import Foundation
import ImageIO

let folder = URL(filePath: CommandLine.arguments[1]), output = URL(filePath: CommandLine.arguments[2]), side = SkyTile.pixels
let space = CGColorSpace(name: CGColorSpace.sRGB)!, info = CGImageAlphaInfo.noneSkipLast.rawValue
let toLight = (0..<256).map { v -> Float in let c = Float(v) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
func toByte(_ light: Float) -> UInt8 { UInt8(min(255, max(0, (light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055) * 255 + 0.5))) }

let files = (0..<SkyTile.count(order: 3)).map { try! Data(contentsOf: folder.appending(path: "Npix\($0).jpg")) }
/// Linear light, half as wide and high as a tile.
func halved(_ pixels: [UInt8]) -> [Float] {
    var result = [Float](repeating: 0, count: side / 2 * side / 2 * 3)
    for y in 0..<side { for x in 0..<side { for c in 0..<3 { result[(y / 2 * side / 2 + x / 2) * 3 + c] += toLight[Int(pixels[(y * side + x) * 4 + c])] / 4 } } }
    return result
}
func pixels(_ file: Data) -> [UInt8] {
    let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithData(file as CFData, nil)!, 0, nil)!
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: info)!
    // The files name no colour space; sRGB is what every viewer takes them for.
    context.draw(image.copy(colorSpace: space) ?? image, in: CGRect(x: 0, y: 0, width: side, height: side))
    return pixels
}
var orders = [files], halves = files.map { halved(pixels($0)) }
for order in [2, 1] {
    var tiles: [Data] = [], next: [[Float]] = []
    for index in 0..<SkyTile.count(order: order) {
        let tile = SkyTile(order: order, index: index)
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        for part in tile.parts {
            let place = part.place(in: tile), left = Int(place.left * Double(side)), top = Int(place.top * Double(side)), light = halves[part.index]
            for y in 0..<side / 2 { for x in 0..<side / 2 { for c in 0..<3 { pixels[((top + y) * side + left + x) * 4 + c] = toByte(light[(y * side / 2 + x) * 3 + c]) } } }
        }
        next.append(halved(pixels))
        let image = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: info)!.makeImage()!
        let file = NSMutableData(), writer = CGImageDestinationCreateWithData(file, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(writer, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
        precondition(CGImageDestinationFinalize(writer))
        tiles.append(file as Data)
    }
    orders.insert(tiles, at: 0)
    halves = next
}
let all = orders.flatMap { $0 }
var result = Data("COSMOSKY".utf8), offset = UInt64(16 + 8 * (all.count + 1))
for order in [UInt32(1), 3] { withUnsafeBytes(of: order.littleEndian) { result.append(contentsOf: $0) } }
for size in all.map(\.count) + [0] { withUnsafeBytes(of: offset.littleEndian) { result.append(contentsOf: $0) }; offset += UInt64(size) }
for file in all { result.append(file) }
try! result.write(to: output)
print("\(all.count) tiles, \(result.count) bytes")
