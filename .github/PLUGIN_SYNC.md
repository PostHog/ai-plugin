# Plugin file sync

The daily sync (`.github/workflows/sync-plugin-files.yml`) regenerates `scripts/read-tools.txt` from the MCP tool definitions on PostHog/posthog master, regenerates the Gemini command files, and bumps the plugin versions when anything changed.

PR creation and auto-merge use the `releaser-ai-plugin` GitHub App.

GitHub Actions supplies the approval using `GITHUB_TOKEN`.

For how a release reaches each client after the sync, see [RELEASING.md](../RELEASING.md).

## Repository setup

An administrator must configure these settings before enabling auto-approval:

1. Open **Settings → Actions → General → Workflow permissions**.
2. Enable **Allow GitHub Actions to create and approve pull requests**.
3. Require the `tests` status check from GitHub Actions on `main`.

Organization policy must permit Actions approvals. Keep existing protections.

## Verification

After merging the workflow change, observe the next sync:

1. The release app creates the PR.
2. GitHub Actions approves it.
3. Auto-merge waits for required checks to pass before merging.

An approval failure stops the workflow before auto-merge is enabled.
