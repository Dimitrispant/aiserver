#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
#  Creates the Python environment for LoRA fine-tuning on the Pi (run once,
#  takes about 10 minutes):   ./training/setup.sh
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail
cd "$(dirname "$0")"

sudo apt install -y python3-venv python3-pip git tmux
python3 -m venv .venv
.venv/bin/pip install --upgrade pip

# CPU-only PyTorch. The --index-url matters: since PyTorch 2.11 a plain
# "pip install torch" on 64-bit Arm fetches the large NVIDIA (CUDA) build.
.venv/bin/pip install torch --index-url https://download.pytorch.org/whl/cpu
.venv/bin/pip install transformers peft trl datasets accelerate sentencepiece

.venv/bin/python -c "import torch, peft, trl; print('torch', torch.__version__, '· peft', peft.__version__, '· trl', trl.__version__)"
echo "Ready. Next: put your examples in training/data.jsonl (see data.example.jsonl), then follow training/README.md."
