# Home server tile: design

## Intent
A dashboard tile for one machine on the user's LAN (their media server): is it healthy, which
services answer, which containers run. It is OFF BY DEFAULT so the README's privacy promise
(nothing leaves the Mac unless you turn it on) stays true.

## Goals
- Header: hostname, uptime, load.
- Four numbers read over SSH: CPU load (per core), memory used, disk used on `/`, temperature.
- Services: user-listed HTTP URLs on the SAME host, each shown up/down with response time and
  version when the service reports one (Plex `/identity` does).
- Docker containers from the host, problem ones first (restarting, unhealthy), then stopped,
  then running.
- Hidden by default, for new installs AND for installs with saved tile preferences. A tile that
  an install has never seen and that is off by default starts hidden; turning it on persists.
- Even when shown, it does nothing until host and user are set in the tile's settings.

## Non-goals
- Starting, stopping or restarting anything; any write on the server.
- Storing a password anywhere. Key-based SSH only; the key stays in the user's `~/.ssh`.
- Cosmos app list / Plex now-playing (need API tokens), Docker over TCP, multiple hosts.

## Anti-goals
- No request of any kind (HTTP, SSH) while the tile is hidden or not configured.
- No auto-trusting of unknown SSH host keys; no option or argument injection from settings.

## Constraints
- SSH via `/usr/bin/ssh` (Process), `BatchMode=yes`, `StrictHostKeyChecking=yes`,
  `IdentitiesOnly=yes`, `ConnectTimeout=5`, killed after 10 s. One fixed read-only script.
- Host and user are validated (`[A-Za-z0-9.-]+`, no leading `-`; user `[A-Za-z_][A-Za-z0-9_-]*`).
- Service URLs must be http/https and their host must equal the configured host; others are dropped.
- HTTP over a LAN IP needs `NSAllowsLocalNetworking` and a local-network usage description in the
  generated Info.plist (`build_app.sh`), localized.
- Same plumbing as the Docker and Cloud tiles; strings in all 7 languages; README and CHANGELOG
  must say: off by default, spawns `ssh` and makes requests only to the host you set.
- Poll about every 30 s from the tile's `.task`.

## Approaches considered
- **A. `/usr/bin/ssh` + one batched read-only script, parsed in Core (chosen).** No dependency,
  uses the user's own key and known_hosts. Cost: spawns a process.
- B. A Swift SSH library: new dependency, key handling inside the app. Rejected.
- C. HTTP only (no SSH): no machine numbers. Rejected: the user wants them.

## Left to the builder
Exact row layout (follow the Docker/Cloud tiles), cost constants for the row budget, wording.
