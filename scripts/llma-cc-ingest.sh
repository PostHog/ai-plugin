#!/usr/bin/env bash
# Runs the manual ingest script for /posthog:llma-cc-ingest. The command
# pre-approves this one file, so it runs without a prompt and without
# pre-approving every python3 call. -I keeps Python from importing a project's
# own modules, such as a json.py, when PYTHONPATH points at the project.

exec python3 -I "$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/../telemetry/scripts/llma_cc_ingest.py" "$@"
