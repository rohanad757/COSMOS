import CosmosSecurity
import Foundation
import Testing

private let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

@Suite struct EntitlementTests {
    @Test func acceptsExactlyTheApprovedList() {
        #expect(EntitlementPolicy.evaluate(EntitlementPolicy.approved).passes)
    }

    @Test func rejectsAnythingExtra() {
        let extra = "com.apple.security.cs.disable-library-validation"
        let report = EntitlementPolicy.evaluate(EntitlementPolicy.approved.union([extra]))
        #expect(!report.passes)
        #expect(report.unexpected == [extra])
    }

    @Test func rejectsAMissingSandbox() {
        #expect(!EntitlementPolicy.evaluate([]).passes)
    }

    @Test func entitlementsFileMatchesThePolicy() throws {
        let data = try Data(contentsOf: root.appending(path: "Resources/Cosmos.entitlements"))
        let entries = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Bool])
        #expect(Set(entries.filter(\.value).keys) == EntitlementPolicy.approved)
    }
}

/// Names of prohibited APIs that appear as whole words, so `currentProcess()` is not mistaken for `Process()`.
private func prohibitedAPIs(in text: String) throws -> [String] {
    let names = ["SecItem\\w*", "SecKeychain\\w*", "Process\\(\\)", "NSTask", "posix_spawn\\w*", "NSAppleScript", "AuthorizationCreate",
                 "SMAppService", "CGEventTap\\w*", "addGlobalMonitorForEvents", "ScreenCaptureKit", "CGWindowListCreateImage"]
    return try text.matches(of: Regex("\\b(?:\(names.joined(separator: "|")))")).map { String(text[$0.range]) }
}

@Test func scanRecognisesProhibitedAPIs() throws {
    #expect(try prohibitedAPIs(in: "let p = Process(); SecItemCopyMatching(q, nil)") == ["Process()", "SecItemCopyMatching"])
    #expect(try prohibitedAPIs(in: "EntitlementAudit.currentProcess()").isEmpty)
}

/// Fails if source code starts using something the security requirements prohibit.
@Test func sourcesAvoidProhibitedAPIs() throws {
    let files = try #require(FileManager.default.enumerator(at: root.appending(path: "Sources"), includingPropertiesForKeys: nil))
        .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    #expect(files.count > 10)
    for file in files {
        #expect(try prohibitedAPIs(in: String(contentsOf: file, encoding: .utf8)).isEmpty, "\(file.lastPathComponent)")
    }
}
