#!/usr/bin/env bash
# Bump the patch version of the posthog plugin and give every client manifest that version, so a
# manifest that fell behind catches up at the next sync. The telemetry plugin keeps its own version.
# A manifest without a `version` is left alone. Any other failure stops the script before it writes.
#
# Usage: scripts/bump-plugin-versions.sh [repository root, default .]

set -euo pipefail

cd "${1:-.}"

CLAUDE_CODE=.claude-plugin/plugin.json
CLIENTS=(.cursor-plugin/plugin.json .codex-plugin/plugin.json .antigravity-plugin/plugin.json gemini-extension.json)
TELEMETRY=telemetry/.claude-plugin/plugin.json

next_patch() {
    jq -er '.version | split(".") | .[2] = (.[2] | tonumber + 1 | tostring) | join(".")' "$1"
}

# Exit 1 means no version; jq's other codes mean the file is broken, which stops the script.
has_version() {
    local status=0
    jq -e 'has("version")' "$1" > /dev/null || status=$?
    [ "$status" -le 1 ] || exit "$status"
    return "$status"
}

set_version() {
    jq -e --arg version "$2" '.version |= (if type == "string" then $version else error("not a string") end)' "$1" > "$1.tmp" || {
        rm -f "$1.tmp"
        exit 1
    }
    mv "$1.tmp" "$1"
}

version="$(next_patch "$CLAUDE_CODE")"
for manifest in "${CLIENTS[@]}"; do
    if [ -f "$manifest" ] && has_version "$manifest"; then
        set_version "$manifest" "$version"
    fi
done
set_version "$CLAUDE_CODE" "$version"

if [ -f "$TELEMETRY" ]; then
    set_version "$TELEMETRY" "$(next_patch "$TELEMETRY")"
fi
