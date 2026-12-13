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
}
