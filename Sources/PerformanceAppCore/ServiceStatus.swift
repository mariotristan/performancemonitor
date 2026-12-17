import Foundation

/// How a cloud provider says it is doing, worst last so `max` picks the worst.
public enum ServiceHealth: Int, Comparable, Sendable {
    case operational, degraded, outage
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

/// One open incident with whatever the feed says about it.
public struct ProviderIncident: Equatable, Sendable {
    public let title: String
    public let detail: String?
    public let started: Date?
    public let link: URL?

    public init(title: String, detail: String? = nil, started: Date? = nil, link: URL? = nil) {
        self.title = title; self.started = started; self.link = link
        let trimmed = detail?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.detail = trimmed.flatMap { $0.isEmpty ? nil : String($0.prefix(400)) }
    }
}

/// What one provider's public status feed says right now.
public struct ProviderStatus: Equatable, Sendable {
    public let health: ServiceHealth
    /// What is affected, one entry per open incident. Empty when all is well.
    public let incidents: [String]
    /// The provider's own one-line summary, when its feed writes one (GitHub
    /// does). Everything else is worded by the app, so it can be localized.
    public let feedDescription: String?
    /// The same incidents with their description, start time and page, where
    /// the feed has them. Same order as `incidents`.
    public let incidentDetails: [ProviderIncident]

    public init(health: ServiceHealth, incidents: [String], feedDescription: String? = nil,
                incidentDetails: [ProviderIncident] = []) {
        self.health = health
        self.incidents = incidents
        self.feedDescription = feedDescription
        self.incidentDetails = incidentDetails
    }
}

/// Reads the four providers' status feeds. Each returns nil when the data is not
/// what that feed publishes, so a changed or error page is never shown as "all
/// clear".
public enum StatusFeedParser {

    /// Atlassian Statuspage: `api/v2/status.json`.
    public static func github(_ data: Data) -> ProviderStatus? {
        guard let root = json(data) as? [String: Any],
              let status = root["status"] as? [String: Any],
              let indicator = status["indicator"] as? String,
              let description = status["description"] as? String else { return nil }
        let health: ServiceHealth
        switch indicator {
        case "none": health = .operational
        case "minor": health = .degraded
        default: health = .outage
        }
        return ProviderStatus(health: health, incidents: health == .operational ? [] : [description],
                              feedDescription: description)
    }

    /// Google Cloud: `incidents.json`, every incident ever; the open ones have no
    /// `end`. An open `SERVICE_INFORMATION` notice counts too (amber, not ignored):
    /// that is a deliberate choice, since an advisory is worth seeing.
    public static func gcp(_ data: Data) -> ProviderStatus? {
        guard let list = json(data) as? [[String: Any]] else { return nil }
        // Closed incidents carry `end` as a timestamp string. Anything else
        // (absent, null, empty) is still open.
        let open = list.filter { (($0["end"] as? String) ?? "").isEmpty }
        let names = open.map { ($0["service_name"] as? String) ?? "Google Cloud" }
        let worst: ServiceHealth = open.contains { ($0["status_impact"] as? String) == "SERVICE_OUTAGE" }
            ? .outage : (open.isEmpty ? .operational : .degraded)
        let details = open.map { e in
            ProviderIncident(
                title: (e["service_name"] as? String) ?? "Google Cloud",
                detail: gcpDetail(e),
                started: (e["begin"] as? String).flatMap(parseDate),
                link: (e["uri"] as? String).flatMap { URL(string: "https://status.cloud.google.com/" + $0) })
        }
        return ProviderStatus(health: worst, incidents: names, incidentDetails: details)
    }

    /// AWS Health: `public/currentevents`. UTF-16, an array, empty when clear.
    /// Status "0" is resolved, "2" a performance issue, "3" a disruption. Resolved
    /// events are ignored on purpose, whether or not the feed keeps them.
    public static func aws(_ data: Data) -> ProviderStatus? {
        guard let text = decodeUTF16OrUTF8(data) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return ProviderStatus(health: .operational, incidents: []) }
        guard let list = json(Data(trimmed.utf8)) as? [[String: Any]] else { return nil }
        var names: [String] = []
        var details: [ProviderIncident] = []
        var worst = ServiceHealth.operational
        for event in list {
            let code = "\(event["status"] ?? "")"
            if code == "0" { continue }
            let service = (event["service_name"] as? String) ?? "AWS"
            let name = (event["region_name"] as? String).map { "\(service) (\($0))" } ?? service
            names.append(name)
            details.append(ProviderIncident(
                title: name,
                // `summary` is generic ("Region Availability"); the latest
                // event_log message says what is actually happening.
                detail: ((event["event_log"] as? [[String: Any]])?.last?["message"] as? String)
                    ?? event["summary"] as? String,
                started: Double("\(event["date"] ?? "")").map { Date(timeIntervalSince1970: $0) }))
            worst = max(worst, code == "3" ? .outage : .degraded)
        }
        return ProviderStatus(health: worst, incidents: names, incidentDetails: details)
    }

    /// Azure status: the RSS feed lists what is currently posted. Items that
    /// say RESOLVED are history, not news.
    public static func azure(_ data: Data) -> ProviderStatus? {
        let reader = RSSTitles()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse() else { return nil }
        let open = reader.itemTitles.filter { !$0.localizedCaseInsensitiveContains("resolved") }
        return ProviderStatus(health: open.isEmpty ? .operational : .degraded, incidents: open,
                              incidentDetails: open.map { ProviderIncident(title: $0) })
    }

    // MARK: helpers

    /// The description, led by the affected products: `service_name` is often just
    /// "Multiple Products", and the real names are only in `affected_products`.
    private static func gcpDetail(_ e: [String: Any]) -> String? {
        let text = (e["external_desc"] as? String)
            ?? ((e["most_recent_update"] as? [String: Any])?["text"] as? String)
        let products = ((e["affected_products"] as? [[String: Any]]) ?? []).compactMap { $0["title"] as? String }
        guard !products.isEmpty else { return text }
        let shown = products.prefix(6).joined(separator: ", ")
        let more = products.count > 6 ? " +\(products.count - 6)" : ""
        let lead = "Affects: " + shown + more
        return text.map { lead + "\n" + $0 } ?? lead
    }

    private static func parseDate(_ text: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: text)
    }

    private static func json(_ data: Data) -> Any? { try? JSONSerialization.jsonObject(with: data) }

    private static func decodeUTF16OrUTF8(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            return String(data: data, encoding: .utf16)
        }
        return String(data: data, encoding: .utf8)
    }

    private final class RSSTitles: NSObject, XMLParserDelegate {
        var itemTitles: [String] = []
        private var inItem = false
        private var inTitle = false
        private var current = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes: [String: String]) {
            if name == "item" { inItem = true }
            if inItem && name == "title" { inTitle = true; current = "" }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) { if inTitle { current += string } }
        func parser(_ parser: XMLParser, foundCDATA data: Data) {
            if inTitle { current += String(decoding: data, as: UTF8.self) }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "title" && inTitle {
                inTitle = false
                itemTitles.append(current.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            if name == "item" { inItem = false }
        }
    }
}
