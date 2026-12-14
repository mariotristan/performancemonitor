import AppKit
import Foundation
import PerformanceAppCore

/// Which known VPN clients are installed and running, for the dashboard's VPN tile.
///
/// It reads only the list of running apps, whether each known app is installed,
/// and this Mac's own network interface list (to see whether a tunnel is up). No
/// process is launched, nothing is read from the clients (no logs, settings or
/// accounts) and nothing is sent anywhere. It polls from the tile's
/// `.task`, so nothing runs while the dashboard is closed or the tile is hidden.
@MainActor
final class VPNMonitor: ObservableObject {
    @Published private(set) var installed: Set<String> = []
    @Published private(set) var running: Set<String> = []
    @Published private(set) var tunnels: [VPNTunnel] = []

    private static let interval: Duration = .seconds(5)

    func poll() async {
        while !Task.isCancelled {
            refresh()
            try? await Task.sleep(for: Self.interval)
        }
    }

    func refresh() {
        let known = Set(VPNClients.known.flatMap(\.bundleIdentifiers))
        let nowInstalled = known.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
        let nowRunning = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)).intersection(known)
        if nowInstalled != installed { installed = nowInstalled }
        if nowRunning != running { running = nowRunning }
        let nowTunnels = Self.readTunnels()
        if nowTunnels != tunnels { tunnels = nowTunnels }
    }

    /// The tunnel interfaces that are up with an IPv4 address, read from the
    /// system's interface list. Independent of the engine's own sampling, which
    /// only lists non-VPN interfaces and only while a detail window is open.
    private static func readTunnels() -> [VPNTunnel] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        var found: [VPNTunnel] = []
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let ifa = current.pointee
            cursor = ifa.ifa_next
            let name = String(cString: ifa.ifa_name)
            guard VPNTunnels.isTunnelInterface(name),
                  (ifa.ifa_flags & UInt32(IFF_UP)) != 0,
                  let sa = ifa.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }
            var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { continue }
            let ip = String(cString: buffer)
            if VPNTunnels.isUsableAddress(ip) { found.append(VPNTunnel(name: name, address: ip)) }
        }
        return found
    }
}
