/// The entitlements COSMOS is allowed to hold. Anything else fails the audit.
///
/// Add an entry only in the phase that uses it, together with docs/ARCHITECTURE.md.
/// Scripts/build-app.sh reads the lines marked `approved` below.
public enum EntitlementPolicy {
    public static let sandbox = "com.apple.security.app-sandbox"

    public static let approved: Set<String> = [
        "com.apple.security.app-sandbox", // approved
        "com.apple.security.files.user-selected.read-only", // approved
        "com.apple.security.network.client", // approved
        "com.apple.security.personal-information.location", // approved
    ]

    public static func evaluate(_ granted: Set<String>) -> EntitlementReport {
        EntitlementReport(
            granted: granted.sorted(),
            unexpected: granted.subtracting(approved).sorted(),
            isSandboxed: granted.contains(sandbox)
        )
    }
}

public struct EntitlementReport: Equatable, Sendable {
    public let granted: [String]
    public let unexpected: [String]
    public let isSandboxed: Bool

    public var passes: Bool { isSandboxed && unexpected.isEmpty }
}
