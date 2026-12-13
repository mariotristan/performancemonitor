# Cloud accounts tile: design

## Intent
A dashboard tile that shows which cloud CLI profiles (AWS, Azure, Google Cloud) are
logged in right now, so the user can see at a glance what is active and what has expired.
Modelled on how Oh My Posh reads these tools: local files only, no CLI calls.

## Goals
- One "Cloud" tile with a section per provider that has config on this Mac.
- Per profile: name, region/project/subscription, and a status: active (with time left),
  expired, or static keys (no expiry to report).
- Read-only, offline, no spawned processes. Reads on a background task, only while the
  dashboard is open and the tile is visible, same as the Docker tile.
- A provider with no config shows a "not configured" state.

## Non-goals
- Running `aws`, `az` or `gcloud`, or any network call.
- A "Verify" button that calls the CLIs (possible follow-up).
- Switching profiles or logging in/out.

## Anti-goals
- Never read, log, store or display tokens, access keys or secrets. Never open
  `~/.aws/credentials`. Cache files are parsed for expiry fields only.

## Constraints
- Follows the Docker tile layout: monitor in `MetricsEngine`, tile in
  `DashboardTiles.swift`, entries in `DashboardTileInfo.swift` / `DashboardView.swift`,
  pure parsers + tests in `PerformanceAppCore`, strings in all 7 localizations,
  CHANGELOG and README entries.
- Cache file formats are not public contracts: parsing must fail soft to "unknown".

## Approaches considered
- **A. Read local config + session caches, expiry only (chosen).** Fast, offline.
  Trade-off: fragile formats, Azure status is best-effort.
- B. Run the CLIs per profile. Accurate but slow, networked, can open a browser.
- C. Hybrid (A live, B on demand). A is the first step toward it.

## Design
- **AWS:** parse `~/.aws/config` (`[profile X]`, `[default]`, `[sso-session Y]`). Profiles
  with `sso_session`/`sso_start_url` take status from `~/.aws/sso/cache/*.json`
  `expiresAt` matched on `startUrl`. Others show "static keys".
  Env vars like `AWS_PROFILE` are not used (a GUI app does not inherit the shell's).
- **Azure:** `~/.azure/azureProfile.json` (strip BOM): subscription name, tenant, user,
  default flag. Signed-in status is best-effort from the MSAL cache; otherwise "unknown".
- **GCP:** `~/.config/gcloud/active_config` and `configurations/config_*` (INI): account,
  project, region. Status from the token expiry in `access_tokens.db`.
- Pure parsers take file contents and a clock, return value types; the monitor does I/O.
- Refresh about every 30 s.

## Left to the builder
Exact row layout and colours (follow Docker tile), SQLite reading method for gcloud,
how to find the MSAL expiry, wording of the strings.
