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

    @Test func displayNameFallsBackWhenEmpty() {
        #expect(HomeServerSlot.displayName(custom: "", defaultTitle: "Home server 2") == "Home server 2")
    }

    @Test func displayNameTrimsAndSingleLines() {
        #expect(HomeServerSlot.displayName(custom: "  NAS\nbackup  ", defaultTitle: "Home server") == "NAS backup")
    }

    @Test func displayNameIsTruncated() {
        let long = String(repeating: "a", count: 60)
        #expect(HomeServerSlot.displayName(custom: long, defaultTitle: "Home server") == String(repeating: "a", count: 40))
    }

    @Test func whitespaceOnlyNameUsesDefault() {
        #expect(HomeServerSlot.displayName(custom: " \n\t ", defaultTitle: "Home server 3") == "Home server 3")
    }
}
