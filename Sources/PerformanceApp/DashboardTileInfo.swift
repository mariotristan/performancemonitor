import SwiftUI
import CoreTransferable
import UniformTypeIdentifiers
import PerformanceAppCore

/// How the dashboard-only tiles look in Settings. The tiles draw themselves;
/// this is only the name, icon and colour for the show/hide and reorder cards.
extension DashboardTile: Transferable {
    var title: String {
        switch self {
        case .speedTest: String(localized: "Speed Test")
        case .services:  String(localized: "Services")
        case .aiUsage:   String(localized: "AI Usage")
        case .ollama:    "Ollama"
        case .docker:    "Docker"
        case .cloud:     String(localized: "Cloud")
        case .vpn:       String(localized: "VPN")
        case .github:    "GitHub"
        case .homeServer: String(localized: "Home server")
        case .homeServer2: String(localized: "Home server 2")
        case .homeServer3: String(localized: "Home server 3")
        case .homeServer4: String(localized: "Home server 4")
        }
    }

    var icon: String {
        switch self {
        case .speedTest: "speedometer"
        case .services:  "cloud"
        case .aiUsage:   "sparkles"
        case .ollama:    "cpu"
        case .docker:    "shippingbox"
        case .cloud:     "cloud.fill"
        case .vpn:       "lock.shield"
        case .github:    "person.2.badge.key"
        case .homeServer, .homeServer2, .homeServer3, .homeServer4: "server.rack"
        }
    }

    var color: Color {
        switch self {
        case .speedTest: MetricTheme.networkDown
        case .services:  DS.Accent.bluetooth
        case .aiUsage:   DS.Accent.memory
        case .ollama:    DS.Accent.gpu
        case .docker:    DS.Accent.disk
        case .cloud:     DS.Accent.bluetooth
        case .vpn:       DS.Accent.networkUp
        case .github:    DS.Accent.cpu
        case .homeServer, .homeServer2, .homeServer3, .homeServer4: DS.Accent.disk
        }
    }

    /// JSON, not plain text: a panel card also accepts plain text, and a tile
    /// dropped on one of those must not be mistaken for a panel.
    public static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

// MARK: - Wording for what Core reports as states

extension OllamaUnload {
    var text: String {
        switch self {
        case .unloading:       String(localized: "unloading")
        case .staysLoaded:     String(localized: "stays loaded")
        case .underMinute:     String(localized: "unloads in under a minute")
        case .inMinutes(let n): String(format: String(localized: "unloads in %d min"), n)
        }
    }
}

extension ProviderStatus {
    /// One line for a tile or notification. Phrased without a plural ("Incidents: 3")
    /// so it reads correctly in every language.
    var summary: String {
        if let feedDescription { return feedDescription }
        switch incidents.count {
        case 0:  return String(localized: "All systems operational")
        case 1:  return incidents[0]
        default: return String(format: String(localized: "Incidents (%d): %@"),
                               incidents.count, incidents.joined(separator: ", "))
        }
    }
}
