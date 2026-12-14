import Testing
@testable import PerformanceAppCore

@Suite struct DashboardTileLayoutTests {
    private let homeTiles: [DashboardTile] = [.homeServer, .homeServer2, .homeServer3, .homeServer4]

    @Test func defaultOrderIsTheCurrentOne() {
        #expect(DashboardTile.allCases == [.speedTest, .services, .aiUsage, .ollama, .docker, .cloud, .vpn, .github, .homeServer, .homeServer2, .homeServer3, .homeServer4])
        #expect(DashboardTileLayout.order(fromStored: []) == DashboardTile.allCases)
    }

    @Test func storedOrderIsRespected() {
        let order = DashboardTileLayout.order(fromStored: ["ollama", "speedTest", "aiUsage", "services", "docker", "cloud", "homeServer", "homeServer2", "homeServer3", "homeServer4"])
        // The stored order predates the VPN tile, so it is appended after the rest.
        #expect(order == [.ollama, .speedTest, .aiUsage, .services, .docker, .cloud, .homeServer, .homeServer2, .homeServer3, .homeServer4, .vpn, .github])
    }

    @Test func theVpnTileIsOnByDefault() {
        #expect(!DashboardTile.vpn.isOffByDefault)
        #expect(DashboardTileLayout.hidden(storedHidden: nil, knownTiles: nil).contains(.vpn) == false)
    }

    @Test func unknownStoredIdsAreIgnored() {
        let order = DashboardTileLayout.order(fromStored: ["bogus", "aiUsage", "cpu"])
        #expect(order == [.aiUsage, .speedTest, .services, .ollama, .docker, .cloud, .vpn, .github, .homeServer, .homeServer2, .homeServer3, .homeServer4])
    }

    @Test func aTileMissingFromTheStoredOrderIsAppended() {
        let order = DashboardTileLayout.order(fromStored: ["services", "speedTest"])
        #expect(order == [.services, .speedTest, .aiUsage, .ollama, .docker, .cloud, .vpn, .github, .homeServer, .homeServer2, .homeServer3, .homeServer4])
    }

    @Test func duplicatesInTheStoredOrderCountOnce() {
        let order = DashboardTileLayout.order(fromStored: ["ollama", "ollama", "services"])
        #expect(order == [.ollama, .services, .speedTest, .aiUsage, .docker, .cloud, .vpn, .github, .homeServer, .homeServer2, .homeServer3, .homeServer4])
    }

    @Test func hiddenTilesAreRemoved() {
        let v = DashboardTileLayout.visible(order: DashboardTile.allCases, hidden: [.ollama, .services])
        #expect(v == [.speedTest, .aiUsage, .docker, .cloud, .vpn, .github, .homeServer, .homeServer2, .homeServer3, .homeServer4])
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
        #expect(DashboardTileLayout.hidden(storedHidden: nil, knownTiles: nil) == Set(homeTiles))
    }

    @Test func offByDefaultTileStartsHiddenForOldPrefs() {
        let h = DashboardTileLayout.hidden(storedHidden: ["docker"], knownTiles: nil)
        #expect(h == Set([.docker] + homeTiles))
    }

    @Test func aShownTileStaysShownOnceKnown() {
        let known = DashboardTile.allCases.map(\.rawValue)
        #expect(DashboardTileLayout.hidden(storedHidden: [], knownTiles: known).isEmpty)
        #expect(DashboardTileLayout.hidden(storedHidden: ["ollama"], knownTiles: known) == [.ollama])
    }

    @Test func onlyHomeServerSlotsAreOffByDefault() {
        #expect(DashboardTile.allCases.filter(\.isOffByDefault) == homeTiles)
    }

    @Test func allHomeServerSlotsAreOffByDefault() {
        #expect(homeTiles.allSatisfy { $0.isOffByDefault })
    }

    @Test func upgradeHidesTheNewSlots() {
        let old = ["speedTest", "services", "aiUsage", "ollama", "docker", "cloud", "homeServer"]
        let h = DashboardTileLayout.hidden(storedHidden: ["docker"], knownTiles: old)
        #expect(h == [.docker, .homeServer2, .homeServer3, .homeServer4])
        #expect(!h.contains(.homeServer))
    }

    @Test func upgradeWithHomeServerHiddenHidesAllSlots() {
        let old = ["speedTest", "services", "aiUsage", "ollama", "docker", "cloud", "homeServer"]
        let h = DashboardTileLayout.hidden(storedHidden: ["homeServer"], knownTiles: old)
        #expect(h == [.homeServer, .homeServer2, .homeServer3, .homeServer4])
    }

    @Test func aShownSlotStaysShown() {
        let known = DashboardTile.allCases.map(\.rawValue)
        #expect(DashboardTileLayout.hidden(storedHidden: ["homeServer3"], knownTiles: known) == [.homeServer3])
    }
}
