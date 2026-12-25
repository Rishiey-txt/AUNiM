"""Photo description drafts via the Tamil-LM-2B vision projector (mmproj) on llama.cpp.

Output is only ever stored as an `ai_draft` awaiting caregiver review (INV-10)."""

from __future__ import annotations

import base64
from typing import Any

from aunim.ai_gateway.adapters.llm_llamacpp import LLMUnavailable, get_llm
from aunim.core.errors import Unavailable
from aunim.media.service import path_for

PROMPT_VERSION = "photo-description-v1"
PROMPT = (
    "Describe this photo in two short, plain English sentences for a family memory album. "
    "Describe only what is visible: how many people, the setting, clothing, objects and activity. "
    "Do not guess anyone's name, relationship, age, place name, date or feelings."
)


def describe_photo(storage_key: str) -> tuple[str, dict[str, Any]]:
    data = path_for(storage_key).read_bytes()
    url = "data:image/jpeg;base64," + base64.b64encode(data).decode()
    llm = get_llm()
    try:
        res = llm.chat(
            [{"role": "user", "content": [{"type": "image_url", "image_url": {"url": url}},
                                          {"type": "text", "text": PROMPT}]}],
            max_tokens=160,
            temperature=0.2,
        )
    except LLMUnavailable as exc:
        raise Unavailable("The local AI model is not running. Start it with `make llm`.", code="model_unavailable") from exc
    text = " ".join(res.text.split())
    return text, {"provider": getattr(llm, "provider", "llama.cpp"), "model": res.model, "prompt_version": PROMPT_VERSION,
                  "latency_ms": res.latency_ms}
