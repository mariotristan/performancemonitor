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
}
