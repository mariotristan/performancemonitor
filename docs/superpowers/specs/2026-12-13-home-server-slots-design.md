# Home server slots: design

## Intent
Let the user watch more than one machine, one dashboard tile per server, without reworking how
dashboard tiles are stored. The user chose "one tile per server" and approved four fixed slots
(approach A over fully dynamic tiles).

## Goals
- Four tiles: "Home server", "Home server 2", "Home server 3", "Home server 4". Each has its own
  monitor and its own saved settings (host, user, key path, services, and a new name).
- All four are off by default, for fresh installs AND existing installs (the existing
  `knownTiles` logic hides tiles an install has not seen). Slot 1 keeps its saved settings
  (`homeServer.*`), so an existing setup keeps working untouched.
- A hidden or unconfigured slot makes no request of any kind (unchanged rule).
- A **Name** field in each tile's settings sets the tile title; empty means the default title.
- When the key file does not exist the tile says so ("Key file not found...") instead of a
  generic failure.

## Non-goals
- Unlimited servers, an Add/Remove UI, dynamic tile ids (approach B, rejected as a larger rework).
- Any change to what is run on a server or to the SSH/HTTP safety rules.

## Anti-goals
- A slot must never share state, polling or settings with another slot.
- No request from any slot unless that slot's tile is shown and its host/user are valid.

## Constraints
- Settings keys: slot 1 `homeServer.<field>` (unchanged); slots 2-4 `homeServer<N>.<field>`;
  fields host, user, keyPath, services, name.
- Tile titles in Settings → Panels use fixed localized names ("Home server", "Home server 2"...);
  the user's Name only changes the title drawn on the tile itself.
- Strings localized in all 7 languages; `scripts/check-strings.sh` passes. README/CHANGELOG say
  there are four slots, each off by default.
- No real host, IP, user or password in committed files.

## Approaches considered
- **A. Four fixed slots (chosen).** Reuses order/hidden/off-by-default logic; small and safe. Cost: max four.
- B. Dynamic tile ids with Add/Remove. Rejected: reworks storage, ordering, drag/drop and the
  off-by-default logic that protects the privacy promise.

## Left to the builder
Exact wording of new strings; where the Name field sits in the popover.
