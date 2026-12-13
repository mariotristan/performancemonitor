# Home Server Tile Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A dashboard "Home server" tile (hostname, uptime, load, memory, disk, temperature, HTTP service checks, Docker containers) for one LAN host, off by default.

**Architecture:** Pure parsing, validation, severity and layout logic in `PerformanceAppCore` (tested with real captured output). An app-target `SSHRunner` runs one fixed read-only script through `/usr/bin/ssh`; `HomeServerMonitor` combines that with HTTP GET checks; `HomeServerTile` draws it. Follows the Docker and Cloud tiles (`git show 99a727b` and the Cloud tile commits are the reference).

**Tech Stack:** Swift 6.3, SwiftUI, Swift Testing, `Process`, `URLSession`.

**Spec:** `docs/superpowers/specs/2026-12-13-home-server-tile-design.md`

## Global Constraints

- **Off by default** for new installs and for installs with saved tile prefs; nothing (SSH or HTTP) runs while the tile is hidden or host/user are unset.
- Read-only on the server. One fixed script (below). Never start/stop/restart anything. No password stored anywhere.
- `/usr/bin/ssh` options exactly: `-i <key> -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=yes -o IdentitiesOnly=yes -T <user>@<host> <script>`; kill after 10 s. Never `accept-new`/`no`.
- Host `^[A-Za-z0-9.-]+$` and not starting with `-`; user `^[A-Za-z_][A-Za-z0-9_-]*$`. Invalid means "not configured", never passed to `ssh`.
- Service URLs: http/https only, host must equal the configured host (case-insensitive), max 8; others dropped.
- Every user-facing string localized in all 7 languages; `scripts/check-strings.sh` passes.
- Docs must say: off by default; when on it spawns `/usr/bin/ssh` and makes requests only to the host you set.
- Run tests with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`.
- **No Claude attribution in commit messages.** Work on branch `home-server-tile`; commit locally; never push.
- Real captured output below is the fixture source. The user's host name and IP must not appear in committed source, tests, docs or defaults (use `media-box`, `192.168.1.10`, user `alex` in fixtures).

## Review Focus

- Settings-injection: host `-oProxyCommand=x`, `a b`, empty, user `root;rm`, key path with spaces: none may reach `ssh` unvalidated.
- A service URL pointing at another host, or `file://`, is dropped.
- Docker missing/permission denied/empty section, or `sensors` absent: reading still parses (containers `[]`, temperature nil).
- An install with saved tile order/hidden prefs from before this tile: the tile starts hidden; after the user shows it, it stays shown across relaunches.
- Restarting and unhealthy containers sort first; stopped (exited) next; running last; "+N more" always has room.
- Host key unknown / ssh exit 255 / timeout shows a clear state, not a hang or a stale "up".
- Memory/disk numbers with zero totals never divide by zero.

---

## The probe script (Task 1 `HomeServerProbe.script`, verbatim)

```sh
echo "##host"; hostname
echo "##uptime"; cat /proc/uptime
echo "##loadavg"; cat /proc/loadavg
echo "##nproc"; nproc
echo "##meminfo"; grep -E "^(MemTotal|MemAvailable):" /proc/meminfo
echo "##df"; df -P -B1 /
echo "##sensors"; sensors -u 2>/dev/null
echo "##docker"; docker ps -a --format "{{.Names}}|{{.Image}}|{{.State}}|{{.Status}}" 2>/dev/null
true
```

Captured sample output (sanitise names per the constraint above before using as fixtures):
`##host` `media-box`; `##uptime` `547656.16 1328475.30`; `##loadavg` `1.64 1.74 1.73 5/688 2140765`; `##nproc` `4`;
`##meminfo` `MemTotal:       15735148 kB` / `MemAvailable:   12701228 kB`;
`##df` header `Filesystem         1-blocks         Used   Available Capacity Mounted on` then
`/dev/sda2      250901458944 183112712192 54969118720      77% /`;
`##sensors` `coretemp-isa-0000` block with `Package id 0:` then `  temp1_input: 51.000` (plus per-core `tempN_input`, an `acpitz-acpi-0` block with `temp1_input: 27.800`);
`##docker` lines such as `cosmos-db|mongo:8|restarting|Restarting (1) 53 seconds ago`,
`files|filebrowser/filebrowser|running|Up 6 days (healthy)`, `speed|lscr.io/linuxserver/speedtest-tracker:latest|running|Up 6 days`,
`old|gcr.io/k8s-minikube/kicbase:v0.0.48|exited|Exited (255) 3 months ago`.

---

### Task 1: Probe parsing

**Files:** Create `Sources/PerformanceAppCore/HomeServerStatus.swift`; Test `Tests/PerformanceAppCoreTests/HomeServerStatusTests.swift` (`@Suite("Home server")`).

**Interfaces (Produces):**
- `public enum ContainerState: Equatable, Sendable { case running, restarting, exited, paused, other }`
- `public enum ContainerHealth: Equatable, Sendable { case healthy, unhealthy, none }`
- `public struct HomeServerContainer: Equatable, Identifiable, Sendable { name, image: String; state: ContainerState; health: ContainerHealth; status: String; var id: String { name } }`
- `public struct HomeServerReading: Equatable, Sendable { hostname: String; uptimeSeconds: Int; load1: Double; cores: Int; memoryTotalBytes: Int; memoryAvailableBytes: Int; diskTotalBytes: Int; diskUsedBytes: Int; temperatureC: Double?; containers: [HomeServerContainer] }` with computed `memoryUsedFraction: Double` and `diskUsedFraction: Double` (0 when the total is 0; clamped 0...1).
- `public enum HomeServerProbe { public static let script: String; public static func parse(_ output: String) -> HomeServerReading? }`

Rules: sections split on lines `##<name>`. `parse` returns nil unless host, uptime, loadavg, nproc, meminfo (both keys, kB×1024) and a `df` data row (columns: total=2nd, used=3rd) are present and numeric. Temperature = the `temp1_input` under a `Package id 0:` heading if present, else the maximum of all `tempN_input` values, else nil. Docker lines split on `|` into exactly 4 parts, other lines ignored; state from the 3rd field (`running`, `restarting`, `exited`, `paused`, else other); health `.unhealthy` if status contains `(unhealthy)`, `.healthy` if `(healthy)`, else `.none` (check unhealthy first).

- [ ] **Step 1: Write failing tests** with the sanitised captured output as a string fixture: `parsesTheCapturedOutput` (hostname `media-box`, uptime 547656, load1 1.64, cores 4, memory total 15735148*1024, available 12701228*1024, disk total 250901458944 used 183112712192, temperature 51.0, 7-line docker block → counts and states), `temperatureFallsBackToTheHottestSensor` (no Package line), `temperatureIsNilWithoutSensors`, `missingDockerSectionGivesNoContainers`, `garbageDockerLinesAreIgnored`, `unhealthyBeatsHealthy` (`Up 1 hour (unhealthy)` → `.unhealthy`), `missingRequiredSectionIsNil` (no `##df` → nil), `emptyOrGarbageOutputIsNil`, `fractionsNeverDivideByZero` (zero totals → 0), `scriptIsReadOnly` (assert the script contains none of `rm `, `>`, `sudo`, `restart`, `stop`, `kill`, `docker run`, and does start every section marker listed above).
- [ ] **Step 2:** Run `swift test --filter HomeServerStatusTests`. Expected: FAIL (types undefined).
- [ ] **Step 3:** Implement the signatures above; `script` is the verbatim block above.
- [ ] **Step 4:** Run the filter again. Expected: PASS.
- [ ] **Step 5:** Commit `Add home server probe parsing`.

### Task 2: Services, validation, severity, ordering, row budget

**Files:** Modify `HomeServerStatus.swift` (or create `HomeServerRules.swift` in Core if the file would exceed ~400 lines); Test `HomeServerStatusTests.swift`.

**Interfaces (Produces):**
- `public struct HomeServerService: Equatable, Identifiable, Sendable { name: String; url: URL; var id: String { name } }`
- `public enum ServiceCheck: Equatable, Sendable { case up(milliseconds: Int, version: String?), down }`
- `public enum HomeServerRules`:
  - `static func isValidHost(_ s: String) -> Bool`, `static func isValidUser(_ s: String) -> Bool`
  - `static func services(fromSettingsText text: String, host: String) -> [HomeServerService]` (lines `Name | URL`; blank lines and lines starting `#` ignored; rules in Global Constraints; duplicate names dropped, first wins)
  - `static func check(statusCode: Int?, milliseconds: Int, body: Data) -> ServiceCheck` (`.up` when statusCode is non-nil and < 500; version = `MediaContainer.version` string from JSON body if present; nil statusCode or >= 500 → `.down`)
  - `static func orderedContainers(_ c: [HomeServerContainer]) -> [HomeServerContainer]` (rank 0: restarting or unhealthy; rank 1: exited/paused/other; rank 2: running; stable by name inside a rank, case-insensitive)
  - `static func severity(loadPerCore: Double) / (memoryUsedFraction:) / (diskUsedFraction:) / (temperatureC:) -> HomeServerSeverity` where `public enum HomeServerSeverity { case good, elevated, critical }` with thresholds: load per core ≥1.0 elevated, ≥2.0 critical; memory ≥0.85 / ≥0.95; disk ≥0.85 / ≥0.95; temperature ≥75 / ≥90. (If the repo's existing `ThresholdSeverity` fits, reuse it instead of a new enum and say so in the report.)
  - `static func visibleRows(available: Double, serviceCount: Int, containerCount: Int) -> (services: Int, containers: Int)`: same contract as `CloudAccounts.visibleRows` (read it first): fixed costs for two section headers, service rows (22), container rows (22), a "+N more" line (19) that is reserved whenever anything is cut off, services take priority over containers, never negative, and at least one container row if there are containers and `available` allows one.

- [ ] **Step 1: Write failing tests**: `hostAndUserValidation` (valid `192.168.1.10`, `media-box.local`, `alex`; invalid `""`, `-oProxyCommand=x`, `a b`, `x;y`, user `root;rm`, `-x`, user starting with a digit), `servicesParseNameAndUrl`, `servicesRejectOtherHostsAndSchemes` (`file:///etc/passwd`, `http://evil.example/x`, host-case difference accepted), `servicesIgnoreCommentsBlankAndDuplicates`, `servicesAreCappedAtEight`, `plexIdentityGivesUpWithVersion` (body `{"MediaContainer":{"version":"1.42.2.10156-f737b826c"}}`, 200, 12 ms), `a401StillCountsAsUp` (Cosmos), `a500OrNoReplyIsDown`, `containersOrderProblemsFirst`, `severityThresholds` (boundaries at each limit), `visibleRowsKeepsTheMoreLine`, `visibleRowsNeverNegative`.
- [ ] **Step 2:** Run `swift test --filter HomeServerStatusTests`. Expected: FAIL.
- [ ] **Step 3:** Implement. Pure, no I/O.
- [ ] **Step 4:** Run. Expected: PASS.
- [ ] **Step 5:** Commit `Add home server rules`.

### Task 3: Default-off tile registration (Core + settings)

**Files:** Modify `Sources/PerformanceAppCore/DashboardTileLayout.swift`, `Tests/PerformanceAppCoreTests/DashboardTileLayoutTests.swift`, `Sources/PerformanceApp/SettingsStore.swift` (around lines 195-205, 278-279, 349-353).

**Interfaces (Produces):**
- `DashboardTile.homeServer` appended after `.cloud`.
- `public var isOffByDefault: Bool` on `DashboardTile` (true only for `.homeServer`).
- `DashboardTileLayout.hidden(storedHidden: [String]?, knownTiles: [String]?) -> Set<DashboardTile>`: known stored hidden ids, plus every `isOffByDefault` tile that is not in `knownTiles` (a nil `knownTiles` means none are known).
- `SettingsStore`: a new pref `dashboard.knownTiles`; in `init`, compute `hiddenDashboardTiles` with the new function, then persist `DashboardTile.allCases.map(\.rawValue)` as known tiles and persist the hidden set. A tile the user later shows stays shown because it is by then in `knownTiles`.

Note: adding the enum case makes the app's `switch` sites non-exhaustive (`DashboardTileInfo.swift`, `DashboardView.swift`). To keep every commit compiling, this task also adds the minimal switch cases: title `String(localized: "Home server")`, icon `"server.rack"`, colour `DS.Accent.disk`, and in `DashboardView` the case rendering `EmptyView()` (replaced in Task 5). Add the key `Home server` to all 7 Localizable files.

- [ ] **Step 1: Write failing tests** (update existing expectations for the new last case, as in the Cloud commits) plus: `offByDefaultTileStartsHiddenWithNoPrefs`, `offByDefaultTileStartsHiddenForOldPrefs` (storedHidden `["docker"]`, known lacks it → hidden contains both), `aShownTileStaysShownOnceKnown` (known includes it, storedHidden empty → not hidden), `onlyHomeServerIsOffByDefault`.
- [ ] **Step 2:** Run `swift test --filter DashboardTileLayoutTests`. Expected: FAIL.
- [ ] **Step 3:** Implement; wire `SettingsStore` as described.
- [ ] **Step 4:** `swift build` (no warnings), `swift test` (all pass), `scripts/check-strings.sh` OK.
- [ ] **Step 5:** Commit `Add the home server tile case, off by default`.

### Task 4: SSH runner and monitor

**Files:** Create `Sources/PerformanceApp/SSHRunner.swift`, `Sources/PerformanceApp/HomeServerMonitor.swift`; Modify `MetricsEngine.swift` (`let homeServer = HomeServerMonitor()` beside `cloud`).

**Interfaces:**
- Consumes: `HomeServerProbe`, `HomeServerRules`, `HomeServerReading`, `ServiceCheck`, `HomeServerService`.
- Produces `enum SSHRunner { enum Failure: Equatable { case hostKeyUnknown, authFailed, unreachable, timedOut, other }; static func run(script: String, host: String, user: String, keyPath: String, timeout: TimeInterval) -> Result<String, Failure> }` building exactly the argument list in Global Constraints, validating host/user via `HomeServerRules` first (invalid → `.other` without launching), expanding a leading `~` in `keyPath`, returning `.other` if the key file does not exist, reading stdout fully before waiting, terminating the process at the timeout, and mapping ssh's stderr text (`Host key verification failed` → `.hostKeyUnknown`, `Permission denied` → `.authFailed`, `Connection refused`/`No route`/`timed out` → `.unreachable`) and exit 255.
- Produces `@MainActor final class HomeServerMonitor: ObservableObject` with `enum State: Equatable { case notConfigured, checking, loaded(Snapshot), failed(SSHRunner.Failure) }`, `struct Snapshot: Equatable { reading: HomeServerReading?; services: [ServiceResult]; failure: SSHRunner.Failure? }`, `struct ServiceResult: Equatable, Identifiable { service: HomeServerService; check: ServiceCheck }`, `@Published private(set) var state`, `@Published var host/user/keyPath/servicesText: String` each persisted in `UserDefaults` under `homeServer.host|user|keyPath|services` (no defaults except `keyPath` = `~/.ssh/id_ed25519`), `func poll() async` (every 30 s; when host/user are invalid sets `.notConfigured` and makes NO request, rechecking every 5 s), `func refresh() async` (runs the ssh probe and the HTTP checks concurrently; HTTP via an ephemeral `URLSession`, 3 s timeout, GET only, only to services returned by `HomeServerRules.services(fromSettingsText:host:)`; state assigned only when changed).
- Info.plist (`build_app.sh`, the heredoc at lines ~91-125): add `NSAppTransportSecurity` → `NSAllowsLocalNetworking` = true and `NSLocalNetworkUsageDescription` (add the localized text to all 7 `Resources/*.lproj/InfoPlist.strings`).

- [ ] **Step 1:** Implement per the signatures. (App-target I/O has no unit tests; keep logic in Core.)
- [ ] **Step 2:** `swift build` — no warnings; `swift test` still passes.
- [ ] **Step 3:** Safe self-check without a real server: a throwaway script (deleted afterwards, not committed) that calls `SSHRunner.run` with host `-oProxyCommand=x` and with an unset key path and asserts both return `.other` without launching a process. Report counts only; never print real hostnames or key contents.
- [ ] **Step 4:** Commit `Add the home server monitor`.

### Task 5: Tile, settings popover, strings, docs

**Files:** Modify `DashboardTiles.swift` (new `HomeServerTile`, plus its settings popover), `DashboardView.swift` (replace the Task 3 placeholder with `HomeServerTile(monitor: engine.homeServer, height: height)`), 7× `Localizable.strings`, `CHANGELOG.md`, `README.md`.

**Interfaces:** Consumes `HomeServerMonitor`, `HomeServerReading`, `HomeServerRules`. Produces `struct HomeServerTile: View { init(monitor: HomeServerMonitor, height: CGFloat) }`.

Layout (follow the Docker and Cloud tiles: `DashTile`, `\.dashScale`, `.task { await monitor.poll() }` on the tile only, `TimelineView(.periodic(from: .now, by: 30))` around the content that depends on the clock):
- `.notConfigured`: one note ("Set the host, user and key in the tile's settings. Nothing is requested until you do.") with the gear.
- Header: hostname, "Up 6d 8h" (localized formats, reuse the Cloud tile's duration formats if applicable) and load as "Load 0.41 per core" coloured by severity.
- Four compact rows: CPU load, Memory, Disk, Temperature (`—` when nil), each a short bar plus value, coloured with `DS.Severity.*` from `HomeServerRules.severity`.
- Services section: name, "Up · 12 ms · v1.42.2" or "Down" (words, not only colour).
- Containers section: "5 of 7 running", rows ordered by `orderedContainers`, problem ones amber with the status text; row count from `HomeServerRules.visibleRows`, with "+N more" using `String(format: String(localized: "+%d more"))`.
- `.failed(reason)`: a clear localized line per reason (host key unknown: "Connect to this host once from Terminal to trust its key"; auth failed; unreachable; timed out).
- Settings popover (gear): fields host, user, key path, a multi-line services box (placeholder `Plex | http://192.168.1.10:32400/identity`), and a note saying it connects only to that host, key-based, read-only.
- Rows: `.accessibilityElement(children: .combine)`; include the section name in each row's label.

Docs: CHANGELOG bullet after the Cloud bullet and README tile list: off by default (turn it on in Settings → Panels, then set host/user/key), what it shows, that it spawns `/usr/bin/ssh` with a fixed read-only script and makes HTTP GETs only to the host you set, never changes anything, stores no password, needs a one-time Terminal connection to trust the host key. Re-read every README/CHANGELOG sentence that promises "no network"/"nothing leaves your Mac" and make it truthful (this tile is the stated exception, off by default).

New localized keys (all 7 languages, grep first, reuse existing ones): the note and failure lines above, `Load`, `Memory`, `Disk`, `Temperature` (reuse if present), `Services`, `Containers`, `%d of %d running`, `Up %@`, `Down`, `Host`, `User`, `Key path`, settings texts, and the Info.plist usage description if not done in Task 4.

- [ ] **Step 1:** Implement the tile, popover and switch case; add strings in all 7 languages with proper translations.
- [ ] **Step 2:** `scripts/check-strings.sh` OK; `swift build` no warnings; `swift test` all pass.
- [ ] **Step 3:** Launch the app (use the `run` skill). Verify by actually looking, or say plainly what you could not see: tile is absent from the dashboard by default and shown in Settings → Panels as hidden; after showing it and leaving host/user empty, it makes no network request (check with `lsof -i -n -P | grep PerformanceApp` or `nettop`); with host/user set via the popover to the user's own server it shows data. Do NOT write the user's real host/user/key into any committed file; to try it, enter values in the running app only.
- [ ] **Step 4:** Docs per above.
- [ ] **Step 5:** Commit logically: `Add the Home server tile`, `Translate the Home server tile`, `Document the Home server tile`.
