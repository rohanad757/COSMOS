import ImageIO
import SwiftUI

/// Read in the background, no larger than needed.
struct PictureImage: View {
    /// For VoiceOver.
    let label: String
    /// Width divided by height.
    let shape: Double
    let file: URL?
    let pixels: Int
    @State private var image: CGImage?
    @State private var hasFailed = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit()
            } else {
                Rectangle().fill(.black).aspectRatio(shape, contentMode: .fit)
                    .overlay { if hasFailed { Text("The picture could not be opened.").foregroundStyle(.white) } }
            }
        }
        .clipShape(.rect(cornerRadius: 6))
        .accessibilityElement()
        .accessibilityLabel("Telescope picture: \(label)")
        .accessibilityAddTraits(.isImage)
        .task(id: file) {
            image = nil
            image = await Self.read(file, pixels: pixels)
            hasFailed = image == nil
        }
    }

    @concurrent private static func read(_ file: URL?, pixels: Int) async -> CGImage? {
        guard let file, let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary)
    }
}
