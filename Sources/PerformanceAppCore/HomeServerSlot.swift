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
}
