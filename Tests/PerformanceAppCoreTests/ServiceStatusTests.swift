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

    // MARK: Wording

    @Test func onlyAFeedThatWritesItsOwnSummaryHasOne() {
        // The app words everything else itself, so it can be localized.
        #expect(ProviderStatus(health: .degraded, incidents: ["A", "B"]).feedDescription == nil)
        #expect(ProviderStatus(health: .degraded, incidents: ["A"], feedDescription: "Partial outage").feedDescription == "Partial outage")
    }
}
