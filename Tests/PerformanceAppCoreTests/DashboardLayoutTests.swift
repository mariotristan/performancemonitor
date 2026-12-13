import Testing
@testable import PerformanceAppCore

@Suite("DashboardLayout")
struct DashboardLayoutTests {

    @Test func aNarrowWindowGetsOneColumn() {
        #expect(DashboardLayout.columns(width: 400, tileCount: 8) == 1)
    }

    @Test func columnsGrowWithWidthButNeverPastFour() {
        #expect(DashboardLayout.columns(width: 800, tileCount: 8) == 2)
        #expect(DashboardLayout.columns(width: 1200, tileCount: 8) == 3)
        #expect(DashboardLayout.columns(width: 1600, tileCount: 8) == 4)
        #expect(DashboardLayout.columns(width: 3400, tileCount: 8) == 4)
    }

    @Test func theDefaultWindowFitsEightTilesInTwoRowsWithoutScrolling() {
        // 1280x800 is what the window opens at. Four columns make two rows, and
        // two minimum-height rows plus the header and verdict fit in 800.
        let columns = DashboardLayout.columns(width: 1280, tileCount: 8)
        #expect(columns == 4)
        let rows = DashboardLayout.rows(tileCount: 8, columns: columns)
        let height = DashboardLayout.tileHeight(available: 800 - 145, rows: rows, gap: 14, minimum: 270)
        #expect(height * Double(rows) + 14 * Double(rows - 1) <= 800 - 145)
    }

    @Test func neverMoreColumnsThanTiles() {
        #expect(DashboardLayout.columns(width: 3400, tileCount: 3) == 3)
        #expect(DashboardLayout.columns(width: 3400, tileCount: 1) == 1)
    }

    @Test func noTilesStillMeansOneColumn() {
        #expect(DashboardLayout.columns(width: 3400, tileCount: 0) == 1)
    }

    @Test func rowsRoundUp() {
        #expect(DashboardLayout.rows(tileCount: 8, columns: 4) == 2)
        #expect(DashboardLayout.rows(tileCount: 7, columns: 4) == 2)
        #expect(DashboardLayout.rows(tileCount: 9, columns: 4) == 3)
        #expect(DashboardLayout.rows(tileCount: 0, columns: 4) == 0)
    }

    @Test func scaleIsOneAtOrBelowTheBaseSize() {
        #expect(DashboardLayout.scale(width: 1000, height: 700) == 1)
        #expect(DashboardLayout.scale(width: 1400, height: 880) == 1)
    }

    @Test func scaleGrowsWithTheSmallerOfTheTwoDimensions() {
        // 2800 wide would allow 2x, but 1056 high only allows 1.2x.
        let s = DashboardLayout.scale(width: 2800, height: 1056)
        #expect(abs(s - 1.2) < 0.001)
    }

    @Test func aFourKDisplayAtNativeSizeScalesUpToFillIt() {
        // 3840x2160 points is a 4K panel run at its native size. The limiting
        // dimension is the height: 2160 / 880.
        let s = DashboardLayout.scale(width: 3840, height: 2160)
        #expect(abs(s - 2160.0 / 880.0) < 0.001)
        #expect(s > 2.4)
    }

    @Test func aRetinaFourKSettingScalesModestly() {
        // The usual 4K setting is 1920x1080 points at 2x.
        let s = DashboardLayout.scale(width: 1920, height: 1080)
        #expect(abs(s - 1080.0 / 880.0) < 0.001)
    }

    @Test func fourKKeepsFourColumnsAndTwoRows() {
        let columns = DashboardLayout.columns(width: 3840, tileCount: 8)
        #expect(columns == 4)
        #expect(DashboardLayout.rows(tileCount: 8, columns: columns) == 2)
    }

    @Test func scaleStopsAtTwoPointSix() {
        #expect(DashboardLayout.scale(width: 9000, height: 6000) == 2.6)
    }

    @Test func tilesShareTheHeightLeftAfterTheGaps() {
        // 2 rows in 1000pt with a 16pt gap: (1000 - 16) / 2.
        #expect(DashboardLayout.tileHeight(available: 1000, rows: 2, gap: 16, minimum: 260) == 492)
    }

    @Test func tilesNeverGetShorterThanTheMinimum() {
        #expect(DashboardLayout.tileHeight(available: 400, rows: 2, gap: 16, minimum: 260) == 260)
        #expect(DashboardLayout.tileHeight(available: 400, rows: 0, gap: 16, minimum: 260) == 260)
    }
}

@Suite("DashboardLayout fit")
struct DashboardLayoutFitTests {
    private func heightUsed(_ f: DashboardLayout.Fit) -> Double {
        // chrome + rows of minimum-height tiles + gaps, all at the fit's scale
        f.scale * (146 + 270 * Double(f.rows) + 14 * Double(f.rows - 1))
    }

    @Test func thirteenTilesOnA1080pScreenFitWithoutScrolling() throws {
        let f = try #require(DashboardLayout.fit(width: 1920, height: 1080, tileCount: 13))
        #expect(heightUsed(f) <= 1080 + 0.001)
        #expect(f.columns * f.rows >= 13)
    }

    @Test func aFewTilesGrowToFillTheScreen() throws {
        let f = try #require(DashboardLayout.fit(width: 1920, height: 1080, tileCount: 2))
        #expect(f.columns == 2)
        #expect(f.rows == 1)
    }

    @Test func neverMoreColumnsThanTiles() throws {
        let f = try #require(DashboardLayout.fit(width: 5000, height: 1200, tileCount: 3))
        #expect(f.columns <= 3)
    }

    @Test func aTinyScreenGivesUpAndLetsItScroll() {
        #expect(DashboardLayout.fit(width: 500, height: 400, tileCount: 13) == nil)
    }

    @Test func noTilesIsNotAFit() {
        #expect(DashboardLayout.fit(width: 1920, height: 1080, tileCount: 0) == nil)
    }
}
