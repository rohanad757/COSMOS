import AVFAudio
import Foundation

/// Keeps COSMOS's own copy of the one music file that the user has chosen.
///
/// With a copy the app needs no lasting access to the user's folders, and the music still plays after the original was moved.
/// On the same disk macOS shares the contents between both files, so the copy takes no extra space.
struct MusicLibrary: Sendable {
    /// Holds nothing but this file.
    let folder: @Sendable () throws -> URL

    enum Problem: Error, CustomStringConvertible {
        case notPlayable(String)

        var description: String {
            switch self {
            case .notPlayable(let name): "“\(name)” cannot be played. It may be damaged, or locked to the app it came from."
            }
        }
    }

    func current() throws -> URL? {
        try FileManager.default.contentsOfDirectory(at: folder(), includingPropertiesForKeys: nil).first { !$0.lastPathComponent.hasPrefix(".") }
    }

    /// Replaces the present file, but only once the new one is known to play.
    @concurrent func add(_ original: URL) async throws -> URL {
        let isScoped = original.startAccessingSecurityScopedResource()
        defer { if isScoped { original.stopAccessingSecurityScopedResource() } }
        let folder = try folder(), files = FileManager.default
        // Hidden until it has been checked. The ending stays, because it tells the player the format.
        let candidate = folder.appending(path: ".new-\(UUID().uuidString)").appendingPathExtension(original.pathExtension)
        defer { try? files.removeItem(at: candidate) }
        try files.copyItem(at: original, to: candidate)
        guard let player = try? AVAudioPlayer(contentsOf: candidate), player.duration > 0 else { throw Problem.notPlayable(original.lastPathComponent) }
        try remove()
        let kept = folder.appending(path: original.lastPathComponent)
        try files.moveItem(at: candidate, to: kept)
        return kept
    }

    func remove() throws {
        while let file = try current() { try FileManager.default.removeItem(at: file) }
    }

    /// Inside the sandbox this resolves to the app's own container.
    static let live = MusicLibrary {
        let folder = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Cosmos/Music", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
