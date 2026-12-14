import Foundation

/// One account `gh` knows about, from `gh auth status`.
public struct GitHubAccount: Equatable, Identifiable, Sendable {
    public let host: String
    public let login: String
    /// The account `gh` uses right now on its host.
    public let isActive: Bool
    /// False when `gh` says the stored token no longer works.
    public let isValid: Bool
    public var id: String { host + "/" + login }

    public init(host: String, login: String, isActive: Bool, isValid: Bool) {
        self.host = host; self.login = login; self.isActive = isActive; self.isValid = isValid
    }
}

/// Reads what `gh auth status` prints. Never keeps a token, a scope list or
/// anything else beyond host, login, and whether it is active and valid.
public enum GitHubAuth {
    /// The arguments that make `gh` print JSON (GitHub CLI 2.64 and later).
    public static let jsonArguments = ["auth", "status", "--json", "hosts"]
    /// The plain output, for older versions of `gh`.
    public static let textArguments = ["auth", "status"]

    /// Nil when the text is not the JSON `gh` prints.
    public static func parse(json: String) -> [GitHubAccount]? {
        guard let data = json.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let hosts = root["hosts"] as? [String: Any] else { return nil }
        var out: [GitHubAccount] = []
        for (hostKey, value) in hosts {
            for entry in value as? [[String: Any]] ?? [] {
                guard let login = entry["login"] as? String, valid(login) else { continue }
                let host = (entry["host"] as? String).flatMap { valid($0) ? $0 : nil } ?? hostKey
                out.append(GitHubAccount(host: host, login: login,
                                         isActive: entry["active"] as? Bool ?? false,
                                         isValid: (entry["state"] as? String) == "success"))
            }
        }
        return ordered(out)
    }

    /// The human output: a host line, then per account "✓ Logged in to H account A (keyring)"
    /// or "X Failed to log in to H account A (keyring)" and "- Active account: true".
    public static func parse(text: String) -> [GitHubAccount] {
        var out: [GitHubAccount] = []
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" }) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if let (host, login, ok) = accountLine(line) {
                // Before gh had several accounts there was no "Active account" line.
                out.append(GitHubAccount(host: host, login: login, isActive: true, isValid: ok))
            } else if line.hasPrefix("- Active account:"), let last = out.last {
                let active = line.lowercased().hasSuffix("true")
                out[out.count - 1] = GitHubAccount(host: last.host, login: last.login,
                                                   isActive: active, isValid: last.isValid)
            }
        }
        return ordered(out)
    }

    private static func accountLine(_ line: String) -> (String, String, Bool)? {
        let ok: Bool
        let rest: Substring
        if let r = line.range(of: "Logged in to ") { ok = true; rest = line[r.upperBound...] }
        else if let r = line.range(of: "Failed to log in to ") { ok = false; rest = line[r.upperBound...] }
        else { return nil }
        let words = rest.split(separator: " ").map(String.init)
        guard words.count >= 3, words[1] == "account" || words[1] == "as",
              valid(words[0]), valid(words[2]) else { return nil }
        return (words[0], words[2], ok)
    }

    /// Host names and logins are short and have no spaces or control characters.
    private static func valid(_ s: String) -> Bool {
        !s.isEmpty && s.count <= 100 && !s.contains(where: { $0.isWhitespace || $0.isNewline || $0.asciiValue.map { $0 < 32 } == true })
    }

    /// Active accounts first, then the order `gh` gave (JSON dictionaries have none, so hosts sort).
    private static func ordered(_ accounts: [GitHubAccount]) -> [GitHubAccount] {
        let indexed = accounts.enumerated().sorted {
            ($0.element.host, $0.offset) < ($1.element.host, $1.offset)
        }.map(\.element)
        return indexed.filter(\.isActive) + indexed.filter { !$0.isActive }
    }
}
