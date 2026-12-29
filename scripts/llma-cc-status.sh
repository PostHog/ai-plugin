#!/usr/bin/env bash
# Prints the capture settings and the last send status for /posthog:llma-cc-status
# and /posthog:llma-cc-setup. The commands pre-approve this one file, so they run
# without a prompt and without pre-approving a whole interpreter.
#
# The output goes into the conversation, so the API key is reported as set or
# not set and its value is never printed.

if [ -n "${POSTHOG_API_KEY:+x}" ]; then
    api_key="(set)"
else
    api_key="(not set)"
fi

echo "POSTHOG_LLMA_CC_ENABLED=${POSTHOG_LLMA_CC_ENABLED:-(not set, defaults to false)}"
echo "POSTHOG_API_KEY=$api_key"
echo "POSTHOG_HOST=${POSTHOG_HOST:-(not set, defaults to US)}"
echo "POSTHOG_LLMA_PRIVACY_MODE=${POSTHOG_LLMA_PRIVACY_MODE:-(not set, defaults to false)}"
echo "POSTHOG_LLMA_CUSTOM_PROPERTIES=${POSTHOG_LLMA_CUSTOM_PROPERTIES:-(not set)}"
echo

# The capture code reads its own status file, so this looks where the hook wrote it on every OS.
telemetry="$(CDPATH= cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../telemetry" && pwd)"
# -I keeps Python from importing modules from the folder the user has open, such as a project's own json.py.
python3 -I - "$telemetry" <<'PY'
import json
import sys

sys.path.insert(0, sys.argv[1])
from posthog_llma import read_status

status = read_status()
print(json.dumps(status, indent=2) if status else "No sessions sent yet")
PY
