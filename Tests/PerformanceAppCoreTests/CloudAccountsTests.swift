import Testing
import Foundation
@testable import PerformanceAppCore

@Suite("Cloud accounts")
struct CloudAccountsTests {
    private let config = "# top comment\r\n[default]\r\nregion = us-east-1\r\n\r\n; another\r\n[profile  dev ]\r\nregion=eu-west-1\r\nsso_session = corp\r\n\r\n[sso-session corp]\r\nsso_start_url = https://corp.awsapps.com/start\r\nsso_region = us-east-1\r\n"

    @Test func awsParsesProfilesAndDefault() throws {
        let p = AWSConfigParser.profiles(config)
        #expect(p.map(\.name) == ["default", "dev"])
        #expect(p[0].region == "us-east-1")
        let dev = p[1]
        #expect(dev.region == "eu-west-1")
        #expect(dev.ssoSession == "corp")
        #expect(dev.ssoStartURL == "https://corp.awsapps.com/start")
    }

    @Test func awsSkipsNonProfileSections() {
        let text = "[sso-session x]\nsso_start_url = u\n[services y]\nfoo = bar\n[profile a]\nlogin_session = arn:aws:iam::1:user/a\n[weird]\nk=v\n"
        let p = AWSConfigParser.profiles(text)
        #expect(p.map(\.name) == ["a"])
        #expect(p[0].loginSession == "arn:aws:iam::1:user/a")
    }

    @Test func awsLoginCacheNameIsSha256OfTheSession() {
        #expect(AWSSessionCache.loginFileName(loginSession: "abc")
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad.json")
    }

    @Test func awsSSOCacheNameIsSha1OfTheSessionName() {
        #expect(AWSSessionCache.ssoFileName(sessionName: "abc", startURL: "ignored")
                == "a9993e364706816aba3e25717850c26c9cd0d89d.json")
        #expect(AWSSessionCache.ssoFileName(sessionName: nil, startURL: "abc")
                == "a9993e364706816aba3e25717850c26c9cd0d89d.json")
        #expect(AWSSessionCache.ssoFileName(sessionName: nil, startURL: nil) == nil)
    }

    @Test func awsExpiryParsesUTCAndZSuffixes() {
        let expected = Date(timeIntervalSince1970: 1796446322)
        let utc = Data(#"{"expiresAt":"2026-12-05T04:52:02UTC"}"#.utf8)
        let z = Data(#"{"accessToken":{"expiresAt":"2026-12-05T04:52:02Z"}}"#.utf8)
        #expect(AWSSessionCache.expiry(ssoCache: utc) == expected)
        #expect(AWSSessionCache.expiry(loginCache: z) == expected)
    }

    @Test func awsExpiryIsNilForGarbage() {
        #expect(AWSSessionCache.expiry(ssoCache: Data("nope".utf8)) == nil)
        #expect(AWSSessionCache.expiry(loginCache: Data("[]".utf8)) == nil)
        #expect(AWSSessionCache.expiry(ssoCache: Data(#"{"expiresAt":"tomorrow"}"#.utf8)) == nil)
    }

    @Test func azureReadsSubscriptionsWithBOM() throws {
        let json = #"{"installationId":"x","subscriptions":[{"id":"s1","name":"Prod","state":"Enabled","user":{"name":"a@b.com","type":"user"},"isDefault":true,"tenantId":"t","tenantDisplayName":"Contoso","environmentName":"AzureCloud"},{"id":"s2","name":"Dev","user":{"name":"a@b.com","type":"user"},"isDefault":false}]}"#
        let data = Data([0xEF, 0xBB, 0xBF]) + Data(json.utf8)
        let subs = try #require(AzureProfileParser.subscriptions(data))
        #expect(subs.count == 2)
        #expect(subs[0].name == "Prod")
        #expect(subs[0].detail == "Contoso")
        #expect(subs[0].isDefault)
        #expect(subs[0].provider == .azure)
        #expect(subs[0].session == .unknown)
        #expect(subs[1].detail == "a@b.com")
        #expect(!subs[1].isDefault)
    }

    @Test func azureIsNilForBadJSON() {
        #expect(AzureProfileParser.subscriptions(Data("nope".utf8)) == nil)
        #expect(AzureProfileParser.subscriptions(Data(#"{"other":1}"#.utf8)) == nil)
        #expect(AzureProfileParser.subscriptions(Data()) == nil)
    }

    @Test func azureSignedInNeedsARefreshToken() {
        let with = #"{"AccessToken":{},"RefreshToken":{"k":{"secret":"FAKE-NOT-REAL"}}}"#
        let without = #"{"AccessToken":{"k":{"secret":"FAKE-NOT-REAL"}},"RefreshToken":{}}"#
        #expect(AzureProfileParser.isSignedIn(tokenCache: Data(with.utf8)))
        #expect(!AzureProfileParser.isSignedIn(tokenCache: Data(without.utf8)))
        #expect(!AzureProfileParser.isSignedIn(tokenCache: Data(#"{"Account":{}}"#.utf8)))
        #expect(!AzureProfileParser.isSignedIn(tokenCache: Data("nope".utf8)))
    }

    @Test func gcloudReadsCoreAndCompute() {
        let ini = "[core]\naccount = me@x.com\nproject = my-proj\n\n[compute]\nregion = europe-west1\nzone = europe-west1-b\n"
        let c = GCloudParser.configuration(name: "default", ini: ini)
        #expect(c.account == "me@x.com")
        #expect(c.project == "my-proj")
        #expect(c.region == "europe-west1")
        let empty = GCloudParser.configuration(name: "x", ini: "garbage")
        #expect(empty.account == nil && empty.project == nil && empty.region == nil)
    }

    @Test func gcloudTokenExpiryAcceptsMicroseconds() {
        let expected = Date(timeIntervalSince1970: 1796446322)
        let plain = GCloudParser.tokenExpiry("2026-12-05 04:52:02")
        #expect(plain == expected)
        let micro = GCloudParser.tokenExpiry("2026-12-05 04:52:02.123456")
        #expect(micro != nil)
        #expect(abs(micro!.timeIntervalSince(expected) - 0.123456) < 0.001)
    }

    @Test func gcloudTokenExpiryNilForEmpty() {
        #expect(GCloudParser.tokenExpiry("") == nil)
        #expect(GCloudParser.tokenExpiry("soon") == nil)
    }

    // MARK: Snapshot

    private final class FakeFiles: CloudFileSource, @unchecked Sendable {
        var files: [String: Data]
        var tokens: [String: String]
        private(set) var requested: [String] = []
        init(_ files: [String: String] = [:], tokens: [String: String] = [:]) {
            self.files = files.mapValues { Data($0.utf8) }; self.tokens = tokens
        }
        func data(at homeRelativePath: String) -> Data? { requested.append(homeRelativePath); return files[homeRelativePath] }
        func fileNames(inHomeRelativeDirectory path: String) -> [String] {
            requested.append(path)
            let prefix = path.hasSuffix("/") ? path : path + "/"
            return files.keys.filter { $0.hasPrefix(prefix) && !$0.dropFirst(prefix.count).contains("/") }
                .map { String($0.dropFirst(prefix.count)) }
        }
        func gcloudTokenExpiries() -> [String: String] { tokens }
    }

    private let now = Date(timeIntervalSince1970: 1796446322 - 4 * 86400) // 2026-12-01
    private let loginName = AWSSessionCache.loginFileName(loginSession: "arn:aws:iam::1:user/a")
    private let ssoName = AWSSessionCache.ssoFileName(sessionName: "corp", startURL: nil)!

    private var awsConfig: String {
        "[default]\nregion = us-east-1\n[profile a]\nlogin_session = arn:aws:iam::1:user/a\n[profile s]\nsso_session = corp\n[sso-session corp]\nsso_start_url = https://c/start\n[profile keys]\nregion = eu-west-1\n"
    }

    private func awsSession(_ snap: CloudSnapshot, _ name: String) -> CloudSession? {
        snap.profiles[.aws]?.first { $0.name == name }?.session
    }

    @Test func nothingConfiguredMeansEmptyProviders() {
        let snap = CloudAccounts.snapshot(files: FakeFiles(), now: now)
        for p in CloudProvider.allCases {
            #expect(snap.profiles[p] ?? [] == [])
            #expect(!snap.isConfigured(p))
        }
    }

    @Test func awsLoginProfileActiveUntilItsExpiry() {
        let f = FakeFiles([".aws/config": awsConfig,
                           ".aws/login/cache/\(loginName)": #"{"accessToken":{"expiresAt":"2026-12-05T04:52:02Z"}}"#])
        let snap = CloudAccounts.snapshot(files: f, now: now)
        #expect(awsSession(snap, "a") == .active(until: Date(timeIntervalSince1970: 1796446322)))
        #expect(snap.isConfigured(.aws))
    }

    @Test func awsExpiredCacheIsExpired() {
        let f = FakeFiles([".aws/config": awsConfig,
                           ".aws/sso/cache/\(ssoName)": #"{"expiresAt":"2026-11-01T00:00:00Z"}"#])
        let snap = CloudAccounts.snapshot(files: f, now: now)
        #expect(awsSession(snap, "s") == .expired(at: Date(timeIntervalSince1970: 1793491200)))
    }

    @Test func awsMissingCacheIsUnknownNotExpired() {
        let f = FakeFiles([".aws/config": awsConfig])
        let snap = CloudAccounts.snapshot(files: f, now: now)
        #expect(awsSession(snap, "a") == .unknown)
        #expect(awsSession(snap, "s") == .unknown)
    }

    @Test func awsProfileWithoutSessionKeysHasNoExpiry() {
        let snap = CloudAccounts.snapshot(files: FakeFiles([".aws/config": awsConfig]), now: now)
        #expect(awsSession(snap, "keys") == .noExpiry)
        #expect(snap.profiles[.aws]?.first { $0.name == "keys" }?.detail == "eu-west-1")
    }

    @Test func azureSignedInWhenRefreshTokenPresent() {
        let profile = #"{"subscriptions":[{"id":"s1","name":"Prod","isDefault":true,"tenantDisplayName":"Contoso"}]}"#
        let signedIn = FakeFiles([".azure/azureProfile.json": profile,
                                  ".azure/msal_token_cache.json": #"{"RefreshToken":{"k":{"secret":"x"}}}"#])
        #expect(CloudAccounts.snapshot(files: signedIn, now: now).profiles[.azure]?.first?.session == .active(until: nil))
        let noCache = FakeFiles([".azure/azureProfile.json": profile])
        #expect(CloudAccounts.snapshot(files: noCache, now: now).profiles[.azure]?.first?.session == .unknown)
    }

    @Test func gcloudActiveConfigIsDefaultAndFirst() {
        let f = FakeFiles([".config/gcloud/active_config": "work\n",
                           ".config/gcloud/configurations/config_alpha": "[core]\naccount = a@x.com\n",
                           ".config/gcloud/configurations/config_work": "[core]\naccount = w@x.com\nproject = proj-1\n"],
                          tokens: ["w@x.com": "2026-12-02 00:00:00"])
        let list = CloudAccounts.snapshot(files: f, now: now).profiles[.gcp] ?? []
        #expect(list.map(\.name) == ["work", "alpha"])
        #expect(list[0].isDefault && !list[1].isDefault)
        #expect(list[0].detail == "proj-1")
        #expect(list[1].detail == "a@x.com")
        #expect(list[0].session == .active(until: Date(timeIntervalSince1970: 1796446322 - 3 * 86400 - 17522)))
        #expect(list[1].session == .unknown)
    }

    @Test func gcloudStaleTokenIsExpired() {
        let f = FakeFiles([".config/gcloud/configurations/config_default": "[core]\naccount = a@x.com\n"],
                          tokens: ["a@x.com": "2026-11-01 00:00:00"])
        let s = CloudAccounts.snapshot(files: f, now: now).profiles[.gcp]?.first?.session
        #expect(s == .expired(at: Date(timeIntervalSince1970: 1793491200)))
    }

    @Test func malformedFilesDegradeToUnknown() {
        let f = FakeFiles([".aws/config": "\u{0}\u{1}garbage[[[",
                           ".aws/login/cache/\(loginName)": "not json",
                           ".azure/azureProfile.json": "{{{",
                           ".azure/msal_token_cache.json": "nope",
                           ".config/gcloud/configurations/config_x": "%%%"],
                          tokens: ["": "bad"])
        let snap = CloudAccounts.snapshot(files: f, now: now)
        #expect(snap.profiles[.aws] ?? [] == [])
        #expect(snap.profiles[.azure] ?? [] == [])
        #expect(snap.profiles[.gcp]?.first?.session == .unknown)
        let g = FakeFiles([".aws/config": awsConfig, ".aws/login/cache/\(loginName)": "not json"])
        #expect(awsSession(CloudAccounts.snapshot(files: g, now: now), "a") == .unknown)
    }

    @Test func noSecretsInTheSnapshot() {
        let secret = "SENTINEL-SECRET-123"
        let f = FakeFiles([
            ".aws/config": awsConfig + "aws_secret_access_key = \(secret)\n",
            ".aws/login/cache/\(loginName)": #"{"accessToken":{"accessToken":"\#(secret)","secretAccessKey":"\#(secret)","expiresAt":"2026-12-05T04:52:02Z"}}"#,
            ".aws/sso/cache/\(ssoName)": #"{"accessToken":"\#(secret)","expiresAt":"2026-12-05T04:52:02Z"}"#,
            ".azure/azureProfile.json": #"{"subscriptions":[{"id":"s1","name":"Prod","isDefault":true}]}"#,
            ".azure/msal_token_cache.json": #"{"RefreshToken":{"k":{"secret":"\#(secret)"}}}"#,
            ".config/gcloud/configurations/config_d": "[core]\naccount = a@x.com\naccess_token = \(secret)\n"],
            tokens: ["a@x.com": "2026-12-02 00:00:00"])
        let snap = CloudAccounts.snapshot(files: f, now: now)
        #expect(!String(describing: snap).contains(secret))
        #expect(snap.profiles[.aws]?.isEmpty == false)
    }

    @Test func neverOpensAwsCredentials() {
        let f = FakeFiles([".aws/config": awsConfig, ".aws/credentials": "[default]\naws_secret_access_key = x\n"])
        _ = CloudAccounts.snapshot(files: f, now: now)
        #expect(!f.requested.contains { $0.contains(".aws/credentials") })
    }

    @Test func manyProfilesAreSortedDefaultFirst() {
        let cfg = "[profile zed]\nregion=a\n[profile beta]\nregion=a\n[default]\nregion=a\n[profile alpha]\nregion=a\n"
        let snap = CloudAccounts.snapshot(files: FakeFiles([".aws/config": cfg]), now: now)
        #expect(snap.profiles[.aws]?.map(\.name) == ["default", "alpha", "beta", "zed"])
    }

    @Test func timeLeftFormatsUnderAMinuteMinutesHoursAndDays() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func left(_ seconds: TimeInterval) -> (hours: Int, minutes: Int) {
            CloudAccounts.timeLeft(until: now.addingTimeInterval(seconds), now: now)
        }
        #expect(left(30) == (0, 0))
        #expect(left(-50) == (0, 0))
        #expect(left(45 * 60 + 20) == (0, 45))
        #expect(left(3 * 3600 + 12 * 60) == (3, 12))
        #expect(left(50 * 3600 + 5 * 60) == (50, 5))
    }

    @Test func fewProfilesAllFit() {
        #expect(CloudAccounts.visibleRows(available: 400, profileCounts: [2, 1], noteLines: 2) == [2, 1])
    }

    @Test func cutOffListLeavesRoomForTheMoreLine() {
        let counts = [30, 5]
        for available in stride(from: 40.0, through: 900.0, by: 7.0) {
            let rows = CloudAccounts.visibleRows(available: available, profileCounts: counts, noteLines: 2)
            guard rows.contains(where: { $0 > 0 }), zip(rows, counts).contains(where: { $0 < $1 }) else { continue }
            let used = zip(rows, counts).reduce(0.0) { acc, pair in
                pair.0 > 0 ? acc + CloudAccounts.headerCost + Double(pair.0) * CloudAccounts.rowCost : acc }
            let note = 2 * CloudAccounts.noteLineCost + 6
            // Either the forced single row, or everything plus the more line fits.
            let forced = rows.reduce(0, +) == 1
            #expect(forced || used + CloudAccounts.moreCost + note <= available)
        }
    }

    @Test func aHeaderIsNeverOrphaned() {
        for available in stride(from: 0.0, through: 600.0, by: 5.0) {
            let rows = CloudAccounts.visibleRows(available: available, profileCounts: [4, 4, 4], noteLines: 1)
            #expect(rows.count == 3)
            // 0 rows means no header, so any shown header has at least one row by construction.
            #expect(rows.reduce(0, +) >= 1)
        }
    }

    @Test func zeroHeightStillShowsOneRow() {
        #expect(CloudAccounts.visibleRows(available: 0, profileCounts: [3], noteLines: 2) == [1])
        #expect(CloudAccounts.visibleRows(available: -50, profileCounts: [3, 2], noteLines: 0) == [1, 0])
    }

    @Test func noProvidersMeansNoRows() {
        #expect(CloudAccounts.visibleRows(available: 300, profileCounts: [], noteLines: 1) == [])
    }

    @Test func timeLeftFormatPicksByMagnitude() {
        #expect(CloudAccounts.timeLeftFormat(hours: 0) == .minutes)
        #expect(CloudAccounts.timeLeftFormat(hours: 1) == .hoursMinutes)
        #expect(CloudAccounts.timeLeftFormat(hours: 23) == .hoursMinutes)
        #expect(CloudAccounts.timeLeftFormat(hours: 24) == .daysHours)
    }

    @Test func anActiveSessionPastItsExpiryIsEffectivelyExpired() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(CloudAccounts.effective(.active(until: now.addingTimeInterval(-1)), now: now) == .expired(at: now.addingTimeInterval(-1)))
        #expect(CloudAccounts.effective(.active(until: now.addingTimeInterval(60)), now: now) == .active(until: now.addingTimeInterval(60)))
        #expect(CloudAccounts.effective(.active(until: nil), now: now) == .active(until: nil))
    }

    @Test func duplicateAWSProfileNamesKeepTheLastSection() {
        let p = AWSConfigParser.profiles("[default]\nregion = us-east-1\n[profile default]\nregion = eu-west-1\n[profile b]\nregion = x\n")
        #expect(p.map(\.name) == ["default", "b"])
        #expect(p[0].region == "eu-west-1")
    }

    @Test func profilesSortWithoutRegardToCase() {
        func profile(_ name: String, _ isDefault: Bool = false) -> CloudProfile {
            CloudProfile(id: name, provider: .aws, name: name, detail: "", isDefault: isDefault, session: .unknown)
        }
        struct Files: CloudFileSource {
            func data(at p: String) -> Data? {
                p == ".aws/config" ? Data("[profile beta]\n[profile Alpha]\n[profile charlie]\n[default]\n".utf8) : nil
            }
            func fileNames(inHomeRelativeDirectory path: String) -> [String] { [] }
            func gcloudTokenExpiries() -> [String: String] { [:] }
        }
        let names = CloudAccounts.snapshot(files: Files(), now: Date()).profiles[.aws]?.map(\.name)
        #expect(names == ["default", "Alpha", "beta", "charlie"])
    }
}
