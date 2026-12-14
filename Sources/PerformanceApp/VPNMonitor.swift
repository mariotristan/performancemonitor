import AppKit
import Foundation
import PerformanceAppCore

/// Which known VPN clients are installed and running, for the dashboard's VPN tile.
///
/// It reads only the list of running apps and whether each known app is
/// installed. No process is launched, nothing is read from the clients (no logs,
/// settings or accounts) and nothing is sent anywhere. It polls from the tile's
/// `.task`, so nothing runs while the dashboard is closed or the tile is hidden.
@MainActor
final class VPNMonitor: ObservableObject {
    @Published private(set) var installed: Set<String> = []
    @Published private(set) var running: Set<String> = []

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
    }
}
