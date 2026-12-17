import Testing
import Foundation
@testable import PerformanceAppCore

@Suite("HomeServerHistory")
struct HomeServerHistoryTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func reading(load: Double = 1, cores: Int = 4, memUsed: Int = 50, temp: Double? = nil,
                         disks: [(String, Int)] = [("/", 50)]) -> HomeServerReading {
        HomeServerReading(hostname: "h", uptimeSeconds: 1, load1: load, cores: cores,
                          memoryTotalBytes: 100, memoryAvailableBytes: 100 - memUsed,
                          diskTotalBytes: 100, diskUsedBytes: 50, temperatureC: temp, containers: [],
                          disks: disks.map { HomeServerDisk(mount: $0.0, totalBytes: 100, usedBytes: $0.1) })
    }

    @Test func startsEmpty() {
        let h = HomeServerHistory()
        #expect(h.count == 0)
        #expect(h.loadSeries.isEmpty && h.memorySeries.isEmpty && h.temperatureSeries.isEmpty)
    }

    @Test func recordsEachMetricPerSample() {
        var h = HomeServerHistory()
        h.append(reading(load: 2, cores: 4, memUsed: 25, temp: 50, disks: [("/", 40)]), at: t0)
        h.append(reading(load: 4, cores: 4, memUsed: 75, temp: 60, disks: [("/", 60)]), at: t0 + 30)
        #expect(h.loadSeries == [0.5, 1.0])
        #expect(h.memorySeries == [0.25, 0.75])
        #expect(h.temperatureSeries == [50, 60])
        #expect(h.diskSeries("/") == [0.4, 0.6])
        #expect(h.count == 2)
    }

    @Test func itNeverHoldsMoreThanTheCapacity() {
        var h = HomeServerHistory(capacity: 3)
        for i in 0..<10 { h.append(reading(load: Double(i), cores: 1), at: t0 + Double(i) * 30) }
        #expect(h.count == 3)
        #expect(h.loadSeries == [7, 8, 9])
    }

    @Test func aMissingTemperatureIsSkippedNotZero() {
        var h = HomeServerHistory()
        h.append(reading(temp: 50), at: t0)
        h.append(reading(temp: nil), at: t0 + 30)
        h.append(reading(temp: 55), at: t0 + 60)
        #expect(h.temperatureSeries == [50, 55])
        #expect(h.loadSeries.count == 3)
    }

    @Test func aDiskThatAppearsLaterHasAShorterSeries() {
        var h = HomeServerHistory()
        h.append(reading(disks: [("/", 10)]), at: t0)
        h.append(reading(disks: [("/", 20), ("/mnt/a", 90)]), at: t0 + 30)
        #expect(h.diskSeries("/") == [0.1, 0.2])
        #expect(h.diskSeries("/mnt/a") == [0.9])
        #expect(h.diskSeries("/nope").isEmpty)
        #expect(h.mounts == ["/", "/mnt/a"])
    }

    @Test func aDiskThatVanishesStopsGrowing() {
        var h = HomeServerHistory()
        h.append(reading(disks: [("/", 10), ("/mnt/a", 90)]), at: t0)
        h.append(reading(disks: [("/", 20)]), at: t0 + 30)
        #expect(h.diskSeries("/mnt/a") == [0.9])
    }

    @Test func aLongGapStartsAFreshLine() {
        var h = HomeServerHistory()
        h.append(reading(load: 1, cores: 1), at: t0)
        h.append(reading(load: 2, cores: 1), at: t0 + 30)
        // The Mac slept for an hour: do not draw a line across it.
        h.append(reading(load: 3, cores: 1), at: t0 + 30 + 3600)
        #expect(h.loadSeries == [3])
    }

    @Test func aGapJustUnderTheLimitKeepsTheLine() {
        var h = HomeServerHistory()
        h.append(reading(load: 1, cores: 1), at: t0)
        h.append(reading(load: 2, cores: 1), at: t0 + HomeServerHistory.maxGap)
        #expect(h.loadSeries == [1, 2])
    }

    @Test func aClockThatGoesBackwardsStartsAFreshLine() {
        var h = HomeServerHistory()
        h.append(reading(load: 1, cores: 1), at: t0 + 100)
        h.append(reading(load: 2, cores: 1), at: t0)
        #expect(h.loadSeries == [2])
    }

    @Test func resetForgetsEverything() {
        var h = HomeServerHistory()
        h.append(reading(), at: t0)
        h.reset()
        #expect(h.count == 0)
        #expect(h.mounts.isEmpty)
    }

    @Test func aCapacityBelowOneIsRaisedToOne() {
        var h = HomeServerHistory(capacity: 0)
        h.append(reading(load: 1, cores: 1), at: t0)
        h.append(reading(load: 2, cores: 1), at: t0 + 30)
        #expect(h.loadSeries == [2])
    }
}
