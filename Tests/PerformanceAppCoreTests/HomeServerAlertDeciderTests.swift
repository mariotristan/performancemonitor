import Testing
@testable import PerformanceAppCore

@Suite("HomeServerAlertDecider")
struct HomeServerAlertDeciderTests {
    typealias D = HomeServerAlertDecider
    private let all = D.Enabled(disk: true, diskWarning: false, containers: true, unreachable: true)

    private func disk(_ mount: String, _ fraction: Double) -> HomeServerDiskRow {
        HomeServerDiskRow(mount: mount, label: mount, totalBytes: 100, usedBytes: Int(fraction * 100), usedFraction: fraction)
    }
    private func container(_ name: String, _ state: ContainerState, health: ContainerHealth = .none) -> HomeServerContainer {
        HomeServerContainer(name: name, image: "img", state: state, health: health, status: "")
    }
    private func reading(containers: [HomeServerContainer] = []) -> HomeServerReading {
        HomeServerReading(hostname: "h", uptimeSeconds: 1, load1: 0, cores: 1, memoryTotalBytes: 1, memoryAvailableBytes: 1,
                          diskTotalBytes: 0, diskUsedBytes: 0, temperatureC: nil, containers: containers)
    }
    private func ok(_ disks: [HomeServerDiskRow] = [], containers: [HomeServerContainer] = []) -> HomeServerObservation {
        .reading(reading(containers: containers), disks: disks)
    }

    // MARK: Disks

    @Test func aDiskAtTheCriticalLevelAlertsOnce() {
        var d = D()
        #expect(d.observe(ok([disk("/", 0.96)]), enabled: all) == [.diskCritical(label: "/", fraction: 0.96)])
        #expect(d.observe(ok([disk("/", 0.97)]), enabled: all).isEmpty)
    }

    @Test func belowTheLevelNothingHappens() {
        var d = D()
        #expect(d.observe(ok([disk("/", 0.94)]), enabled: all).isEmpty)
    }

    @Test func aDiskHoveringAtTheThresholdDoesNotAlertEveryPoll() {
        var d = D()
        _ = d.observe(ok([disk("/", 0.96)]), enabled: all)
        // Dips just under 95% but not three points below: still armed off.
        #expect(d.observe(ok([disk("/", 0.94)]), enabled: all).isEmpty)
        #expect(d.observe(ok([disk("/", 0.96)]), enabled: all).isEmpty)
    }

    @Test func itReArmsOnceThreePointsBelow() {
        var d = D()
        _ = d.observe(ok([disk("/", 0.96)]), enabled: all)
        #expect(d.observe(ok([disk("/", 0.91)]), enabled: all).isEmpty)
        #expect(d.observe(ok([disk("/", 0.96)]), enabled: all) == [.diskCritical(label: "/", fraction: 0.96)])
    }

    @Test func disksAreIndependent() {
        var d = D()
        let first = d.observe(ok([disk("/", 0.96), disk("/mnt/a", 0.5)]), enabled: all)
        #expect(first == [.diskCritical(label: "/", fraction: 0.96)])
        let second = d.observe(ok([disk("/", 0.96), disk("/mnt/a", 0.97)]), enabled: all)
        #expect(second == [.diskCritical(label: "/mnt/a", fraction: 0.97)])
    }

    @Test func theWarningLevelIsOffUnlessAskedFor() {
        var d = D()
        #expect(d.observe(ok([disk("/", 0.88)]), enabled: all).isEmpty)
        var warn = D()
        let on = D.Enabled(disk: true, diskWarning: true, containers: false, unreachable: false)
        #expect(warn.observe(ok([disk("/", 0.88)]), enabled: on) == [.diskElevated(label: "/", fraction: 0.88)])
        // Going on to critical alerts again, once.
        #expect(warn.observe(ok([disk("/", 0.96)]), enabled: on) == [.diskCritical(label: "/", fraction: 0.96)])
    }

    @Test func jumpingStraightToCriticalIsOneAlertNotTwo() {
        var d = D()
        let on = D.Enabled(disk: true, diskWarning: true, containers: false, unreachable: false)
        #expect(d.observe(ok([disk("/", 0.97)]), enabled: on) == [.diskCritical(label: "/", fraction: 0.97)])
    }

    @Test func aDiskThatDisappearsIsForgotten() {
        var d = D()
        _ = d.observe(ok([disk("/mnt/a", 0.96)]), enabled: all)
        _ = d.observe(ok([]), enabled: all)
        #expect(d.observe(ok([disk("/mnt/a", 0.96)]), enabled: all) == [.diskCritical(label: "/mnt/a", fraction: 0.96)])
    }

    @Test func anUnreachablePollNeverCountsAsAnAllClearForDisks() {
        var d = D()
        _ = d.observe(ok([disk("/", 0.96)]), enabled: all)
        _ = d.observe(.unreachable, enabled: all)
        #expect(d.observe(ok([disk("/", 0.96)]), enabled: all).isEmpty)
    }

    @Test func aDisabledKindNeitherAlertsNorUsesUpTheCrossing() {
        var d = D()
        let off = D.Enabled(disk: false, diskWarning: false, containers: true, unreachable: true)
        #expect(d.observe(ok([disk("/", 0.97)]), enabled: off).isEmpty)
        #expect(d.observe(ok([disk("/", 0.97)]), enabled: all) == [.diskCritical(label: "/", fraction: 0.97)])
    }

    // MARK: Containers

    @Test func aProblemMustHoldForTwoPolls() {
        var d = D()
        _ = d.observe(ok(containers: [container("web", .running)]), enabled: all)
        #expect(d.observe(ok(containers: [container("web", .restarting)]), enabled: all).isEmpty)
        #expect(d.observe(ok(containers: [container("web", .restarting)]), enabled: all) == [.containersTrouble(names: ["web"])])
        #expect(d.observe(ok(containers: [container("web", .restarting)]), enabled: all).isEmpty)
    }

    @Test func oneBadPollThatClearsIsNotNews() {
        var d = D()
        _ = d.observe(ok(containers: [container("web", .running)]), enabled: all)
        _ = d.observe(ok(containers: [container("web", .restarting)]), enabled: all)
        #expect(d.observe(ok(containers: [container("web", .running)]), enabled: all).isEmpty)
        #expect(d.observe(ok(containers: [container("web", .restarting)]), enabled: all).isEmpty)
    }

    @Test func unhealthyCounts() {
        var d = D()
        let sick = container("db", .running, health: .unhealthy)
        _ = d.observe(ok(containers: [sick]), enabled: all)
        #expect(d.observe(ok(containers: [sick]), enabled: all) == [.containersTrouble(names: ["db"])])
    }

    @Test func containersThatWereAlreadyExitedAtTheFirstPollAreNotNews() {
        var d = D()
        let old = container("old-job", .exited)
        _ = d.observe(ok(containers: [old]), enabled: all)
        #expect(d.observe(ok(containers: [old]), enabled: all).isEmpty)
        #expect(d.observe(ok(containers: [old]), enabled: all).isEmpty)
    }

    @Test func aContainerThatExitsAfterTheFirstPollIsNews() {
        var d = D()
        _ = d.observe(ok(containers: [container("web", .running)]), enabled: all)
        _ = d.observe(ok(containers: [container("web", .exited)]), enabled: all)
        #expect(d.observe(ok(containers: [container("web", .exited)]), enabled: all) == [.containersTrouble(names: ["web"])])
    }

    @Test func aBaselineExitedContainerThatRunsAndThenExitsIsNews() {
        var d = D()
        _ = d.observe(ok(containers: [container("job", .exited)]), enabled: all)
        _ = d.observe(ok(containers: [container("job", .running)]), enabled: all)
        _ = d.observe(ok(containers: [container("job", .exited)]), enabled: all)
        #expect(d.observe(ok(containers: [container("job", .exited)]), enabled: all) == [.containersTrouble(names: ["job"])])
    }

    @Test func severalContainersReachingTheRuleTogetherAreOneEvent() {
        var d = D()
        let a = container("a", .restarting), b = container("b", .running, health: .unhealthy)
        _ = d.observe(ok(containers: [a, b]), enabled: all)
        #expect(d.observe(ok(containers: [a, b]), enabled: all) == [.containersTrouble(names: ["a", "b"])])
    }

    @Test func pausedAndOtherStatesAreIgnored() {
        var d = D()
        for _ in 0..<3 { #expect(d.observe(ok(containers: [container("x", .paused), container("y", .other)]), enabled: all).isEmpty) }
    }

    @Test func aContainerThatRecoversReArms() {
        var d = D()
        _ = d.observe(ok(containers: [container("web", .running)]), enabled: all)
        _ = d.observe(ok(containers: [container("web", .restarting)]), enabled: all)
        _ = d.observe(ok(containers: [container("web", .restarting)]), enabled: all)
        _ = d.observe(ok(containers: [container("web", .running)]), enabled: all)
        _ = d.observe(ok(containers: [container("web", .restarting)]), enabled: all)
        #expect(d.observe(ok(containers: [container("web", .restarting)]), enabled: all) == [.containersTrouble(names: ["web"])])
    }

    // MARK: Reachability

    @Test func threeFailedPollsInARowAlertOnce() {
        var d = D()
        #expect(d.observe(.unreachable, enabled: all).isEmpty)
        #expect(d.observe(.unreachable, enabled: all).isEmpty)
        #expect(d.observe(.unreachable, enabled: all) == [.hostUnreachable])
        #expect(d.observe(.unreachable, enabled: all).isEmpty)
    }

    @Test func aSuccessInBetweenResetsTheCount() {
        var d = D()
        _ = d.observe(.unreachable, enabled: all)
        _ = d.observe(.unreachable, enabled: all)
        _ = d.observe(ok(), enabled: all)
        #expect(d.observe(.unreachable, enabled: all).isEmpty)
        #expect(d.observe(.unreachable, enabled: all).isEmpty)
    }

    @Test func answeringAgainAfterTheAlertSaysRecovered() {
        var d = D()
        for _ in 0..<3 { _ = d.observe(.unreachable, enabled: all) }
        #expect(d.observe(ok(), enabled: all) == [.hostRecovered])
        #expect(d.observe(ok(), enabled: all).isEmpty)
    }

    @Test func noRecoveryWithoutAnEarlierAlert() {
        var d = D()
        _ = d.observe(.unreachable, enabled: all)
        #expect(d.observe(ok(), enabled: all).isEmpty)
    }

    @Test func reachabilityAlertsCanBeOff() {
        var d = D()
        let off = D.Enabled(disk: true, diskWarning: false, containers: true, unreachable: false)
        for _ in 0..<4 { #expect(d.observe(.unreachable, enabled: off).isEmpty) }
    }

    @Test func resetForgetsEverything() {
        var d = D()
        _ = d.observe(ok([disk("/", 0.96)]), enabled: all)
        d.reset()
        #expect(d.observe(ok([disk("/", 0.96)]), enabled: all) == [.diskCritical(label: "/", fraction: 0.96)])
    }
}
