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

/// One mounted disk on the home server, from `df`.
public struct HomeServerDisk: Equatable, Identifiable, Sendable {
    public let mount: String
    public let totalBytes: Int
    public let usedBytes: Int
    public var id: String { mount }

    public init(mount: String, totalBytes: Int, usedBytes: Int) {
        self.mount = mount; self.totalBytes = totalBytes; self.usedBytes = usedBytes
    }

    public var usedFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(usedBytes) / Double(totalBytes), 0), 1)
    }
}

/// One temperature sensor, as `sensors` names it.
public struct HomeServerSensor: Equatable, Identifiable, Sendable {
    public let name: String
    public let celsius: Double
    public var id: String { name }
    public init(name: String, celsius: Double) { self.name = name; self.celsius = celsius }
}

/// The extra facts the expanded tile shows. All optional: a server that
/// does not report one simply leaves it out.
public struct HomeServerDetails: Equatable, Sendable {
    public var osName: String?
    public var kernel: String?
    public var cpuModel: String?
    public var load5: Double?
    public var load15: Double?
    public var swapTotalBytes: Int = 0
    public var swapUsedBytes: Int = 0
    public var addresses: [String] = []
    public var sensors: [HomeServerSensor] = []
    public init() {}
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
    /// Every real mounted disk, the root one first. The two `disk*Bytes`
    /// totals above describe the root disk (or the first one listed).
    public let disks: [HomeServerDisk]
    public var details = HomeServerDetails()

    public init(hostname: String, uptimeSeconds: Int, load1: Double, cores: Int,
                memoryTotalBytes: Int, memoryAvailableBytes: Int,
                diskTotalBytes: Int, diskUsedBytes: Int,
                temperatureC: Double?, containers: [HomeServerContainer],
                distro: HomeServerDistro? = nil, disks: [HomeServerDisk] = []) {
        self.hostname = hostname; self.uptimeSeconds = uptimeSeconds; self.load1 = load1
        self.cores = cores; self.memoryTotalBytes = memoryTotalBytes
        self.memoryAvailableBytes = memoryAvailableBytes
        self.diskTotalBytes = diskTotalBytes; self.diskUsedBytes = diskUsedBytes
        self.temperatureC = temperatureC; self.containers = containers
        self.distro = distro
        self.disks = disks.isEmpty && diskTotalBytes > 0
            ? [HomeServerDisk(mount: "/", totalBytes: diskTotalBytes, usedBytes: diskUsedBytes)] : disks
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
    echo "##kernel"; uname -r
    echo "##cpu"; grep -m1 -E "^(model name|Model)" /proc/cpuinfo 2>/dev/null
    echo "##ip"; hostname -I 2>/dev/null
    echo "##meminfo"; grep -E "^(MemTotal|MemAvailable|SwapTotal|SwapFree):" /proc/meminfo
    echo "##df"; df -P -B1 -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs -x ramfs 2>/dev/null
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
              let disks = df(sections["df"] ?? []), let disk = disks.first else { return nil }
        let (memTotal, memTotalOverflow) = memTotalKB.multipliedReportingOverflow(by: 1024)
        let (memAvail, memAvailOverflow) = memAvailKB.multipliedReportingOverflow(by: 1024)
        guard !memTotalOverflow, !memAvailOverflow else { return nil }
        var reading = HomeServerReading(hostname: host, uptimeSeconds: Int(uptime), load1: load, cores: cores,
                                 memoryTotalBytes: memTotal, memoryAvailableBytes: memAvail,
                                 diskTotalBytes: disk.totalBytes, diskUsedBytes: disk.usedBytes,
                                 temperatureC: temperature(sections["sensors"] ?? []),
                                 containers: containers(sections["docker"] ?? []),
                                 distro: HomeServerDistro.parse(sections["os"] ?? []), disks: disks)
        reading.details = details(sections, loadWords: (sections["loadavg"] ?? []).first.map {
            $0.split(whereSeparator: { $0 == " " }).map(String.init) } ?? [])
        return reading
    }

    private static func details(_ sections: [String: [String]], loadWords: [String]) -> HomeServerDetails {
        func first(_ name: String) -> String? {
            (sections[name] ?? []).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
        }
        var d = HomeServerDetails()
        for line in sections["os"] ?? [] where line.hasPrefix("PRETTY_NAME=") {
            d.osName = line.dropFirst("PRETTY_NAME=".count).trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
        }
        d.kernel = first("kernel")
        if let cpu = first("cpu"), let colon = cpu.firstIndex(of: ":") {
            d.cpuModel = cpu[cpu.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if loadWords.count >= 3 { d.load5 = Double(loadWords[1]); d.load15 = Double(loadWords[2]) }
        let mem = sections["meminfo"] ?? []
        if let total = meminfo(mem, "SwapTotal"), let free = meminfo(mem, "SwapFree"),
           total <= Int.max / 1024, total >= free {
            d.swapTotalBytes = total * 1024; d.swapUsedBytes = (total - free) * 1024
        }
        d.addresses = (first("ip") ?? "").split(separator: " ").map(String.init)
        d.sensors = sensorList(sections["sensors"] ?? [])
        return d
    }

    private static func sensorList(_ lines: [String]) -> [HomeServerSensor] {
        var chip = "", label = ""
        var out: [HomeServerSensor] = []
        for raw in lines {
            let indented = raw.first == " " || raw.first == "\t"
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if !indented {
                if line.hasSuffix(":") { label = String(line.dropLast()) } else { chip = line; label = "" }
                continue
            }
            guard let colon = line.firstIndex(of: ":"), line.hasPrefix("temp"), line[..<colon].hasSuffix("_input"),
                  let v = Double(line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)), v.isFinite
            else { continue }
            let name = (label.isEmpty ? chip : label + " · " + chip)
            out.append(HomeServerSensor(name: name + (out.contains { $0.name == name } ? " #\(out.count + 1)" : ""), celsius: v))
        }
        return out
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

    /// Real disks only, the root one first. Rows sharing a device (bind
    /// mounts, btrfs subvolumes) and the usual system mounts are folded away.
    private static func df(_ lines: [String]) -> [HomeServerDisk]? {
        var seen = Set<String>()
        var disks: [HomeServerDisk] = []
        for line in lines {
            let cols = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            guard cols.count >= 6, let total = Int(cols[1]), let used = Int(cols[2]), total > 0, used >= 0 else { continue }
            let mount = cols[5...].joined(separator: " ")
            if mount.hasPrefix("/boot") || mount.hasPrefix("/snap") || mount.hasPrefix("/var/lib/docker")
                || mount.hasPrefix("/run") || mount.hasPrefix("/sys") || mount.hasPrefix("/proc")
                || mount.hasPrefix("/dev") { continue }
            guard seen.insert(String(cols[0]) + "|" + String(total)).inserted else { continue }
            disks.append(HomeServerDisk(mount: mount, totalBytes: total, usedBytes: used))
        }
        guard !disks.isEmpty else { return nil }
        if let root = disks.firstIndex(where: { $0.mount == "/" }), root != 0 { disks.swapAt(0, root) }
        return disks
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
