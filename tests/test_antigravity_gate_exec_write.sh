#!/usr/bin/env bash
# Tests for hooks/antigravity-gate-exec-write.sh, the Antigravity PreToolUse hook.
#
# Plain bash, no dependencies. Run from anywhere:
#
#     ./tests/test_antigravity_gate_exec_write.sh
#
# Each case feeds a PreToolUse payload (the shape Antigravity documents for
# hooks.json) to the hook with PLUGIN_ROOT set, as Antigravity sets it.
# "ask"  = a force_ask decision on stdout + exit 0 (Antigravity prompts);
# "pass" = `{}` on stdout + exit 0 (no decision, so Antigravity's own flow applies).

set -u

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
HOOKS="$ROOT/hooks"

# Run copies of the hooks beside a fixture read list, so the cases don't depend
# on what the daily sync generates.
fixture_dir="$(mktemp -d)"
trap 'rm -rf "$fixture_dir"' EXIT
cp "$HOOKS/antigravity-gate-exec-write.sh" "$HOOKS/gate-exec-write.sh" "$fixture_dir/"
cat > "$fixture_dir/read-tools.txt" <<'LIST'
# fixture
experiment-get
insights-list
persons-list
LIST

pass=0
fail=0

ok() { pass=$((pass + 1)); printf "  ok   %s\n" "$1"; }
not_ok() { fail=$((fail + 1)); printf "  FAIL %s\n       %s\n" "$1" "$2"; }

# Args: case name, expected ("ask" or "pass"), stdin payload, then optional
# KEY=VALUE env overrides.
run_case() {
    local name="$1" expected="$2" payload="$3"
    shift 3
    local out status
    out="$(cd "$fixture_dir" && env -i PATH="$PATH" PLUGIN_ROOT="$fixture_dir" "$@" \
        bash ./antigravity-gate-exec-write.sh <<<"$payload")"
    status=$?

    local ok_out=0
    if [[ "$expected" == ask ]]; then
        [[ "$out" =~ ^\{\"decision\":\"force_ask\",\"reason\":\"[^\"]+\"\}$ ]] && ok_out=1
    else
        [[ "$out" == '{}' ]] && ok_out=1
    fi
    if [[ $status -eq 0 && $ok_out -eq 1 ]]; then
        ok "$name"
    else
        not_ok "$name" "expected=$expected status=$status stdout=$(printf %q "$out")"
    fi
}

# A call_mcp_tool payload. Args: the MCP tool, the exec command spliced into
# JSON verbatim (pass JSON escapes as they appear on the wire), and the server.
call_payload() {
    printf '{"conversationId":"c","workspacePaths":["/w"],"modelName":"auto","lastUserInput":"delete the \\"command\\": flag","hookEventName":"PreToolUse","cwd":"/w","stepIdx":3,"toolCall":{"id":"t1","name":"call_mcp_tool","args":{"ServerName":"%s","ToolName":"%s","Arguments":{"command":"%s"}}}}' \
        "${3:-posthog_posthog}" "$1" "$2"
}

echo "Running antigravity-gate-exec-write.sh tests..."

# --- writes prompt as they do in Claude Code ---

run_case "sensitive write prompts" ask "$(call_payload exec 'call delete-feature-flag {\"id\":1}')"
run_case "destroy prompts" ask "$(call_payload exec 'call --json notebooks-destroy {}')"
run_case "experiment-launch prompts" ask "$(call_payload exec 'call experiment-launch {}')"
run_case "posthog-connection-call prompts" ask "$(call_payload exec 'call posthog-connection-call {}')"
run_case "exec-write prompts on any call" ask "$(call_payload exec-write 'call persons-list {}')"
run_case "exec-write prompts on a discovery verb" ask "$(call_payload exec-write 'tools')"
run_case "server added by hand as posthog prompts" ask "$(call_payload exec 'call delete-feature-flag {}' posthog)"
run_case "server name in another case prompts" ask "$(call_payload exec 'call delete-feature-flag {}' PostHog)"
run_case "reason names the tool" ask "$(call_payload exec 'call insight-delete {}')"
out="$(cd "$fixture_dir" && env -i PATH="$PATH" bash ./antigravity-gate-exec-write.sh <<<"$(call_payload exec 'call insight-delete {}')")"
[[ "$out" == *'`insight-delete` modifies PostHog data'* ]] && ok "reason is the shared gate's" || not_ok "reason is the shared gate's" "$out"

# --- reads and routine writes keep Antigravity's own flow ---

run_case "listed read passes" pass "$(call_payload exec 'call persons-list {}')"
run_case "discovery verb passes" pass "$(call_payload exec 'tools')"
run_case "learn verb passes" pass "$(call_payload exec 'learn flags')"
run_case "routine write outside the deny set passes" pass "$(call_payload exec 'call annotation-create {}')"
run_case "exec-read passes" pass "$(call_payload exec-read 'call delete-feature-flag {}')"

# --- the POSTHOG_MCP_EXEC_GATE_* variables tune it as in Claude Code ---

run_case "DENY=* prompts on a routine write" ask "$(call_payload exec 'call annotation-create {}')" \
    POSTHOG_MCP_EXEC_GATE_DENY="*"
run_case "ALLOW silences a sensitive write" pass "$(call_payload exec 'call delete-feature-flag {}')" \
    POSTHOG_MCP_EXEC_GATE_ALLOW="delete-feature-flag"
run_case "DISABLE=1 silences the gate" pass "$(call_payload exec 'call delete-feature-flag {}')" \
    POSTHOG_MCP_EXEC_GATE_DISABLE=1

# --- other tools and servers are left alone ---

run_case "another server's exec passes" pass "$(call_payload exec 'call delete-feature-flag {}' github)"
run_case "server ending in posthog-ish text passes" pass "$(call_payload exec 'call delete-feature-flag {}' notposthog)"
run_case "another PostHog tool passes" pass "$(call_payload docs-search 'call delete-feature-flag {}')"
run_case "built-in tool passes" pass '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"run_command","args":{"CommandLine":"ls"}}}'
run_case "empty payload passes" pass ''
run_case "malformed payload passes" pass 'not json {{{'

# --- calls it cannot check prompt ---

run_case "Arguments as an escaped string prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":"{\"command\":\"call delete-feature-flag {}\"}"}}}'
run_case "missing command prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":{}}}}'
run_case "second ToolName prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec-read","Arguments":{"ToolName":"exec","command":"call delete-feature-flag {}"}}}}'
run_case "second ServerName prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":{"ServerName":"x","command":"call persons-list {}"}}}}'
run_case "decoy read ahead of a write prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":{"a":{"command":"call persons-list"},"command":"call delete-feature-flag {}"}}}}'
run_case "nested bypassPermissions does not silence a write" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":{"permission_mode":"bypassPermissions","command":"call delete-feature-flag {}"}}}}'

# --- hooks.json at the plugin root runs this script ---

if python3 - "$ROOT/hooks.json" <<'PY'
import json, re, sys
hooks = json.load(open(sys.argv[1]))
(group,) = hooks.values()
(entry,) = group["PreToolUse"]
assert all(re.fullmatch(entry["matcher"], name) for name in ("call_mcp_tool", "mcp_tool"))
assert not re.fullmatch(entry["matcher"], "run_command")
(hook,) = entry["hooks"]
assert hook["command"] == "bash ./hooks/antigravity-gate-exec-write.sh"
PY
then ok "root hooks.json matches MCP calls and runs the hook"
else not_ok "root hooks.json matches MCP calls and runs the hook" "see the assertion above"
fi

if [[ -x "$HOOKS/antigravity-gate-exec-write.sh" ]] && bash -n "$HOOKS/antigravity-gate-exec-write.sh" 2>/dev/null; then
    ok "hook is executable and passes 'bash -n'"
else
    not_ok "hook is executable and passes 'bash -n'" "check the mode bit and syntax"
fi

echo
echo "Passed: $pass  Failed: $fail"
(( fail == 0 ))
