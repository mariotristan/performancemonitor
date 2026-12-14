import Foundation

/// The four independent home server slots. Slot 1 keeps the settings keys the
/// single-server tile used, so existing installs keep their configuration.
public enum HomeServerSlot {
    public static let count = 4

    public static func keyPrefix(slot: Int) -> String {
        let s = min(max(slot, 1), count)
        return s == 1 ? "homeServer" : "homeServer\(s)"
    }

    public static func tile(forSlot slot: Int) -> DashboardTile? {
        switch slot {
        case 1: .homeServer
        case 2: .homeServer2
        case 3: .homeServer3
        case 4: .homeServer4
        default: nil
        }
    }

    /// The title drawn on a slot's tile: the user's own name when set (one line,
    /// at most 40 characters), otherwise `defaultTitle`.
    public static func displayName(custom: String, defaultTitle: String) -> String {
        let singleLine = custom
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let name = String(singleLine.prefix(40)).trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? defaultTitle : name
    }
}
