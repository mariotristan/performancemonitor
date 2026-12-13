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

/// Read-only access to files under the home directory. Paths are home-relative.
public protocol CloudFileSource: Sendable {
    func data(at homeRelativePath: String) -> Data?
    func fileNames(inHomeRelativeDirectory path: String) -> [String]
    /// gcloud account -> raw `token_expiry`, from its credential store.
    func gcloudTokenExpiries() -> [String: String]
}

public struct CloudSnapshot: Equatable, Sendable {
    public var profiles: [CloudProvider: [CloudProfile]]

    public init(profiles: [CloudProvider: [CloudProfile]] = [:]) { self.profiles = profiles }

    public func isConfigured(_ p: CloudProvider) -> Bool { !(profiles[p] ?? []).isEmpty }
}

public enum CloudAccounts {
    /// Heights in unscaled points, as the tile draws them (header text plus its
    /// 6pt spacing, a two-line profile plus spacing, the "+N more" line, a note line).
    public static let headerCost = 23.0
    public static let rowCost = 43.0
    public static let moreCost = 19.0
    public static let noteLineCost = 18.0

    /// How many profile rows to draw under each configured provider, in order.
    /// `available` is the room for the whole list in unscaled points (the tile's
    /// height divided by its scale, minus its own chrome); `noteLines` is how many
    /// lines the "Not configured" note needs (0 when it is not shown).
    /// A provider with 0 rows gets no header either. When anything is cut off, room
    /// for the "+N more" line is kept; the first provider always shows a row.
    public static func visibleRows(available: Double, profileCounts: [Int], noteLines: Int) -> [Int] {
        guard !profileCounts.isEmpty else { return [] }
        let note = noteLines > 0 ? Double(noteLines) * noteLineCost + 6 : 0
        let budget = available - note
        let all = profileCounts.reduce(0.0) { $0 + headerCost + Double($1) * rowCost }
        if all <= budget { return profileCounts }

        var remaining = budget - moreCost
        var out: [Int] = []
        for count in profileCounts {
            let fit = Int((remaining - headerCost) / rowCost)
            if count > 0, fit >= 1 {
                let rows = min(count, fit)
                out.append(rows)
                remaining -= headerCost + Double(rows) * rowCost
            } else {
                out.append(0)
            }
        }
        if out.allSatisfy({ $0 == 0 }), let first = profileCounts.first, first > 0 { out[0] = 1 }
        return out
    }

    public enum TimeLeftFormat: Equatable, Sendable { case daysHours, hoursMinutes, minutes }

    /// Which wording to use for a time left: under an hour, under a day, or a day and more.
    public static func timeLeftFormat(hours: Int) -> TimeLeftFormat {
        hours >= 24 ? .daysHours : hours > 0 ? .hoursMinutes : .minutes
    }

    /// A session whose expiry has passed by `now` counts as expired, even if the
    /// snapshot was taken while it was still active.
    public static func effective(_ session: CloudSession, now: Date) -> CloudSession {
        if case .active(let until?) = session, until <= now { return .expired(at: until) }
        return session
    }

    /// Whole hours and minutes from `now` until `until`, rounded down; both zero
    /// when under a minute (or already past). Hours are not folded into days.
    public static func timeLeft(until: Date, now: Date) -> (hours: Int, minutes: Int) {
        let total = max(0, Int(until.timeIntervalSince(now))) / 60
        return (total / 60, total % 60)
    }

    public static func snapshot(files: CloudFileSource, now: Date) -> CloudSnapshot {
        CloudSnapshot(profiles: [
            .aws: sorted(aws(files, now)),
            .azure: sorted(azure(files)),
            .gcp: sorted(gcp(files, now)),
        ])
    }

    private static func sorted(_ list: [CloudProfile]) -> [CloudProfile] {
        list.sorted { a, b in
            if a.isDefault != b.isDefault { return a.isDefault }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    private static func text(_ files: CloudFileSource, _ path: String) -> String? {
        files.data(at: path).flatMap { String(data: $0, encoding: .utf8) }
    }

    private static func classify(_ expiry: Date?, now: Date) -> CloudSession {
        guard let expiry else { return .unknown }
        return expiry <= now ? .expired(at: expiry) : .active(until: expiry)
    }

    private static func aws(_ files: CloudFileSource, _ now: Date) -> [CloudProfile] {
        guard let config = text(files, ".aws/config") else { return [] }
        return AWSConfigParser.profiles(config).map { p in
            let session: CloudSession
            if let login = p.loginSession {
                let data = files.data(at: ".aws/login/cache/" + AWSSessionCache.loginFileName(loginSession: login))
                session = classify(data.flatMap { AWSSessionCache.expiry(loginCache: $0) }, now: now)
            } else if let name = AWSSessionCache.ssoFileName(sessionName: p.ssoSession, startURL: p.ssoStartURL) {
                let data = files.data(at: ".aws/sso/cache/" + name)
                session = classify(data.flatMap { AWSSessionCache.expiry(ssoCache: $0) }, now: now)
            } else {
                session = .noExpiry
            }
            return CloudProfile(id: "aws:" + p.name, provider: .aws, name: p.name,
                                detail: p.region ?? "", isDefault: p.name == "default", session: session)
        }
    }

    private static func azure(_ files: CloudFileSource) -> [CloudProfile] {
        guard let data = files.data(at: ".azure/azureProfile.json"),
              let subs = AzureProfileParser.subscriptions(data) else { return [] }
        let session: CloudSession
        if let cache = files.data(at: ".azure/msal_token_cache.json"), AzureProfileParser.isSignedIn(tokenCache: cache) {
            session = .active(until: nil)
        } else {
            session = .unknown
        }
        return subs.map {
            CloudProfile(id: "azure:" + $0.id, provider: .azure, name: $0.name, detail: $0.detail,
                         isDefault: $0.isDefault, session: session)
        }
    }

    private static func gcp(_ files: CloudFileSource, _ now: Date) -> [CloudProfile] {
        let dir = ".config/gcloud/configurations"
        let prefix = "config_"
        let names = files.fileNames(inHomeRelativeDirectory: dir)
            .filter { $0.hasPrefix(prefix) && $0.count > prefix.count }
            .map { String($0.dropFirst(prefix.count)) }
        guard !names.isEmpty else { return [] }
        let active = text(files, ".config/gcloud/active_config")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "default"
        let tokens = files.gcloudTokenExpiries()
        return names.map { name in
            let c = GCloudParser.configuration(name: name, ini: text(files, "\(dir)/\(prefix)\(name)") ?? "")
            let session = c.account.flatMap { tokens[$0] }
                .map { classify(GCloudParser.tokenExpiry($0), now: now) } ?? .unknown
            return CloudProfile(id: "gcp:" + name, provider: .gcp, name: name,
                                detail: c.project ?? c.account ?? "", isDefault: name == active, session: session)
        }
    }
}
