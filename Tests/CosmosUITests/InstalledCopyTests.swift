@testable import CosmosUI
import Foundation
import Testing

@Suite struct InstalledCopyTests {
    @Test func aReplacedProgramIsNoticed() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("old".utf8).write(to: file)
        let copy = InstalledCopy(program: file)
        try copy.check()
        // As the build script does it: the old one is removed and a new one takes its place.
        try FileManager.default.removeItem(at: file)
        #expect(throws: InstalledCopy.Replaced.self) { try copy.check() }
        try Data("new".utf8).write(to: file)
        #expect(throws: InstalledCopy.Replaced.self) { try copy.check() }
        #expect("\(InstalledCopy.Replaced())".contains("Quit it and open it again"))
    }
}
