#!/usr/bin/env bash
# Tamil-LM-2B instruct (Apache-2.0) via llama.cpp, OpenAI-compatible API on :8081, with the vision projector for
# photo-description drafts. Download weights first with `make models-llm`.
set -euo pipefail
DIR="$(cd "$(dirname "$0")/../weights" && pwd)"
exec llama-server -m "$DIR/tamil-lm-2b-instruct-Q4_K_M.gguf" --mmproj "$DIR/tamil-lm-2b-instruct-mmproj-q8_0.gguf" \
  --host 127.0.0.1 --port "${LLM_PORT:-8081}" --ctx-size 8192 --jinja --parallel 2
