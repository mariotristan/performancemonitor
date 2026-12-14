import Foundation

/// A VPN client app the dashboard knows how to look for. Found by its bundle
/// identifier, so nothing about the client is read beyond "is it installed" and
/// "is it running": no logs, no settings, no accounts.
public struct VPNClient: Equatable, Identifiable, Sendable {
    public let name: String
    public let bundleIdentifiers: [String]
    public var id: String { name }

    public init(name: String, bundleIdentifiers: [String]) {
        self.name = name
        self.bundleIdentifiers = bundleIdentifiers
    }
}

public enum VPNClients {
    /// Identifiers read from the installed apps' own Info.plist files.
    public static let known: [VPNClient] = [
        VPNClient(name: "GlobalProtect", bundleIdentifiers: ["com.paloaltonetworks.GlobalProtect.client"]),
        VPNClient(name: "Netskope", bundleIdentifiers: ["com.netskope.client.Netskope-Client"]),
    ]
}

public struct VPNClientRow: Equatable, Identifiable, Sendable {
    public let client: VPNClient
    public let isRunning: Bool
    public var id: String { client.id }
}

/// A VPN tunnel interface that is up with an address.
public struct VPNTunnel: Equatable, Identifiable, Sendable {
    public let name: String
    public let address: String
    public var id: String { name }

    public init(name: String, address: String) {
        self.name = name
        self.address = address
    }
}

public struct VPNStatus: Equatable, Sendable {
    /// Known clients that are installed or running, in catalog order.
    public let clients: [VPNClientRow]
    public let tunnels: [VPNTunnel]
    public var hasTunnel: Bool { !tunnels.isEmpty }
}

public enum VPNSummary {
    public static func make(installed: Set<String>, running: Set<String>, tunnels: [VPNTunnel],
                            catalog: [VPNClient] = VPNClients.known) -> VPNStatus {
        let rows: [VPNClientRow] = catalog.compactMap { client in
            let ids = Set(client.bundleIdentifiers)
            let isRunning = !ids.isDisjoint(with: running)
            guard isRunning || !ids.isDisjoint(with: installed) else { return nil }
            return VPNClientRow(client: client, isRunning: isRunning)
        }
        var seen = Set<String>()
        let unique = tunnels.filter { seen.insert($0.name).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return VPNStatus(clients: rows, tunnels: unique)
    }
}

/// Which network interfaces count as a VPN tunnel. The same rule the Network
/// panel uses (`utun`, `ppp` and `ipsec` interfaces), with a usable address.
public enum VPNTunnels {
    public static func isTunnelInterface(_ name: String) -> Bool {
        name.hasPrefix("utun") || name.hasPrefix("ppp") || name.hasPrefix("ipsec")
    }

    /// Not empty, not 0.0.0.0 and not a self-assigned 169.254.x.x address, which a
    /// system tunnel can carry without any VPN being connected.
    public static func isUsableAddress(_ address: String) -> Bool {
        !address.isEmpty && address != "0.0.0.0" && !address.hasPrefix("169.254.")
    }
}
