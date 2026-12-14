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

    /// The VPN interfaces among the Mac's local interfaces.
    public static func tunnels(from interfaces: [LocalInterface]) -> [VPNTunnel] {
        interfaces.filter { $0.kind == .vpn }.map { VPNTunnel(name: $0.name, address: $0.address) }
    }
}
