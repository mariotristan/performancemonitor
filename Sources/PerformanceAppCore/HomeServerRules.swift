import Foundation

public struct HomeServerService: Equatable, Identifiable, Sendable {
    public let name: String
    public let url: URL
    public var id: String { name }
    public init(name: String, url: URL) { self.name = name; self.url = url }
}

public enum ServiceCheck: Equatable, Sendable {
    case up(milliseconds: Int, version: String?)
    case down
}

public enum HomeServerSeverity: Equatable, Sendable { case good, elevated, critical }

extension HomeServerReading {
    /// One-minute load per core; a missing or negative core count counts as one.
    public var loadPerCore: Double { load1 / Double(max(cores, 1)) }
}

/// Pure rules for the home server tile. No I/O.
public enum HomeServerRules {
    public static let maxServices = 8
    public static let headerCost = 23.0
    public static let rowCost = 22.0
    public static let moreCost = 19.0

    private static func matches(_ s: String, first: (Character) -> Bool, rest: (Character) -> Bool) -> Bool {
        guard let f = s.first, first(f) else { return false }
        return s.allSatisfy(rest)
    }
    private static func ascii(_ c: Character) -> Bool { c.isASCII && (c.isLetter || c.isNumber) }

    /// `^[A-Za-z0-9.-]+$`, not starting with `-`.
    public static func isValidHost(_ s: String) -> Bool {
        matches(s, first: { $0 != "-" && (ascii($0) || $0 == ".") }, rest: { ascii($0) || $0 == "." || $0 == "-" })
    }

    /// `^[A-Za-z_][A-Za-z0-9_-]*$`.
    public static func isValidUser(_ s: String) -> Bool {
        matches(s, first: { ($0.isASCII && $0.isLetter) || $0 == "_" }, rest: { ascii($0) || $0 == "_" || $0 == "-" })
    }

    public static func services(fromSettingsText text: String, host: String) -> [HomeServerService] {
        var out: [HomeServerService] = []
        var seen = Set<String>()
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" || $0 == "\r\n" }) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), let bar = line.firstIndex(of: "|") else { continue }
            let name = line[..<bar].trimmingCharacters(in: .whitespaces)
            let urlText = line[line.index(after: bar)...].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !seen.contains(name),
                  let url = URL(string: urlText), let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let urlHost = url.host, urlHost.lowercased() == host.lowercased() else { continue }
            seen.insert(name)
            out.append(HomeServerService(name: name, url: url))
            if out.count == maxServices { break }
        }
        return out
    }

    /// Whether an HTTP redirect from `original` to `target` may be followed. Never:
    /// requests go only to the configured host, so the 3xx response is the result.
    public static func allowsRedirect(from original: URL, to target: URL) -> Bool { false }

    public static func check(statusCode: Int?, milliseconds: Int, body: Data) -> ServiceCheck {
        guard let code = statusCode, code < 500 else { return .down }
        var version: String?
        if let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
           let container = obj["MediaContainer"] as? [String: Any],
           let v = container["version"] as? String { version = v }
        return .up(milliseconds: milliseconds, version: version)
    }

    public static func orderedContainers(_ c: [HomeServerContainer]) -> [HomeServerContainer] {
        func rank(_ x: HomeServerContainer) -> Int {
            if x.state == .restarting || x.health == .unhealthy { return 0 }
            return x.state == .running ? 2 : 1
        }
        return c.enumerated().sorted { a, b in
            let (ra, rb) = (rank(a.element), rank(b.element))
            if ra != rb { return ra < rb }
            let order = a.element.name.caseInsensitiveCompare(b.element.name)
            if order != .orderedSame { return order == .orderedAscending }
            return a.offset < b.offset
        }.map(\.element)
    }

    private static func level(_ v: Double, _ elevated: Double, _ critical: Double) -> HomeServerSeverity {
        v >= critical ? .critical : v >= elevated ? .elevated : .good
    }
    public static func severity(loadPerCore: Double) -> HomeServerSeverity { level(loadPerCore, 1.0, 2.0) }
    public static func severity(memoryUsedFraction: Double) -> HomeServerSeverity { level(memoryUsedFraction, 0.85, 0.95) }
    public static func severity(diskUsedFraction: Double) -> HomeServerSeverity { level(diskUsedFraction, 0.85, 0.95) }
    public static func severity(temperatureC: Double) -> HomeServerSeverity { level(temperatureC, 75, 90) }

    /// The exact `ssh` argument list. Options given here override `~/.ssh/config`;
    /// the extra ones switch off everything in a config that could forward, run
    /// commands, share connections or write known_hosts. `user@host` and the script come last.
    public static func sshArguments(user: String, host: String, keyPath: String, script: String) -> [String] {
        var a = ["-i", keyPath]
        for o in ["BatchMode=yes", "ConnectTimeout=5", "StrictHostKeyChecking=yes", "IdentitiesOnly=yes",
                  "ForwardAgent=no", "ForwardX11=no", "ClearAllForwardings=yes", "PermitLocalCommand=no",
                  "RemoteCommand=none", "ControlMaster=no", "ControlPath=none", "UpdateHostKeys=no"] {
            a += ["-o", o]
        }
        return a + ["-T", "\(user)@\(host)", script]
    }

    public static func visibleRows(available: Double, serviceCount: Int, containerCount: Int) -> (services: Int, containers: Int) {
        guard available.isFinite else { return (0, 0) }
        let s = max(serviceCount, 0), c = max(containerCount, 0)
        let all = (s > 0 ? headerCost : 0) + (c > 0 ? headerCost : 0) + Double(s + c) * rowCost
        if all <= available { return (s, c) }

        func fit(_ room: Double) -> Int { max(Int((room - headerCost) / rowCost), 0) }
        func cost(_ rows: Int) -> Double { rows > 0 ? headerCost + Double(rows) * rowCost : 0 }
        let budget = available - moreCost
        guard s > 0 else {
            // Only containers: show what fits, forcing one row when a header and row fit at all.
            let rows = min(c, fit(budget))
            return (0, rows == 0 && available >= headerCost + rowCost ? 1 : 0)
        }
        // Services come first; the first service row is always shown.
        let svc = max(min(s, fit(budget)), 1)
        guard c > 0 else { return (svc, 0) }
        let cont = min(c, fit(budget - cost(svc)))
        if cont > 0 { return (svc, cont) }
        // No container row fits: give up service rows only if that buys one container row.
        var k = svc - 1
        while k >= 1 {
            if fit(budget - cost(k)) >= 1 { return (k, 1) }
            k -= 1
        }
        return (svc, 0)
    }
}
