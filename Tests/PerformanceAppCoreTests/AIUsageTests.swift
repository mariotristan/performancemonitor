import Testing
import Foundation
@testable import PerformanceAppCore

@Suite("CopilotQuota")
struct CopilotQuotaTests {

    private let sample = """
    { "copilot_plan": "business", "quota_reset_date_utc": "2027-01-01T00:00:00.000Z",
      "quota_snapshots": {
        "chat": { "unlimited": true, "entitlement": 0, "credits_used": 0, "remaining": 0 },
        "premium_interactions": { "unlimited": false, "entitlement": 20000, "credits_used": 17466,
                                  "remaining": 2534, "percent_remaining": 12.6 } } }
    """

    @Test func readsUsedIncludedRemainingAndReset() throws {
        let q = try #require(CopilotQuota.parse(Data(sample.utf8)))
        #expect(q.plan == "business")
        #expect(q.used == 17_466)
        #expect(q.included == 20_000)
        #expect(q.remaining == 2_534)
        #expect(q.resetDate == ISO8601DateFormatter().date(from: "2027-01-01T00:00:00Z"))
    }

    @Test func fractionUsedIsUsedOverIncluded() throws {
        let q = try #require(CopilotQuota.parse(Data(sample.utf8)))
        #expect(abs(q.fractionUsed - 0.8733) < 0.0001)
    }

    @Test func noCreditAllowanceIsNotAQuota() {
        let none = #"{"quota_snapshots":{"premium_interactions":{"entitlement":0,"credits_used":0,"remaining":0}}}"#
        #expect(CopilotQuota.parse(Data(none.utf8)) == nil)
        #expect(CopilotQuota.parse(Data(#"{"copilot_plan":"free"}"#.utf8)) == nil)
        #expect(CopilotQuota.parse(Data("nope".utf8)) == nil)
    }

    @Test func overUsingTheAllowanceClampsTheBarButNotTheNumbers() throws {
        let over = #"{"quota_snapshots":{"premium_interactions":{"entitlement":100,"credits_used":130,"remaining":0}}}"#
        let q = try #require(CopilotQuota.parse(Data(over.utf8)))
        #expect(q.used == 130)
        #expect(q.fractionUsed == 1)
    }
}

@Suite("ClaudeUsage")
struct ClaudeUsageTests {

    private func line(id: String, ts: String, input: Int = 2, output: Int = 190, write: Int = 100, read: Int = 5000) -> String {
        #"{"timestamp":"\#(ts)","requestId":"r-\#(id)","message":{"id":"\#(id)","usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_creation_input_tokens":\#(write),"cache_read_input_tokens":\#(read)}}}"#
    }

    @Test func readsTokensAndTimestampFromALogLine() throws {
        let e = try #require(ClaudeUsageParser.entry(fromLine: line(id: "m1", ts: "2026-12-11T03:58:30.797Z")))
        #expect(e.id == "m1")
        #expect(e.input == 2 && e.output == 190 && e.cacheWrite == 100 && e.cacheRead == 5000)
        #expect(e.timestamp == ISO8601DateFormatter.withFractionalSeconds.date(from: "2026-12-11T03:58:30.797Z"))
    }

    @Test func linesWithoutUsageAreSkipped() {
        #expect(ClaudeUsageParser.entry(fromLine: #"{"type":"user","message":{"role":"user","content":"hi"}}"#) == nil)
        #expect(ClaudeUsageParser.entry(fromLine: "not json") == nil)
        #expect(ClaudeUsageParser.entry(fromLine: "") == nil)
    }

    @Test func aMessageLoggedTwiceIsCountedOnce() throws {
        let a = try #require(ClaudeUsageParser.entry(fromLine: line(id: "m1", ts: "2026-12-11T03:58:30.797Z")))
        let b = try #require(ClaudeUsageParser.entry(fromLine: line(id: "m1", ts: "2026-12-11T03:58:30.799Z")))
        let totals = ClaudeUsageAggregator.totals([a, b], from: .distantPast, to: .distantFuture)
        #expect(totals.output == 190)
    }

    @Test func aStreamedMessageCountsItsLargestFigures() throws {
        let partial = try #require(ClaudeUsageParser.entry(fromLine: line(id: "m1", ts: "2026-12-11T03:58:30.797Z", output: 10)))
        let final = try #require(ClaudeUsageParser.entry(fromLine: line(id: "m1", ts: "2026-12-11T03:58:31.000Z", output: 190)))
        #expect(ClaudeUsageAggregator.totals([partial, final], from: .distantPast, to: .distantFuture).output == 190)
        #expect(ClaudeUsageAggregator.totals([final, partial], from: .distantPast, to: .distantFuture).output == 190)
    }

    @Test func totalsOnlyCoverTheWindow() throws {
        let inside = try #require(ClaudeUsageParser.entry(fromLine: line(id: "a", ts: "2026-12-05T10:00:00.000Z")))
        let before = try #require(ClaudeUsageParser.entry(fromLine: line(id: "b", ts: "2026-11-30T23:59:59.000Z")))
        let start = ISO8601DateFormatter().date(from: "2026-12-01T00:00:00Z")!
        let t = ClaudeUsageAggregator.totals([inside, before], from: start, to: .distantFuture)
        #expect(t.output == 190)
        #expect(t.messages == 1)
    }

    @Test func newTokensExcludeCacheReads() throws {
        let e = try #require(ClaudeUsageParser.entry(fromLine: line(id: "a", ts: "2026-12-05T10:00:00.000Z")))
        let t = ClaudeUsageAggregator.totals([e], from: .distantPast, to: .distantFuture)
        #expect(t.newTokens == 2 + 190 + 100)
        #expect(t.cacheRead == 5000)
    }

    /// A synthetic line in the shape Claude Code writes today (checked against
    /// this Mac's logs, December 2026): extra usage keys, `isSidechain`, and a
    /// streamed message repeated once per content block with the same figures.
    private func realShape(id: String, ts: String, sidechain: Bool = false) -> String {
        #"{"type":"assistant","isSidechain":\#(sidechain),"uuid":"u-\#(id)","timestamp":"\#(ts)","message":{"id":"\#(id)","type":"message","role":"assistant","model":"claude-x","content":[],"usage":{"input_tokens":2,"cache_creation_input_tokens":337,"cache_read_input_tokens":28123,"output_tokens":24187,"output_tokens_details":{},"server_tool_use":{"web_search_requests":0},"service_tier":"standard","cache_creation":{"ephemeral_5m_input_tokens":0},"inference_geo":"","iterations":[],"speed":"standard","fallback_credit":null}}}"#
    }

    @Test func todaysLogShapeParsesAndStreamingRepeatsCountOnce() throws {
        let lines = [realShape(id: "m1", ts: "2026-12-16T15:58:01.764Z"),
                     realShape(id: "m1", ts: "2026-12-16T15:58:02.248Z"),
                     realShape(id: "s1", ts: "2026-12-16T15:59:00.000Z", sidechain: true)]
        let entries = try lines.map { try #require(ClaudeUsageParser.entry(fromLine: $0)) }
        let t = ClaudeUsageAggregator.totals(entries, from: .distantPast, to: .distantFuture)
        #expect(t.messages == 2)  // the sub-agent (sidechain) message counts, the repeat does not
        #expect(t.output == 2 * 24187)
        #expect(t.cacheWrite == 2 * 337)
    }

    @Test func linesOfOtherTypesThatMentionUsageAreSkipped() {
        #expect(ClaudeUsageParser.entry(fromLine: #"{"type":"cost-state","timestamp":"2026-12-16T15:58:01.764Z","usage":{"input_tokens":5}}"#) == nil)
    }

    @Test func theMonthStartsAtMidnightUTCOnTheFirst() {
        let now = ISO8601DateFormatter().date(from: "2026-12-12T18:30:00Z")!
        #expect(ClaudeUsageAggregator.monthStartUTC(containing: now) == ISO8601DateFormatter().date(from: "2026-12-01T00:00:00Z"))
    }
}

@Suite("SpendBudget")
struct SpendBudgetTests {

    @Test func fractionIsSpentOverLimit() {
        #expect(abs(SpendBudget(spent: 34.09, limit: 400).fraction - 0.085225) < 0.00001)
    }

    @Test func aMissingLimitReadsAsZeroNotACrash() {
        #expect(SpendBudget(spent: 10, limit: 0).fraction == 0)
    }

    @Test func spendingPastTheLimitClampsTheBar() {
        #expect(SpendBudget(spent: 500, limit: 400).fraction == 1)
    }

    @Test func daysUntilResetRoundUp() {
        let now = ISO8601DateFormatter().date(from: "2026-12-12T20:03:00Z")!
        let reset = ISO8601DateFormatter().date(from: "2027-01-01T00:00:00Z")!
        #expect(ResetCountdown.days(until: reset, from: now) == 20)
        #expect(ResetCountdown.days(until: now, from: reset) == 0)
    }
}

@Suite("TokenFormat")
struct TokenFormatTests {
    @Test func countsAreCompactAndKeepOneDecimalWhereItMatters() {
        #expect(TokenFormat.compact(0) == "0")
        #expect(TokenFormat.compact(999) == "999")
        #expect(TokenFormat.compact(1_260) == "1.3K")
        #expect(TokenFormat.compact(48_000) == "48K")
        #expect(TokenFormat.compact(12_340_000) == "12M")
        #expect(TokenFormat.compact(2_400_000) == "2.4M")
        #expect(TokenFormat.compact(3_100_000_000) == "3.1B")
    }
}

@Suite("CopilotMenuBar")
struct CopilotMenuBarTests {
    private func quota(used: Int, included: Int = 20_000, remaining: Int? = nil) -> CopilotQuota {
        CopilotQuota(plan: nil, used: used, included: included,
                     remaining: remaining ?? max(included - used, 0), resetDate: nil)
    }

    @Test func percentUsedRoundsToTheNearestWholeNumber() {
        #expect(CopilotMenuBar.figure(quota(used: 17_400), mode: .percentUsed) == "87%")
        #expect(CopilotMenuBar.figure(quota(used: 17_466), mode: .percentUsed) == "87%")
        #expect(CopilotMenuBar.figure(quota(used: 17_800), mode: .percentUsed) == "89%")
    }

    @Test func zeroAndFullAreExact() {
        #expect(CopilotMenuBar.figure(quota(used: 0), mode: .percentUsed) == "0%")
        #expect(CopilotMenuBar.figure(quota(used: 20_000), mode: .percentUsed) == "100%")
    }

    @Test func almostFullNeverReadsAsFull() {
        // 19,950 of 20,000 is 99.75%: it must not round up to a "100%" that means exhausted.
        #expect(CopilotMenuBar.figure(quota(used: 19_950), mode: .percentUsed) == "99%")
    }

    @Test func overTheAllowanceIsClampedTo100() {
        #expect(CopilotMenuBar.figure(quota(used: 25_000, remaining: 0), mode: .percentUsed) == "100%")
        #expect(CopilotMenuBar.figure(quota(used: 25_000, remaining: -5_000), mode: .creditsLeft) == "0")
    }

    @Test func creditsLeftIsCompact() {
        #expect(CopilotMenuBar.figure(quota(used: 17_500), mode: .creditsLeft) == "2.5K")
        #expect(CopilotMenuBar.figure(quota(used: 19_900), mode: .creditsLeft) == "100")
        #expect(CopilotMenuBar.figure(quota(used: 0), mode: .creditsLeft) == "20K")
    }

    @Test func noQuotaHasNoFigure() {
        #expect(CopilotMenuBar.figure(nil, mode: .percentUsed) == nil)
        #expect(CopilotMenuBar.figure(nil, mode: .creditsLeft) == nil)
    }

    @Test func severityFollowsTheAIUsageBar() {
        #expect(CopilotMenuBar.severity(quota(used: 14_999)) == .normal)    // 74.995%
        #expect(CopilotMenuBar.severity(quota(used: 15_000)) == .warning)   // 75%
        #expect(CopilotMenuBar.severity(quota(used: 17_999)) == .warning)
        #expect(CopilotMenuBar.severity(quota(used: 18_000)) == .critical)  // 90%
        #expect(CopilotMenuBar.severity(quota(used: 25_000)) == .critical)
        #expect(CopilotMenuBar.severity(nil) == .normal)
    }
}
