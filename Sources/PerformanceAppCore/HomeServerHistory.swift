import Foundation

/// A short, in-memory history of what one home server reported, for the charts
/// in the expanded tile. Nothing is written to disk.
///
/// Only successful readings are added: a failed check leaves no sample (never a
/// zero), and a gap longer than a few polls, such as the Mac sleeping, starts a
/// fresh line so a chart never draws across time it knows nothing about.
public struct HomeServerHistory: Equatable, Sendable {
    /// One hour at the tile's 30-second poll.
    public static let defaultCapacity = 120
    /// Longer than this between two samples starts a new line (five polls).
    public static let maxGap: TimeInterval = 150

    private struct Sample: Equatable, Sendable {
        let time: Date
        let loadPerCore: Double
        let memoryFraction: Double
        let temperatureC: Double?
        let disks: [String: Double]
    }

    public let capacity: Int
    private var samples: [Sample] = []
    private var mountOrder: [String] = []

    public init(capacity: Int = HomeServerHistory.defaultCapacity) {
        self.capacity = max(capacity, 1)
    }

    public var count: Int { samples.count }

    public mutating func reset() {
        samples = []
        mountOrder = []
    }

    public mutating func append(_ reading: HomeServerReading, at time: Date) {
        if let last = samples.last, time < last.time || time.timeIntervalSince(last.time) > Self.maxGap {
            reset()
        }
        var disks: [String: Double] = [:]
        for disk in reading.disks { disks[disk.mount] = disk.usedFraction }
        samples.append(Sample(time: time, loadPerCore: reading.loadPerCore,
                              memoryFraction: reading.memoryUsedFraction,
                              temperatureC: reading.temperatureC, disks: disks))
        if samples.count > capacity { samples.removeFirst(samples.count - capacity) }
        for disk in reading.disks where !mountOrder.contains(disk.mount) { mountOrder.append(disk.mount) }
        // Forget mounts no sample mentions any more, so the list cannot grow for ever.
        mountOrder.removeAll { mount in !samples.contains { $0.disks[mount] != nil } }
    }

    public var loadSeries: [Double] { samples.map(\.loadPerCore) }
    public var memorySeries: [Double] { samples.map(\.memoryFraction) }
    /// Only the samples that had a temperature, so a sensor that comes and goes
    /// leaves a shorter series rather than zeros.
    public var temperatureSeries: [Double] { samples.compactMap(\.temperatureC) }

    /// The mounts seen, in the order they first appeared.
    public var mounts: [String] { mountOrder }

    public func diskSeries(_ mount: String) -> [Double] { samples.compactMap { $0.disks[mount] } }
}
