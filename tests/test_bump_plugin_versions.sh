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

# Every file under a directory with its checksum, to compare a run's before and after.
snapshot() {
    (cd "$1" && find . -type f -exec sha256sum {} + | sort -k 2)
}

# Args: case name, expected exit ("0" or "fail"), expected "path=version ..." after the run
# ("-" for a manifest without a version), then pairs of manifest path and its JSON.
# Every run must leave no new file behind, and a failed run must leave every file as it was.
check() {
    local name="$1" expected_exit="$2" expected="$3" dir status actual="" entry path before after files_ok
    shift 3
    dir="$(mktemp -d)"
    write_manifests "$dir" "$@"
    before="$(snapshot "$dir")"
    status=0
    bash "$BUMP" "$dir" > /dev/null 2>&1 || status=$?
    after="$(snapshot "$dir")"
    for entry in $expected; do
        path="${entry%%=*}"
        actual+="$path=$(jq -r '.version // "-"' "$dir/$path" 2> /dev/null) "
    done
    if [ "$expected_exit" = 0 ]; then
        [ "$(cut -c 67- <<< "$before")" = "$(cut -c 67- <<< "$after")" ] && files_ok=yes || files_ok=no
    else
        [ "$before" = "$after" ] && files_ok=yes || files_ok=no
    fi
    if { [ "$expected_exit" = 0 ] && [ "$status" -eq 0 ]; } || { [ "$expected_exit" = fail ] && [ "$status" -ne 0 ]; }; then
        if [ "${actual% }" = "$expected" ] && [ "$files_ok" = yes ]; then
            pass=$((pass + 1))
            rm -rf "$dir"
            return
        fi
    fi
    fail=$((fail + 1))
    echo "FAIL: $name: exit $status, got '${actual% }', files as expected: $files_ok; want exit $expected_exit, '$expected'"
    rm -rf "$dir"
}

CLAUDE=.claude-plugin/plugin.json
ANTIGRAVITY=.antigravity-plugin/plugin.json
CODEX=.codex-plugin/plugin.json
CURSOR=.cursor-plugin/plugin.json
GEMINI=gemini-extension.json
TELEMETRY=telemetry/.claude-plugin/plugin.json

check "bumps Claude Code and gives every client its version" 0 \
    "$CLAUDE=1.3.12 $CURSOR=1.3.12 $CODEX=1.3.12 $ANTIGRAVITY=1.3.12 $GEMINI=1.3.12" \
    "$CLAUDE" '{"version":"1.3.11"}' "$CURSOR" '{"version":"1.3.11"}' "$CODEX" '{"version":"1.3.11"}' \
    "$ANTIGRAVITY" '{"version":"1.3.11"}' "$GEMINI" '{"version":"1.3.11"}'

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

check "bumps past a client that is ahead of Claude Code" 0 \
    "$CLAUDE=1.3.14 $ANTIGRAVITY=1.3.14" \
    "$CLAUDE" '{"version":"1.3.11"}' "$ANTIGRAVITY" '{"version":"1.3.13"}'

check "leaves a telemetry manifest without a version alone" 0 \
    "$CLAUDE=1.3.12 $TELEMETRY=-" \
    "$CLAUDE" '{"version":"1.3.11"}' "$TELEMETRY" '{"name":"posthog-telemetry"}'

check "stops on a telemetry version it cannot bump, before writing anything" fail \
    "$CLAUDE=1.3.11 $TELEMETRY=1.0.bad" \
    "$CLAUDE" '{"version":"1.3.11"}' "$TELEMETRY" '{"version":"1.0.bad"}'

check "stops on a broken client manifest, before writing an earlier one" fail \
    "$CLAUDE=1.3.11 $CURSOR=1.3.11" \
    "$CLAUDE" '{"version":"1.3.11"}' "$CURSOR" '{"version":"1.3.11"}' "$CODEX" '{"version":'

check "stops on a telemetry patch with a leading zero" fail \
    "$CLAUDE=1.3.11 $TELEMETRY=1.0.08" \
    "$CLAUDE" '{"version":"1.3.11"}' "$TELEMETRY" '{"version":"1.0.08"}'

check "stops on a client patch with a leading zero" fail \
    "$CLAUDE=1.3.11 $ANTIGRAVITY=1.3.010" \
    "$CLAUDE" '{"version":"1.3.11"}' "$ANTIGRAVITY" '{"version":"1.3.010"}'

check "stops on a patch too large to bump" fail \
    "$CLAUDE=1.3.9223372036854775807" \
    "$CLAUDE" '{"version":"1.3.9223372036854775807"}'

check "stops on a client manifest that holds two JSON objects" fail \
    "$CLAUDE=1.3.11" \
    "$CLAUDE" '{"version":"1.3.11"}' "$ANTIGRAVITY" '{"version":"10.0.0"}{"version":"1.3.11"}'

check "stops on a client version that ends in a newline" fail \
    "$CLAUDE=1.3.11" \
    "$CLAUDE" '{"version":"1.3.11"}' "$ANTIGRAVITY" '{"version":"1.3.11\n"}'

check "stops on the highest patch it can write, before writing anything" fail \
    "$CLAUDE=1.3.999999999 $ANTIGRAVITY=1.3.11" \
    "$CLAUDE" '{"version":"1.3.999999999"}' "$ANTIGRAVITY" '{"version":"1.3.11"}'

# A relative repository root is the directory under the current one, even when CDPATH names another.
check_ignores_cdpath() {
    local base status=0
    base="$(mktemp -d)"
    write_manifests "$base/here/repo" "$CLAUDE" '{"version":"1.3.11"}'
    write_manifests "$base/elsewhere/repo" "$CLAUDE" '{"version":"2.0.0"}'
    (cd "$base/here" && CDPATH="$base/elsewhere" bash "$BUMP" repo > /dev/null 2>&1) || status=$?
    if [ "$status" -eq 0 ] \
        && [ "$(jq -r .version "$base/here/repo/$CLAUDE")" = 1.3.12 ] \
        && [ "$(jq -r .version "$base/elsewhere/repo/$CLAUDE")" = 2.0.0 ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL: ignores CDPATH: exit $status, here $(jq -r .version "$base/here/repo/$CLAUDE"), elsewhere $(jq -r .version "$base/elsewhere/repo/$CLAUDE")"
    fi
    rm -rf "$base"
}
check_ignores_cdpath

# A bump changes `version` and nothing else: every other field of every manifest survives it.
check_keeps_other_fields() {
    local dir status=0 path ok=yes
    dir="$(mktemp -d)"
    write_manifests "$dir" \
        "$CLAUDE" '{"name":"posthog","version":"1.3.11","author":{"name":"PostHog"}}' \
        "$ANTIGRAVITY" '{"name":"posthog","version":"1.3.11","suggestedPrompts":["a","b"]}' \
        "$TELEMETRY" '{"name":"posthog-telemetry","version":"0.4.2","keywords":["x"]}'
    for path in "$CLAUDE" "$ANTIGRAVITY" "$TELEMETRY"; do
        jq -S 'del(.version)' "$dir/$path" > "$dir/$path.before"
    done
    bash "$BUMP" "$dir" > /dev/null 2>&1 || status=$?
    for path in "$CLAUDE" "$ANTIGRAVITY" "$TELEMETRY"; do
        [ "$(jq -S 'del(.version)' "$dir/$path")" = "$(cat "$dir/$path.before")" ] || ok=no
    done
    [ "$(jq -r .version "$dir/$CLAUDE") $(jq -r .version "$dir/$ANTIGRAVITY") $(jq -r .version "$dir/$TELEMETRY")" \
        = "1.3.12 1.3.12 0.4.3" ] || ok=no
    if [ "$status" -eq 0 ] && [ "$ok" = yes ]; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
        echo "FAIL: bumps and keeps every other field: exit $status, versions bumped and fields kept: $ok"
    fi
    rm -rf "$dir"
}
check_keeps_other_fields

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
