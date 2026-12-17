import Testing
@testable import PerformanceAppCore

@Suite("OverlayState")
struct OverlayStateTests {

    @Test func startsClosed() {
        let s = OverlayState<String>()
        #expect(s.current == nil)
    }

    @Test func openingStartsTheItemAndStopsNothing() {
        var s = OverlayState<String>()
        let change = s.open("cpu")
        #expect(s.current == "cpu")
        #expect(change == OverlayState.Change(stop: nil, start: "cpu"))
    }

    @Test func openingAnotherStopsTheFirstAndStartsTheSecond() {
        var s = OverlayState<String>()
        _ = s.open("cpu")
        let change = s.open("disk")
        #expect(s.current == "disk")
        #expect(change == OverlayState.Change(stop: "cpu", start: "disk"))
    }

    @Test func openingTheSameItemAgainChangesNothing() {
        var s = OverlayState<String>()
        _ = s.open("cpu")
        let change = s.open("cpu")
        #expect(s.current == "cpu")
        #expect(change.isEmpty)
    }

    @Test func closingStopsTheCurrentItem() {
        var s = OverlayState<String>()
        _ = s.open("cpu")
        let change = s.close()
        #expect(s.current == nil)
        #expect(change == OverlayState.Change(stop: "cpu", start: nil))
    }

    @Test func closingWhenNothingIsOpenDoesNothing() {
        var s = OverlayState<String>()
        let change = s.close()
        #expect(s.current == nil)
        #expect(change.isEmpty)
    }

    @Test func closingTwiceStopsOnlyOnce() {
        var s = OverlayState<String>()
        _ = s.open("cpu")
        _ = s.close()
        #expect(s.close().isEmpty)
    }

    // MARK: Moving between items

    private let order = ["cpu", "memory", "disk"]

    @Test func nextMovesForwardAndWraps() {
        var s = OverlayState<String>()
        _ = s.open("cpu")
        #expect(s.openNext(in: order) == OverlayState.Change(stop: "cpu", start: "memory"))
        _ = s.openNext(in: order)
        #expect(s.current == "disk")
        #expect(s.openNext(in: order) == OverlayState.Change(stop: "disk", start: "cpu"))
    }

    @Test func previousMovesBackAndWraps() {
        var s = OverlayState<String>()
        _ = s.open("memory")
        _ = s.openPrevious(in: order)
        #expect(s.current == "cpu")
        #expect(s.openPrevious(in: order) == OverlayState.Change(stop: "cpu", start: "disk"))
    }

    @Test func aSingleItemStaysWhereItIs() {
        var s = OverlayState<String>()
        _ = s.open("cpu")
        #expect(s.openNext(in: ["cpu"]).isEmpty)
        #expect(s.openPrevious(in: ["cpu"]).isEmpty)
        #expect(s.current == "cpu")
    }

    @Test func anEmptyListChangesNothing() {
        var s = OverlayState<String>()
        _ = s.open("cpu")
        #expect(s.openNext(in: []).isEmpty)
        #expect(s.current == "cpu")
    }

    @Test func movingWhileClosedDoesNothing() {
        var s = OverlayState<String>()
        #expect(s.openNext(in: order).isEmpty)
        #expect(s.openPrevious(in: order).isEmpty)
        #expect(s.current == nil)
    }

    @Test func anItemHiddenWhileOpenFallsBackToTheFirst() {
        var s = OverlayState<String>()
        _ = s.open("gone")
        #expect(s.openNext(in: order) == OverlayState.Change(stop: "gone", start: "cpu"))
        var t = OverlayState<String>()
        _ = t.open("gone")
        #expect(t.openPrevious(in: order) == OverlayState.Change(stop: "gone", start: "cpu"))
    }
}
