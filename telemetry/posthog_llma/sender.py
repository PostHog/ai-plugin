"""Send batches of events to PostHog and manage status file."""

import json
import os
import urllib.request
import urllib.error
from datetime import datetime, timezone
from typing import Callable, Iterator, Optional

from posthog_llma.paths import claude_config_dir

DEFAULT_HOST = "https://us.i.posthog.com"
STATUS_FILE = str(claude_config_dir() / "posthog-llma-status.json")
MAX_EVENTS_PER_REQUEST = 5000
# PostHog rejects a request body over 20 MB.
MAX_REQUEST_BYTES = 15 * 1024 * 1024


def send_batch(
    events: list[dict],
    *,
    api_key: str,
    host: str = DEFAULT_HOST,
    distinct_id: str,
    on_sent: Optional[Callable[[list[dict]], None]] = None,
) -> dict:
    """Send events to PostHog's /batch endpoint, split to fit its limits on count and size.

    Each event dict must have 'event' and 'properties' keys,
    and optionally a 'timestamp' key.

    Calls `on_sent` with the events of each request that PostHog accepts.

    Returns {"status": "ok", "sent": N} on success or
    {"status": "error", "error": str, "sent": N}. Stops at the first request that fails.
    """
    if not events:
        return {"status": "ok", "sent": 0}

    batch = []
    fallback_ts = datetime.now(timezone.utc).isoformat()

    for ev in events:
        entry = {
            "event": ev["event"],
            "properties": {
                **ev["properties"],
                "$lib": "posthog-ai-plugin",
            },
            "distinct_id": distinct_id,
            "timestamp": ev.get("timestamp") or fallback_ts,
        }
        # PostHog's /batch endpoint dedupes on the event-level `uuid`
        # field via ClickHouse's ReplacingMergeTree. Pass through when
        # the builder set it (deterministic uuid5 in event_builder.py).
        if ev.get("uuid"):
            entry["uuid"] = ev["uuid"]
        batch.append(entry)

    sent = 0
    for request in _split(batch):
        result = _post(request, api_key=api_key, host=host)
        if result["status"] != "ok":
            break
        if on_sent:
            on_sent(events[sent : sent + len(request)])
        sent += len(request)
    return {**result, "sent": sent}


def _split(batch: list[dict]) -> Iterator[list[dict]]:
    """Yield requests within both limits. An event over the size limit goes alone."""
    request: list[dict] = []
    request_bytes = 0
    for entry in batch:
        entry_bytes = len(json.dumps(entry))
        too_big = request_bytes + entry_bytes > MAX_REQUEST_BYTES
        if request and (too_big or len(request) == MAX_EVENTS_PER_REQUEST):
            yield request
            request, request_bytes = [], 0
        request.append(entry)
        request_bytes += entry_bytes
    yield request


def _post(batch: list[dict], *, api_key: str, host: str) -> dict:
    payload = json.dumps({
        "api_key": api_key,
        "batch": batch,
    }).encode("utf-8")

    url = f"{host.rstrip('/')}/batch"

    req = urllib.request.Request(
        url,
        data=payload,
        headers={
            "Content-Type": "application/json",
            "User-Agent": "posthog-ai-plugin/1.0",
        },
        method="POST",
    )

    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            return {"status": "ok", "response_code": resp.status}
    except urllib.error.HTTPError as e:
        body = ""
        try:
            body = e.read().decode("utf-8", errors="replace")[:500]
        except Exception:
            pass
        return {"status": "error", "error": f"HTTP {e.code}: {body}"}
    except Exception as e:
        return {"status": "error", "error": str(e)}


def write_status(status: dict) -> None:
    """Write last send status for /posthog:llma-cc-status to read."""
    status["timestamp"] = datetime.now(timezone.utc).isoformat()
    try:
        os.makedirs(os.path.dirname(STATUS_FILE), exist_ok=True)
        with open(STATUS_FILE, "w") as f:
            json.dump(status, f, indent=2)
    except OSError:
        pass


def read_status() -> Optional[dict]:
    """Read last send status."""
    try:
        with open(STATUS_FILE) as f:
            return json.load(f)
    except (OSError, json.JSONDecodeError):
        return None
