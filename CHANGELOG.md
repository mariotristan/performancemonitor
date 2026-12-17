# Changelog

## Unreleased: Eleven new dashboard tiles, a full screen button and the Wi-Fi name

**Added**
- **A Speed Test tile on the dashboard.** It does nothing until you click **Run test**. It then measures download, upload, idle latency and responsiveness using macOS's own `networkQuality` tool (about 20 seconds, using Apple's test servers), shows the result with the time it was taken, and keeps the last 30 results, on this Mac only, so you can see a trend. The tile charts download speed over those runs, lists the last three on a taller tile, and a trash button clears them. A test still only runs when you click it. While it runs, a dial follows your live download speed with the upload beside it and a progress bar underneath; **Cancel** stops it. It is on the dashboard only, not in the overview.
- **A Services tile on the dashboard.** It shows whether GitHub, Azure, AWS and Google Cloud are reporting an outage, read from each provider's public status feed (GitHub's status API, Azure's RSS feed, AWS Health's current events, Google Cloud's incident list). It checks when the dashboard opens and every five minutes while it is open, and the refresh button checks at once. A feed that cannot be read shows "Couldn't check", never a green dot.
- **An AI Usage tile on the dashboard.** GitHub Copilot's credits (used, included, left, and when they reset) come from GitHub with a token you paste in the tile's settings, kept in the Keychain. Claude Code shows the tokens it has used today and this month, read from its own log files on this Mac, plus a spending limit you type in and update by hand. Both are labelled for what they are: the Copilot endpoint is undocumented and may change, and the Claude token counts cover this Mac only.
- **An Ollama tile on the dashboard.** It shows whether a local Ollama server is running and its version, which models are loaded in memory right now (parameters, quantization, size, how much sits on the GPU, and when each unloads), and how many models are installed. It checks every five seconds while the dashboard is open, only ever reads from Ollama's local API, and never starts, stops or loads anything. The address defaults to 127.0.0.1:11434 and can be changed in the tile's settings.
 AWS and Google Cloud list incidents worldwide, so a row can be amber or red for a region you do not use.
- **A GitHub tile on the dashboard.** It lists the GitHub accounts the GitHub CLI is signed in to and marks which one is active, using `gh auth status`; an account whose token no longer works shows "Token invalid". It runs only that read-only command every five minutes while the tile is showing (and when you press its refresh button), never switches account and never reads or keeps a token. `gh` asks GitHub whether each token is still valid, so this tile makes a request to GitHub. It needs the GitHub CLI installed (Homebrew or `/usr/local/bin`).
- **The distro's logo in the Home server tile.** The tile reads `/etc/os-release` with the same read-only SSH check and shows the logo of the distribution (Ubuntu, Fedora, Debian, Arch, Mint, openSUSE, Red Hat, CentOS, Rocky, AlmaLinux, Alpine, Raspberry Pi OS, NixOS, Kali, Manjaro, Pop!_OS) beside the host name. Derivatives show their family's logo, and anything else gets the generic Linux one. The logos come from Simple Icons (CC0); the names and logos belong to their owners.
- **Click a dashboard tile to see all of it, over the dashboard.** Clicking a tile no longer opens a separate window: the metric panels (CPU, Memory, Disk, Network, GPU, Thermal, Battery, Bluetooth) show their full detail in an overlay, and every other tile opens enlarged. Esc, the close button or a click outside closes it. The menu bar popover still opens windows. Inside an overlay, the left and right arrow keys (or the arrows in its corner) move to the previous or next tile in the dashboard's order, wrapping at the ends.
- **Every disk in the Home server tile.** It lists each mounted disk with its own usage bar (system mounts and duplicates left out) instead of only `/`. The overlay adds the OS, kernel, processor, load over 1, 5 and 15 minutes, memory, swap, IP addresses, every temperature sensor and each container's image, all from the same read-only SSH check.
- **Hide or rename a disk in the Home server tile.** The tile's settings have a new Disks section listing the mounts from the last check, each with a Show toggle and an optional name, per server. A hidden disk is left out of the tile and the overlay, and if you hide them all the root disk still shows. A disk that is unplugged keeps its setting. It is stored only on this Mac, and needs no new request.
- **Services feeds checked against the live providers.** AWS incidents now show the latest update text instead of the generic "Region Availability", and a Google Cloud incident whose `end` is null or empty still counts as open. The AWS, Google Cloud, GitHub and Azure (empty feed) parsers, the Ollama reader (checked against Ollama 0.40.21, including the year-2319 expiry that means "keep loaded") and the Claude Code log reader are now pinned to captures of the real feeds, API and logs. A Google Cloud incident named "Multiple Products" now lists the products it affects, and the AI Usage help says that a classic GitHub token works for Copilot (a fine-grained one is unconfirmed) and which tokens the Claude counts include and that they will not match Anthropic's figures.
- **Home server history charts.** The Home server overlay now charts CPU load per core, memory and temperature over the last hour or so (a check every 30 seconds, up to 120 points). The history lives in memory only and is cleared when the host, user or key changes; a failed check adds no point, and a long gap such as the Mac sleeping starts a new line instead of drawing across it. No new requests: it uses the same read-only SSH check.
- **Home server alerts.** Three opt-in notifications in Settings → Alerts, each off by default: a disk reaching 95% full (it only alerts again after dropping below 92%, with an optional extra warning at 85%; disks you hid in the tile's settings are ignored), a container that is restarting, unhealthy or has exited for two checks in a row (containers already exited when checking began are ignored), and a server that fails three checks in a row (with a "back" notice when it answers again). Turning one on makes the app connect over SSH to the home servers you have set up every 30 seconds, even with the dashboard closed; with all three off nothing is contacted while the dashboard is closed.
- **Incident details in the Services overlay.** Each provider lists its open incidents with the feed's description, when they began and a link where the feed has one.
- **Dashboard polish.**
  - The Thermal tile now judges the battery temperature by the battery's own scale instead of the CPU's, so a warm battery is no longer shown green.
  - The Disk tile says "Read" and "Write" instead of "R" and "W", and the fan speed unit is translated.
  - Hovering a bar in the CPU tile's per-core strip shows that core's usage, and VoiceOver reads every core.
  - The Public IP row says "Off" when the lookup is switched off in Settings, instead of "Looking up…" for ever (dashboard and overview).
  - The dashboard drops out of "Keep on top" while it is full screen and goes back to it on leaving.
  - A **Full screen** button in the dashboard header, next to "Keep on top", switches to full screen and back (it reads "Exit full screen" while you are in it). The green window button and Ctrl+⌘+F still work.
  - **The Wi-Fi name in the Network tile.** macOS hides the name of the Wi-Fi network from apps until Location Services is allowed for them, so the tile now shows a **Show Wi-Fi name** button. Clicking it asks for that permission; once allowed, the tile shows "Network: <name>". If you said no, it points you to System Settings instead. Nothing is asked until you click, and the app never reads, uses or stores your location.
  - The Cloud and Home server tiles list every profile, service and container: when they do not all fit the tile they scroll, instead of ending in "+N more". The CPU row in the Home server tile no longer cuts off "Load 0.38 per core".
  - The Services tile's footer ("Each provider's own status page · checked …") no longer spills over the tile's border when the four rows are tall; the rows scroll instead.
  - VoiceOver: each tile is announced by name, panel tiles read as one button, label and value pairs are read together, and the speed test figures say "Download" and "Upload" instead of the arrow symbols.
- **A Docker tile on the dashboard.** It shows whether a Docker engine is running (Docker Desktop, Colima or OrbStack, or a socket path you set in the tile's settings), how many containers there are, and up to six of them with image, CPU and memory, busiest first. It reads the engine's own unix socket with read-only GET requests, so it makes no network request, never starts or stops anything, and does not need the `docker` command. CPU is worked out between two of its own checks, so it reads "—" for the first five seconds. It checks every five seconds while the tile is showing; with no engine it says "Docker not found". Like the other tiles it can be hidden or moved in Settings → Panels.
- **A Cloud tile on the dashboard.** It shows which AWS, Azure and Google Cloud CLI profiles are logged in, with "2 of 3 active" per provider, how long each session has left, and "Expired" or "No expiry info" where that applies. It is read only from the CLIs' local config and session-cache files, so it makes no network request, never runs `aws`, `az` or `gcloud`, never opens `~/.aws/credentials`, keeps only the expiry time from cache files and never stores or shows a token. It refreshes every 30 seconds while the tile is showing. Azure shows only "Signed in" (or "Unknown" when its token cache is missing), because its cache has no usable expiry. Profiles that exist only in `~/.aws/credentials` are not shown. For Google Cloud, "Expired" means the cached access token has expired, which `gcloud` renews on its own the next time it is used. Like the other tiles it can be hidden or moved in Settings → Panels.
- **A VPN tile on the dashboard.** It shows whether a VPN tunnel is up and its address, and whether GlobalProtect and Netskope are installed and running. It reads only the list of running apps and the Mac's own network interfaces every five seconds while the tile is showing. It never opens the clients' logs or settings, launches no process and makes no network request. Like the other tiles it can be hidden or moved in Settings → Panels.
- **A Home server tile on the dashboard, off by default.** Turn it on in Settings → Panels, then set the host, user and key path (and, if you like, services to check, one `Name | URL` per line) in the tile's settings. It shows the server's name and uptime, load per core, memory, disk and temperature, whether each service answers (Up with its response time and version, or Down), and which Docker containers are running, with restarting, unhealthy and stopped ones first. **Until it is on and the host and user are valid, it makes no request and starts no process.** When it is on and showing, every 30 seconds it runs `/usr/bin/ssh` with a fixed read-only script and makes HTTP GET requests only to the host you set. It never changes anything on the server, stores no password (it uses your SSH key, which stays in `~/.ssh`), does not follow HTTP redirects, and needs you to connect once from Terminal so the host key is trusted (`StrictHostKeyChecking=yes`). If it cannot connect, the tile says why.
- **Up to four home servers, each with its own name.** Settings → Panels now has Home server, Home server 2, 3 and 4, each off by default with its own host, user, key path, services and an optional Name (shown as the tile's title). Nothing is requested for a slot until it is shown and configured, and slots share no settings. If the key path points to a file that does not exist, the tile now says "Key file not found. Check the key path in the tile's settings." instead of a generic message.
- **An optional GitHub Copilot item in the menu bar** (Settings → Menu Bar, off by default). It shows the share of your credits used (`Copilot 87%`) or the credits left (`Copilot 2.5K left`), turns amber from 75% used and red from 90% when "Colour when above alert threshold" is on, and shows `Copilot ?` rather than an old number if the last check failed. It uses the token you pasted in the AI Usage tile and is greyed out until there is one. **While it is on, the app asks GitHub for your credits every 15 minutes, even with the dashboard closed**; turn it off and that stops. It is not offered in the first-run tour.
- **The new tiles and alerts are translated.** The Speed Test, Services, AI Usage and Ollama tiles, their settings and the new notifications now appear in German, Spanish, French, Japanese, Dutch and Simplified Chinese instead of English. Wording that was built in the app's core code (how long until a model unloads, the incident count) is now built where it can be translated, and phrased without plurals so it reads correctly in every language. A new check, `scripts/check-strings.sh`, runs in CI and fails if any language is missing a string or changes its placeholders.
- **Hide and reorder the dashboard-only tiles.** Settings → Panels has a new "Dashboard-only tiles" section: Speed Test, Services, AI Usage, Ollama, Docker, Cloud and Home server each get a card you can drag to reorder and an eye to hide, remembered between launches. A hidden tile is not drawn at all, so it makes no requests. The grid reflows to however many tiles are showing. They still never appear in the popover.
- **Optional alerts for the Services, AI Usage and Ollama tiles** (Settings → Alerts → Dashboard tile alerts). All three are off by default: a cloud provider moving to a problem or an outage, Copilot credits reaching a threshold you choose (90% by default, once per reset period), and a local Ollama server that was running going quiet. A provider must be worse on two checks in a row before you are told (and you are told when it recovers), a feed that cannot be read is never treated as an outage, and Ollama needs two missed checks after having been seen running. **Each alert you turn on keeps checking in the background, even with the dashboard closed**: providers every five minutes, Copilot every ten, and Ollama every 30 seconds against your own server. With all three off, nothing is requested while the dashboard is closed.

## v1.6.0: The dashboard *(2026-12-12)*

**Added**
- **A new app icon.** A glowing ring gauge with a rising sparkline, in the dashboard's colours, replaces the signal bars.
- **A dashboard window with every metric at once.** Open it with the grid button at the top of the overview. It is a normal window, so it has the full-screen button and can take a whole display, which suits a second monitor. CPU, Memory, Disk, Network, GPU and Displays, Thermal, Battery and Bluetooth each get a tile with a full chart, the numbers behind it, and for CPU and Memory the three biggest processes. The grid follows your panel order and hidden panels, fills the window without scrolling at normal sizes, and everything scales up as the window grows so it can be read from across a desk.
- **It remembers where you left it.** It reopens on the same display at the same size, and "Keep on top" holds it above other windows while it is not full screen. It follows your theme. Clicking a tile opens that metric's detail window.
- **Made for 4K.** The dashboard scales up to 2.6× so a 3840×2160 display at native size is filled and readable, and so is the usual 1920×1080 Retina setting. Padding, corners, axis labels, the Wi-Fi bars and the device battery pills grow with it, and the number of process rows follows the room there is.
- The little floating panel is unchanged. It is still the one that stays visible over another app's full-screen window; the dashboard is not, because a full-screen window gets its own Space.

**Changed**
- Closing a detail window no longer switches off sampling the dashboard still needs, and the other way round. Sampling for a metric runs while any window is showing it.

## v1.5.0: A dashboard look *(2026-12-11)*

**Added**
- **Developer themes.** Settings → General has a new Theme section with Dracula, Monokai, Tokyo Night, Nord, One Dark, Catppuccin, Gruvbox, Solarized, GitHub and Rosé Pine, plus Default, which is the look above. A theme applies at once to every window. The five dark-only themes always make the app dark, and the Appearance setting says so; themes that have a light side (Catppuccin, Gruvbox, Solarized, GitHub, Rosé Pine) follow System, Light or Dark as before. The palettes are approximations of the published ones, nudged only where a colour would have been hard to read.

**Changed**
- **A new look, everywhere.** Layered near-black surfaces, one accent colour per metric, a large figure on every card, and glowing history lines with a dot on the current reading. The overview, the floating panel, all eight detail windows, Settings, the welcome tour and the History window share one design, so they no longer look like different apps.
- **Thermal and Battery cards match the rest.** They had been plain text; they now lead with a large figure like CPU and Memory do (the hottest sensor, the charge level).
- **Dark is the default for new installs.** If you have used the app before and never chose an appearance, nothing changes for you. System, Light and Dark all still work, and the Appearance setting is where it was.
- Numbers roll instead of snapping when they change, and cards respond to the pointer. Both are switched off under *Reduce motion*.
- The overview is a little taller (about 50 points) to make room for the larger figures.

**Fixed**
- **Clicking the Dock icon did nothing.** With no window open it now opens the overview, the same one the menu bar icon and the shortcut open. If a window is already open, it is brought forward as before.

No change to what is measured. With every window closed, idle CPU is unchanged: 1.2% before and after on an M3 Pro, measured interleaved over three 90-second runs each. The overview itself, with its number animations, was not measured while open.

## v1.4.0: Memory, measured properly *(2026-12-06)*

**Fixed**
- **Memory used was wrong, in both directions.** The sampler counted file-backed pages the system can reclaim at any moment as used, and left compressed memory out of the total entirely. It now reports app memory plus wired plus compressed, which is what Activity Monitor shows. Which way your figure moves depends on your Mac: one with a lot of file cache will read lower than before, one with a lot of compressed memory will read higher. Fixed by [@szkocot](https://github.com/szkocot) in [#14](https://github.com/inequitas/performancemonitor/pull/14).
  - Your memory history will show a step where the old figure stops and the corrected one begins, and the weekly summary will average across that boundary for a week. Nothing is wrong; the readings on either side were measured differently.
  - `snapshot.json` is now schema 2, because `memoryUsedGB` and `memoryPercent` report a different quantity under the same name.

**Added**
- **Switches for the warnings.** One master switch turns off every performance alert at once: the overview warnings, the notification alerts and the menu bar threshold colours. The overview warnings can also be turned off on their own, or per topic, so a machine that is always warm does not have to say so forever. Notification settings, the weekly summary and update notices keep their own controls, and the JSON file still reports everything.

## v1.3.1: A readable menu bar, and one feature withdrawn *(2026-10-02)*

**Fixed**
- **The menu bar readout was unreadable on a light menu bar.** It was drawn as a white, non-template image, so it stayed white whatever the bar looked like, and it never followed a theme change. It is now drawn the way system status items are, which lets macOS retint it per menu-bar appearance. Reported and fixed by [@aleksanderprokofiev-cmd](https://github.com/aleksanderprokofiev-cmd) in [#13](https://github.com/inequitas/performancemonitor/pull/13).

**Removed**
- **Shortcuts actions.** 1.3.0 listed three of them and none ever ran. macOS found them, so they appeared in Spotlight and in the Shortcuts app, but refused to connect when one was run, reporting that Shortcuts "couldn't communicate with the app". In the system log the connection fails right after macOS reports it cannot find a Team ID for the app, which it does not have: it is ad-hoc signed rather than signed with an Apple Developer ID. That is the most likely cause, though without a Developer ID to test against it is not proven. They were announced on the strength of having been found, without anyone having run one. They can come back if the app is ever signed with a Developer ID.

The JSON file of current readings is unaffected and remains the way to get these numbers into another tool.

## v1.3.0: Names, not numbers *(2026-08-07)*

**Knowing what you are looking at**

- **A process glossary.** 231 entries explaining what a process actually is, in all seven languages. `oahd` reads as Rosetta, `ecosystemd` as Continuity, `mds_stores` as Spotlight indexing, `wdavdaemon_unprivileged` as Microsoft Defender. Each row shows the readable name, with a tap for the full explanation and the raw name. Chosen by measuring what a real machine runs rather than by guessing: 20 of the top 20 processes in the CPU list are now named, and 40 of 40 in the memory list.
- **An app and its helpers are one row.** Chrome, Electron apps and Xcode spawn a helper per tab, window or compile job, and each looks unremarkable while together they account for most of the machine. Firefox with 17 processes is one row adding up to 8.6% rather than seventeen rows of nothing much. Rows open to show the individual processes, and quitting a group reaches all of them.
- **A plain-language verdict**, at the top of the overview. Not just what is happening but what it means and what you can do: high memory use is normal and only matters once the machine starts paging, and the line says so.

**New windows on the machine**

- **Shortcuts actions.** Read one metric, ask how the Mac is doing in words, or name the busiest app. Enough to build the automations people ask for without this app growing a scheduler. *These did not work and were removed in 1.3.1; see there.*
- **A JSON file of the current readings**, for SwiftBar, xbar and SketchyBar. Off by default, written at most every five seconds, deleted when you turn it off.
- **Listening ports and open connections** in the Network window. Read-only; blocking is a firewall's job.
- **Sleep, wake and throttling marked on the history graphs**, so an hour of high CPU has an explanation next to it. Wake reasons are named only where the system log says something you can check.
- **A floating panel** that stays visible over full-screen apps, for watching temperature during a game or a render.
- **Watts in the menu bar**, and **a weekly summary on Monday morning**. Both off by default.

**Lighter, and measured**

- GPU utilisation was copying the accelerator's entire property dictionary to read one key. Asking for just that key is 64 times cheaper.
- Bluetooth was running `system_profiler` every 25 seconds whether or not anything showed Bluetooth.
- Idle CPU went from 2.29% to 1.86% on an M3 Pro, measured back to back. The spread between runs went from 1.20 to 0.08 points, which matters as much as the average: what was removed was the bursty work.

**Fixes**

- The first click in an unfocused window now does what it was aimed at, instead of only bringing the window forward.
- "Out of memory" no longer appears on a Mac with a third of its memory free. Swap in use is a standing total left over from whenever memory was last tight, not a description of now; the machine has to actually be paging.
- `ps` was truncating process names to 16 characters, which turned three different WebKit helpers into one name.
- Bluetooth permission is asked for at launch again, not when the overview is first opened.

## v1.2.0: Deeper into the chip, lighter than ever *(2026-07-30)*

**Deeper into the chip**
- **Per-component power draw**: CPU, GPU, Neural Engine and memory wattage read separately, on top of the total system power that 1.1.0 added. Useful now that running models locally is normal; Activity Monitor doesn't show this.
- **Per-process disk I/O**: a "Top Disk Usage" list in the Disk window, so a disk that will not stop rattling is finally explainable. Covers processes running under your own user account, which the window says plainly.

**A proper first run**
- **Guided tour**: a five-step walkthrough on first launch that explains the app and sets it up as you go, including a live preview of the menu bar that renders with the real drawing code. Reachable again later from Settings → About.

**Menu bar**
- **Fixed-width values** so items stop jittering and neighbouring icons stop shifting around, which matters if you use a menu bar manager.
- **Compact mode** that combines every enabled metric into a single menu bar item.
- Drag-reordering in Settings is now keyboard-accessible, contributed by **@Borisserz**.

**Lighter again**
- Closed windows now tear their content down instead of quietly carrying on. A detail window that had been opened once kept re-rendering for the rest of the session, which by itself roughly doubled idle CPU and never dropped back. The History window also kept re-querying its database every ten seconds after being closed.
- The latency probe now only runs while the Network window is open. It was firing a request at an external host every five seconds for the entire session, for a number nothing was displaying.
- History rows are batched to disk once a minute rather than written on every tick.
- Measured on an M3 Pro: roughly 4.2% idle CPU before these changes, roughly 2.2% after, both after a detail window had been opened and closed. `scripts/benchmark.sh` reproduces it.

**Also**
- `scripts/test.sh` runs the test suite on machines with only the Command Line Tools installed, where a bare `swift test` cannot find swift-testing.
- A security policy and a code of conduct.

## v1.1.0: Deeper, lighter, multilingual *(2026-07-24)*

**New metrics**
- **Power draw in watts**: total system power (from the SMC) plus battery charge/discharge wattage.
- **SSD wear level**: percentage used, total bytes written, and power-on hours, read from the drive's NVMe SMART data (no root needed).
- **Network data usage**: today / this week / this month totals for download and upload.

**Look back in time**
- **History window**: graphs from the last hour up to 30 days, with min/avg/max bands, backed by an efficient on-disk store. Includes a "last 7 days" summary.

**Smarter & clearer**
- **Sustained alerts**: CPU/GPU/memory alerts now only fire when a threshold stays crossed for a duration you set, instead of on every brief spike.
- **Menu bar threshold colouring**: a menu bar value turns orange/red when it goes over your alert threshold.
- **Personal Hotspot** is detected and shown with its own icon.

**Now in your language**
- **7 languages**: English, Dutch, German, French, Spanish, Simplified Chinese, and Japanese, with an in-app language switcher.

**Lighter than ever**
- **Idle CPU cut by ~80%** (roughly 13% → 2.5% on an M3 Pro): the popover and detail views stop doing layout work when closed, full sensor sampling only runs while the Thermal window is open, and the app's scene no longer re-renders on every tick.

**Also**
- **About tab** in Settings with links to the website, source code, and ways to support the project.
- **Beta channel** opt-in directly in Settings, with a one-click way back to the stable release.
- Fixed the public IP not updating after switching networks (e.g. Wi-Fi → Personal Hotspot).
- First community contribution: the Bluetooth parser was refactored by **@jaideepkathiresan**. Thank you! 🙏

## v1.0.0: First stable release *(2026-07-19)*
- **Signed auto-updates**: updates downloaded in-app are now cryptographically verified with an Ed25519 (Curve25519) signature before the archive is unpacked or its quarantine flag is cleared. Because this app has no Apple Developer ID and is not notarised, this signature check is what stands in for Gatekeeper's trust guarantee. Downloads are also restricted to trusted GitHub hosts (`github.com`, `objects.githubusercontent.com`).
  - **Transition note:** this is the **first signed** release, and it ships both the verifying client and its own signature. Older installed clients (which predate this change) will still install this release without verifying, since their code has no verification step. From the release **after** this one, verification is effectively enforced everywhere: every client in the field verifies, and any update whose signature is missing or invalid is refused. Each release must upload both `PerformanceApp.zip` and `PerformanceApp.zip.sig`.
- **Beta update channel**: `1.x.y-beta.N` builds are published as GitHub pre-releases and are only offered to installs of the separate "Performance Monitor Beta" app (own bundle ID, own settings, badged icon). Stable installs can never be offered a beta; beta installs are offered newer betas and the next stable.
- **Big internal restructure**: the monolithic metrics engine was split into a thin coordinator with per-domain samplers, a settings store, a history store, and pure parsing/formatting logic in a separate library covered by a test suite (88 tests, from zero).
- **Lower own footprint**: process lists (`ps`/`nettop`) are only sampled while a window that shows them is actually visible (max every 3 s), and all IOKit/mach reads moved off the main thread. The app no longer spawns helper processes every second while idle in the menu bar.
- **First-run onboarding**: a one-time welcome window explains the menu bar location, key features, the Bluetooth/notification permission prompts, and offers Start-at-login. Existing users don't see it.
- **Accessibility**: VoiceOver label on the menu bar item with live values, chart summaries, and text alternatives for colour-only status (connection dots, temperature, battery).
- **Local crash reports**: crashes are captured via Apple's MetricKit and written as JSON to `~/Library/Application Support/PerformanceApp/CrashReports/`. Nothing is uploaded; everything stays on your Mac.
- **Apple Silicon only**: the app is built and verified arm64-only (M1 or later, macOS 14+); requirements are now stated explicitly.

### v0.3.13: Fix Dock icon fix (for real this time) *(2026-07-17)*
- **Dock icon fix, root cause**: v0.3.12 fixed a stale-snapshot bug but the underlying "is another window still open" check was itself broken: `NSStatusBarWindow` (the menu bar icon's backing window) reports `isVisible == true` permanently, so the check always thought another window was open and never restored the accessory activation policy. It now only counts other real, titled app windows via a new `NSApp.hasOtherVisibleTitledWindow(besides:)` helper, ignoring status-bar/popover plumbing windows.

### v0.3.12: Fix Dock icon getting stuck on *(2026-07-17)*
- **Dock icon fix**: opening a detail window (or Settings while another window was still open) could permanently pin the Dock icon visible for the rest of the session, even with Show in Dock off; `WindowFloatAccessor` had no restore-on-close logic at all, and `WindowFocuser` only decided once, at first open, whether to ever restore it. Both now read `showInDock` live when the window closes instead of a stale snapshot.

### v0.3.11: Settings icon jump fix, brightness removed *(2026-07-13)*
- **Settings icons fixed**: SF Symbol animations fully suppressed across all settings tabs; icons no longer jump on each metrics refresh
- **Brightness removed**: display brightness control removed; macOS 15+ restricts the private CoreDisplay API to entitled system apps, making it a no-op

### v0.3.10 Bug fixes: SMART status, global shortcut, appearance, brightness *(2026-07-13)*
- **SMART status**: disk health now reads correctly on Apple Silicon via `diskutil`, checked at startup and every 5 minutes; shows in GPU & Disk detail
- **Global shortcut**: ⌥⌘P now works system-wide (from desktop, other apps) using Carbon `RegisterEventHotKey`; no Accessibility permission needed
- **Appearance**: System/Light/Dark picker now correctly applies to the main popover (overview) and all detail windows, not just Settings
- **Brightness controls**: moved from Settings to the GPU & Displays detail view; shows a per-display brightness slider for each controllable display
- **Settings icon flicker**: animation suppression broadened to cover the full Settings tab view

### v0.3.9: Adaptive network speed units, settings icon fix *(2026-07-04)*
- **Adaptive network units**: menu bar network speed now scales automatically, using K below 1 MB/s, M up to 1 GB/s, G above that (e.g. `30k`, `1.4m`, `0.2g`)
- **Settings icon jump fixed**: section icons no longer shift position when section content changes height (e.g. toggling alerts on/off)

### v0.3.8: Network detail expansion, menu bar & settings improvements *(2026-07-04)*
- **Network detail expansion**: each interface row (Ethernet, Wi-Fi, etc.) now expands to show IP, Subnet mask, Gateway, and DNS server; collapsed state shows IP and prefix length at a glance
- **IPv4 only**: network details filter out IPv6 addresses throughout; only human-friendly addresses shown
- **Menu bar drag fix**: reordering menu bar metrics now tracks the mouse precisely regardless of where within the row you grab
- **Panel reordering fix**: drag-to-reorder in Settings → Panels no longer flickers when crossing card boundaries
- **Settings row spacing**: metric rows in Settings now have consistent horizontal padding

### v0.3.7: UI improvements *(2026-07-03)*
- **Full-card tap**: every overview panel is now fully tappable to open its detail view, not just the chart area
- **Disk detail**: new Storage section at the top shows volume name, a used/free fill bar, and GB counts; redundant header text removed from the read/write section
- **GPU detail**: each display now shows its color profile, True Tone badge, and connection type (Built-in / HDMI / DisplayPort / Thunderbolt)

### v0.3.6: Network & notification improvements *(2026-07-03)*
- **Primary network interface** highlighted in green and sorted to the top in both the overview IP list and network detail view
- **Ping server setting** in Settings → Metrics: choose between Apple (default), Cloudflare (1.1.1.1), Google (8.8.8.8), or Quad9 (9.9.9.9); switching takes effect immediately
- **Notification permissions** requested at launch so the dialog appears proactively rather than silently failing later
- **Notification status banner** in Settings → Updates warns when notifications are disabled with a direct link to System Settings
- **Bundle ID** changed to `com.performancemonitor`
- **Settings icon flicker** fixed: section icons no longer animate on each metrics update

### v0.3.5: Battery card improvements *(2026-07-03)*
- **Battery overview card** shows an explicit "Charging" / "On Battery" status label, charging wattage clearly labelled as charging speed, and time remaining on battery, with "0h 0m" suppressed when nearly full
- **Battery detail icon** reflects actual charge level (0 / 25 / 50 / 75 / 100%) and adds a bolt when charging, updating live
- **Periodic update checks** every 3 hours while the app is running

### v0.3.4: In-app update checker *(2026-07-03)*
- **Updates tab** in Settings checks GitHub on launch and notifies when a new version is available
- **System notification** with three actions: Update Now, Remind Me Later, Skip This Version
- **One-click install**: downloads the release zip, replaces the app bundle, and relaunches automatically; falls back to revealing the new app in Finder if permissions prevent replacement
- **Configurable snooze**: set the "Remind Me Later" duration to 1, 3, 7, or 14 days from Settings → Updates
- **Settings window focus** fixed: no longer hides behind other apps on open
- **Settings window sizing**: all tabs now auto-size to their content, no scrolling required

### v0.3.3: Extended temperature sensors, multi-generation Apple Silicon support *(2026-07-03)*
- **Extended SMC sensor coverage** across all Apple Silicon generations (M1 / M2 / M3 / M4): CPU and GPU temperatures now read correctly on all chips including M3 (Te\*/Tf\* keys) and M4
- **Trackpad temperature**: Force Touch haptic actuator sensors (M3/M4 TD\* grid) averaged into a single Trackpad entry; individual palm-rest sensors shown on M1/M2
- **System group**: Trackpad, WiFi Proximity, Airport Proximity, Charger Proximity, and board sensors grouped under an expandable System row that starts open
- **Storage group**: SSD temperature shown with expandable sub-rows for Macs with multiple drives (up to 4 SSDs mapped)
- **Memory group**: Memory module temperatures shown with expandable sub-rows
- **Airflow temperatures**: Intake air temperature (TaLP / TaRF) shown alongside each fan's RPM in the Fans section
- **Battery thermistors** suppressed from temperature list (already shown in the Battery detail view)

### v0.3.2: Butterfly charts, VPN indicator, temperature colours *(2026-07-03)*
- **Network and Disk detail charts** redesigned as butterfly charts: download/read grows upward, upload/write grows downward on a shared scale with max, midpoint, and 0 labels outside the chart area so they never overlap the data
- **VPN shield** always visible in the Network overview card: green when a VPN is active, blue specifically for FortiClient, grey when off
- **Temperature colour coding** in the Thermal and Battery detail views: CPU/GPU thresholds at 60 / 75 / 90 °C (green → yellow → orange → red); Battery at 35 / 45 / 55 °C

### v0.3.1: Persistent settings *(2026-07-02)*
- All settings now survive restarts and app updates: panel order and visibility, alert toggles and thresholds, menu bar style and metric, refresh interval, card styles (area/gauge), dock visibility, and all other preferences
- Dock icon option fixed: no longer reappears after closing Settings
- Settings use `UserDefaults` with stable keys; new settings added in future versions default gracefully without breaking existing saved data

### v0.3.0: Settings tabs, visual panel manager, configurable alerts *(2026-07-02)*
- **Settings redesigned** into four tabs: General, Metrics, Alerts, History, and Panels
- **Visual panel manager**: drag-and-drop mini grid in Settings → Panels mirrors the actual layout; drag any card to reorder, including moving Network and Bluetooth between grid rows; tap the eye icon to show or hide individual panels
- **Configurable alerts**: each metric (CPU, Memory, Disk, GPU, Thermal) has its own enable toggle and threshold slider; alerts are fully independent of each other
- **Unified panel layout**: full-width cards (Network, Bluetooth) can now be positioned anywhere in the overview, appearing between grid rows as you arrange them

### v0.2.2: GPU utilization, menu bar sparkline, Settings fix *(2026-07-01)*
- **GPU utilization %**: live usage read from `IOAccelerator`; GPU card switches between chart, gauge, and info (GPU name + displays) views from the card menu
- **Menu bar sparkline**: mini live chart in the menu bar showing the last 30 seconds of the selected metric; toggle between sparkline and plain text in Settings → Menu bar style
- **Settings window** now opens in front correctly on menu bar-only apps

### v0.2.1: Disk card redesign, UI polish *(2026-07-01)*
- **Disk card** replaced the unlabelled single sparkline with a labelled butterfly chart: read speed (indigo) grows upward, write speed (purple) grows downward, on a shared scale
- **Disk gauge mode**: new ring view showing disk used %, with free / total GB alongside
- **Chart styles simplified**: line and bar removed everywhere; only Area and Gauge remain
- **Centered values** across all overview cards (CPU, Memory, Thermal, Battery, GPU, Disk)

### v0.2.0: SMC temperatures, fan readings, network connection indicators *(2026-07-01)*
- **Thermal card** on the main overview now shows CPU, GPU, and Battery temperatures simultaneously, each colour-coded
- **SMC temperature fix**: resolved a critical bug where `dataType` was read from the wrong IOKit response, causing temperatures to disappear entirely
- **Fan RPM fix**: corrected data-type decoding (float vs fixed-point) and key name detection; fans now labelled **Left** / **Right** on two-fan Macs
- **Fan control removed**: SMC writes require a root-level privileged helper; unprivileged writes return `kIOReturnError`. Fan speeds remain read-only.
- **Network connection indicators**: WiFi and Ethernet icons shown left of bandwidth speeds; primary connection is green, secondary (when both active) is white; updates in real time when connections change

### v0.1.1 *(2026-07-01)*
- Bluetooth battery percentage for AirPods (Left/Right/Case) and BLE devices (e.g. Logitech MX Master via GATT)
- Ring gauge chart style for CPU, Memory, and Disk cards

### v0.1.0 *(2026-07-01)*
- Initial release: CPU, Memory, Network, Disk, GPU, Battery, Bluetooth, Thermal overview
