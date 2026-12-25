import Foundation
import Security

/// Reads the entitlements this running process was signed with. Uses code-signing APIs only, never the Keychain.
public enum EntitlementAudit {
    public struct ReadError: Error, Equatable, Sendable { public let status: OSStatus }

    public static func currentProcess() throws -> EntitlementReport {
        var code: SecCode?
        try check(SecCodeCopySelf([], &code))
        var staticCode: SecStaticCode?
        if let code { try check(SecCodeCopyStaticCode(code, [], &staticCode)) }
        guard let staticCode else { throw ReadError(status: errSecInternalError) }

        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation | kSecCSRequirementInformation)
        try check(SecCodeCopySigningInformation(staticCode, flags, &information))

        let entitlements = (information as? [String: Any])?[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        // An entitlement present but set to false grants nothing.
        let granted = (entitlements ?? [:]).filter { ($0.value as? Bool) != false }.keys
        return EntitlementPolicy.evaluate(Set(granted))
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw ReadError(status: status) }
    }
}
