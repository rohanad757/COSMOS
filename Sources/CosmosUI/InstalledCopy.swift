import Foundation

/// Notices when the app's files were replaced while it was running. The running program and the new files may not fit
/// together, so nothing more is read from them.
struct InstalledCopy: Sendable {
    struct Replaced: Error, CustomStringConvertible {
        let description = "COSMOS was updated while it was open. Quit it and open it again."
    }

    private let program: URL
    private let atLaunch: Identity?

    private struct Identity: Equatable { let file: UInt64, changed: Date }

    init(program: URL) {
        self.program = program
        atLaunch = Self.identity(of: program)
    }

    /// Throws if the program on disk is no longer the one that was there at the start.
    func check() throws {
        guard atLaunch == Self.identity(of: program) else { throw Replaced() }
    }

    private static func identity(of url: URL) -> Identity? {
        guard let values = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false)),
              let file = values[.systemFileNumber] as? UInt64, let changed = values[.modificationDate] as? Date else { return nil }
        return Identity(file: file, changed: changed)
    }
}
