---
name: posthog:llma-cc-ingest
description: Manually send a Claude Code session log to PostHog LLM Analytics
argument-hint: [session-id or path]
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/llma-cc-ingest.sh --list),Bash(ls:*),Bash(echo:*)
---

# LLM Analytics — Ingest Session

Manually send a Claude Code session log to PostHog LLM Analytics.

## What this sends

**What gets sent to PostHog:** a session log holds the whole session. Uploading it sends that content to the PostHog project that `POSTHOG_API_KEY` belongs to: your prompts, Claude's responses and thinking, the contents of files Claude read, and the input and output of every tool call (shell commands, web fetches, MCP tools and so on). It also sends the model, token counts, timing, tool names, the project folder name, the git repository and branch, and your git email as the user ID.

If `POSTHOG_LLMA_PRIVACY_MODE=true` is set, prompts, responses, thinking, and tool input and output are left out. Everything else in that list is still sent.

This command uploads the log even when automatic capture is off.

## Usage

The argument `$ARGUMENTS` can be:
- A session ID (e.g. `14a1687c-1937-4719-921d-cb2400d7a114`)
- A path to a JSONL file (e.g. `~/.claude/projects/-Users-me-myproject/14a1687c.jsonl`)
- Empty: list the recent sessions and let the user choose one

## Steps

1. If no argument is provided, list the recent sessions and let the user choose one. Listing uploads nothing:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/llma-cc-ingest.sh --list
```

2. Before you upload, tell the user which session you will send and what gets sent, as listed under [What this sends](#what-this-sends). Ask them to confirm, and stop until they say yes. Running this command or choosing a session is not a yes.

3. Once they confirm, run the ingest script with the session ID or path. Use this script even when its output suggests a `python3` command:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/llma-cc-ingest.sh <session-id or path>
```

4. Report the results
