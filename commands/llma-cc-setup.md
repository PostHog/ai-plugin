---
name: posthog:llma-cc-setup
description: Set up PostHog LLM Analytics to capture Claude Code sessions
argument-hint: [api-key]
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/llma-cc-status.sh *),Bash(echo:*),Bash(cat:*),Bash(mkdir:*)
---

# LLM Analytics — Claude Code Setup

Help the user configure PostHog LLM Analytics for Claude Code session capture.

## What this does

When enabled, every Claude Code session is automatically sent to PostHog's LLM Analytics as `$ai_generation`, `$ai_span`, and `$ai_trace` events — giving visibility into model usage, token consumption, tool calls, and costs.

**What gets sent to PostHog:** turning this on sends each session's content to the PostHog project you configure: your prompts, Claude's responses and thinking, the contents of files Claude reads, and the input and output of every tool call (shell commands, web fetches, MCP tools and so on). It also sends the model, token counts, timing, tool names, the project folder name, the git repository and branch, and your git email as the user ID.

Set `POSTHOG_LLMA_PRIVACY_MODE=true` to leave out prompts, responses, thinking, and tool input and output. Everything else in that list is still sent.

Before you set it up for someone, tell them what gets sent and confirm they want to turn it on.

## Configuration

Both `POSTHOG_LLMA_CC_ENABLED=true` and `POSTHOG_API_KEY` are required. Set them via environment variables — either in your shell profile or in Claude Code's settings.json `env` block.

### Required

- `POSTHOG_LLMA_CC_ENABLED` — Set to `true` to enable (must be explicitly opted in)
- `POSTHOG_API_KEY` — PostHog project API key (starts with `phc_`)

### Optional

- `POSTHOG_HOST` — PostHog instance URL (default: `https://us.i.posthog.com`, use `https://eu.i.posthog.com` for EU)
- `POSTHOG_LLMA_PRIVACY_MODE` — Set to `true` to redact prompt/output content (tokens and costs still captured)
- `POSTHOG_LLMA_DISTINCT_ID` — Override the distinct_id (default: git user email)
- `POSTHOG_LLMA_TRACE_GROUPING` — `session` (default) or `message`
- `POSTHOG_LLMA_CUSTOM_PROPERTIES` — JSON object of custom properties added to all events (e.g. `{"ai_product": "my-app"}`)

## Steps

1. Check if the env vars are already set, with the script under [Check current status](#check-current-status)
2. If the user provided an API key as an argument (`$ARGUMENTS`), guide them to set it
3. Help them choose US or EU hosting
4. Offer them a choice of how to configure

## Option 1: Claude Code settings.json (recommended)

For global setup, add to `~/.claude/settings.json`:

```json
{
  "env": {
    "POSTHOG_LLMA_CC_ENABLED": "true",
    "POSTHOG_API_KEY": "phc_...",
    "POSTHOG_HOST": "https://eu.i.posthog.com"
  }
}
```

For per-project setup, add to `.claude/settings.local.json`:

```json
{
  "env": {
    "POSTHOG_LLMA_CC_ENABLED": "true",
    "POSTHOG_API_KEY": "phc_...",
    "POSTHOG_HOST": "https://eu.i.posthog.com"
  }
}
```

### Custom properties

To tag all events with custom properties (e.g. for filtering in PostHog):

```json
{
  "env": {
    "POSTHOG_LLMA_CC_ENABLED": "true",
    "POSTHOG_API_KEY": "phc_...",
    "POSTHOG_LLMA_CUSTOM_PROPERTIES": "{\"ai_product\": \"my-app\", \"team\": \"platform\"}"
  }
}
```

## Option 2: Shell profile

```bash
export POSTHOG_LLMA_CC_ENABLED=true
export POSTHOG_API_KEY="phc_..."
export POSTHOG_HOST="https://eu.i.posthog.com"  # for EU, omit for US
export POSTHOG_LLMA_CUSTOM_PROPERTIES='{"ai_product": "my-app"}'  # optional
```

## Check current status

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/llma-cc-status.sh
```
