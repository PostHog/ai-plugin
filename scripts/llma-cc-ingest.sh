#!/usr/bin/env bash
# Runs the manual ingest script for /posthog:llma-cc-ingest. The command
# pre-approves only `--list`, which uploads nothing, so an upload still goes
# through Claude Code's permission check. -I keeps Python from importing a
# project's own modules, such as a json.py, when PYTHONPATH points at the project.

exec python3 -I "$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)/../telemetry/scripts/llma_cc_ingest.py" "$@"
