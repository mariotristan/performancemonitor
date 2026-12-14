import Testing
@testable import PerformanceAppCore

@Suite struct HomeServerSlotTests {
    @Test func slotOneKeepsTheOriginalKeys() {
        #expect(HomeServerSlot.keyPrefix(slot: 1) == "homeServer")
    }

    @Test func otherSlotsHaveDistinctPrefixes() {
        #expect(HomeServerSlot.keyPrefix(slot: 2) == "homeServer2")
        #expect(HomeServerSlot.keyPrefix(slot: 3) == "homeServer3")
        #expect(HomeServerSlot.keyPrefix(slot: 4) == "homeServer4")
        let keys = (1...4).flatMap { s in
            ["host", "user", "keyPath", "services"].map { HomeServerSlot.keyPrefix(slot: s) + "." + $0 }
        }
        #expect(Set(keys).count == keys.count)
    }

    @Test func outOfRangeSlotIsClamped() {
        #expect(HomeServerSlot.keyPrefix(slot: 0) == "homeServer")
        #expect(HomeServerSlot.keyPrefix(slot: -3) == "homeServer")
        #expect(HomeServerSlot.keyPrefix(slot: 9) == "homeServer4")
    }

    @Test func tilesMapToSlots() {
        let tiles = DashboardTile.allCases.filter { $0.homeServerSlot != nil }
        #expect(tiles == [.homeServer, .homeServer2, .homeServer3, .homeServer4])
        #expect(tiles.map { $0.homeServerSlot } == [1, 2, 3, 4])
        #expect(DashboardTile.docker.homeServerSlot == nil)
        for slot in 1...4 { #expect(HomeServerSlot.tile(forSlot: slot)?.homeServerSlot == slot) }
        #expect(HomeServerSlot.tile(forSlot: 0) == nil)
        #expect(HomeServerSlot.tile(forSlot: 5) == nil)
    }
}
