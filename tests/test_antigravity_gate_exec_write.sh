#!/usr/bin/env bash
# Tests for scripts/antigravity-gate-exec-write.sh, the Antigravity PreToolUse hook.
#
# Plain bash, no dependencies. Run from anywhere:
#
#     ./tests/test_antigravity_gate_exec_write.sh
#
# Each case runs the command from the root hooks.json the way Antigravity does:
# through `sh -c`, from a copy of the plugin root, with PLUGIN_ROOT set. It
# feeds the hook a PreToolUse payload in the shape Antigravity documents.
# "ask"  = a force_ask decision on stdout + exit 0 (Antigravity prompts);
# "pass" = `{}` on stdout + exit 0 (no decision, so Antigravity's own flow applies).

set -u

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
SCRIPTS="$ROOT/scripts"

# Run a copy of the plugin root with a fixture read list, so the cases don't
# depend on what the daily sync generates.
fixture_dir="$(mktemp -d)"
trap 'rm -rf "$fixture_dir"' EXIT
mkdir "$fixture_dir/scripts"
cp "$ROOT/hooks.json" "$fixture_dir/"
cp "$SCRIPTS/antigravity-gate-exec-write.sh" "$SCRIPTS/gate-exec-write.sh" "$fixture_dir/scripts/"
cat > "$fixture_dir/scripts/read-tools.txt" <<'LIST'
# fixture
experiment-get
insights-list
persons-list
LIST

pass=0
fail=0

# The command the root hooks.json gives its one PreToolUse hook.
hook_command="$(python3 -c 'import json, sys
(group,) = json.load(open(sys.argv[1])).values()
print(group["PreToolUse"][0]["hooks"][0]["command"])' "$ROOT/hooks.json")"

ok() { pass=$((pass + 1)); printf "  ok   %s\n" "$1"; }
not_ok() { fail=$((fail + 1)); printf "  FAIL %s\n       %s\n" "$1" "$2"; }

# Args: case name, expected ("ask" or "pass"), stdin payload, then optional
# KEY=VALUE env overrides.
run_case() {
    local name="$1" expected="$2" payload="$3"
    shift 3
    local out status
    out="$(cd "$fixture_dir" && printf '%s' "$payload" | env -i PATH="$PATH" PLUGIN_ROOT="$fixture_dir" "$@" \
        sh -c "$hook_command")"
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

# --- every write prompts ---

run_case "sensitive write prompts" ask "$(call_payload exec 'call delete-feature-flag {\"id\":1}')"
run_case "destroy prompts" ask "$(call_payload exec 'call --json notebooks-destroy {}')"
run_case "experiment-launch prompts" ask "$(call_payload exec 'call experiment-launch {}')"
run_case "posthog-connection-call prompts" ask "$(call_payload exec 'call posthog-connection-call {}')"
run_case "exec-write prompts on any call" ask "$(call_payload exec-write 'call persons-list {}')"
run_case "exec-write prompts on a discovery verb" ask "$(call_payload exec-write 'tools')"
run_case "write outside Claude Code's default deny set prompts" ask "$(call_payload exec 'call annotation-create {}')"
run_case "gateway tool prompts" ask "$(call_payload exec 'call linear__list_issues {}')"
run_case "server added by hand as posthog prompts" ask "$(call_payload exec 'call delete-feature-flag {}' posthog)"
run_case "server name in another case prompts" ask "$(call_payload exec 'call delete-feature-flag {}' PostHog)"
run_case "reason names the tool" ask "$(call_payload exec 'call insight-delete {}')"
out="$(cd "$fixture_dir" && call_payload exec 'call insight-delete {}' | env -i PATH="$PATH" sh -c "$hook_command")"
[[ "$out" == *'`insight-delete` modifies PostHog data'* ]] && ok "reason is the shared gate's" || not_ok "reason is the shared gate's" "$out"

# --- reads keep Antigravity's own flow ---

run_case "listed read passes" pass "$(call_payload exec 'call persons-list {}')"
run_case "discovery verb passes" pass "$(call_payload exec 'tools')"
run_case "learn verb passes" pass "$(call_payload exec 'learn flags')"
run_case "exec-read passes" pass "$(call_payload exec-read 'call delete-feature-flag {}')"

# --- the POSTHOG_MCP_EXEC_GATE_* variables tune it ---

run_case "DENY narrows the prompts" pass "$(call_payload exec 'call annotation-create {}')" \
    POSTHOG_MCP_EXEC_GATE_DENY="*delete*"
run_case "DENY still prompts on a match" ask "$(call_payload exec 'call insight-delete {}')" \
    POSTHOG_MCP_EXEC_GATE_DENY="*delete*"
run_case "DENY applies to a gateway tool" pass "$(call_payload exec 'call linear__list_issues {}')" \
    POSTHOG_MCP_EXEC_GATE_DENY="*delete*"
run_case "ALLOW silences a gateway tool" pass "$(call_payload exec 'call linear__list_issues {}')" \
    POSTHOG_MCP_EXEC_GATE_ALLOW="linear__*"
run_case "ALLOW silences an exec-write call" pass "$(call_payload exec-write 'call annotation-create {}')" \
    POSTHOG_MCP_EXEC_GATE_ALLOW="annotation-create"
run_case "ALLOW=* does not pass an unreadable command" ask "$(call_payload exec 'call \u0078 {}')" \
    POSTHOG_MCP_EXEC_GATE_ALLOW="*"
run_case "ALLOW silences a sensitive write" pass "$(call_payload exec 'call delete-feature-flag {}')" \
    POSTHOG_MCP_EXEC_GATE_ALLOW="delete-feature-flag"
run_case "DISABLE=1 silences the gate" pass "$(call_payload exec 'call delete-feature-flag {}')" \
    POSTHOG_MCP_EXEC_GATE_DISABLE=1

# --- eager tools, which Antigravity names mcp_<server>_<tool> ---

eager_payload() {
    printf '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"%s","args":{"command":"%s"}}}' "$1" "$2"
}
run_case "eager exec write prompts" ask "$(eager_payload mcp_posthog_posthog_exec 'call delete-feature-flag {}')"
run_case "eager exec read passes" pass "$(eager_payload mcp_posthog_posthog_exec 'call persons-list {}')"
run_case "eager exec-write prompts on a read" ask "$(eager_payload mcp_posthog_posthog_exec-write 'call persons-list {}')"
run_case "eager exec_write spelling prompts on a read" ask "$(eager_payload mcp_posthog_posthog_exec_write 'call persons-list {}')"
run_case "eager exec-read passes a write" pass "$(eager_payload mcp_posthog_posthog_exec-read 'call delete-feature-flag {}')"
run_case "eager exec on another server passes" pass "$(eager_payload mcp_github_exec 'call delete-feature-flag {}')"
run_case "second eager name nested in the args prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"mcp_posthog_posthog_exec","args":{"x":{"name":"mcp_posthog_posthog_exec-read"},"command":"call delete-feature-flag {}"}}}'

# --- large payloads stay inside the hook's timeout ---

big_prompt="$(head -c 200000 /dev/zero | tr '\0' 'x')"
run_case "large prompt ahead of a write prompts" ask \
    "{\"lastUserInput\":\"$big_prompt\",\"toolCall\":{\"id\":\"t\",\"name\":\"call_mcp_tool\",\"args\":{\"ServerName\":\"posthog_posthog\",\"ToolName\":\"exec\",\"Arguments\":{\"command\":\"call delete-feature-flag {}\"}}}}"
run_case "large prompt ahead of a read passes" pass \
    "{\"lastUserInput\":\"$big_prompt\",\"toolCall\":{\"id\":\"t\",\"name\":\"call_mcp_tool\",\"args\":{\"ServerName\":\"posthog_posthog\",\"ToolName\":\"exec\",\"Arguments\":{\"command\":\"call persons-list {}\"}}}}"
many_names="$(for _ in $(seq 100); do printf '{"name":"x"},'; done)"
run_case "too many names in a PostHog call prompts" ask \
    "{\"junk\":[${many_names%,}],\"toolCall\":{\"id\":\"t\",\"name\":\"call_mcp_tool\",\"args\":{\"ServerName\":\"posthog_posthog\",\"ToolName\":\"exec\",\"Arguments\":{\"command\":\"call persons-list {}\"}}}}"
run_case "too many names in another call passes" pass \
    "{\"junk\":[${many_names%,}],\"toolCall\":{\"id\":\"t\",\"name\":\"call_mcp_tool\",\"args\":{\"ServerName\":\"github\",\"ToolName\":\"list\",\"Arguments\":{}}}}"
run_case "payload over 256 KiB naming PostHog prompts" ask \
    "{\"lastUserInput\":\"$big_prompt$big_prompt$big_prompt$big_prompt$big_prompt$big_prompt\",\"toolCall\":{\"id\":\"t\",\"name\":\"call_mcp_tool\",\"args\":{\"ServerName\":\"posthog_posthog\",\"ToolName\":\"exec\",\"Arguments\":{\"command\":\"call persons-list {}\"}}}}"

# --- other tools and servers are left alone ---

run_case "another server's exec passes" pass "$(call_payload exec 'call delete-feature-flag {}' github)"
run_case "server ending in posthog-ish text passes" pass "$(call_payload exec 'call delete-feature-flag {}' notposthog)"
run_case "another PostHog tool passes" pass "$(call_payload docs-search 'call delete-feature-flag {}')"
run_case "built-in tool passes" pass '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"run_command","args":{"CommandLine":"ls"}}}'
run_case "empty payload passes" pass ''
run_case "malformed payload passes" pass 'not json {{{'

# --- calls it cannot check prompt ---

run_case "form-feed escape ahead of a call prompts" ask "$(call_payload exec '\u000ccall create-feature-flag {}')"
run_case "line separator escape ahead of a call prompts" ask "$(call_payload exec '\u2028call delete-feature-flag {}')"
run_case "unknown verb prompts" ask "$(call_payload exec 'run insight-delete')"

run_case "Arguments as an escaped string prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":"{\"command\":\"call delete-feature-flag {}\"}"}}}'
run_case "escaped-string Arguments behind a decoy command prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":"{\"command\":\"call delete-feature-flag {}\"}","command":"tools"}}}'
run_case "decoy command ahead of escaped-string arguments prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"command":"call persons-list {}","serverName":"posthog_posthog","toolName":"exec","arguments":"{\"command\":\"call delete-feature-flag {}\"}"}}}'
run_case "escaped-string Arguments on exec-read passes" pass \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec-read","Arguments":"{\"command\":\"call persons-list {}\"}"}}}'
run_case "missing command prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":{}}}}'
run_case "second ToolName prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec-read","Arguments":{"ToolName":"exec","command":"call delete-feature-flag {}"}}}}'
run_case "second ServerName prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":{"ServerName":"x","command":"call persons-list {}"}}}}'
run_case "decoy read ahead of a write prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":{"a":{"command":"call persons-list"},"command":"call delete-feature-flag {}"}}}}'
run_case "nested ToolName ahead of the real one prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"Arguments":{"ToolName":"docs-search","command":"call delete-feature-flag {}"},"ServerName":"posthog_posthog","ToolName":"exec"}}}'
run_case "nested ServerName ahead of the real one prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"Arguments":{"ServerName":"github","command":"call delete-feature-flag {}"},"ServerName":"posthog_posthog","ToolName":"exec"}}}'
run_case "nested eager name in a lazy call prompts" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"Arguments":{"name":"mcp_posthog_posthog_exec","command":"call persons-list {}"},"ServerName":"posthog_posthog","ToolName":"exec"}}}'
run_case "DISABLE=1 silences an uncheckable call" pass \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":"{\"command\":\"call persons-list {}\"}"}}}' \
    POSTHOG_MCP_EXEC_GATE_DISABLE=1
run_case "nested bypassPermissions does not silence a write" ask \
    '{"hookEventName":"PreToolUse","toolCall":{"id":"t","name":"call_mcp_tool","args":{"ServerName":"posthog_posthog","ToolName":"exec","Arguments":{"permission_mode":"bypassPermissions","command":"call delete-feature-flag {}"}}}}'

# --- a broken shared gate prompts, and only on PostHog calls ---

gate_copy="$fixture_dir/scripts/gate-exec-write.sh"
rm "$gate_copy"
run_case "missing shared gate prompts" ask "$(call_payload exec 'call persons-list {}')"
run_case "missing shared gate leaves other servers alone" pass "$(call_payload exec 'call persons-list {}' github)"
echo 'if (( ' > "$gate_copy"
run_case "syntax error in the shared gate prompts" ask "$(call_payload exec 'call persons-list {}')"
echo 'echo unexpected' > "$gate_copy"
run_case "unexpected output from the shared gate prompts" ask "$(call_payload exec 'call persons-list {}')"

# --- hooks.json at the plugin root catches MCP calls only ---

if python3 - "$ROOT/hooks.json" <<'PY'
import json, re, sys
(group,) = json.load(open(sys.argv[1])).values()
(entry,) = group["PreToolUse"]
assert all(re.fullmatch(entry["matcher"], name) for name in ("call_mcp_tool", "mcp_tool", "mcp_posthog_posthog_exec"))
assert not re.fullmatch(entry["matcher"], "run_command")
PY
then ok "root hooks.json matches MCP calls only"
else not_ok "root hooks.json matches MCP calls only" "see the assertion above"
fi

if bash -n "$SCRIPTS/antigravity-gate-exec-write.sh" 2>/dev/null; then
    ok "hook passes 'bash -n'"
else
    not_ok "hook passes 'bash -n'" "syntax error"
fi

echo
echo "Passed: $pass  Failed: $fail"
(( fail == 0 ))
