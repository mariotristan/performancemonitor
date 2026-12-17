# Performance Monitor

A lightweight macOS menu bar app that gives you real-time system metrics at a glance (CPU, memory, network, disk, GPU, battery, and Bluetooth), all in a clean popover interface. More at **[mariotristan.github.io/performancemonitor](https://mariotristan.github.io/performancemonitor/)**.

[![CI](https://github.com/mariotristan/performancemonitor/actions/workflows/ci.yml/badge.svg)](https://github.com/mariotristan/performancemonitor/actions/workflows/ci.yml) ![macOS](https://img.shields.io/badge/macOS-14%2B-blue) ![Swift](https://img.shields.io/badge/Swift-5.10-orange) ![Version](https://img.shields.io/badge/version-1.6.0-lightgrey) ![License](https://img.shields.io/badge/license-MIT-green)

<p align="center">
  <img src="screenshots/demo.gif" width="420" alt="Performance Monitor in use: live metrics in the menu bar, the overview popover with CPU, memory, disk, thermal, GPU, battery, network and Bluetooth cards, and the CPU detail window with per-core usage and top processes">
</p>

<p align="center">
  <img src="screenshots/cpu_screen.png" width="260" alt="CPU detail window with per-core usage">
  <img src="screenshots/network_screen.png" width="260" alt="Network detail window with latency and throughput charts">
  <img src="screenshots/Thermal_Screen.png" width="260" alt="Thermal detail window with per-sensor temperatures">
</p>

<p align="center">
  <img src="screenshots/themes.png" width="900" alt="The same overview in five themes: Default, Dracula, Nord, Catppuccin and Gruvbox">
</p>

<p align="center"><sub>The same overview in five of the eleven themes. More screenshots (all detail views and settings) in <a href="screenshots/">screenshots/</a>. The network address shown is a placeholder.</sub></p>

---

## Requirements

- **Apple Silicon (M1 or later)**: this build is arm64-only and will not run on Intel Macs
- **macOS 14 (Sonoma) or later**

---

## What's new

**Next release (already on `main`)** — eleven more dashboard tiles: a **Speed Test** that only runs when you click it, **Services** (are GitHub, Azure, AWS and Google Cloud reporting an outage?), **AI Usage** (your GitHub Copilot credits and Claude Code usage), **Ollama** (is it running, and which models are loaded), **Docker** (is an engine running, and which containers are busiest), **Cloud** (which AWS, Azure and Google Cloud CLI profiles are logged in), **VPN** (is a tunnel up, and are GlobalProtect and Netskope running), and up to four optional **Home server** tiles, each off by default (how your own servers and their services are doing, over SSH). The dashboard screenshot below shows the eight metric tiles; the new ones sit after them.

**v1.6.0** — a dashboard window with every metric at once, built for a second monitor or full screen and scaled for 4K, plus a new app icon. The [changelog](CHANGELOG.md) has the details.

**v1.5.0** — a new look and developer themes. Every window shares one dark, dashboard-style design, and Settings → General has eleven themes: Dracula, Monokai, Tokyo Night, Nord, One Dark, Catppuccin, Gruvbox, Solarized, GitHub and Rosé Pine, plus the default. Clicking the Dock icon now opens the overview. Nothing about what is measured changed, and idle CPU is the same. The [changelog](CHANGELOG.md) has the details.

See [CHANGELOG.md](CHANGELOG.md) for the full version history.

---

## Features

### CPU
- Overall usage percentage updated every second
- Per-process breakdown (Top CPU) with usage normalized across all logical cores
- An app and its helper processes shown as one row, expandable to the individual processes
- A readable name and a one-line explanation for 231 known processes, in every supported language
- Performance and Efficiency core counts (Apple Silicon)
- Historical usage chart

### Memory
- Real-time breakdown: Used, Wired, Compressed, Free
- Used memory excludes reclaimable file cache and purgeable pages and includes compressed memory
- Memory pressure indicator
- Historical usage chart

### Alerts
- Turn off “Enable all alerts” to silence overview warnings, threshold colours, and notification alerts without losing individual choices
- Settings → Alerts lets you disable all overview warnings or individual CPU, memory, disk, and thermal warnings
- Notification alerts have separate master and per-metric switches in the same tab

### Network
- Live upload and download throughput
- Butterfly chart in detail view: download up, upload down, shared scale with axis labels
- VPN indicator: shield icon always visible, green (VPN on), blue (FortiClient), grey (off)
- Connection type indicator: WiFi and/or Ethernet icon; primary connection is green, secondary is white
- Local IP address (tap to copy)
- Public IP address (tap to copy)
- Wi-Fi network name (SSID, once you allow Location Services from the **Show Wi-Fi name** button) and signal strength in dBm with visual bar indicator
- Listening ports and open connections per app, read-only (same coverage as `lsof` without `sudo`)
- Historical speed chart

### Disk
- Read and write throughput per second
- Free and total disk space
- Historical I/O chart

### GPU & Displays
- Live GPU utilization % via IOAccelerator (same source as Activity Monitor)
- Switchable card view: chart sparkline, ring gauge, or display info
- Connected display names with native pixel resolutions and Retina badge
- Quick link to Display Arrangement settings

### Battery
- Charge percentage and charging state
- Time remaining / time to full
- Battery health percentage and condition
- Cycle count and design cycle count
- Temperature, voltage, and amperage

### Bluetooth
- Connected and paired device list
- Battery percentage per device:
  - **AirPods**: Left, Right, and Case shown separately
  - **BLE devices** (e.g. Logitech MX Master): battery read via GATT Battery Service

---

### Automation

- **JSON snapshot**: optionally writes the current readings to `~/Library/Application Support/PerformanceApp/snapshot.json` every five seconds, for status bar tools such as SwiftBar, xbar and SketchyBar. Off by default, and deleted when you turn it off

### History

- Tiered storage: one second, one minute and one hour resolutions, kept for one hour, 48 hours and 90 days
- Sleep, wake and thermal throttling marked on the graphs, with the wake reason where the system log gives one that means something
- A weekly summary notification on Monday morning, off by default

### Themes

- A dark, dashboard look, and eleven themes to choose from in Settings → General: Dracula, Monokai, Tokyo Night, Nord, One Dark, Catppuccin, Gruvbox, Solarized, GitHub, Rosé Pine, and the default
- A theme applies at once to every window. Dark-only themes keep the app dark; the five that have a light side follow System, Light or Dark

### Dashboard

- One window with every metric at once, built for a second monitor: it takes a whole display in full screen, reopens where you left it, and everything scales up with the window
- Each tile has a full chart and the detail behind the number; CPU and Memory add their top processes. It follows your panel order, your theme and your Appearance setting
- A **Speed Test** tile that stays idle until you click **Run test**: download, upload, idle latency and responsiveness from macOS's own `networkQuality`, with the time of the last result. The last 30 results are kept on this Mac (nothing leaves it) and shown as a small chart and list, and can be cleared from the tile
- A **Services** tile showing whether GitHub, Azure, AWS and Google Cloud report an outage right now, read from each provider's own public status feed. Click a row to open its status page. AWS and Google Cloud report incidents worldwide, so an amber or red row may be in a region you do not use
- An **AI Usage** tile with your GitHub Copilot credits (used, included, left and the reset date) and Claude Code usage. Copilot needs a GitHub token you paste in the tile's settings (a classic personal access token works; a fine-grained one is not confirmed); it is kept in the Keychain and sent only to `api.github.com`. It reads GitHub's `copilot_internal/user` endpoint, which GitHub's own clients use but does not document, so it may stop working without notice. Claude's spending limit is a figure you type in, because that balance lives in your Anthropic account; the token counts under it are read from Claude Code's local logs and cover this Mac only (input, output and cache-write tokens, not cache reads; the month starts at 00:00 UTC), so they will not match Anthropic's own figures
- An **Ollama** tile showing whether a local Ollama server is up and which models it holds in memory right now (size, parameters, quantization, how much is on the GPU, and when each unloads), plus how many models are installed. It only reads from Ollama's local API and never starts, stops or loads anything. The host and port are in the tile's settings
- A **Docker** tile: whether an engine (Docker Desktop, Colima or OrbStack) is running, how many containers, and the busiest few with their CPU and memory. Read-only, over the engine's own unix socket
- A **Cloud** tile showing which AWS, Azure and Google Cloud CLI profiles are logged in and how long each session has left. It reads only the CLIs' local config and session-cache files: it never runs them, never opens `~/.aws/credentials`, and makes no network request. Azure shows only "Signed in" (or "Unknown" when its token cache is missing); profiles that exist only in `~/.aws/credentials` are not shown; for Google Cloud, "Expired" means the cached access token, which `gcloud` renews itself
- A **GitHub** tile listing the GitHub accounts the GitHub CLI is signed in to and which one is active, read from `gh auth status`. It runs only that read-only command (never switches account, never reads a token) every five minutes while the tile is showing, and its refresh button runs it at once. `gh` itself asks GitHub whether each stored token still works, so this tile does make a request to GitHub; a token it rejects shows as "Token invalid"
- A **VPN** tile showing whether a VPN tunnel is up (and its address) and whether the known VPN clients, GlobalProtect and Netskope, are installed and running. It reads only the list of running apps and the Mac's own network interfaces every five seconds while the tile is showing: it never opens the clients' logs or settings, launches nothing and makes no network request
- Up to four **Home server** tiles, each **off by default** with its own host, user, key, services and optional name (turn one on in Settings → Panels, then set them in that tile's settings; nothing is requested for a slot until it is shown and configured). If the key file is missing the tile says "Key file not found" and asks you to check the key path. Each shows a server's uptime, load per core, memory, disk and temperature, whether the services you list (such as Plex) answer, and which Docker containers are running, with problems first. While a tile is on and showing, each one runs `/usr/bin/ssh` with a fixed read-only script and makes HTTP GET requests only to the host you set, every 30 seconds. It never changes anything on the server, stores no password (it uses your SSH key, which stays in `~/.ssh`), does not follow HTTP redirects, and needs one connection from Terminal first to trust the host key (`StrictHostKeyChecking=yes`)
- The tiles after your panels can be hidden and reordered in Settings → Panels; a hidden tile makes no requests
- Optional notifications for the new tiles, off by default: a cloud provider reporting a problem or outage, Copilot credits reaching a threshold you choose (90% by default), and Ollama stopping. A provider has to be bad on two checks in a row before you hear about it, and an unreadable feed never counts as an outage
- An optional **GitHub Copilot** menu bar item showing credits used (`Copilot 87%`) or left (`Copilot 2.5K left`), amber from 75% used and red from 90%. Off by default

<p align="center">
  <img src="screenshots/dashboard.png" width="900" alt="The dashboard window: CPU, Memory, Disk, Thermal, GPU, Battery, Network and Bluetooth tiles with charts">
</p>

<p align="center"><sub>Process names, devices and network addresses in this image are samples.</sub></p>

### Floating panel

- A small always-on-top readout that stays visible over full-screen apps, for watching temperature during a game or a render
- Remembers where you put it; holds nothing at all while hidden

---

## Installation

### Homebrew

```bash
brew install --cask mariotristan/tap/performance-monitor
```

### Manual

1. Download `PerformanceApp.zip` from [Releases](https://github.com/mariotristan/performancemonitor/releases)
2. Unzip and drag **Performance Monitor.app** to `/Applications`
3. Launch it; the app appears in your menu bar
4. Grant **Bluetooth** permission when prompted to see Bluetooth device info

> **Gatekeeper note:** The app is ad-hoc signed (no Apple Developer ID). On first launch, right-click the app → **Open** to bypass the unidentified developer warning.

---

## Beta releases

Beta builds let early testers try upcoming changes before they reach the stable channel.

- **Workflow:** new features are developed on the `beta` branch (branched from `main`). Beta builds are tagged `vX.Y.Z-beta.N` (e.g. `v1.1.0-beta.1`) and published as GitHub **pre-releases**. Stable releases are still tagged `vX.Y.Z` from `main`, as before.
- **Building a beta:** `bash build_app.sh --beta` produces "Performance Monitor Beta" with its own bundle ID (`com.performancemonitor.beta`, so its settings are separate from the stable app) and a badged icon. `scripts/release.sh X.Y.Z-beta.N --beta [--publish]` builds, tags, and publishes it as a pre-release.
- **Update channel:** each build embeds a `PMUpdateChannel` key (`stable` or `beta`) in its `Info.plist`. Stable installs only ever see stable releases (GitHub's "latest" endpoint never returns a pre-release). Beta installs check the full releases list and are offered the newest version (beta or stable), so a beta install eventually rolls onto the corresponding stable release once one ships. The channel is shown in Settings → Updates when running the beta build.

---

## Building from Source

Requires an Apple Silicon Mac, Xcode Command Line Tools, and Swift 5.10+.

```bash
git clone https://github.com/mariotristan/performancemonitor.git
cd performancemonitor
bash build_app.sh
open ".build/bundle/Performance Monitor.app"
```

The build script compiles a release binary, assembles the `.app` bundle (under the hidden `.build/bundle/`, so Spotlight doesn't index it), embeds the icon, injects the version from `VERSION`, and applies an ad-hoc code signature. Only the signed `.zip` for distribution is written to `dist/`. Pass `--beta` to build the beta-channel variant instead.

---

## Permissions

| Permission | Why |
|---|---|
| Bluetooth | Read paired device names and battery levels |
| Location Services | Optional, and only asked when you click **Show Wi-Fi name** in the Network tile. macOS hides the Wi-Fi network name from every app until this is allowed. The app never reads, uses or stores your location |

No telemetry, no analytics, no account. Every measurement is taken and displayed on your own machine, except in the optional Home server tiles (off by default), which read your own servers'.
The app makes three network requests on its own: an update check against GitHub, an optional public-IP lookup
you can switch off, and a latency probe to a host you pick in Settings. The dashboard adds two more, both only while it is
open: the speed test, which runs only when you click **Run test** (macOS's own `networkQuality` tool and Apple's test
servers), the Services tile, which reads GitHub's, Azure's, AWS's and Google Cloud's public status feeds every
five minutes, and the AI Usage tile, which asks GitHub for your Copilot credits every ten minutes, and only if you have
pasted a token. Claude Code's usage is read from its log files on your Mac and sent nowhere. The Ollama tile talks only to your own Ollama server (127.0.0.1:11434 by default) every five seconds, and makes no internet request. The Docker tile talks only to the Docker engine's unix socket on your Mac every five seconds (read-only GET requests), and makes no network request at all. The Cloud tile reads only local CLI config and cache files every 30 seconds and makes no network request. The VPN tile reads only the list of running apps and your own network interfaces every five seconds and makes no network request. The GitHub tile runs `gh auth status` every five minutes, which asks GitHub whether each signed-in account's token is still valid; the app never sees a token. The four **Home server** tiles are each off by default and make no request, and start no process, until you turn one on in Settings → Panels and set a valid host and user. Once a tile is on and showing, it runs `/usr/bin/ssh` with a fixed read-only script against its host (key-based, `StrictHostKeyChecking=yes`, no password stored, the key stays in `~/.ssh`) and sends HTTP GET requests only to addresses on that same host that you list, every 30 seconds. If you turn on a **Home server** alert in Settings → Alerts (disk almost full, container problems, server stops answering; all off by default), the app also makes that same read-only SSH check every 30 seconds in the background, even with the dashboard closed, for each server you have set up. It does not follow redirects and never changes anything on the server. Nothing else leaves your Mac for them.
Three optional notifications (Settings → Alerts → Dashboard tile alerts) are the one exception to "only while the dashboard is open". They are off by default, and each one you switch on keeps checking in the background, even with the dashboard closed: cloud service outages read the same four status feeds every five minutes, Copilot credits ask GitHub every ten minutes (and need the pasted token), and Ollama stopping asks your own server every 30 seconds. Switch one off and its checks stop; with all three off, nothing is requested while the dashboard is closed.
The optional **GitHub Copilot** menu bar item (Settings → Menu Bar, off by default, needs the same pasted token) is the other exception: while it is on, the app asks GitHub for your credits every 15 minutes, even with the dashboard closed. Turn it off and those requests stop.

---

## Releasing

Releases are built and published by GitHub Actions. Bump `VERSION`, add a `## vX.Y.Z` section to `CHANGELOG.md`, merge, then push a tag:

```bash
git tag v1.6.0 && git push origin v1.6.0
```

The **Release** workflow tests, builds, signs the update archive, creates the GitHub release and bumps the Homebrew cask. A tag like `v1.6.0-beta.1` publishes a pre-release for the beta channel instead. The workflow needs two repository secrets: `UPDATE_SIGNING_KEY` (the contents of `scripts/private_key.txt`) and `HOMEBREW_TAP_TOKEN` (a token with write access to `mariotristan/homebrew-tap`). Pushes and pull requests run **CI**; changes under `site/` redeploy the website.

## License

[MIT](LICENSE)

---

### Menu Bar
- Configurable metric: CPU, Memory, Network, or Disk
- Two display styles: **Sparkline** (mini live chart + current value) or **Text only**
- Sparkline shows the last 30 seconds of history, updated every second

### Thermal & Fans
- CPU, GPU, and Battery temperatures read from the SMC via IOKit, which works across all Apple Silicon (M1–M4)
- All three temperatures shown on the main overview card, colour-coded green → yellow → orange → red
- **Extended sensor detail** in the Thermal view: individual CPU cores, GPU clusters, Trackpad, Storage, Memory, and System board sensors
- Grouped rows with expandable chevrons: tap to see individual core or cluster readings
- System group (Trackpad, WiFi/Airport proximity, Charger) shown expanded by default
- Fan speeds (Left/Right) with min/max range, position bar, and intake airflow temperature
- System thermal pressure level (Nominal → Critical)

## Tech Stack

- **Swift / SwiftUI**: UI and app lifecycle
- **IOKit**: CPU, disk, battery, and HID device metrics
- **CoreWLAN**: Wi-Fi signal strength
- **IOBluetooth**: Paired Bluetooth device list
- **CoreBluetooth**: BLE GATT Battery Service reads
- **Swift Package Manager**: No Xcode project required
