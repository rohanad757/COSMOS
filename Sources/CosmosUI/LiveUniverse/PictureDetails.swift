import CosmosAstronomy
import CosmosCore
import ImageIO
import SwiftUI

/// A telescope picture with its credit and what it does and does not show.
struct PictureDetails: View {
    let picture: TelescopePicture
    let file: URL?
    @State private var showsLarge = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { showsLarge = true } label: { PictureImage(label: picture.title, shape: picture.width / picture.height, file: file, pixels: 640) }
                .buttonStyle(.plain)
                .help("Show a larger view")
            Text("Credit: \(picture.credit)").font(.caption).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            DisclosureGroup("About This Picture") { PictureText(picture: picture).padding(.top, 6) }.font(.callout)
        }
        .sheet(isPresented: $showsLarge) {
            VStack(alignment: .leading, spacing: 12) {
                PictureImage(label: picture.title, shape: picture.width / picture.height, file: file, pixels: 2_048)
                    .frame(minWidth: 480, idealWidth: 900, maxWidth: .infinity, minHeight: 320, idealHeight: 640, maxHeight: .infinity)
                HStack(alignment: .bottom) {
                    PictureText(picture: picture)
                    Spacer()
                    Button("Done") { showsLarge = false }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
    }
}

private struct PictureText: View {
    let picture: TelescopePicture

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(picture.title).fontWeight(.semibold)
            Text("Credit: \(picture.credit)").textSelection(.enabled)
            Group {
                Text("\(picture.telescope). \(picture.light).")
                Text("Colours were assigned to filters and are not what the eye would see. \(size) wide. Made smaller for COSMOS; placed by its stars to about \(picture.error.formatted(.number.precision(.significantDigits(1))))″.")
            }
            .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Link("Original", destination: picture.page).help(picture.page.absoluteString)
                Link("CC BY 4.0", destination: URL(string: "https://creativecommons.org/licenses/by/4.0/")!)
                Text(DataClassification.directObservation.label).foregroundStyle(Theme.accent)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var size: String {
        picture.width >= 1 ? "\(picture.width.formatted(.number.precision(.fractionLength(1))))°"
            : "\((picture.width * 60).formatted(.number.precision(.fractionLength(picture.width * 60 < 10 ? 1 : 0))))′"
    }
}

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
