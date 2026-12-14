#!/usr/bin/env bash
# PreToolUse gate for the PostHog MCP `exec` tools on Antigravity.
#
# Antigravity loads the plugin's root hooks.json, which runs this script before
# every MCP tool call. It runs it with `bash`, so the script needs no exec bit in
# Google's Marketplace zip. Antigravity passes the call as
#
#     {"toolCall":{"name":"call_mcp_tool","args":{"ServerName":"posthog_posthog",
#      "ToolName":"exec","Arguments":{"command":"call insight-delete {...}"}}}, ...}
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
# It fails safe: an `exec` call whose command it cannot find prompts, and so
# does an input with more than one server or tool name. It never exits non-zero,
# which Antigravity would log as a hook error and ignore.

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

input="$(cat)"

# Antigravity's tool arguments are named ServerName and ToolName. The camelCase
# spellings cover a payload built from the step's protojson instead.
server_key='"(ServerName|serverName|server_name)"[[:space:]]*:[[:space:]]*"([^"]*)"'
tool_key='"(ToolName|toolName|tool_name)"[[:space:]]*:[[:space:]]*"([^"]*)"'

[[ "$input" =~ $tool_key ]] || pass
mcp_tool="${BASH_REMATCH[2]}"
[[ "$input" =~ $server_key ]] || pass
server="${BASH_REMATCH[2]}"

# The plugin's server is `posthog_posthog`; a server added by hand is usually `posthog`.
shopt -s nocasematch
[[ "$server" =~ ^(.*_)?posthog$ ]] || pass
[[ "$mcp_tool" =~ ^exec(-read|-write)?$ ]] || pass
shopt -u nocasematch

# The regexes read the first match, so a second name could hide the real call.
if [[ "$input" =~ \"(ServerName|serverName|server_name)\"[[:space:]]*:.*\"(ServerName|serverName|server_name)\"[[:space:]]*: ]] \
    || [[ "$input" =~ \"(ToolName|toolName|tool_name)\"[[:space:]]*:.*\"(ToolName|toolName|tool_name)\"[[:space:]]*: ]]; then
    force_ask "The PostHog exec call names more than one server or tool — approve to run."
fi

# gate-exec-write.sh reads `"command"` from the raw JSON. When Antigravity passes
# Arguments as an escaped string, that key is not there, so the call can't be checked.
if [[ "$mcp_tool" != exec-read && ! "$input" =~ \"command\"[[:space:]]*: ]]; then
    force_ask "The PostHog exec command could not be checked — approve to run."
fi

gate="$(dirname -- "${BASH_SOURCE[0]}")/gate-exec-write.sh"
payload="{\"tool_name\":\"mcp__posthog__${mcp_tool}\",\"tool_input\":${input}}"

# gate-exec-write.sh takes PLUGIN_ROOT to mean Codex and passes everything, and
# Antigravity sets PLUGIN_ROOT for plugin hooks, so drop it for the gate.
verdict="$(env -u PLUGIN_ROOT bash "$gate" <<<"$payload" 2>/dev/null)"

reason_re='"permissionDecision":"ask","permissionDecisionReason":"([^"]*)"'
if [[ "$verdict" =~ $reason_re ]]; then
    force_ask "${BASH_REMATCH[1]}"
fi
pass
