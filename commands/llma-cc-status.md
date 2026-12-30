---
name: posthog:llma-cc-status
description: Check if Claude Code sessions are being sent to PostHog LLM Analytics
allowed-tools: Bash(bash ${CLAUDE_PLUGIN_ROOT}/scripts/llma-cc-status.sh *)
---

# LLM Analytics — Claude Code Status

Check the status of the PostHog LLM Analytics integration for Claude Code.

## Steps

1. Print the settings and the last send status:

```bash
bash ${CLAUDE_PLUGIN_ROOT}/scripts/llma-cc-status.sh
```

2. Summarize the results for the user:
   - If API key is not set: explain they need to run `/posthog:llma-cc-setup`
   - If API key is set but `POSTHOG_LLMA_CC_ENABLED` is not `true`: explain that capture is off, so no session is sent automatically. To turn it on, they can run `/posthog:llma-cc-setup`
   - If API key is set, `POSTHOG_LLMA_CC_ENABLED` is `true` and there is no status file: explain that data will be sent after the next session ends
   - If status file exists: show when the last session was sent, how many events, and whether it succeeded
