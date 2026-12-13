import Foundation
import CryptoKit

/// Minimal INI reader shared by the AWS and gcloud parsers. Never fails.
/// Keys are lower-cased; `#` and `;` lines are comments; CRLF is accepted.
enum INI {
    static func sections(_ text: String) -> [(header: String, values: [String: String])] {
        var sections: [(header: String, values: [String: String])] = []
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            if line.hasPrefix("[") {
                guard let close = line.firstIndex(of: "]") else { continue }
                let header = line[line.index(after: line.startIndex)..<close]
                    .trimmingCharacters(in: .whitespaces)
                sections.append((header, [:]))
            } else if let eq = line.firstIndex(of: "="), !sections.isEmpty {
                let key = line[..<eq].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                if !key.isEmpty { sections[sections.count - 1].values[key] = value }
            }
        }
        return sections
    }
}

public struct AWSProfileConfig: Equatable, Sendable {
    public let name: String
    public let region: String?
    public let ssoSession: String?
    public let ssoStartURL: String?
    public let loginSession: String?

    public init(name: String, region: String?, ssoSession: String?, ssoStartURL: String?, loginSession: String?) {
        self.name = name; self.region = region; self.ssoSession = ssoSession
        self.ssoStartURL = ssoStartURL; self.loginSession = loginSession
    }
}

/// Reads `~/.aws/config`. Never fails: text that is not an AWS config yields [].
public enum AWSConfigParser {
    public static func profiles(_ config: String) -> [AWSProfileConfig] {
        let sections = INI.sections(config)

        var ssoURLs: [String: String] = [:]
        for s in sections {
            guard let name = suffix(of: s.header, keyword: "sso-session") else { continue }
            if let url = s.values["sso_start_url"] { ssoURLs[name] = url }
        }

        var out: [AWSProfileConfig] = []
        for s in sections {
            let name: String
            if s.header == "default" {
                name = "default"
            } else if let n = suffix(of: s.header, keyword: "profile"), !n.isEmpty {
                name = n
            } else {
                continue
            }
            let session = s.values["sso_session"]
            let profile = AWSProfileConfig(name: name,
                                           region: s.values["region"],
                                           ssoSession: session,
                                           ssoStartURL: s.values["sso_start_url"] ?? session.flatMap { ssoURLs[$0] },
                                           loginSession: s.values["login_session"])
            // The same name twice (`[default]` and `[profile default]`): the last section wins.
            if let i = out.firstIndex(where: { $0.name == name }) { out[i] = profile } else { out.append(profile) }
        }
        return out
    }

    /// "profile  dev " with keyword "profile" gives "dev"; nil for other headers.
    private static func suffix(of header: String, keyword: String) -> String? {
        let parts = header.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard parts.count >= 2, parts[0] == keyword else { return nil }
        return parts.dropFirst().joined(separator: " ")
    }
}

/// Where the AWS CLI keeps its sign-in cache, and when those sessions lapse.
/// Only the expiry is ever read; token values are never touched.
public enum AWSSessionCache {
    /// `~/.aws/sso/cache/<sha1>.json`, hashed from the sso-session name, else the start URL.
    public static func ssoFileName(sessionName: String?, startURL: String?) -> String? {
        guard let key = sessionName ?? startURL else { return nil }
        return hex(Insecure.SHA1.hash(data: Data(key.utf8))) + ".json"
    }

    /// `~/.aws/login/cache/<sha256>.json` for `aws login` sessions.
    public static func loginFileName(loginSession: String) -> String {
        hex(SHA256.hash(data: Data(loginSession.utf8))) + ".json"
    }

    public static func expiry(ssoCache: Data) -> Date? {
        guard let root = (try? JSONSerialization.jsonObject(with: ssoCache)) as? [String: Any] else { return nil }
        return date(root["expiresAt"] as? String)
    }

    public static func expiry(loginCache: Data) -> Date? {
        guard let root = (try? JSONSerialization.jsonObject(with: loginCache)) as? [String: Any],
              let token = root["accessToken"] as? [String: Any] else { return nil }
        return date(token["expiresAt"] as? String)
    }

    private static func date(_ text: String?) -> Date? {
        guard var text = text?.trimmingCharacters(in: .whitespaces) else { return nil }
        if text.hasSuffix("UTC") { text = String(text.dropLast(3)) + "Z" }
        let plain = ISO8601DateFormatter()
        if let d = plain.date(from: text) { return d }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }

    private static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// Reads the Azure CLI's `~/.azure` files. Never fails; never keeps a token value.
public enum AzureProfileParser {
    public static func subscriptions(_ data: Data) -> [CloudProfile]? {
        var data = data
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { data = data.dropFirst(3) }
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let subs = root["subscriptions"] as? [[String: Any]] else { return nil }
        return subs.compactMap { sub in
            guard let name = sub["name"] as? String else { return nil }
            let tenant = (sub["tenantDisplayName"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let user = (sub["user"] as? [String: Any])?["name"] as? String
            return CloudProfile(id: (sub["id"] as? String) ?? name, provider: .azure, name: name,
                                detail: tenant ?? user ?? "",
                                isDefault: (sub["isDefault"] as? Bool) ?? false,
                                session: .unknown)
        }
    }

    /// True when the MSAL cache holds at least one refresh token. Only counts entries.
    public static func isSignedIn(tokenCache: Data) -> Bool {
        guard let root = (try? JSONSerialization.jsonObject(with: tokenCache)) as? [String: Any],
              let refresh = root["RefreshToken"] as? [String: Any] else { return false }
        return !refresh.isEmpty
    }
}

/// Reads gcloud's `configurations/config_<name>` INI and credential expiry.
public enum GCloudParser {
    public static func configuration(name: String, ini: String)
        -> (account: String?, project: String?, region: String?) {
        let sections = INI.sections(ini)
        func value(_ section: String, _ key: String) -> String? {
            let v = sections.first { $0.header == section }?.values[key]
            return (v?.isEmpty ?? true) ? nil : v
        }
        return (value("core", "account"), value("core", "project"), value("compute", "region"))
    }

    /// Naive UTC `yyyy-MM-dd HH:mm:ss` with optional fractional seconds.
    public static func tokenExpiry(_ raw: String) -> Date? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var whole = text
        var fraction = 0.0
        if let dot = text.firstIndex(of: ".") {
            whole = String(text[..<dot])
            let digits = text[text.index(after: dot)...]
            guard !digits.isEmpty, digits.allSatisfy(\.isNumber),
                  let f = Double("0." + digits) else { return nil }
            fraction = f
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: whole).map { $0.addingTimeInterval(fraction) }
    }
}
