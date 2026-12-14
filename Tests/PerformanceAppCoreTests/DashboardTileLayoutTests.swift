import Testing
@testable import PerformanceAppCore

@Suite struct DashboardTileLayoutTests {
    @Test func defaultOrderIsTheCurrentOne() {
        #expect(DashboardTile.allCases == [.speedTest, .services, .aiUsage, .ollama, .docker, .cloud, .homeServer])
        #expect(DashboardTileLayout.order(fromStored: []) == DashboardTile.allCases)
    }

    @Test func storedOrderIsRespected() {
        let order = DashboardTileLayout.order(fromStored: ["ollama", "speedTest", "aiUsage", "services", "docker", "cloud", "homeServer"])
        #expect(order == [.ollama, .speedTest, .aiUsage, .services, .docker, .cloud, .homeServer])
    }

    @Test func unknownStoredIdsAreIgnored() {
        let order = DashboardTileLayout.order(fromStored: ["bogus", "aiUsage", "cpu"])
        #expect(order == [.aiUsage, .speedTest, .services, .ollama, .docker, .cloud, .homeServer])
    }

    @Test func aTileMissingFromTheStoredOrderIsAppended() {
        let order = DashboardTileLayout.order(fromStored: ["services", "speedTest"])
        #expect(order == [.services, .speedTest, .aiUsage, .ollama, .docker, .cloud, .homeServer])
    }

    @Test func duplicatesInTheStoredOrderCountOnce() {
        let order = DashboardTileLayout.order(fromStored: ["ollama", "ollama", "services"])
        #expect(order == [.ollama, .services, .speedTest, .aiUsage, .docker, .cloud, .homeServer])
    }

    @Test func hiddenTilesAreRemoved() {
        let v = DashboardTileLayout.visible(order: DashboardTile.allCases, hidden: [.ollama, .services])
        #expect(v == [.speedTest, .aiUsage, .docker, .cloud, .homeServer])
    }

    @Test func visibleKeepsTheGivenOrder() {
        let v = DashboardTileLayout.visible(order: [.ollama, .speedTest, .aiUsage, .services], hidden: [.aiUsage])
        #expect(v == [.ollama, .speedTest, .services])
    }

    @Test func hidingEverythingLeavesNothingAndTheGridCopes() {
        let v = DashboardTileLayout.visible(order: DashboardTile.allCases, hidden: Set(DashboardTile.allCases))
        #expect(v.isEmpty)
        let columns = DashboardLayout.columns(width: 1280, tileCount: 0)
        #expect(columns >= 1)
        #expect(DashboardLayout.rows(tileCount: 0, columns: columns) == 0)
    }

    @Test func hiddenIdsParseAndSkipUnknown() {
        #expect(DashboardTileLayout.hidden(fromStored: ["ollama", "nope"]) == [.ollama])
    }

    @Test func offByDefaultTileStartsHiddenWithNoPrefs() {
        #expect(DashboardTileLayout.hidden(storedHidden: nil, knownTiles: nil) == [.homeServer])
    }

    @Test func offByDefaultTileStartsHiddenForOldPrefs() {
        let h = DashboardTileLayout.hidden(storedHidden: ["docker"], knownTiles: nil)
        #expect(h == [.docker, .homeServer])
    }

    @Test func aShownTileStaysShownOnceKnown() {
        let known = DashboardTile.allCases.map(\.rawValue)
        #expect(DashboardTileLayout.hidden(storedHidden: [], knownTiles: known).isEmpty)
        #expect(DashboardTileLayout.hidden(storedHidden: ["ollama"], knownTiles: known) == [.ollama])
    }

    @Test func onlyHomeServerIsOffByDefault() {
        #expect(DashboardTile.allCases.filter(\.isOffByDefault) == [.homeServer])
    }
}
