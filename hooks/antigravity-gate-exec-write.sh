#!/usr/bin/env bash
# PreToolUse gate for the PostHog MCP `exec` tools on Antigravity.
#
# Antigravity loads the plugin's root hooks.json, which runs this script before
# every MCP tool call. It runs it with `bash` from the plugin root, so the
# script needs no exec bit in Google's Marketplace zip. A call comes in one of
# two forms:
#
#   lazy:  {"toolCall":{"name":"call_mcp_tool","args":{"ServerName":"posthog_posthog",
#           "ToolName":"exec","Arguments":{"command":"call insight-delete {...}"}}}, ...}
#   eager: {"toolCall":{"name":"mcp_posthog_posthog_exec","args":{"command":"..."}}, ...}
#
# Eager is the form for tools a user marks eager in mcp_config.json.
#
# This script hands PostHog `exec`, `exec-read` and `exec-write` calls to
# gate-exec-write.sh in the payload shape that script reads, so writes prompt
# exactly as they do in Claude Code, and the POSTHOG_MCP_EXEC_GATE_* variables
# tune it the same way. A prompt is answered with `force_ask`, which prompts even
# when the user chose "Always allow" for the tool, because the PostHog server
# runs reads and writes through the same `exec` tool.
#
# Every other answer is `{}`, which Antigravity reads as no decision, so its own
# permission flow applies. The script never answers `allow`.
#
# It fails safe. A PostHog `exec` call prompts when its command can't be found,
# and when the payload holds more than one server name, tool name, or PostHog
# `exec` tool name, since a name nested in the arguments could hide the real
# one. The script never exits non-zero, which Antigravity would log as a hook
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

# Prints every string value of a key matching the regex $1, one per line,
# wherever it sits in the JSON. Names are plain identifiers, so a value ends at
# its first quote.
values_of() {
    local rest="$input" re="\"($1)\"[[:space:]]*:[[:space:]]*\"([^\"]*)\""
    while [[ "$rest" =~ $re ]]; do
        printf '%s\n' "${BASH_REMATCH[2]}"
        rest="${rest#*"${BASH_REMATCH[0]}"}"
    done
}

# Antigravity names call_mcp_tool's arguments ServerName and ToolName; the
# camelCase spellings cover a payload built from the step's protojson.
servers="$(values_of 'ServerName|serverName')"
tools="$(values_of 'ToolName|toolName')"
names="$(values_of name)"

# The plugin's server is `posthog_posthog`; a server added by hand is usually `posthog`.
server_re='^(.*_)?[Pp][Oo][Ss][Tt][Hh][Oo][Gg]$'
tool_re='^exec(-read|-write)?$'
eager_re='^mcp_(.*_)?[Pp][Oo][Ss][Tt][Hh][Oo][Gg]_exec([-_]read|[-_]write)?$'

server_count=0 tool_count=0 posthog_server=0 exec_tools=0 eager_calls=0 variant=""
while IFS= read -r value; do
    [[ -n "$value" ]] || continue
    server_count=$((server_count + 1))
    [[ "$value" =~ $server_re ]] && posthog_server=1
done <<<"$servers"
while IFS= read -r value; do
    [[ -n "$value" ]] || continue
    tool_count=$((tool_count + 1))
    if [[ "$value" =~ $tool_re ]]; then
        exec_tools=1
        variant="${BASH_REMATCH[1]}"
    fi
done <<<"$tools"
while IFS= read -r value; do
    if [[ "$value" =~ $eager_re ]]; then
        eager_calls=$((eager_calls + 1))
        variant="${BASH_REMATCH[2]/_/-}"
    fi
done <<<"$names"

lazy_call=$(( posthog_server && exec_tools ))
(( lazy_call || eager_calls )) || pass

# Any second name makes the call ambiguous, whichever one comes first.
if (( server_count > 1 || tool_count > 1 || eager_calls > 1 || (lazy_call && eager_calls) )); then
    force_ask "The PostHog exec call names more than one server or tool — approve to run."
fi

# gate-exec-write.sh reads `"command"` from the raw JSON. When Antigravity
# passes the arguments as an escaped string, that key is not there, so the
# call can't be checked.
if [[ "$variant" != -read && ! "$input" =~ \"command\"[[:space:]]*: ]]; then
    force_ask "The PostHog exec command could not be checked — approve to run."
fi

gate="$(dirname -- "${BASH_SOURCE[0]}")/gate-exec-write.sh"

# gate-exec-write.sh takes PLUGIN_ROOT to mean Codex and passes everything, and
# Antigravity sets PLUGIN_ROOT for plugin hooks, so the gate runs without it.
# The payload goes through a pipe, not a here-string, so a full temp volume
# can't hand the gate an empty input.
verdict="$(printf '{"tool_name":"mcp__posthog__exec%s","tool_input":%s}' "$variant" "$input" \
    | env -u PLUGIN_ROOT bash "$gate" 2>/dev/null)"

reason_re='"permissionDecision":"ask","permissionDecisionReason":"([^"]*)"'
if [[ "$verdict" =~ $reason_re ]]; then
    force_ask "${BASH_REMATCH[1]}"
fi
pass
