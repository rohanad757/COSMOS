import AVFAudio
import CosmosCore
import CosmosPersistence
@testable import CosmosUI
import Foundation
import Testing

/// Remembers what it was asked to do, without a sound.
@MainActor private final class SilentOutput: MusicOutput {
    var isPlaying = false, volume: Float = 1, fades: [Float] = [], works = true
    func play() -> Bool { isPlaying = works; return works }
    func pause() { isPlaying = false }
    func setVolume(_ volume: Float, fadeDuration: TimeInterval) { fades.append(volume) }
}

/// A folder for one test, and a short tone in it.
private struct Place {
    let folder = FileManager.default.temporaryDirectory.appending(path: "cosmos-music-\(UUID().uuidString)", directoryHint: .isDirectory)
    var library: MusicLibrary { MusicLibrary { [folder] in folder.appending(path: "kept", directoryHint: .isDirectory) } }

    init() throws { try FileManager.default.createDirectory(at: folder.appending(path: "kept"), withIntermediateDirectories: true) }

    func tone(_ name: String) throws -> URL {
        let url = folder.appending(path: name), format = try #require(AVAudioFormat(standardFormatWithSampleRate: 8_000, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_000))
        buffer.frameLength = 4_000
        for i in 0..<4_000 { buffer.floatChannelData![0][i] = sin(Float(i) / 3) * 0.1 }
        try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 8_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16]).write(from: buffer)
        return url
    }

    func delete() { try? FileManager.default.removeItem(at: folder) }
}

@MainActor @Suite struct MusicTests {
    @Test func keepsItsOwnCopyOfOnePlayableFile() async throws {
        let place = try Place(), library = place.library
        defer { place.delete() }
        #expect(try library.current() == nil)
        let first = try place.tone("first.wav"), second = try place.tone("second.wav")
        let kept = try await library.add(first)
        #expect(try library.current()?.lastPathComponent == "first.wav" && FileManager.default.contentsEqual(atPath: first.path, andPath: kept.path))
        _ = try await library.add(second)
        #expect(try library.current()?.lastPathComponent == "second.wav")

        // A file that is no music does not replace the one that is.
        let fake = place.folder.appending(path: "fake.mp3")
        try Data("not music".utf8).write(to: fake)
        await #expect(throws: MusicLibrary.Problem.self) { _ = try await library.add(fake) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: library.folder().path) == ["second.wav"])

        try library.remove()
        #expect(try library.current() == nil)
        #expect(FileManager.default.fileExists(atPath: first.path) && FileManager.default.fileExists(atPath: second.path))
    }

    @Test func fadesInAndOut() async throws {
        let place = try Place(), output = SilentOutput()
        defer { place.delete() }
        let player = MusicPlayer(library: place.library, fadeOut: 0.05) { _ in output }
        player.set(wanted: true, volume: 0.5)
        #expect(!player.isPlaying)
        // Starts as soon as there is a file.
        await player.add(try place.tone("Theme.wav"))
        #expect(player.isPlaying && output.isPlaying && player.title == "Theme" && player.problem == nil)
        #expect(output.volume == 0 && output.fades == [0.25])

        player.set(wanted: true, volume: 1)
        #expect(output.fades.last == 1)
        player.set(wanted: false, volume: 1)
        #expect(!player.isPlaying && output.isPlaying && output.fades.last == 0) // still fading
        for _ in 0..<200 where output.isPlaying { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!output.isPlaying)

        player.set(wanted: true, volume: 1)
        output.volume = 0.7 // in the middle of a fade
        player.set(wanted: false, volume: 1)
        player.set(wanted: true, volume: 1)
        try await Task.sleep(for: .milliseconds(300))
        #expect(output.isPlaying && output.volume == 0.7) // neither stopped by the cancelled end nor begun again

        player.remove()
        #expect(!output.isPlaying && player.title == nil && !player.isPlaying)
    }

    @Test func tellsWhenItCannotPlay() async throws {
        let place = try Place(), output = SilentOutput()
        defer { place.delete() }
        output.works = false
        let player = MusicPlayer(library: place.library) { _ in output }
        player.set(wanted: true, volume: 1)
        await player.add(try place.tone("a.wav"))
        #expect(!player.isPlaying && player.problem != nil)
        await player.add(place.folder.appending(path: "missing.mp3"))
        #expect(player.title == "a" && player.problem != nil)
    }

    @Test func playsOnlyInLiveUniverse() async throws {
        let place = try Place(), output = SilentOutput()
        defer { place.delete() }
        _ = try await place.library.add(try place.tone("a.wav"))
        var environment = try RealFiles.environment()
        environment.makeMusicPlayer = { MusicPlayer(library: place.library, fadeOut: 0.01) { _ in output } }
        let coordinator = AppCoordinator(environment: environment), music = coordinator.music
        await coordinator.start()
        #expect(music.title == "a")
        for section in AppSection.allCases + [.liveUniverse, .cosmicJourney, .liveUniverse] {
            coordinator.open(section)
            #expect(music.isPlaying == (section == .liveUniverse), "\(section)")
        }
        coordinator.update { $0.playsMusic = false }
        #expect(!music.isPlaying)
        coordinator.update { $0.playsMusic = true; $0.musicVolume = 1 }
        #expect(music.isPlaying && output.fades.last == 1)
    }

    /// With COSMOS_MUSIC naming a file, the real player opens it and plays it without a sound.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["COSMOS_MUSIC"] != nil)) func playsARealFile() async throws {
        let place = try Place()
        defer { place.delete() }
        let original = URL(filePath: try #require(ProcessInfo.processInfo.environment["COSMOS_MUSIC"])), clock = ContinuousClock()
        var player: AVAudioPlayer?
        let music = MusicPlayer(library: place.library) { file in
            let new = try #require(try MusicPlayer.player(for: file) as? AVAudioPlayer)
            player = new
            return new
        }
        let adding = await clock.measure { await music.add(original) }
        let opening = try clock.measure { _ = try MusicPlayer.player(for: original) }
        #expect(music.problem == nil && music.title != nil)
        let starting = clock.measure { music.set(wanted: true, volume: 0) }
        try await Task.sleep(for: .seconds(2))
        let output = try #require(player)
        print("MUSIC \(output.duration) s, adding \(adding), opening \(opening), starting \(starting), at \(output.currentTime)")
        #expect(output.isPlaying && output.volume == 0 && output.currentTime > 1 && output.numberOfLoops == -1)
        music.remove()
        #expect(FileManager.default.fileExists(atPath: original.path))
    }
}
