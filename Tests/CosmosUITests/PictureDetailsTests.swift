import AppKit
import CosmosAstronomy
@testable import CosmosUI
import SwiftUI
import Testing

private let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appending(path: "Resources/Pictures")

@MainActor @Suite struct PictureDetailsTests {
    /// Lays the panel out at the inspector's narrowest width, off screen, and saves it when COSMOS_SNAPSHOTS names a folder.
    @Test(arguments: ["heic0602a", "eso1914a", "noao-m31"])
    func panelShowsThePictureAndItsCredit(id: String) async throws {
        let picture = try #require(try PictureCatalogue(contentsOf: folder.appending(path: "pictures.json")).pictures.first { $0.id == id })
        let view = NSHostingView(rootView: PictureDetails(picture: picture, file: folder.appending(path: "\(id).jpg")).padding(12)
            .frame(width: 280).background(.black).environment(\.colorScheme, .dark))
        view.frame = CGRect(origin: .zero, size: view.fittingSize)
        let window = NSWindow(contentRect: view.frame, styleMask: [], backing: .buffered, defer: true)
        window.contentView = view
        // The picture is read in the background.
        var colours = 0
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(50))
            view.layoutSubtreeIfNeeded()
            let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            colours = Set((0..<200).compactMap { bitmap.colorAt(x: 40 + $0, y: 60)?.redComponent }).count
            guard colours > 20 else { continue }
            if let snapshots = ProcessInfo.processInfo.environment["COSMOS_SNAPSHOTS"] {
                try bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: snapshots).appending(path: "panel-\(id).png"))
            }
            break
        }
        #expect(colours > 20 && view.fittingSize.width <= 280 && view.fittingSize.height > 300)
    }
}
