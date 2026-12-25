import AVFAudio
import Foundation
import Observation

/// What plays a file. AVAudioPlayer in the app, a silent stand-in for tests.
@MainActor protocol MusicOutput: AnyObject {
    var isPlaying: Bool { get }
    var volume: Float { get set }
    func play() -> Bool
    func pause()
    func setVolume(_ volume: Float, fadeDuration: TimeInterval)
}

extension AVAudioPlayer: MusicOutput {}

/// Plays the user's music in Live Universe, with soft beginnings and ends.
@MainActor @Observable
public final class MusicPlayer {
    nonisolated static let fadeIn = 3.0, fadeOut = 1.5

    /// The name of the chosen file, or nil without one.
    private(set) var title: String?
    /// True from the start of the fade in to the start of the fade out.
    private(set) var isPlaying = false
    private(set) var isAdding = false
    private(set) var problem: String?
    /// Whether the window for choosing a file is open.
    var isChoosing = false

    /// Nil if music cannot be kept, as in most tests.
    private let library: MusicLibrary?
    private let fadeOut: Double
    private let open: @MainActor (URL) throws -> any MusicOutput
    @ObservationIgnored private var output: (any MusicOutput)?
    @ObservationIgnored private var pausing: Task<Void, Never>?
    @ObservationIgnored private var isWanted = false
    @ObservationIgnored private var volume = 0.5

    init(library: MusicLibrary?, fadeOut: Double = MusicPlayer.fadeOut, open: @escaping @MainActor (URL) throws -> any MusicOutput = MusicPlayer.player) {
        self.library = library
        self.fadeOut = fadeOut
        self.open = open
    }

    /// Keeps and plays nothing.
    public static func withoutMusic() -> MusicPlayer { MusicPlayer(library: nil) }

    static func player(for file: URL) throws -> any MusicOutput {
        let player = try AVAudioPlayer(contentsOf: file)
        player.numberOfLoops = -1
        return player
    }

    /// Opens the file chosen in an earlier session. Does not start it.
    func load() {
        do { if let file = try library?.current() { try use(file) } } catch { problem = "Your music could not be opened. \(error)" }
    }

    /// Says whether music should be heard now, and how loud, from 0 to 1.
    func set(wanted: Bool, volume: Double) {
        guard wanted != isWanted || volume != self.volume else { return }
        isWanted = wanted
        self.volume = volume
        apply()
    }

    func add(_ file: URL) async {
        guard let library, !isAdding else { return }
        isAdding = true
        defer { isAdding = false }
        do {
            let kept = try await library.add(file)
            stopNow()
            try use(kept)
            problem = nil
            apply()
        } catch { problem = "\(error)" }
    }

    /// Deletes COSMOS's copy. The user's own file stays.
    func remove() {
        stopNow()
        title = nil
        do { try library?.remove(); problem = nil } catch { problem = "The music could not be removed. \(error)" }
    }

    func failed(_ error: any Error) { problem = "The file could not be opened. \(error.localizedDescription)" }

    private func use(_ file: URL) throws {
        output = try open(file)
        title = file.deletingPathExtension().lastPathComponent
    }

    /// The ear hears equal steps of loudness as equal factors, so the slider's square is used.
    private var gain: Float { Float(volume * volume) }

    private func apply() {
        guard let output else { return }
        if isWanted {
            pausing?.cancel()
            let isStarting = !isPlaying
            if !output.isPlaying {
                output.volume = 0
                guard output.play() else {
                    problem = "The music could not be started. Check the sound output of your Mac."
                    return
                }
            }
            isPlaying = true
            output.setVolume(gain, fadeDuration: isStarting ? Self.fadeIn : 0.1)
        } else if isPlaying {
            isPlaying = false
            output.setVolume(0, fadeDuration: fadeOut)
            // Paused and not stopped, so that the piece goes on where it was.
            pausing = Task { [fadeOut] in
                try? await Task.sleep(for: .seconds(fadeOut + 0.1))
                if !Task.isCancelled { output.pause() }
            }
        }
    }

    private func stopNow() {
        pausing?.cancel()
        output?.pause()
        output = nil
        isPlaying = false
    }
}
