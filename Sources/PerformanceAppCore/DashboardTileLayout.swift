import Foundation

/// The tiles that only the dashboard has: they are not metric panels, so they
/// are kept out of `MetricsEngine.Panel` and with it the popover and detail
/// windows. Declaration order is the default order.
public enum DashboardTile: String, CaseIterable, Codable, Sendable, Identifiable {
    case speedTest, services, aiUsage, ollama, docker, cloud, vpn, github, homeServer, homeServer2, homeServer3, homeServer4
    public var id: String { rawValue }

    /// Tiles that start hidden: they reach out to a machine the user names, so
    /// they only run once the user turns them on.
    public var isOffByDefault: Bool { homeServerSlot != nil }

    /// 1...4 for the home server tiles, nil for every other tile.
    public var homeServerSlot: Int? {
        switch self {
        case .homeServer: 1
        case .homeServer2: 2
        case .homeServer3: 3
        case .homeServer4: 4
        default: nil
        }
    }
}

/// Which of those tiles show, and in what order. Mirrors how the panel list is
/// stored: ids that no longer exist are dropped and tiles added later are
/// appended, so an old preference never loses or breaks a tile.
public enum DashboardTileLayout {
    public static func order(fromStored stored: [String]) -> [DashboardTile] {
        var seen = Set<DashboardTile>()
        let known = stored.compactMap(DashboardTile.init(rawValue:)).filter { seen.insert($0).inserted }
        return known + DashboardTile.allCases.filter { !seen.contains($0) }
    }

    public static func hidden(fromStored stored: [String]) -> Set<DashboardTile> {
        Set(stored.compactMap(DashboardTile.init(rawValue:)))
    }

    /// The hidden set at launch: the stored hidden ids, plus every off-by-default
    /// tile the app has not seen before (`knownTiles`). Once a tile is recorded
    /// as known, the user's choice to show it sticks.
    public static func hidden(storedHidden: [String]?, knownTiles: [String]?) -> Set<DashboardTile> {
        let known = Set((knownTiles ?? []).compactMap(DashboardTile.init(rawValue:)))
        let stored = hidden(fromStored: storedHidden ?? [])
        return stored.union(DashboardTile.allCases.filter { $0.isOffByDefault && !known.contains($0) })
    }

    public static func visible(order: [DashboardTile], hidden: Set<DashboardTile>) -> [DashboardTile] {
        order.filter { !hidden.contains($0) }
    }
}
