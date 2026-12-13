import Foundation

/// The tiles that only the dashboard has: they are not metric panels, so they
/// are kept out of `MetricsEngine.Panel` and with it the popover and detail
/// windows. Declaration order is the default order.
public enum DashboardTile: String, CaseIterable, Codable, Sendable, Identifiable {
    case speedTest, services, aiUsage, ollama, docker, cloud
    public var id: String { rawValue }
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

    public static func visible(order: [DashboardTile], hidden: Set<DashboardTile>) -> [DashboardTile] {
        order.filter { !hidden.contains($0) }
    }
}
