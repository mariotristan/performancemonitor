import Foundation

/// The sizing rules for the dashboard window: how many columns fit, how much
/// bigger everything gets as the window grows, and how tall a tile is when the
/// grid is meant to fill the window instead of scrolling.
public enum DashboardLayout {
    /// The narrowest a tile can be and still hold a chart and its labels.
    static let minimumTileWidth = 315.0
    static let maximumColumns = 4
    /// The window size at which everything is drawn at its base size.
    static let baseWidth = 1400.0
    static let baseHeight = 880.0
    static let maximumScale = 2.6

    public static func columns(width: Double, tileCount: Int) -> Int {
        let fit = Int((width / minimumTileWidth).rounded(.down))
        return max(1, min(maximumColumns, fit, max(tileCount, 1)))
    }

    public static func rows(tileCount: Int, columns: Int) -> Int {
        guard tileCount > 0, columns > 0 else { return 0 }
        return (tileCount + columns - 1) / columns
    }

    /// 1 at or below the base size, growing with the smaller of the two
    /// dimensions so a wide, short window does not blow its tiles out of it.
    public static func scale(width: Double, height: Double) -> Double {
        let raw = min(width / baseWidth, height / baseHeight)
        return min(max(raw, 1), maximumScale)
    }

    public static func tileHeight(available: Double, rows: Int, gap: Double, minimum: Double) -> Double {
        guard rows > 0 else { return minimum }
        let each = (available - gap * Double(rows - 1)) / Double(rows)
        return max(each, minimum)
    }

    /// How a full-screen dashboard lays out so every tile is on screen at once.
    public struct Fit: Equatable {
        public let columns: Int
        public let rows: Int
        public let scale: Double
    }

    /// Below this the type would be too small to read, so the dashboard scrolls instead.
    static let minimumFitScale = 0.55
    static let maximumFitColumns = 8
    static let baseTileHeight = 270.0
    static let baseChrome = 146.0
    static let baseGap = 14.0
    static let basePadding = 40.0

    /// The column count that lets every tile, at its smallest, fit the window at the
    /// largest scale, or nil when even the best choice would be unreadably small.
    /// Tiles then stretch to fill whatever room is left over.
    public static func fit(width: Double, height: Double, tileCount: Int) -> Fit? {
        guard tileCount > 0, width > 0, height > 0 else { return nil }
        var best: Fit?
        for columns in 1...min(tileCount, maximumFitColumns) {
            let rows = self.rows(tileCount: tileCount, columns: columns)
            let neededWidth = basePadding + minimumTileWidth * Double(columns) + baseGap * Double(columns - 1)
            let neededHeight = baseChrome + baseTileHeight * Double(rows) + baseGap * Double(rows - 1)
            let scale = min(width / neededWidth, height / neededHeight, maximumScale)
            if best == nil || scale > best!.scale + 0.0001 {
                best = Fit(columns: columns, rows: rows, scale: scale)
            }
        }
        guard let fit = best, fit.scale >= minimumFitScale else { return nil }
        return fit
    }
}
