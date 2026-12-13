import Foundation

public enum CloudProvider: String, CaseIterable, Sendable {
    case aws, azure, gcp
}

/// What we can tell about a profile's sign-in from local files alone.
public enum CloudSession: Equatable, Sendable {
    /// Signed in; `until` is when it lapses, if known.
    case active(until: Date?)
    case expired(at: Date)
    /// Long-lived credentials with no expiry (access keys, service accounts).
    case noExpiry
    case unknown
}

public struct CloudProfile: Equatable, Identifiable, Sendable {
    public let id: String
    public let provider: CloudProvider
    public let name: String
    /// Region, account or project, whatever identifies it at a glance.
    public let detail: String
    public let isDefault: Bool
    public let session: CloudSession

    public init(id: String, provider: CloudProvider, name: String, detail: String,
                isDefault: Bool, session: CloudSession) {
        self.id = id; self.provider = provider; self.name = name; self.detail = detail
        self.isDefault = isDefault; self.session = session
    }
}
