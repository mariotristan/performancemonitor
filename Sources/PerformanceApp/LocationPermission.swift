import AppKit
import CoreLocation
import PerformanceAppCore

/// Asks macOS for the one thing it gates behind Location Services: the name of
/// the Wi-Fi network. This app never asks for, reads or stores a location; it
/// does not start location updates. The permission prompt appears only when the
/// user clicks "Show Wi-Fi name" in the Network tile.
@MainActor
final class LocationPermission: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var authorization: LocationAuthorization = .notDetermined
    private var manager: CLLocationManager?

    /// Reads the current status; creating the manager shows no prompt.
    func refresh() {
        let m = manager ?? { let m = CLLocationManager(); m.delegate = self; manager = m; return m }()
        let next = Self.map(m.authorizationStatus)
        if next != authorization { authorization = next }
    }

    /// Shows the system prompt (only if the user has never been asked).
    func request() {
        refresh()
        // A menu bar app is not frontmost, and macOS only shows the prompt for an active app.
        NSApp.activate(ignoringOtherApps: true)
        manager?.requestWhenInUseAuthorization()
    }

    func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            let next = Self.map(status)
            if next != self.authorization { self.authorization = next }
        }
    }

    private static func map(_ status: CLAuthorizationStatus) -> LocationAuthorization {
        switch status {
        case .notDetermined: return .notDetermined
        case .authorizedAlways, .authorized: return .authorized
        default: return .denied   // denied, restricted
        }
    }
}
