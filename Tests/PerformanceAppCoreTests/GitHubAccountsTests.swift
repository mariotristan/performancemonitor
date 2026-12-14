import Testing
import Foundation
@testable import PerformanceAppCore

@Suite("GitHub accounts")
struct GitHubAccountsTests {
    private let json = """
    {"hosts":{"github.com":[
     {"state":"success","active":false,"host":"github.com","login":"work","tokenSource":"keyring","scopes":"repo","gitProtocol":"https"},
     {"state":"success","active":true,"host":"github.com","login":"me","tokenSource":"keyring","scopes":"repo, gist","gitProtocol":"https"},
     {"state":"error","active":false,"host":"github.com","login":"old","tokenSource":"keyring","error":"bad credentials"}]}}
    """

    @Test func readsAccountsFromJsonActiveFirst() throws {
        let a = try #require(GitHubAuth.parse(json: json))
        #expect(a.map(\.login) == ["me", "work", "old"])
        #expect(a[0].isActive && a[0].isValid)
        #expect(!a[1].isActive && a[1].isValid)
        #expect(!a[2].isValid)
    }

    @Test func jsonThatIsNotJsonIsNil() {
        #expect(GitHubAuth.parse(json: "unknown flag: --json") == nil)
        #expect(GitHubAuth.parse(json: "{}") == nil)
        #expect(GitHubAuth.parse(json: "") == nil)
    }

    @Test func emptyJsonHostsIsNoAccounts() throws {
        #expect(try #require(GitHubAuth.parse(json: "{\"hosts\":{}}")).isEmpty)
    }

    private let text = """
    github.com
      ✓ Logged in to github.com account me (keyring)
      - Active account: true
      - Git operations protocol: https
      - Token: gho_************************************
      - Token scopes: 'gist', 'repo'

      ✓ Logged in to github.com account work (keyring)
      - Active account: false
      - Git operations protocol: https
      - Token: gho_************************************

      X Failed to log in to github.com account old (keyring)
      - Active account: false
      - The token in keyring is invalid.
    ghe.example.com
      ✓ Logged in to ghe.example.com account corp (GH_ENTERPRISE_TOKEN)
      - Active account: true
    """

    @Test func readsAccountsFromText() {
        let a = GitHubAuth.parse(text: text)
        #expect(Set(a.map(\.id)) == ["github.com/me", "github.com/work", "github.com/old", "ghe.example.com/corp"])
        #expect(a.filter(\.isActive).map(\.login).sorted() == ["corp", "me"])
        #expect(a.first { $0.login == "old" }?.isValid == false)
        #expect(a.first { $0.login == "work" }?.isActive == false)
    }

    @Test func oldGhWithoutActiveLineCountsAsActive() {
        let a = GitHubAuth.parse(text: "github.com\n  ✓ Logged in to github.com as me (oauth_token)\n")
        #expect(a == [GitHubAccount(host: "github.com", login: "me", isActive: true, isValid: true)])
    }

    @Test func notLoggedInIsEmpty() {
        #expect(GitHubAuth.parse(text: "You are not logged into any GitHub hosts. To log in, run: gh auth login").isEmpty)
    }

    @Test func tokensAreNeverKept() {
        let all = GitHubAuth.parse(text: text).map { "\($0)" }.joined() + (GitHubAuth.parse(json: json) ?? []).map { "\($0)" }.joined()
        #expect(!all.contains("gho_"))
    }
}
