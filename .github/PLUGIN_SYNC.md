# Plugin file sync

The daily sync (`.github/workflows/sync-plugin-files.yml`) regenerates `scripts/read-tools.txt` from the MCP tool definitions on PostHog/posthog master, regenerates the Gemini command files, and bumps the plugin versions when anything changed.

PR creation and auto-merge use the `releaser-ai-plugin` GitHub App. The workflow gets its token through GitHub's workload federation, which gives a token only to scheduled and manual runs of this workflow on `main`.

The `approver-ai-plugin` GitHub App supplies the approval. It has only the pull requests write permission and no private key. The workflow gets its token through GitHub's workload federation, which gives a token only to scheduled runs of this workflow on `main`.

The `approve` job runs no repository code. It approves the PR only when the `releaser-ai-plugin` App opened it and every changed file is one that the sync writes. That file list must match the unowned paths in `.github/CODEOWNERS`.

A manual run (`workflow_dispatch`) does not approve its PR, because the approver's federation policy accepts only scheduled runs. A person reviews and approves that PR, and auto-merge then merges it. A manual run always syncs `main`.

For how a release reaches each client after the sync, see [RELEASING.md](../RELEASING.md).

## Repository setup

The sync needs:

1. The `releaser-ai-plugin` App, with a workload federation policy for this workflow on `main` and the `schedule` and `workflow_dispatch` events.
2. The `approver-ai-plugin` App, installed on this repository only, with a workload federation policy for this workflow on `main` and the `schedule` event.
3. The `tests` status check from GitHub Actions, required on `main`.

The sync does not need **Allow GitHub Actions to create and approve pull requests**. Keep existing protections.

## Verification

After merging a workflow change, observe the next scheduled sync that has changes:

1. The release app creates the PR and turns on auto-merge.
2. The approver app approves it.
3. Auto-merge waits for required checks to pass before merging.

If a check in the `approve` job fails, the job does not approve. The PR keeps auto-merge on and waits for a person to approve it.
