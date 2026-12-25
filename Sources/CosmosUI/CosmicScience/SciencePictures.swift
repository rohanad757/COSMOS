import CosmosCore
import CosmosScience
import SwiftUI

/// Real telescope pictures with their credit, kept apart from the simulation above them.
struct SciencePictures: View {
    let pictures: [SciencePicture]
    let file: (String) throws -> URL
    @State private var enlarged: SciencePicture?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(pictures) { picture in
                VStack(alignment: .leading, spacing: 6) {
                    Button { enlarged = picture } label: { image(picture, pixels: 1_100).frame(maxHeight: 340) }
                        .buttonStyle(.plain)
                        .help("Show a larger view")
                    SciencePictureText(picture: picture)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(item: $enlarged) { picture in
            VStack(alignment: .leading, spacing: 12) {
                image(picture, pixels: 1_600)
                    .frame(minWidth: 480, idealWidth: 860, maxWidth: .infinity, minHeight: 320, idealHeight: 600, maxHeight: .infinity)
                HStack(alignment: .bottom) {
                    SciencePictureText(picture: picture)
                    Spacer()
                    Button("Done") { enlarged = nil }.keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
    }

    private func image(_ picture: SciencePicture, pixels: Int) -> some View {
        PictureImage(label: "\(picture.title). \(picture.description)", shape: picture.shape, file: try? file(picture.id), pixels: pixels)
    }
}

private struct SciencePictureText: View {
    let picture: SciencePicture

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(picture.title).fontWeight(.semibold)
            Text(picture.text).lineSpacing(3)
            Text(picture.making).font(.callout).foregroundStyle(.secondary)
            Text("Credit: \(picture.credit)").font(.callout).textSelection(.enabled)
            HStack(spacing: 12) {
                Link("Original", destination: picture.page).help(picture.page.absoluteString)
                Link("CC BY 4.0", destination: SciencePicture.licence)
                Text(picture.change).foregroundStyle(.secondary)
                Text(DataClassification.directObservation.label).foregroundStyle(Theme.accent)
            }
            .font(.callout)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
