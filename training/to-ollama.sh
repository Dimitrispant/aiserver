#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  Converts ./merged to a GGUF file and adds it to Ollama.
#
#    ./to-ollama.sh [NAME] [OLLAMA_BASE]
#      NAME         the model's name in Ollama            (default: my-model)
#      OLLAMA_BASE  the Ollama model with the same chat format as the model
#                   you trained; its chat template is copied (default: qwen2.5:0.5b)
#                   Qwen/Qwen3-0.6B → qwen3:0.6b · google/gemma-3-270m-it → gemma3:270m
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
cd "$(dirname "$0")"

name="${1:-my-model}"
base="${2:-qwen2.5:0.5b}"
[[ -d merged ]] || { echo "No ./merged folder yet. Run: python merge.py"; exit 1; }
[[ -x .venv/bin/python ]] || { echo "No Python environment yet. Run: ./setup.sh"; exit 1; }

[[ -d llama.cpp ]] || git clone --depth 1 https://github.com/ggml-org/llama.cpp
# If this stops with "No module named ...", run: .venv/bin/pip install <that module>
.venv/bin/python llama.cpp/convert_hf_to_gguf.py merged --outfile "$name.gguf" --outtype q8_0

ollama pull "$base"
ollama show --modelfile "$base" | sed "s|^FROM .*|FROM ./$name.gguf|" >Modelfile
ollama create "$name" -f Modelfile
echo
echo "Done. Try it:  ollama run $name"
echo "In Open WebUI it appears as cpu.$name, in n8n as $name (Ollama CPU credential)."
