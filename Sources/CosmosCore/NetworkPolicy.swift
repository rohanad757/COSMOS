import Foundation

/// Decides whether a URL may be contacted: HTTPS only, documented hosts only.
///
/// Redirect targets must be checked too, not just the first URL.
public struct NetworkPolicy: Sendable {
    public enum Violation: Error, Equatable, Sendable {
        case notHTTPS
        case embeddedCredentials
        case nonStandardPort(Int)
        case hostNotAllowed(String)
    }

    public let allowedHosts: Set<String>

    public init(allowedHosts: Set<String>) {
        self.allowedHosts = Set(allowedHosts.map { $0.lowercased() })
    }

    public static let standard = NetworkPolicy(allowedHosts: Set(DataProvider.all.compactMap(\.host)))

    public func validate(_ url: URL) throws(Violation) {
        guard url.scheme?.lowercased() == "https" else { throw .notHTTPS }
        guard url.user == nil, url.password == nil else { throw .embeddedCredentials }
        if let port = url.port, port != 443 { throw .nonStandardPort(port) }
        let host = url.host()?.lowercased() ?? ""
        guard allowedHosts.contains(host) else { throw .hostNotAllowed(host) }
    }
}
