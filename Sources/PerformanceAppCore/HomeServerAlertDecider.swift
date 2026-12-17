import Foundation

/// What one poll of a home server saw, as far as alerts are concerned.
public enum HomeServerObservation: Equatable, Sendable {
    /// A reading came back. `disks` are the rows the user chose to show, so a
    /// disk they hid never alerts.
    case reading(HomeServerReading, disks: [HomeServerDiskRow])
    /// The server could not be read at all (no answer, refused key, timeout).
    case unreachable
}

public enum HomeServerAlertEvent: Equatable, Sendable {
    case diskCritical(label: String, fraction: Double)
    case diskElevated(label: String, fraction: Double)
    case containersTrouble(names: [String])
    case hostUnreachable
    case hostRecovered
}

/// Decides when one home server should send a notification. Pure: it sees one
/// observation per poll and returns the events to notify about, and touches no
/// network, clock or UserNotifications.
///
/// Every kind is built to be quiet: one alert per crossing, a margin before a
/// disk can alert again, a container problem must hold for two polls, and a
/// server must fail three polls in a row before it counts as unreachable.
public struct HomeServerAlertDecider: Sendable {
    /// Which kinds the user switched on. A kind that is off is skipped without
    /// touching its state, so turning it on later starts from a clean slate.
    public struct Enabled: Equatable, Sendable {
        public var disk: Bool
        public var diskWarning: Bool
        public var containers: Bool
        public var unreachable: Bool
        public init(disk: Bool, diskWarning: Bool, containers: Bool, unreachable: Bool) {
            self.disk = disk; self.diskWarning = diskWarning
            self.containers = containers; self.unreachable = unreachable
        }
    }

    /// How far below a level a disk must fall before it can alert at it again.
    static let reArmMargin = 0.03
    static let failuresBeforeUnreachable = 3
    static let pollsBeforeContainerAlert = 2

    private struct DiskState { var critical = false; var warned = false }

    private var disks: [String: DiskState] = [:]

    private var seenContainers = false
    private var exitedAtStart: Set<String> = []
    private var containerStreak: [String: Int] = [:]
    private var containerAlerted: Set<String> = []

    private var failures = 0
    private var unreachableAlerted = false

    public init() {}

    public mutating func reset() { self = HomeServerAlertDecider() }

    public mutating func observe(_ observation: HomeServerObservation, enabled: Enabled) -> [HomeServerAlertEvent] {
        switch observation {
        case .unreachable:
            failures += 1
            guard enabled.unreachable, failures >= Self.failuresBeforeUnreachable, !unreachableAlerted else { return [] }
            unreachableAlerted = true
            return [.hostUnreachable]

        case .reading(let reading, let rows):
            var events: [HomeServerAlertEvent] = []
            failures = 0
            if unreachableAlerted && enabled.unreachable { events.append(.hostRecovered) }
            unreachableAlerted = false
            if enabled.disk { events += diskEvents(rows, warning: enabled.diskWarning) }
            if enabled.containers { events += containerEvents(reading.containers) }
            return events
        }
    }

    // MARK: Disks

    private mutating func diskEvents(_ rows: [HomeServerDiskRow], warning: Bool) -> [HomeServerAlertEvent] {
        var events: [HomeServerAlertEvent] = []
        let present = Set(rows.map(\.mount))
        disks = disks.filter { present.contains($0.key) }
        for row in rows {
            var state = disks[row.mount] ?? DiskState()
            let f = row.usedFraction
            if HomeServerRules.severity(diskUsedFraction: f) == .critical {
                if !state.critical {
                    events.append(.diskCritical(label: row.label, fraction: f))
                    state.critical = true
                    state.warned = true
                }
            } else {
                if HomeServerRules.severity(diskUsedFraction: f + Self.reArmMargin) != .critical { state.critical = false }
                if warning, HomeServerRules.severity(diskUsedFraction: f) == .elevated, !state.warned {
                    events.append(.diskElevated(label: row.label, fraction: f))
                    state.warned = true
                }
            }
            if HomeServerRules.severity(diskUsedFraction: f + Self.reArmMargin) == .good { state.warned = false }
            disks[row.mount] = state
        }
        return events
    }

    // MARK: Containers

    private mutating func containerEvents(_ containers: [HomeServerContainer]) -> [HomeServerAlertEvent] {
        if !seenContainers {
            seenContainers = true
            exitedAtStart = Set(containers.filter { $0.state == .exited }.map(\.name))
        }
        let present = Set(containers.map(\.name))
        exitedAtStart.formIntersection(present)
        containerStreak = containerStreak.filter { present.contains($0.key) }
        containerAlerted.formIntersection(present)

        var newlyTroubled: [String] = []
        for c in containers {
            let healthy = c.state == .running && c.health != .unhealthy
            if healthy { exitedAtStart.remove(c.name) }
            let problem = c.state == .restarting || c.health == .unhealthy
                || (c.state == .exited && !exitedAtStart.contains(c.name))
            if problem {
                containerStreak[c.name, default: 0] += 1
                if containerStreak[c.name, default: 0] >= Self.pollsBeforeContainerAlert,
                   containerAlerted.insert(c.name).inserted {
                    newlyTroubled.append(c.name)
                }
            } else {
                containerStreak[c.name] = nil
                containerAlerted.remove(c.name)
            }
        }
        return newlyTroubled.isEmpty ? [] : [.containersTrouble(names: newlyTroubled.sorted())]
    }
}
