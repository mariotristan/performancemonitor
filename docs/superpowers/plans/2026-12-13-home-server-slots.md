# Home Server Slots Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Four independent Home server tiles ("Home server", "Home server 2/3/4"), each with its own monitor and saved settings, all off by default; plus a per-tile Name and a clear "Key file not found" message.

**Architecture:** Add three `DashboardTile` cases (`homeServer2...4`) so the existing order/hidden/`knownTiles` logic hides them for fresh AND existing installs. Core gets a tiny slot helper (settings-key prefix, slot number). `MetricsEngine` holds an array of four `HomeServerMonitor(slot:)`; `DashboardView` maps each tile case to its monitor. Slot 1 keeps its existing `homeServer.*` keys.

**Tech Stack:** Swift 6.3, SwiftUI, Swift Testing.

**Spec:** `docs/superpowers/specs/2026-12-13-home-server-slots-design.md`

## Global Constraints

- Every slot is **off by default** (fresh installs and installs with saved tile prefs); a hidden or unconfigured slot makes no SSH or HTTP request; slots share no state or settings.
- Settings keys: slot 1 `homeServer.<field>` (unchanged, existing installs keep working); slots 2-4 `homeServer2.<field>` ... `homeServer4.<field>`; fields `host`, `user`, `keyPath`, `services`, `name`.
- Do not change what runs on a server, the ssh argument list, validation, redirect refusal, or any SSH/HTTP safety rule.
- Strings in all 7 languages (`Sources/PerformanceApp/Resources/{en,de,es,fr,ja,nl,zh-Hans}.lproj/Localizable.strings`), proper translations; `scripts/check-strings.sh` OK.
- No real host, IP, user or password of the user's in any committed file (use `media-box`, `192.168.1.10`, `alex`).
- Run tests with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test`; build with `swift build` and no warnings.
- **No Claude attribution in commit messages.** Branch `home-server-slots`; commit locally; never push; leave no app process running.

## Review Focus

- Existing install with saved prefs (`dashboard.hiddenTiles` lacking the new tiles, `dashboard.knownTiles` listing the old 7): the three new slots start hidden; once shown they stay shown.
- Slot isolation: setting host on slot 2 does not change slot 1's `homeServer.host`; key prefixes cannot collide (`homeServer.host` vs `homeServer2.host`).
- Slot 1's existing settings still load (no migration step needed).
- A hidden slot's tile is not built, so its monitor never polls; the engine creating four monitors starts no timers or requests.
- Name edge cases: empty, whitespace-only, very long, containing newlines: tile title falls back to the default / is single-line and truncated.
- Key file missing (typo) gives the new message, not the generic one; invalid host/user still gives the generic one.

---

### Task 1: Four slots wired end to end (default titles)

**Files:** Modify `Sources/PerformanceAppCore/DashboardTileLayout.swift`, `Tests/PerformanceAppCoreTests/DashboardTileLayoutTests.swift`; create `Sources/PerformanceAppCore/HomeServerSlot.swift` and `Tests/PerformanceAppCoreTests/HomeServerSlotTests.swift`; modify `Sources/PerformanceApp/HomeServerMonitor.swift`, `MetricsEngine.swift`, `DashboardView.swift`, `DashboardTileInfo.swift`, `DashboardTiles.swift` (only the call sites needed to compile), 7× `Localizable.strings`.

**Interfaces:**
- Produces in Core: `DashboardTile` cases `homeServer2, homeServer3, homeServer4` appended after `homeServer`; `isOffByDefault` true for all four home-server cases; `public var homeServerSlot: Int?` (1...4 for those cases, nil otherwise).
- Produces `public enum HomeServerSlot { public static let count = 4; public static func keyPrefix(slot: Int) -> String` (`"homeServer"` for 1, `"homeServer2"` ... for 2-4; for an out-of-range slot returns `"homeServer"` clamped into 1...4); `public static func tile(forSlot slot: Int) -> DashboardTile?` }`.
- Produces `HomeServerMonitor.init(slot: Int)` (the old `init()` removed); its settings keys come from `HomeServerSlot.keyPrefix(slot:)` + `".host"|".user"|".keyPath"|".services"`; `let slot: Int`.
- `MetricsEngine`: replace `let homeServer = HomeServerMonitor()` with `let homeServers: [HomeServerMonitor] = (1...HomeServerSlot.count).map { HomeServerMonitor(slot: $0) }`.
- `DashboardView`: each of the four home-server cases renders `HomeServerTile(monitor: engine.homeServers[slot - 1], height: height)` using `tile.homeServerSlot`.
- `DashboardTileInfo`: titles `String(localized: "Home server")`, `"Home server 2"`, `"Home server 3"`, `"Home server 4"` (add the 3 new keys, translated, to all 7 files; a trailing number is acceptable in every language); same icon `server.rack` and colour `DS.Accent.disk` for all four.

- [ ] **Step 1: Write failing tests**: `HomeServerSlotTests`: `slotOneKeepsTheOriginalKeys` (`keyPrefix(slot: 1) == "homeServer"`), `otherSlotsHaveDistinctPrefixes` (2...4 → `homeServer2`...`4`, all four unique, none a prefix-collision of another's `+ ".host"` key), `outOfRangeSlotIsClamped`, `tilesMapToSlots` (each home-server tile's `homeServerSlot` is 1...4 in order; other tiles nil; `tile(forSlot:)` round-trips). Update `DashboardTileLayoutTests` expectations for the three new last cases and add: `allHomeServerSlotsAreOffByDefault`, `upgradeHidesTheNewSlots` (`hidden(storedHidden: ["docker"], knownTiles: <the 7 old raw values>)` contains `.homeServer2/3/4` but not `.homeServer`... NOTE: with those known tiles `.homeServer` is known, so it is NOT hidden; assert exactly that), `aShownSlotStaysShown` (known includes all, storedHidden empty → empty set).
- [ ] **Step 2:** Run `swift test --filter "HomeServerSlotTests|DashboardTileLayoutTests"`. Expected: FAIL (compile errors).
- [ ] **Step 3:** Implement the Core pieces, then the app wiring above; the existing `HomeServerTile`/`HomeServerSettings` keep working unchanged against a monitor passed in.
- [ ] **Step 4:** `swift build` (no warnings), full `swift test`, `scripts/check-strings.sh` OK.
- [ ] **Step 5:** Commit `Add four home server slots`.

### Task 2: Name, key-not-found message, strings, docs

**Files:** Modify `HomeServerMonitor.swift`, `SSHRunner.swift`, `DashboardTiles.swift` (`HomeServerTile`, `HomeServerSettings`), 7× `Localizable.strings`, `CHANGELOG.md`, `README.md`; Core test in `Tests/PerformanceAppCoreTests/HomeServerSlotTests.swift`.

**Interfaces:**
- Produces in Core `HomeServerSlot.displayName(custom: String, defaultTitle: String) -> String`: trims whitespace and newlines, collapses internal newlines to a single space, truncates to 40 characters; returns `defaultTitle` when the result is empty.
- `HomeServerMonitor`: `@Published var name: String` persisted under `<prefix>.name` (default empty) and `func displayName(default: String) -> String` using the Core function.
- `SSHRunner.Failure` gains `case keyNotFound`; `SSHRunner.run` returns `.failure(.keyNotFound)` when the key path is non-empty, valid in shape, and the file does not exist or is a directory (host/user invalid, empty key path, a leading `-` or NUL stay `.other`).
- `HomeServerTile`: `DashTile` title is the monitor's display name (default title chosen by slot: `String(localized: "Home server")` for slot 1, and the localized `"Home server 2"`... for the rest); `failureLine` maps `.keyNotFound` to the new localized message "Key file not found. Check the key path in the tile's settings."
- `HomeServerSettings`: a **Name** field (placeholder: the default title) above Host, bound to `monitor.name`; add the keys `Name`, the new failure message and any placeholder text to all 7 languages.

- [ ] **Step 1: Write failing tests** `displayNameFallsBackWhenEmpty`, `displayNameTrimsAndSingleLines` (`"  NAS\nbackup  "` → `NAS backup`), `displayNameIsTruncated` (60 chars → 40), `whitespaceOnlyNameUsesDefault`.
- [ ] **Step 2:** Run `swift test --filter HomeServerSlotTests`. Expected: FAIL.
- [ ] **Step 3:** Implement Core function, monitor `name`, `keyNotFound` in `SSHRunner`, tile title, failure line, settings Name field, strings in all 7 languages.
- [ ] **Step 4:** `swift build` (no warnings), full `swift test`, `scripts/check-strings.sh` OK. Throwaway check (deleted afterwards): `SSHRunner.run` with a valid host/user and a nonexistent key path returns `.keyNotFound` without launching ssh (no ssh child process), while an invalid host still returns `.other`.
- [ ] **Step 5:** Docs: CHANGELOG bullet after the Home server bullet and README (tile count, Home server paragraph): four slots, each off by default, each with its own host/user/key/services/name, nothing is requested for a slot until it is shown and configured, plus the key-not-found message. Keep every "no network"/"nothing leaves your Mac" sentence true.
- [ ] **Step 6:** Commit `Name home servers and explain a missing key file`, then `Document the home server slots`.
