"""Structured JSON logging with a redaction allow-list (INV-13).

Only fields named in ALLOWED_FIELDS reach the sink. Anything else — and anything whose name looks like
transcript/name/medication/url/text/story/phone — is dropped, even if a caller passes it.
"""

from __future__ import annotations

import json
import logging
import re
import sys
from typing import Any

ALLOWED_FIELDS = frozenset(
    {
        "event", "level", "module", "request_id", "patient_id", "device_id", "caregiver_id", "occurrence_id",
        "schedule_id", "job_id", "job_kind", "sos_event_id", "status", "intent", "reply_language", "latency_ms",
        "validator_results", "cited_count", "count", "attempt", "error_code", "http_status", "path", "method",
        "duration_ms", "channel", "kind", "stage", "model", "prompt_version", "result",
    }
)
SENSITIVE = re.compile(r"(transcript|name|medication|dosage|url|text|story|phone|email|utterance|reply|token|password)", re.I)

_logger = logging.getLogger("aunim")


def _clean(fields: dict[str, Any]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for key, value in fields.items():
        if key not in ALLOWED_FIELDS or (SENSITIVE.search(key) and key not in {"reply_language"}):
            continue
        out[key] = value
    return out


def redact(fields: dict[str, Any]) -> dict[str, Any]:
    return _clean(fields)


def log(event: str, level: int = logging.INFO, **fields: Any) -> None:
    payload = {"event": event, **_clean(fields)}
    _logger.log(level, json.dumps(payload, default=str, ensure_ascii=False))


def configure_logging() -> None:
    if _logger.handlers:
        return
    handler = logging.StreamHandler(sys.stdout)
    handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
    _logger.addHandler(handler)
    _logger.setLevel(logging.INFO)
    _logger.propagate = False
