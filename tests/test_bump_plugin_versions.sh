#!/usr/bin/env bash
# Tests for scripts/bump-plugin-versions.sh, the version bump of the daily sync, on temporary manifests.
#
# Requires jq, like the script. Run from anywhere:
#
#     ./tests/test_bump_plugin_versions.sh

set -u

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
BUMP="$HERE/../scripts/bump-plugin-versions.sh"

pass=0
fail=0

# Args: directory, then pairs of manifest path and its JSON.
write_manifests() {
    local dir="$1" path
    shift
    while [ "$#" -gt 0 ]; do
        path="$dir/$1"
        mkdir -p "$(dirname "$path")"
        printf '%s\n' "$2" > "$path"
        shift 2
    done
}

# Args: case name, expected exit ("0" or "fail"), expected "path=version ..." after the run
# ("-" for a manifest without a version), then pairs of manifest path and its JSON.
check() {
    local name="$1" expected_exit="$2" expected="$3" dir status actual="" entry path
    shift 3
    dir="$(mktemp -d)"
    write_manifests "$dir" "$@"
    status=0
    bash "$BUMP" "$dir" > /dev/null 2>&1 || status=$?
    for entry in $expected; do
        path="${entry%%=*}"
        actual+="$path=$(jq -r '.version // "-"' "$dir/$path") "
    done
    local leftovers
    leftovers="$(find "$dir" -name '*.tmp' | wc -l | tr -d ' ')"
    if { [ "$expected_exit" = 0 ] && [ "$status" -eq 0 ]; } || { [ "$expected_exit" = fail ] && [ "$status" -ne 0 ]; }; then
        if [ "${actual% }" = "$expected" ] && [ "$leftovers" = 0 ]; then
            pass=$((pass + 1))
            rm -rf "$dir"
            return
        fi
    fi
    fail=$((fail + 1))
    echo "FAIL: $name: exit $status, got '${actual% }', $leftovers .tmp files; want exit $expected_exit, '$expected', no .tmp files"
    rm -rf "$dir"
}

CLAUDE=.claude-plugin/plugin.json
ANTIGRAVITY=.antigravity-plugin/plugin.json
CODEX=.codex-plugin/plugin.json
TELEMETRY=telemetry/.claude-plugin/plugin.json

check "bumps Claude Code and gives every client its version" 0 \
    "$CLAUDE=1.3.12 $CODEX=1.3.12 $ANTIGRAVITY=1.3.12" \
    "$CLAUDE" '{"version":"1.3.11"}' "$CODEX" '{"version":"1.3.11"}' "$ANTIGRAVITY" '{"version":"1.3.11"}'

check "heals a client manifest that fell behind" 0 \
    "$CLAUDE=1.3.13 $ANTIGRAVITY=1.3.13" \
    "$CLAUDE" '{"version":"1.3.12"}' "$ANTIGRAVITY" '{"version":"1.3.11"}'

check "leaves a manifest without a version alone" 0 \
    "$CLAUDE=1.3.12 $ANTIGRAVITY=-" \
    "$CLAUDE" '{"version":"1.3.11"}' "$ANTIGRAVITY" '{"name":"posthog"}'

check "bumps the telemetry plugin on its own version" 0 \
    "$CLAUDE=1.3.12 $TELEMETRY=0.4.3" \
    "$CLAUDE" '{"version":"1.3.11"}' "$TELEMETRY" '{"version":"0.4.2"}'

check "stops on a Claude Code version it cannot bump" fail \
    "$CLAUDE=1.x $ANTIGRAVITY=1.3.11" \
    "$CLAUDE" '{"version":"1.x"}' "$ANTIGRAVITY" '{"version":"1.3.11"}'

check "stops on a null client version" fail \
    "$CLAUDE=1.3.11 $ANTIGRAVITY=-" \
    "$CLAUDE" '{"version":"1.3.11"}' "$ANTIGRAVITY" '{"version":null}'

check "stops on a client manifest that is not JSON" fail \
    "$CLAUDE=1.3.11" \
    "$CLAUDE" '{"version":"1.3.11"}' "$ANTIGRAVITY" '{"version":'

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
