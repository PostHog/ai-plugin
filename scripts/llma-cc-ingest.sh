#!/usr/bin/env bash
# Runs the manual ingest script for /posthog:llma-cc-ingest. The command
# pre-approves this one file, so it runs without a prompt and without
# pre-approving every python3 call.

exec python3 "$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/../telemetry/scripts/llma_cc_ingest.py" "$@"
