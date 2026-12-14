import Foundation

/// Where the app stands with Location Services. macOS only gives an app the
/// Wi-Fi network name once the user has allowed location access for it; the app
/// never reads or stores a location.
public enum LocationAuthorization: Equatable, Sendable {
    case notDetermined, denied, authorized
}

/// What the Network tile should do about the Wi-Fi name.
public enum WiFiNameState: Equatable, Sendable {
    /// macOS gave a name: show it.
    case name(String)
    /// Not on Wi-Fi: nothing to show.
    case notOnWiFi
    /// No name and the user has not been asked yet: offer a button that asks.
    case canRequest
    /// No name because the user said no: point them to System Settings.
    case blocked
    /// Allowed, but macOS has no name to give (a hidden network, or not yet): say nothing.
    case unknown
}

public enum WiFiName {
    public static func state(onWiFi: Bool, ssid: String?, authorization: LocationAuthorization) -> WiFiNameState {
        guard onWiFi else { return .notOnWiFi }
        if let name = ssid?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty { return .name(name) }
        switch authorization {
        case .notDetermined: return .canRequest
        case .denied:        return .blocked
        case .authorized:    return .unknown
        }
    }
}
