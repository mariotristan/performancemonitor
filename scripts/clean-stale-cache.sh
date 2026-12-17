#!/bin/bash
# clean-stale-cache.sh — sourced by build_app.sh and scripts/test.sh, from the
# repository root, before they run SwiftPM.
#
# macOS paths are case-insensitive but SwiftPM's clang module cache records the
# path it was built from. A clone built as ~/code/Personal/x and later as
# ~/code/personal/x (the same folder) then fails with
#   fatal error: module '_DarwinFoundation2' is defined in both '.../Personal/...' and '.../personal/...'
# The fix is to drop the module caches (they are rebuilt in seconds), so this
# remembers the path of the last build and does that when it changes. With no
# remembered path (a build from before this script existed) it clears them once.
# Only ModuleCache directories under .build are ever removed.

pm_clean_stale_module_cache() {
    local marker=".build/.pm-build-path" here previous="" found=0 dir
    [ -d .build ] || return 0
    # $PWD, not `pwd -P`: SwiftPM records the path as it was typed, while
    # `pwd -P` reports the on-disk case and would hide the very change we look for.
    here="$PWD"
    [ -f "$marker" ] && previous="$(cat "$marker" 2>/dev/null || true)"
    if [ "$previous" != "$here" ]; then
        for dir in .build/*/ModuleCache .build/*/*/ModuleCache; do
            [ -d "$dir" ] || continue
            rm -rf "$dir"
            found=1
        done
        [ "$found" = 1 ] && echo "==> Removed a stale module cache (the repo path changed, for example only its letter case)"
    fi
    printf '%s\n' "$here" > "$marker"
    return 0
}

pm_clean_stale_module_cache
