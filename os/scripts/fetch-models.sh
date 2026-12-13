#!/usr/bin/env bash
# Downloads the default on-device models into os/device/aurora/glasses/models/.
# Qwen2.5 Instruct, Apache-2.0. Swap in Llama 3.2 3B/1B or Phi-3.5-mini by changing the URLs
# and the ro.aurora.llm.* properties in device.mk.
set -euo pipefail
DIR="$(cd "$(dirname "$0")/.." && pwd)/device/aurora/glasses/models"
HF=https://huggingface.co
fetch() { [ -f "$DIR/$2" ] || curl -L --fail -o "$DIR/$2" "$HF/$1/resolve/main/$2"; }
fetch Qwen/Qwen2.5-3B-Instruct-GGUF   qwen2.5-3b-instruct-q4_k_m.gguf
fetch Qwen/Qwen2.5-0.5B-Instruct-GGUF qwen2.5-0.5b-instruct-q8_0.gguf
ls -lh "$DIR"/*.gguf
