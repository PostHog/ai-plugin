#!/usr/bin/env bash
# Bump the posthog plugin's patch version past the highest version of its manifests, and give every
# client manifest that version, so a manifest that fell behind or ran ahead lines up at the next sync
# that changes a file. The telemetry plugin keeps its own version. A client or telemetry manifest
# without a `version` is left alone. Any other problem, such as Claude Code's manifest without one,
# stops the script before it changes a file. Only a failed rename in the last step can leave some
# manifests bumped and others not.
#
# Usage: scripts/bump-plugin-versions.sh [repository root, default .]

set -euo pipefail

# CDPATH unset, so a relative root is always under the current directory.
CDPATH= cd -- "${1:-.}"

CLAUDE_CODE=.claude-plugin/plugin.json
CLIENTS=(.cursor-plugin/plugin.json .codex-plugin/plugin.json .antigravity-plugin/plugin.json gemini-extension.json)
TELEMETRY=telemetry/.claude-plugin/plugin.json

# The manifest as one JSON object. Anything else, such as two objects in one file, stops the script.
ONE_OBJECT='if length == 1 and (.[0] | type == "object") then .[0] else error("not one JSON object") end'

# Exit 1 means no version. jq's other codes mean the file is broken, which stops the script.
has_version() {
    local status=0
    jq -se "$ONE_OBJECT | has(\"version\")" "$1" > /dev/null || status=$?
    [ "$status" -le 1 ] || exit "$status"
    return "$status"
}

# Semantic version numbers without leading zeros, small enough for shell arithmetic, and nothing after them.
version_of() {
    jq -ser "$ONE_OBJECT"' | .version | if type == "string" and test("\\A(0|[1-9][0-9]{0,8})(\\.(0|[1-9][0-9]{0,8})){2}\\z") then . else error("not MAJOR.MINOR.PATCH") end' "$1"
}

# A patch at the top of that range has no next version that version_of accepts, so it stops the script.
next_patch() {
    local major minor patch
    IFS=. read -r major minor patch <<< "$1"
    if [ "$patch" -ge 999999999 ]; then
        echo "patch $patch is the highest this script can bump" >&2
        exit 1
    fi
    echo "$major.$minor.$((patch + 1))"
}

# Each new manifest is written to <manifest>.tmp first. They replace the manifests only once all are written.
staged=()
trap 'for manifest in "${staged[@]}"; do rm -f "$manifest.tmp"; done' EXIT

stage() {
    staged+=("$1")
    jq --arg version "$2" '.version = $version' "$1" > "$1.tmp"
}

plugin_manifests=("$CLAUDE_CODE")
versions=("$(version_of "$CLAUDE_CODE")")
for manifest in "${CLIENTS[@]}"; do
    if [ -f "$manifest" ] && has_version "$manifest"; then
        version="$(version_of "$manifest")"
        plugin_manifests+=("$manifest")
        versions+=("$version")
    fi
done
highest="$(printf '%s\n' "${versions[@]}" | sort -V | tail -n 1)"
version="$(next_patch "$highest")"
for manifest in "${plugin_manifests[@]}"; do
    stage "$manifest" "$version"
done

if [ -f "$TELEMETRY" ] && has_version "$TELEMETRY"; then
    telemetry_version="$(version_of "$TELEMETRY")"
    telemetry_version="$(next_patch "$telemetry_version")"
    stage "$TELEMETRY" "$telemetry_version"
fi

for manifest in "${staged[@]}"; do
    mv "$manifest.tmp" "$manifest"
done
staged=()
