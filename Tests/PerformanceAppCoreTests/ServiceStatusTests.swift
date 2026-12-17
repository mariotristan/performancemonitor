import Testing
import Foundation
@testable import PerformanceAppCore

@Suite("ServiceStatus")
struct ServiceStatusTests {

    private func d(_ s: String) -> Data { Data(s.utf8) }

    // MARK: GitHub

    @Test func githubAllClearIsOperational() throws {
        let s = try #require(StatusFeedParser.github(d(#"{"status":{"indicator":"none","description":"All Systems Operational"}}"#)))
        #expect(s.health == .operational)
        #expect(s.feedDescription == "All Systems Operational")
    }

    @Test func githubIndicatorsMapToHealth() throws {
        func health(_ i: String) -> ServiceHealth? {
            StatusFeedParser.github(d(#"{"status":{"indicator":"\#(i)","description":"x"}}"#))?.health
        }
        #expect(health("minor") == .degraded)
        #expect(health("major") == .outage)
        #expect(health("critical") == .outage)
    }

    @Test func githubGarbageIsNotAStatus() {
        #expect(StatusFeedParser.github(d("<html>")) == nil)
        #expect(StatusFeedParser.github(d(#"{"status":{}}"#)) == nil)
    }

    // MARK: GCP

    private let gcp = """
    [ {"service_name":"Compute Engine","end":"2026-10-20T12:08:00+00:00","status_impact":"SERVICE_OUTAGE"},
      {"service_name":"Cloud Run","status_impact":"SERVICE_DISRUPTION"},
      {"service_name":"BigQuery","status_impact":"SERVICE_INFORMATION"} ]
    """

    @Test func gcpCountsOnlyIncidentsWithoutAnEnd() throws {
        let s = try #require(StatusFeedParser.gcp(d(gcp)))
        #expect(s.incidents == ["Cloud Run", "BigQuery"])
        #expect(s.health == .degraded)
    }

    @Test func gcpKeepsDescriptionStartAndLink() throws {
        let json = #"[{"service_name":"GKE","status_impact":"SERVICE_DISRUPTION","begin":"2026-12-16T10:00:00+00:00","external_desc":"  Nodes fail to start  ","uri":"incidents/abc"}]"#
        let i = try #require(StatusFeedParser.gcp(d(json))?.incidentDetails.first)
        #expect(i.title == "GKE")
        #expect(i.detail == "Nodes fail to start")
        #expect(i.started != nil)
        #expect(i.link?.absoluteString == "https://status.cloud.google.com/incidents/abc")
    }

    @Test func gcpMultipleProductsListsTheAffectedProducts() throws {
        let json = #"[{"service_name":"Multiple Products","status_impact":"SERVICE_DISRUPTION","external_desc":"Elevated errors","affected_products":[{"title":"BigQuery"},{"title":"Apigee"},{"title":"A3"},{"title":"A4"},{"title":"A5"},{"title":"A6"},{"title":"A7"}]}]"#
        let i = try #require(StatusFeedParser.gcp(d(json))?.incidentDetails.first)
        #expect(i.title == "Multiple Products")
        #expect(i.detail == "Affects: BigQuery, Apigee, A3, A4, A5, A6 +1\nElevated errors")
    }

    @Test func gcpAnOpenInformationalNoticeIsNotIgnored() throws {
        let s = try #require(StatusFeedParser.gcp(d(#"[{"service_name":"BigQuery","status_impact":"SERVICE_INFORMATION"}]"#)))
        #expect(s.health == .degraded)
        #expect(s.incidents == ["BigQuery"])
    }

    @Test func gcpAnOpenOutageMakesItAnOutage() throws {
        let s = try #require(StatusFeedParser.gcp(d(#"[{"service_name":"GKE","status_impact":"SERVICE_OUTAGE"}]"#)))
        #expect(s.health == .outage)
    }

    @Test func gcpWithNothingOpenIsOperational() throws {
        let s = try #require(StatusFeedParser.gcp(d(#"[{"service_name":"x","end":"2026-01-01T00:00:00+00:00"}]"#)))
        #expect(s.health == .operational)
        #expect(s.incidents.isEmpty)
    }

    // MARK: AWS

    private let aws = """
    [ {"service_name":"Multiple services","region_name":"UAE","status":"3"},
      {"service_name":"EC2","region_name":"Ohio","status":"2"},
      {"service_name":"S3","region_name":"Oregon","status":"0"} ]
    """

    @Test func awsResolvedStatusZeroIsIgnoredEvenWhenItIsTheOnlyEvent() throws {
        let s = try #require(StatusFeedParser.aws(d(#"[{"service_name":"S3","region_name":"Oregon","status":"0","date":"1700000000"}]"#)))
        #expect(s.health == .operational)
        #expect(s.incidents.isEmpty)
        #expect(s.incidentDetails.isEmpty)
    }

    @Test func awsReadsStatusCodesAndSkipsResolved() throws {
        let s = try #require(StatusFeedParser.aws(d(aws)))
        #expect(s.health == .outage)
        #expect(s.incidents == ["Multiple services (UAE)", "EC2 (Ohio)"])
    }

    @Test func awsFeedIsUTF16WithAByteOrderMark() throws {
        var data = Data([0xFF, 0xFE])
        data.append(try #require(#"[{"service_name":"EC2","region_name":"Ohio","status":"2"}]"#.data(using: .utf16LittleEndian)))
        let s = try #require(StatusFeedParser.aws(data))
        #expect(s.health == .degraded)
    }

    @Test func awsEmptyFeedIsOperational() throws {
        // AWS serves an empty array (sometimes a bare BOM) when nothing is open.
        #expect(StatusFeedParser.aws(d("[]"))?.health == .operational)
        #expect(StatusFeedParser.aws(Data([0xFF, 0xFE]))?.health == .operational)
    }

    // MARK: Azure

    private let azure = """
    <?xml version="1.0"?><rss version="2.0"><channel><title>Azure Status</title>
    <item><title>Virtual Machines - West Europe</title></item>
    <item><title>RESOLVED: Storage - East US</title></item></channel></rss>
    """

    @Test func azureListsPostedItemsAndSkipsResolvedOnes() throws {
        let s = try #require(StatusFeedParser.azure(d(azure)))
        #expect(s.incidents == ["Virtual Machines - West Europe"])
        #expect(s.health == .degraded)
    }

    @Test func azureWithNoItemsIsOperational() throws {
        let s = try #require(StatusFeedParser.azure(d("<rss><channel><title>Azure Status</title></channel></rss>")))
        #expect(s.health == .operational)
    }

    @Test func azureNonXMLIsNotAStatus() {
        #expect(StatusFeedParser.azure(d("nope")) == nil)
    }

    // MARK: Real captures (2026-12-16), trimmed and shortened
    // Verified against the live feeds for issue #12.

    /// githubstatus.com/api/v2/status.json, verbatim.
    private let realGitHub = #"{"page":{"id":"kctbh9vrtdwd","name":"GitHub","url":"https://www.githubstatus.com","time_zone":"Etc/UTC","updated_at":"2026-12-17T02:07:47.147Z"},"status":{"indicator":"none","description":"All Systems Operational"}}"#

    @Test func githubRealCaptureReads() throws {
        let s = try #require(StatusFeedParser.github(d(realGitHub)))
        #expect(s.health == .operational)
        #expect(s.incidents.isEmpty)
    }

    /// health.aws.amazon.com/public/currentevents: UTF-16 with a BOM, status is
    /// a string, `date` is an epoch string, event_log statuses are integers and
    /// the useful text is the last event_log message (summary is generic).
    private let realAWS = """
    [{"date":"1772369485","arn":"arn:aws:health:me-central-1::event/MULTIPLE_SERVICES/X","region_name":"UAE","status":"3",
      "service":"multipleservices-me-central-1","service_name":"Multiple services","summary":"Region Availability",
      "event_log":[{"summary":"Increased Error Rates","message":"We are investigating issues in the ME-CENTRAL-1 Region.","status":1,"timestamp":1772369485},
                   {"summary":"Increased Error Rates","message":"We are unable to restore access to the affected resources.","status":3,"timestamp":1789468030}],
      "impacted_services":{"s3rtc-me-central-1":{"service_name":"Amazon S3 Replication Time Control","current":"3","max":"3"}},
      "impacted_service_status_changes":[]},
     {"date":"1772430987","arn":"arn:aws:health:me-south-1::event/MULTIPLE_SERVICES/Y","region_name":"Bahrain","status":"3",
      "service":"multipleservices-me-south-1","service_name":"Multiple services","summary":"Region Availability",
      "event_log":[{"summary":"Increased Error Rates","message":"The damage spanned multiple Availability Zones.","status":3,"timestamp":1789467748}]}]
    """

    private func utf16WithBOM(_ text: String) -> Data {
        var data = Data([0xFF, 0xFE])
        data.append(text.data(using: .utf16LittleEndian)!)
        return data
    }

    @Test func awsRealCaptureIsAnOutageWithRegionNames() throws {
        let s = try #require(StatusFeedParser.aws(utf16WithBOM(realAWS)))
        #expect(s.health == .outage)
        #expect(s.incidents == ["Multiple services (UAE)", "Multiple services (Bahrain)"])
        #expect(s.incidentDetails.first?.started == Date(timeIntervalSince1970: 1772369485))
    }

    @Test func awsDetailIsTheLatestUpdateNotTheGenericSummary() throws {
        let s = try #require(StatusFeedParser.aws(utf16WithBOM(realAWS)))
        #expect(s.incidentDetails.first?.detail == "We are unable to restore access to the affected resources.")
        #expect(s.incidentDetails.last?.detail == "The damage spanned multiple Availability Zones.")
    }

    @Test func awsAnHTMLErrorPageServedAs200IsNotAStatus() {
        #expect(StatusFeedParser.aws(d("<!DOCTYPE html><html><body>Service Unavailable</body></html>")) == nil)
        #expect(StatusFeedParser.aws(utf16WithBOM("<html>oops</html>")) == nil)
    }

    /// status.cloud.google.com/incidents.json: only closed incidents were
    /// available, each with `end` as a string. Open ones are assumed to omit it,
    /// and a null or empty `end` must not hide an open incident either.
    private let realGCPClosed = """
    [{"id":"abc","number":"1","begin":"2026-10-20T06:00:00+00:00","created":"2026-10-20T08:35:37+00:00",
      "end":"2026-10-20T12:08:00+00:00","modified":"2026-11-05T06:17:42+00:00",
      "external_desc":"Multiple services were experiencing issues in the europe-west2 region.",
      "updates":[],"most_recent_update":{"status":"AVAILABLE","text":"# Incident Report"},
      "status_impact":"SERVICE_DISRUPTION","severity":"medium","service_key":"multiple-products",
      "service_name":"Multiple Products","affected_products":[{"title":"AlloyDB","id":"x"}],
      "uri":"incidents/abc","currently_affected_locations":[],"previously_affected_locations":[]}]
    """

    @Test func gcpRealClosedIncidentIsOperational() throws {
        let s = try #require(StatusFeedParser.gcp(d(realGCPClosed)))
        #expect(s.health == .operational)
        #expect(s.incidentDetails.isEmpty)
    }

    @Test func gcpANullOrEmptyEndStillCountsAsOpen() throws {
        let null = try #require(StatusFeedParser.gcp(d(#"[{"service_name":"GKE","end":null,"status_impact":"SERVICE_OUTAGE"}]"#)))
        #expect(null.health == .outage)
        let empty = try #require(StatusFeedParser.gcp(d(#"[{"service_name":"GKE","end":"","status_impact":"SERVICE_DISRUPTION"}]"#)))
        #expect(empty.incidents == ["GKE"])
    }

    /// azure.status.microsoft/en-us/status/feed/ while nothing is posted: a
    /// channel with namespaces and no items. No feed with an item could be
    /// captured, so the item format is still unverified.
    private let realAzureEmpty = """
    <?xml version="1.0" encoding="utf-8"?>
    <rss xmlns:a10="http://www.w3.org/2005/Atom"
      version="2.0">
      <channel xmlns:slash="http://purl.org/rss/1.0/modules/slash/" xmlns:content="http://purl.org/rss/1.0/modules/content/" xmlns:wfw="http://wellformedweb.org/CommentAPI/" xmlns:dc="http://purl.org/dc/elements/1.1/">
        <title>Azure Status</title>
        <link>https://azure.status.microsoft/en-us/status/</link>
        <description>Azure Status</description>
        <language>en-us</language>
        <lastBuildDate>Thu, 17 Dec 2026 03:26:00 Z</lastBuildDate>
      </channel>
    </rss>
    """

    @Test func azureRealEmptyFeedIsOperational() throws {
        let s = try #require(StatusFeedParser.azure(d(realAzureEmpty)))
        #expect(s.health == .operational)
        #expect(s.incidents.isEmpty)
    }

    @Test func azureTitlesInsideCDATAParse() throws {
        let xml = "<rss><channel><title>Azure Status</title><item><title><![CDATA[Virtual Machines - West Europe]]></title></item></channel></rss>"
        #expect(StatusFeedParser.azure(d(xml))?.incidents == ["Virtual Machines - West Europe"])
    }

    // MARK: Wording

    @Test func onlyAFeedThatWritesItsOwnSummaryHasOne() {
        // The app words everything else itself, so it can be localized.
        #expect(ProviderStatus(health: .degraded, incidents: ["A", "B"]).feedDescription == nil)
        #expect(ProviderStatus(health: .degraded, incidents: ["A"], feedDescription: "Partial outage").feedDescription == "Partial outage")
    }
}
