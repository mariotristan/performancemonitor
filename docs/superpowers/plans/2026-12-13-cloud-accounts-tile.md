# Cloud Accounts Tile Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A dashboard "Cloud" tile showing which AWS, Azure and Google Cloud CLI profiles are logged in right now (active with time left, expired, or no expiry to report).

**Architecture:** Pure parsers and one pure `CloudAccounts.snapshot(files:now:)` in `PerformanceAppCore` (no I/O, fully tested with a fake file source). A `CloudAccountsMonitor` in the app target does the file reads on a background task and publishes the snapshot; `CloudAccountsTile` draws it. Mirrors the Docker tile (commit 99a727b is the reference diff).

**Tech Stack:** Swift 6.3, SwiftUI, Swift Testing (`@Suite`/`@Test`/`#expect`), CryptoKit (SHA1/SHA256 for cache file names), system `SQLite3` (read-only).

**Spec:** `docs/superpowers/specs/2026-12-13-cloud-accounts-tile-design.md`

## Global Constraints

- Read-only, offline, no spawned processes, no network. Never run `aws`, `az` or `gcloud`.
- Never open `~/.aws/credentials`. Cache files are parsed for expiry/presence only; no token, key or secret value is ever stored in a model, logged or shown.
- Poll about every 30 s, only from the tile's `.task` (nothing runs while the dashboard is closed or the tile hidden).
- Every parser fails soft: bad or missing input gives `.unknown`/empty, never a crash.
- Every user-facing string is localized in all 7 languages (`scripts/check-strings.sh` must pass).
- **No Claude attribution in commit messages or PR text** (user's standing rule; it overrides the default trailer).
- Work on branch `cloud-accounts-tile`. Commit steps run only if the user has agreed to commits; never push.

## Review Focus

- All three CLIs absent (no dirs at all): every provider shows "not configured", no crash.
- Malformed/truncated JSON or INI, and a UTF-8 BOM on `azureProfile.json`: provider degrades to unknown.
- AWS INI quirks: `[profile  name ]` spacing, `#`/`;` comments, CRLF line endings, `[sso-session x]` and `[services x]` sections must not appear as profiles.
- Timestamp formats: AWS SSO cache writes `2026-12-05T04:52:02UTC`, `aws login` writes `...Z`; both must parse.
- Secret leakage: fixtures carry a sentinel secret string; no field of any returned value may contain it.
- Dozens of profiles: the tile shows what fits and "+N more" instead of overflowing.
- A profile whose cache file is missing (never logged in) is `expired`-free: it shows `unknown`, not a false "expired".

## Open decision (needs the user before Task 3 is final)

On this Mac `[slalom-gdl]` is Azure-federated: its expiry exists only as `aws_expiration` in `~/.aws/credentials`, which the approved design forbids opening. Default in this plan: honour the design, so that profile shows "No expiry info". Task 7 (optional) reads only the `aws_expiration` line of that file, discarding every other line. Do Task 7 only if the user approves it.

---

## File Structure

- Create `Sources/PerformanceAppCore/CloudAccounts.swift`: models, `CloudFileSource` protocol, `CloudAccounts.snapshot`.
- Create `Sources/PerformanceAppCore/CloudParsers.swift`: `AWSConfigParser`, `AWSSessionCache`, `AzureProfileParser`, `GCloudParser`.
- Create `Tests/PerformanceAppCoreTests/CloudAccountsTests.swift`.
- Modify `Sources/PerformanceAppCore/DashboardTileLayout.swift`, `Tests/PerformanceAppCoreTests/DashboardTileLayoutTests.swift`.
- Create `Sources/PerformanceApp/CloudAccountsMonitor.swift` (monitor + real `CloudFileSource`).
- Modify `DashboardTileInfo.swift`, `DashboardView.swift`, `MetricsEngine.swift`, `DashboardTiles.swift`, 7× `Resources/*.lproj/Localizable.strings`, `CHANGELOG.md`, `README.md`.

---

### Task 1: Models and AWS parsing

**Files:** Create `CloudAccounts.swift`, `CloudParsers.swift`; Test `CloudAccountsTests.swift`.

**Interfaces:**
- Produces (in `CloudAccounts.swift`):
  - `public enum CloudProvider: String, CaseIterable, Sendable { case aws, azure, gcp }`
  - `public enum CloudSession: Equatable, Sendable { case active(until: Date?), expired(at: Date), noExpiry, unknown }`
  - `public struct CloudProfile: Equatable, Identifiable, Sendable { id: String; provider: CloudProvider; name: String; detail: String; isDefault: Bool; session: CloudSession }`
- Produces (in `CloudParsers.swift`):
  - `public struct AWSProfileConfig: Equatable, Sendable { name: String; region: String?; ssoSession: String?; ssoStartURL: String?; loginSession: String? }`
  - `AWSConfigParser.profiles(_ config: String) -> [AWSProfileConfig]` (`[default]` is named `"default"`; sso-session/services/other sections skipped; also resolves `sso_start_url` through a profile's `sso_session` section)
  - `AWSSessionCache.ssoFileName(sessionName: String?, startURL: String?) -> String?` (lowercase hex SHA1 of the session name, else of the start URL, `+ ".json"`; nil if both nil)
  - `AWSSessionCache.loginFileName(loginSession: String) -> String` (hex SHA256 + `.json`)
  - `AWSSessionCache.expiry(ssoCache: Data) -> Date?` reads top-level `expiresAt`; `AWSSessionCache.expiry(loginCache: Data) -> Date?` reads `accessToken.expiresAt`; both accept `...Z` and `...UTC` suffixes.

- [ ] **Step 1: Write failing tests** in `CloudAccountsTests.swift` (`@Suite("Cloud accounts") struct CloudAccountsTests`): `awsParsesProfilesAndDefault` (config with `[default]`, `[profile  dev ]`, `[sso-session corp]`, comments, CRLF → names `["default","dev"]`, dev region/ssoSession resolved to start URL), `awsSkipsNonProfileSections`, `awsLoginCacheNameIsSha256OfTheSession` (expected value for the string `"abc"`: `ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad`), `awsSSOCacheNameIsSha1OfTheSessionName` (for `"abc"`: `a9993e364706816aba3e25717850c26c9cd0d89d`), `awsExpiryParsesUTCAndZSuffixes` (`2026-12-05T04:52:02UTC` and `...Z` both equal `Date(timeIntervalSince1970: 1796446322)`), `awsExpiryIsNilForGarbage`.
- [ ] **Step 2:** Run `swift test --filter CloudAccountsTests`. Expected: FAIL (types undefined).
- [ ] **Step 3:** Implement the signatures above. INI: hand-rolled line parser (trim, skip blank/`#`/`;`, `key = value` split on first `=`, strip `\r`). Dates via `ISO8601DateFormatter` after replacing a trailing `UTC` with `Z`.
- [ ] **Step 4:** Run the same command. Expected: PASS.
- [ ] **Step 5:** Commit `Add cloud account models and AWS config parsing`.

### Task 2: Azure and Google Cloud parsing

**Files:** Modify `CloudParsers.swift`; Test `CloudAccountsTests.swift`.

**Interfaces:**
- Produces:
  - `AzureProfileParser.subscriptions(_ data: Data) -> [CloudProfile]?` (strip leading BOM; `name` = subscription name, `detail` = `tenantDisplayName` else `user.name`, `isDefault` from `isDefault`, `session: .unknown` for the caller to fill; nil when not valid JSON with a `subscriptions` array)
  - `AzureProfileParser.isSignedIn(tokenCache: Data) -> Bool` (true when the MSAL cache JSON has a non-empty `RefreshToken` object; only counts entries, reads no values)
  - `GCloudParser.configuration(name: String, ini: String) -> (account: String?, project: String?, region: String?)` (sections `[core]` and `[compute]`)
  - `GCloudParser.tokenExpiry(_ raw: String) -> Date?` (naive UTC `yyyy-MM-dd HH:mm:ss` with optional `.ffffff`)

- [ ] **Step 1: Write failing tests**: `azureReadsSubscriptionsWithBOM`, `azureIsNilForBadJSON`, `azureSignedInNeedsARefreshToken` (cache with/without `RefreshToken` entries), `gcloudReadsCoreAndCompute`, `gcloudTokenExpiryAcceptsMicroseconds`, `gcloudTokenExpiryNilForEmpty`.
- [ ] **Step 2:** Run `swift test --filter CloudAccountsTests`. Expected: FAIL for the new tests.
- [ ] **Step 3:** Implement with `JSONSerialization` and the same INI helper from Task 1 (make it `internal`).
- [ ] **Step 4:** Run. Expected: PASS.
- [ ] **Step 5:** Commit `Add Azure and Google Cloud parsing`.

### Task 3: Snapshot assembly

**Files:** Modify `CloudAccounts.swift`; Test `CloudAccountsTests.swift`.

**Interfaces:**
- Consumes: everything from Tasks 1 and 2.
- Produces:
  - `public protocol CloudFileSource: Sendable { func data(at homeRelativePath: String) -> Data?; func fileNames(inHomeRelativeDirectory path: String) -> [String]; func gcloudTokenExpiries() -> [String: String] }` (the last returns account → raw `token_expiry`)
  - `public struct CloudSnapshot: Equatable, Sendable { public var profiles: [CloudProvider: [CloudProfile]] ; public func isConfigured(_ p: CloudProvider) -> Bool }`
  - `CloudAccounts.snapshot(files: CloudFileSource, now: Date) -> CloudSnapshot`

Rules: AWS reads `.aws/config`; a profile with `login_session` → `.aws/login/cache/<loginFileName>`; with sso session/start URL → `.aws/sso/cache/<ssoFileName>`; expiry past `now` → `.expired`, future → `.active(until:)`, cache file missing or unreadable → `.unknown`; no sso/login keys → `.noExpiry`. Azure: signed in per `isSignedIn(tokenCache: .azure/msal_token_cache.json)` → `.active(until: nil)`, cache absent/unreadable → `.unknown`. GCP: each `.config/gcloud/configurations/config_*` is a profile, `isDefault` from `.config/gcloud/active_config`; session from `gcloudTokenExpiries()[account]` (past → `.expired`, future → `.active`, absent → `.unknown`). Order: default first, then by name. A provider with no readable config has an empty array.

- [ ] **Step 1: Write failing tests** with an in-test `FakeFiles: CloudFileSource` (dictionary of path → Data): `nothingConfiguredMeansEmptyProviders`, `awsLoginProfileActiveUntilItsExpiry`, `awsExpiredCacheIsExpired`, `awsMissingCacheIsUnknownNotExpired`, `awsProfileWithoutSessionKeysHasNoExpiry`, `azureSignedInWhenRefreshTokenPresent`, `gcloudActiveConfigIsDefaultAndFirst`, `gcloudStaleTokenIsExpired`, `malformedFilesDegradeToUnknown`, `noSecretsInTheSnapshot` (fixtures contain `SENTINEL-SECRET-123` as token/key values; assert `String(describing: snapshot)` does not contain it), `manyProfilesAreSortedDefaultFirst`.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement `snapshot` composing the parsers; no I/O beyond the protocol.
- [ ] **Step 4:** Run `swift test --filter CloudAccountsTests`. Expected: PASS.
- [ ] **Step 5:** Commit `Add cloud accounts snapshot`.

### Task 4: Register the tile

**Files:** Modify `DashboardTileLayout.swift`, `DashboardTileLayoutTests.swift`.

**Interfaces:** Produces `DashboardTile.cloud` (appended after `.docker`).

- [ ] **Step 1:** Update the existing expectations in `DashboardTileLayoutTests` to include `.cloud` last (same edit pattern as commit 99a727b).
- [ ] **Step 2:** Run `swift test --filter DashboardTileLayoutTests`. Expected: FAIL.
- [ ] **Step 3:** Add `cloud` to the enum.
- [ ] **Step 4:** Run. Expected: PASS (the app target will not compile until Task 6; that is expected).
- [ ] **Step 5:** Commit `Add the cloud dashboard tile case`.

### Task 5: Monitor and file source

**Files:** Create `Sources/PerformanceApp/CloudAccountsMonitor.swift`; Modify `MetricsEngine.swift` (add `let cloud = CloudAccountsMonitor()` beside `docker`).

**Interfaces:**
- Consumes: `CloudFileSource`, `CloudAccounts.snapshot`, `CloudSnapshot`.
- Produces: `@MainActor final class CloudAccountsMonitor: ObservableObject` with `enum State: Equatable { case checking; case loaded(CloudSnapshot) }`, `@Published private(set) var state`, `func poll() async` (loop: refresh, sleep 30 s), `func refresh() async`. Plus `struct HomeFiles: CloudFileSource` (reads under `NSHomeDirectory()`; `fileNames` lists a directory; `gcloudTokenExpiries()` opens `.config/gcloud/access_tokens.db` with `SQLITE_OPEN_READONLY` and runs exactly `SELECT account_id, token_expiry FROM access_tokens`, never selecting `access_token`; returns `[:]` on any error).

- [ ] **Step 1:** Implement per the signatures; refresh runs `snapshot` inside `Task.detached(priority: .utility)` like `DockerMonitor.refresh`.
- [ ] **Step 2:** Run `swift build`. Expected: build fails only in files still missing the `.cloud` switch cases (Task 6); `CloudAccountsMonitor.swift` itself has no errors.
- [ ] **Step 3:** Commit `Add the cloud accounts monitor`.

### Task 6: Tile, wiring, strings, docs

**Files:** Modify `DashboardTileInfo.swift` (title `String(localized: "Cloud")`, icon `"cloud.fill"`, color `DS.Accent.bluetooth`; `.services` already uses `"cloud"`, so keep these distinct), `DashboardView.swift` (`case .cloud: CloudAccountsTile(monitor: engine.cloud, height: height)`), `DashboardTiles.swift` (new `CloudAccountsTile`), 7× `Localizable.strings`, `CHANGELOG.md`, `README.md`.

**Interfaces:** Consumes `CloudAccountsMonitor`, `CloudSnapshot`, `CloudProfile`, `CloudSession`. Produces `struct CloudAccountsTile: View` with `init(monitor:height:)`.

Tile layout (reuse Docker's `DashTile`, `statusLine`-style header, `capacity` math): one header row per configured provider (`AWS` / `Azure` / `Google Cloud` plus a count like `2 of 3 active`), then profile rows: name, `detail` underneath, trailing status text coloured `DS.Severity.good` (active), `DS.Severity.critical` (expired), `DS.Ink.tertiary` (no expiry / unknown). Active shows time left (`3h 12m left`, or `Signed in` when `until` is nil). Unconfigured providers collapse into one note "Not configured: Azure, Google Cloud". Overflow shows `+N more`. Each row `.accessibilityElement(children: .combine)`; the status is words, not only colour. Task `.task { await monitor.poll() }`.

New localized strings (add to all 7 files, English text identical in `en`): `Cloud`, `Not configured: %@`, `%d of %d active`, `%@ left`, `Signed in`, `Expired`, `No expiry info`, `Unknown`, `+%d more` (already exists, reuse), `Checking…` (exists, reuse). Use no plurals.

- [ ] **Step 1:** Add the tile, switch cases, and strings (translate for de/es/fr/ja/nl/zh-Hans).
- [ ] **Step 2:** Run `scripts/check-strings.sh`. Expected: `OK: <n> keys in all 7 languages`.
- [ ] **Step 3:** Run `swift build && swift test`. Expected: build succeeds, all tests pass.
- [ ] **Step 4:** Launch the app (`run` skill), open the dashboard, confirm the Cloud tile shows this Mac's profiles (`default` active/expired per its cache, `slalom-gdl` "No expiry info", Azure "Monterrey Azure Innovation Lab" signed in, GCP `default` config) and that hiding it in Settings → Panels works.
- [ ] **Step 5:** Add a CHANGELOG "next release" bullet and a README tile mention (same place and tone as the Docker entries), noting: files only, no CLI calls, never reads credentials, gcloud tokens refresh on use so "Expired" there means the cached token, and Azure shows only "Signed in".
- [ ] **Step 6:** Commit `Add the Cloud accounts tile`.

### Task 7 (optional, only if the user approves): AWS temporary-key expiry

**Files:** Modify `CloudAccounts.swift`, `CloudAccountsTests.swift`.

- [ ] **Step 1:** Add `AWSSessionCache.expiry(credentialsFileText: String, profile: String) -> Date?` returning only `aws_expiration` for that section; the implementation must not retain any other line. Failing tests: `readsOnlyTheExpirationOfTheNamedProfile`, `sentinelSecretNeverAppears`.
- [ ] **Step 2:** In `snapshot`, for a profile with no sso/login keys, call it on `.aws/credentials`; a past value → `.expired`, future → `.active`, absent → `.noExpiry`.
- [ ] **Step 3:** Run `swift test --filter CloudAccountsTests`. Expected: PASS.
- [ ] **Step 4:** Update the spec's anti-goal line and the README note to say the one `aws_expiration` line is read. Commit.
