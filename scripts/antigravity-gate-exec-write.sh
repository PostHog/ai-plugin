#!/usr/bin/env bash
# PreToolUse gate for the PostHog MCP `exec` tools on Antigravity.
#
# Antigravity loads the plugin's root hooks.json, which runs this script before
# every MCP tool call. It runs it with `bash` from the plugin root, so the
# script needs no exec bit in Google's Marketplace zip. It lives in scripts/,
# with gate-exec-write.sh and read-tools.txt, because that is the directory
# Antigravity's docs name for hook scripts in a Marketplace bundle. A call comes
# in one of two forms:
#
#   lazy:  {"toolCall":{"name":"call_mcp_tool","args":{"ServerName":"posthog_posthog",
#           "ToolName":"exec","Arguments":{"command":"call insight-delete {...}"}}}, ...}
#   eager: {"toolCall":{"name":"mcp_posthog_posthog_exec","args":{"command":"..."}}, ...}
#
# Eager is the form for tools a user marks eager in mcp_config.json.
#
# This script hands PostHog `exec`, `exec-read` and `exec-write` calls to
# gate-exec-write.sh in the payload shape that script reads. Every command that
# isn't a known read prompts, tools from other servers connected to PostHog
# included, because Antigravity only sees PostHog's `exec`. The
# POSTHOG_MCP_EXEC_GATE_* variables tune it, with DENY defaulting to `*`. A
# prompt is answered with `force_ask`, which prompts even when the user chose
# "Always allow" for the tool, because the PostHog server runs reads and writes
# through the same `exec` tool.
#
# hooks.json runs this script on macOS and Linux. On Windows, where `bash` may be
# missing or an empty WSL stub, it runs antigravity-gate-exec-write.ps1, which
# makes the same decisions. Its `test %OS% != Windows_NT` picks the script: `sh`
# reads `%OS%` literally, and cmd.exe expands it or has no `test`.
#
# Every other answer is `{}`, which Antigravity reads as no decision, so its own
# permission flow applies. The script never answers `allow`.
#
# It fails safe. A PostHog `exec` call prompts when its command can't be found,
# when gate-exec-write.sh is missing or fails, and when the payload holds more
# than one server name, tool name, or PostHog `exec` tool name, since a name
# nested in the arguments could hide the real one. The script never exits non-zero, which Antigravity would log as a hook
# error and ignore.

trap 'exit 0' EXIT
set -u

pass() {
    printf '{}'
    exit 0
}

force_ask() {
    printf '{"decision":"force_ask","reason":"%s"}' "$1"
    exit 0
}

# The shared gate's switch-off, checked first so this script's own prompts honor it.
if [[ -n "${POSTHOG_MCP_EXEC_GATE_DISABLE:-}" && "${POSTHOG_MCP_EXEC_GATE_DISABLE}" != "0" ]]; then
    pass
fi

input="$(cat)"

# Past these limits the payload is not checked, so the hook stays well inside
# its timeout: a payload that mentions PostHog prompts, and any other passes.
max_bytes=262144
max_matches=16
too_big() {
    shopt -s nocasematch
    [[ "$input" == *posthog* ]] && force_ask "The PostHog exec call is too large to check — approve to run."
    pass
}
(( ${#input} <= max_bytes )) || too_big

# The plugin's server is `posthog_posthog`; a server added by hand is usually `posthog`.
server_re='^(.*_)?[Pp][Oo][Ss][Tt][Hh][Oo][Gg]$'
tool_re='^exec(-read|-write)?$'
eager_re='^mcp_(.*_)?[Pp][Oo][Ss][Tt][Hh][Oo][Gg]_exec([-_]read|[-_]write)?$'

server_count=0 tool_count=0 posthog_server=0 exec_tools=0 eager_calls=0 variant=""

# Reads every string value of a key matching the regex $1, wherever it sits in
# the JSON, and counts it as kind $2. Names are plain identifiers, so a value
# ends at its first quote. Each match hands the regex only the text after it,
# and the match count is capped, so the scan stays bounded. It needs no temp files.
scan() {
    local rest="$input" value matches=0
    local re="\"($1)\"[[:space:]]*:[[:space:]]*\"([^\"]*)\"(.*)"
    while [[ "$rest" =~ $re ]]; do
        matches=$((matches + 1))
        (( matches <= max_matches )) || too_big
        value="${BASH_REMATCH[2]}"
        rest="${BASH_REMATCH[3]}"
        case "$2" in
            server)
                server_count=$((server_count + 1))
                [[ "$value" =~ $server_re ]] && posthog_server=1
                ;;
            tool)
                tool_count=$((tool_count + 1))
                if [[ "$value" =~ $tool_re ]]; then
                    exec_tools=1
                    variant="${BASH_REMATCH[1]}"
                fi
                ;;
            name)
                if [[ "$value" =~ $eager_re ]]; then
                    eager_calls=$((eager_calls + 1))
                    variant="${BASH_REMATCH[2]/_/-}"
                fi
                ;;
        esac
    done
}

# Antigravity names call_mcp_tool's arguments ServerName and ToolName; the
# camelCase spellings cover a payload built from the step's protojson. Eager
# tools are named mcp_<server>_<tool>, the format agy 1.5.22 builds their names with
# (`mcp_%s_%s` in its binary).
scan 'ServerName|serverName' server
scan 'ToolName|toolName' tool
scan name name

lazy_call=$(( posthog_server && exec_tools ))
(( lazy_call || eager_calls )) || pass

# Any second name makes the call ambiguous, whichever one comes first.
if (( server_count > 1 || tool_count > 1 || eager_calls > 1 || (lazy_call && eager_calls) )); then
    force_ask "The PostHog exec call names more than one server or tool — approve to run."
fi

# gate-exec-write.sh reads `"command"` from the raw JSON. When Antigravity
# passes the arguments as an escaped string, the real command is hidden inside
# it, and any `"command"` key the gate finds elsewhere is a decoy, so the call
# can't be checked.
string_args_re='"([Aa]rguments)"[[:space:]]*:[[:space:]]*"'
if [[ "$variant" != -read && ( "$input" =~ $string_args_re || ! "$input" =~ \"command\"[[:space:]]*: ) ]]; then
    force_ask "The PostHog exec command could not be checked — approve to run."
fi

gate="$(dirname -- "${BASH_SOURCE[0]}")/gate-exec-write.sh"

# The payload goes through a pipe, not a here-string, so a full temp volume
# can't hand the gate an empty input.
if ! verdict="$(printf '{"tool_name":"mcp__posthog__exec%s","tool_input":%s}' "$variant" "$input" \
    | bash "$gate" --fail-closed-tunable 2>/dev/null)"; then
    force_ask "The PostHog write gate could not run — approve to run."
fi
[[ -n "$verdict" ]] || pass

reason_re='"permissionDecision":"ask","permissionDecisionReason":"([^"]*)"'
if [[ "$verdict" =~ $reason_re ]]; then
    force_ask "${BASH_REMATCH[1]}"
fi
force_ask "The PostHog exec command could not be checked — approve to run."
