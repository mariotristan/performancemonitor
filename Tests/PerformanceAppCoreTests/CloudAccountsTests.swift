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
}
