import Foundation
import CryptoKit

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
        var sections: [(header: String, values: [String: String])] = []
        for raw in config.components(separatedBy: "\n") {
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
            out.append(AWSProfileConfig(name: name,
                                        region: s.values["region"],
                                        ssoSession: session,
                                        ssoStartURL: s.values["sso_start_url"] ?? session.flatMap { ssoURLs[$0] },
                                        loginSession: s.values["login_session"]))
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
