# Fine-tune your own small model (optional)

Teach a small model (under 1B parameters) a job, such as sorting emails into
your own categories or answering in a fixed format, right on the Pi. The result
runs in **Ollama on the Pi's processor**, so it shows up in Open WebUI and n8n
like any other model.

**What to expect**
- It's slow but workable for small models and small datasets: plan on an hour
  to a few hours for a few hundred examples, with all 4 cores at 100%.
- Anything bigger (1B+ models, thousands of examples) belongs on a PC with an
  NVIDIA card or on Google Colab's free GPU. Export a GGUF file there, then use
  step 5 below.
- The AI HAT+ 2 can't run these models: Hailo doesn't support compiling your own
  LLMs for it yet, and hailo-ollama can't load LoRA adapters.

## Steps

**1. Set up the Python environment** (once, about 10 minutes):

```bash
cd ~/ai-server/training
./setup.sh
```

**2. Write your examples.** Copy the example file and replace its lines with your own.
Each line is one conversation. 50–500 examples where every answer follows the
same layout work better than many inconsistent ones.

```bash
cp data.example.jsonl data.jsonl
nano data.jsonl
```

**3. Train** inside tmux, so it keeps going if your SSH connection drops:

```bash
sudo systemctl stop ollama        # frees memory and processor time while training
tmux new -s train
cd ~/ai-server/training && source .venv/bin/activate
python train.py                   # or: python train.py --base Qwen/Qwen3-0.6B
```

Leave tmux running in the background with **Ctrl+B, then D**. Come back with `tmux attach -t train`.
The `loss` number should go down as it learns. Check the temperature now and then: `vcgencmd measure_temp`.

**4. Merge** the adapter into the model (same `--base` as in step 3):

```bash
python merge.py
sudo systemctl start ollama
```

**5. Add it to Ollama:**

```bash
./to-ollama.sh my-model                      # trained from Qwen2.5-0.5B-Instruct
./to-ollama.sh my-model qwen3:0.6b           # trained from Qwen/Qwen3-0.6B
```

Then `ollama run my-model`. In Open WebUI it's `cpu.my-model`. In n8n, pick `my-model`
with the Ollama CPU credential.

## Good base models under 1B

| Hugging Face name | Ollama equivalent (for step 5) | Notes |
|---|---|---|
| `Qwen/Qwen2.5-0.5B-Instruct` | `qwen2.5:0.5b` | Default. Simple chat format, easy to train |
| `Qwen/Qwen3-0.6B` | `qwen3:0.6b` | Newer. Turn its "thinking" off when you use it |
| `google/gemma-3-270m-it` | `gemma3:270m` | Tiny, made for fine-tuning. Needs a free Hugging Face account and accepting Google's licence (`hf auth login`) |

## If something goes wrong

- **Out of memory**: lower `--max-length` (e.g. 256), or pick a smaller base model.
- **"No module named …" in step 5**: `.venv/bin/pip install <that module>` and run it again.
- **The model ignores what it learned**: add more, and more consistent, examples, or train for one more epoch (`--epochs 4`).
