"""LLM adapter for Sarvam's chat completions API (OpenAI-compatible). AUNiM runs no self-hosted model."""

from __future__ import annotations

import time
from dataclasses import dataclass
from typing import Any

import httpx

from aunim.core.config import get_settings
from aunim.system import runtime


class LLMUnavailable(RuntimeError):
    pass


@dataclass
class LLMResult:
    text: str
    finish_reason: str
    latency_ms: int
    model: str


class SarvamLLM:
    provider = "sarvam"

    def __init__(self, model: str | None = None, timeout: float | None = None) -> None:
        s = get_settings()
        self.model = model or s.llm_model_name
        self.timeout = timeout or s.llm_timeout_seconds

    def healthy(self) -> bool:
        return bool(runtime.effective(get_settings().sarvam_api_key))

    def chat(
        self,
        messages: list[dict[str, Any]],
        *,
        max_tokens: int = 220,
        temperature: float = 0.3,
        json_schema: dict[str, Any] | None = None,
        stop: list[str] | None = None,
    ) -> LLMResult:
        settings = get_settings()
        body: dict[str, Any] = {
            "model": self.model,
            "messages": messages,
            "max_tokens": max_tokens,
            "temperature": temperature,
            "top_p": 0.9,
        }
        if stop:
            body["stop"] = stop
        if json_schema is not None:
            body["response_format"] = {"type": "json_schema", "json_schema": {"name": "out", "schema": json_schema}}
        t0 = time.perf_counter()
        try:
            r = httpx.post(
                f"{settings.sarvam_base_url.rstrip('/')}/v2/chat/completions",
                headers={"api-subscription-key": runtime.effective(settings.sarvam_api_key)},
                json=body,
                timeout=self.timeout,
            )
            r.raise_for_status()
        except httpx.HTTPError as exc:
            raise LLMUnavailable(type(exc).__name__) from exc
        data = r.json()
        choice = data["choices"][0]
        return LLMResult(
            text=(choice["message"].get("content") or "").strip(),
            finish_reason=choice.get("finish_reason") or "stop",
            latency_ms=int((time.perf_counter() - t0) * 1000),
            model=str(data.get("model") or self.model),
        )


_llm: SarvamLLM | None = None


def get_llm() -> SarvamLLM:
    global _llm
    if _llm is None:
        _llm = SarvamLLM()
    return _llm


def set_llm(llm: Any) -> None:
    """Swap the adapter (config or tests). Anything with `.chat()`/`.healthy()` works."""
    global _llm
    _llm = llm
