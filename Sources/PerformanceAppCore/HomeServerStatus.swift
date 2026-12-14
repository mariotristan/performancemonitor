import Foundation

public enum ContainerState: Equatable, Sendable { case running, restarting, exited, paused, other }
public enum ContainerHealth: Equatable, Sendable { case healthy, unhealthy, none }

/// One container on the home server, from `docker ps -a`.
public struct HomeServerContainer: Equatable, Identifiable, Sendable {
    public let name: String
    public let image: String
    public let state: ContainerState
    public let health: ContainerHealth
    /// Docker's own words, such as "Up 6 days (healthy)".
    public let status: String
    public var id: String { name }

    public init(name: String, image: String, state: ContainerState, health: ContainerHealth, status: String) {
        self.name = name; self.image = image; self.state = state
        self.health = health; self.status = status
    }
}

/// What one probe of the home server found.
public struct HomeServerReading: Equatable, Sendable {
    public let hostname: String
    public let uptimeSeconds: Int
    public let load1: Double
    public let cores: Int
    public let memoryTotalBytes: Int
    public let memoryAvailableBytes: Int
    public let diskTotalBytes: Int
    public let diskUsedBytes: Int
    public let temperatureC: Double?
    public let containers: [HomeServerContainer]
    public let distro: HomeServerDistro?

    public init(hostname: String, uptimeSeconds: Int, load1: Double, cores: Int,
                memoryTotalBytes: Int, memoryAvailableBytes: Int,
                diskTotalBytes: Int, diskUsedBytes: Int,
                temperatureC: Double?, containers: [HomeServerContainer],
                distro: HomeServerDistro? = nil) {
        self.hostname = hostname; self.uptimeSeconds = uptimeSeconds; self.load1 = load1
        self.cores = cores; self.memoryTotalBytes = memoryTotalBytes
        self.memoryAvailableBytes = memoryAvailableBytes
        self.diskTotalBytes = diskTotalBytes; self.diskUsedBytes = diskUsedBytes
        self.temperatureC = temperatureC; self.containers = containers
        self.distro = distro
    }

    public var memoryUsedFraction: Double {
        guard memoryTotalBytes > 0 else { return 0 }
        return min(max(Double(memoryTotalBytes - memoryAvailableBytes) / Double(memoryTotalBytes), 0), 1)
    }

    public var diskUsedFraction: Double {
        guard diskTotalBytes > 0 else { return 0 }
        return min(max(Double(diskUsedBytes) / Double(diskTotalBytes), 0), 1)
    }
}

/// The one read-only script run over SSH, and the reader of what it prints.
public enum HomeServerProbe {
    public static let script = """
    echo "##host"; hostname
    echo "##os"; grep -E "^(ID|ID_LIKE|PRETTY_NAME)=" /etc/os-release 2>/dev/null
    echo "##uptime"; cat /proc/uptime
    echo "##loadavg"; cat /proc/loadavg
    echo "##nproc"; nproc
    echo "##meminfo"; grep -E "^(MemTotal|MemAvailable):" /proc/meminfo
    echo "##df"; df -P -B1 /
    echo "##sensors"; sensors -u 2>/dev/null
    echo "##docker"; docker ps -a --format "{{.Names}}|{{.Image}}|{{.State}}|{{.Status}}" 2>/dev/null
    true
    """

    /// Nil unless every required section is present and numeric.
    public static func parse(_ output: String) -> HomeServerReading? {
        let sections = split(output)
        func words(_ name: String) -> [Substring] {
            (sections[name] ?? []).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                .map { $0.split(whereSeparator: { $0 == " " || $0 == "\t" }) } ?? []
        }
        guard let host = (sections["host"] ?? []).map({ $0.trimmingCharacters(in: .whitespaces) }).first(where: { !$0.isEmpty }),
              let uptimeWord = words("uptime").first, let uptime = Double(uptimeWord), uptime.isFinite, uptime >= 0,
              uptime < Double(Int.max),
              let loadWord = words("loadavg").first, let load = Double(loadWord), load.isFinite,
              let coreWord = words("nproc").first, let cores = Int(coreWord),
              let memTotalKB = meminfo(sections["meminfo"] ?? [], "MemTotal"),
              let memAvailKB = meminfo(sections["meminfo"] ?? [], "MemAvailable"),
              let disk = df(sections["df"] ?? []) else { return nil }
        let (memTotal, memTotalOverflow) = memTotalKB.multipliedReportingOverflow(by: 1024)
        let (memAvail, memAvailOverflow) = memAvailKB.multipliedReportingOverflow(by: 1024)
        guard !memTotalOverflow, !memAvailOverflow else { return nil }
        return HomeServerReading(hostname: host, uptimeSeconds: Int(uptime), load1: load, cores: cores,
                                 memoryTotalBytes: memTotal, memoryAvailableBytes: memAvail,
                                 diskTotalBytes: disk.total, diskUsedBytes: disk.used,
                                 temperatureC: temperature(sections["sensors"] ?? []),
                                 containers: containers(sections["docker"] ?? []),
                                 distro: HomeServerDistro.parse(sections["os"] ?? []))
    }

    private static func split(_ output: String) -> [String: [String]] {
        var out: [String: [String]] = [:]
        var current: String?
        for line in output.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" }) {
            if line.hasPrefix("##") {
                let name = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
                current = name
                if out[name] == nil { out[name] = [] }
            } else if let current {
                out[current, default: []].append(String(line))
            }
        }
        return out
    }

    private static func meminfo(_ lines: [String], _ key: String) -> Int? {
        for line in lines where line.hasPrefix(key + ":") {
            let parts = line.dropFirst(key.count + 1).split(whereSeparator: { $0 == " " || $0 == "\t" })
            if let first = parts.first, let value = Int(first), value >= 0 { return value }
        }
        return nil
    }

    private static func df(_ lines: [String]) -> (total: Int, used: Int)? {
        for line in lines {
            let cols = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            if cols.count >= 3, let total = Int(cols[1]), let used = Int(cols[2]), total >= 0, used >= 0 {
                return (total, used)
            }
        }
        return nil
    }

    private static func temperature(_ lines: [String]) -> Double? {
        var hottest: Double?
        var packageHeading = false
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasSuffix(":") && !line.contains("_input") {
                packageHeading = line.hasPrefix("Package id 0:")
                continue
            }
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon]
            guard key.hasPrefix("temp"), key.hasSuffix("_input"),
                  let value = Double(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)),
                  value.isFinite else { continue }
            if packageHeading && key == "temp1_input" { return value }
            hottest = max(hottest ?? value, value)
        }
        return hottest
    }

    private static func containers(_ lines: [String]) -> [HomeServerContainer] {
        lines.compactMap { line in
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 4, !parts[0].isEmpty else { return nil }
            let state: ContainerState
            switch parts[2] {
            case "running": state = .running
            case "restarting": state = .restarting
            case "exited": state = .exited
            case "paused": state = .paused
            default: state = .other
            }
            let health: ContainerHealth = parts[3].contains("(unhealthy)") ? .unhealthy
                : parts[3].contains("(healthy)") ? .healthy : .none
            return HomeServerContainer(name: parts[0], image: parts[1], state: state, health: health, status: parts[3])
        }
    }
}
