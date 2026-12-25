"""LLM adapter for a self-hosted llama.cpp `llama-server` running Tamil-LM-2B (GGUF) — OpenAI-compatible API."""

from __future__ import annotations

import time
from dataclasses import dataclass
from typing import Any

import httpx

from aunim.core.config import get_settings


class LLMUnavailable(RuntimeError):
    pass


@dataclass
class LLMResult:
    text: str
    finish_reason: str
    latency_ms: int
    model: str


class LlamaCppLLM:
    provider = "llama.cpp"

    def __init__(self, base_url: str | None = None, model: str | None = None, timeout: float | None = None) -> None:
        s = get_settings()
        self.base_url = (base_url or s.llm_base_url).rstrip("/")
        self.model = model or s.llm_model_name
        self.timeout = timeout or s.llm_timeout_seconds

    def healthy(self) -> bool:
        try:
            return httpx.get(f"{self.base_url}/health", timeout=2).status_code == 200
        except httpx.HTTPError:
            return False

    def chat(
        self,
        messages: list[dict[str, Any]],
        *,
        max_tokens: int = 220,
        temperature: float = 0.3,
        json_schema: dict[str, Any] | None = None,
        stop: list[str] | None = None,
    ) -> LLMResult:
        body: dict[str, Any] = {
            "model": self.model,
            "messages": messages,
            "max_tokens": max_tokens,
            "temperature": temperature,
            "top_p": 0.9,
            "repeat_penalty": 1.3,
            # Qwen3.5-based models think by default; companion replies must be direct.
            "chat_template_kwargs": {"enable_thinking": False},
        }
        if stop:
            body["stop"] = stop
        if json_schema is not None:
            body["response_format"] = {"type": "json_schema", "json_schema": {"name": "out", "schema": json_schema}}
        t0 = time.perf_counter()
        try:
            r = httpx.post(f"{self.base_url}/v1/chat/completions", json=body, timeout=self.timeout)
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


_llm: LlamaCppLLM | None = None


def get_llm() -> LlamaCppLLM:
    global _llm
    if _llm is None:
        _llm = LlamaCppLLM()
    return _llm


def set_llm(llm: Any) -> None:
    """Swap the adapter (config or tests). Anything with `.chat()`/`.healthy()` works."""
    global _llm
    _llm = llm
