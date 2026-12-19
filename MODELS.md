# Models for this AI server

Checked in December 2026. New small models appear every few months; the last section shows how to find and test them.

## HAT or processor?

| | **AI HAT+ 2** (hailo-ollama, port 8000) | **Processor** (Ollama, port 11434) |
|---|---|---|
| Speed | 7–10 tokens/s for 1–1.5B models | 18–22 tokens/s (1B) down to 2–4 tokens/s (4B) |
| Memory a model sees | **2048 tokens, fixed** | 8192 (set in `.env`, can go higher) |
| Tool calling (n8n AI Agent, Home Assistant) | No, with HAT software 5.1.1 | Yes, with tool-capable models |
| Images, documents, web search | No (too little context) | Yes |
| Load on the Pi | Almost none: the processor stays free | All 4 cores while answering |
| Your own fine-tuned models | No | Yes (`training/`) |

**Rule of thumb:** short, routine jobs (summarise a message, sort it, rewrite it, draft a reply) go to the HAT.
Long conversations, documents, web search, images and agents go to the processor.

A token is about ¾ of a word. All speeds are for a Raspberry Pi 5 and vary with the prompt, the context length and the temperature.

---

## AI HAT+ 2 models

`./scripts/pull-models.sh hat` picks these from what your hailo-ollama offers (`models/hat-models.txt`).
Hailo renames models between versions, so both names are shown.

| Model (5.2+ name) | Name in 5.1.1 | Speed | Good for |
|---|---|---|---|
| `qwen2.5:1.5b` | `qwen2.5-instruct:1.5b` | ~7.3 tok/s | General chat, summaries, rewriting |
| `qwen2:1.5b` | `qwen2:1.5b` | ~8.0 tok/s | General. The model Raspberry Pi's guide uses |
| `qwen2.5-coder:1.5b` | `qwen2.5-coder:1.5b` | ~8.1 tok/s | Short code questions, shell commands |
| `deepseek-r1:1.5b` | `deepseek_r1_distill_qwen:1.5b` | ~7.6 tok/s | Step-by-step reasoning (writes its thinking first, so answers take longer) |
| `llama3.2:1b` | (from 5.2.0) | ~9.8 tok/s | Fastest |
| `llama3.2:3b` | only in 5.1.1 | slower | Bigger. Hailo dropped it in 5.2.0 |

**Coming with newer HAT software** (only after Raspberry Pi updates `hailo-h10-all`; don't install by hand):

| Model | From version | Speed |
|---|---|---|
| `qwen3:1.7b` | 5.3.0 | ~4.7 tok/s |
| `gemma4:e2b` | 5.5.0 | ~5.5 tok/s |
| `qwen3:4b` | 5.5.0 | ~2.1 tok/s |

Version 5.5.0 also adds **tool calling** and an **OpenAI-compatible API** to hailo-ollama, which would let n8n agents and Home Assistant use the HAT.

**On the HAT, but not through hailo-ollama** (only through Hailo's Python apps, `github.com/hailo-ai/hailo-apps`):
Whisper speech-to-text (Tiny, Base, Small; Medium from 5.5.0) and vision-language models that describe images (Qwen2-VL-2B, Qwen3-VL-2B/4B).
With HAT software 5.1.1 they can't run while hailo-ollama is running (sharing arrives in 5.3.0).

Speeds above are Hailo's own figures (tokens per second, after the first token).

---

## Processor models (Ollama)

`./scripts/pull-models.sh cpu` downloads the *minimal* and *recommended* rows (`models/cpu-models.txt`).

| Model | Download | Speed | Tools | Good for | Level |
|---|---|---|---|---|---|
| `gemma3:4b` | 3.3 GB | ~8–11 tok/s | – | **Everyday default**: chat, summaries, many languages, reads images | minimal |
| `embeddinggemma:300m` | 0.6 GB | – | – | **Document search** (embeddings) for Open WebUI and n8n, 100+ languages | minimal |
| `gemma3:1b` | 0.8 GB | ~18–22 tok/s | – | Fastest: quick replies, sorting, Open WebUI's task model | recommended |
| `qwen3.5:4b` | 3.4 GB | ~2.3 tok/s | ✓ | Best quality on this Pi; n8n agents; reads images. Switch *think* off | recommended |
| `granite4:3b` | ~2.1 GB | ~3–4 tok/s | ✓ | n8n agents that call tools, faster than qwen3.5:4b | recommended |
| `qwen2.5-coder:3b` | 1.9 GB | ~2–5 tok/s | – | Writing and explaining code | recommended |
| `gemma4:e2b` | 7.2 GB | ~3.9 tok/s | ✓ | Google's newest small model: images, tools | full |
| `qwen3-vl:2b` | ~1.9 GB | – | ✓ | Reading screenshots, photos, scanned pages | full |
| `qwen3-embedding:0.6b` | 0.6 GB | – | – | Stronger embeddings (switch Open WebUI to it and re-upload documents) | full |

**Also good, not in the lists:** `qwen3.5:2b` (~4.4 tok/s, tools: a faster agent model), `qwen3.5:0.8b` (tiny, 1 GB), `ministral-3:3b` (tools, images), `lfm2.5-thinking:1.2b` (tools, made for small devices).

**Too big to be pleasant here:** 7–9B models manage only 2–5 tok/s (e.g. `qwen3.5:9b`, 6.6 GB) and 12–14B ones about 1 tok/s.
They're fine for overnight n8n batch jobs where nobody waits for the answer.

### Tips

- **Thinking models** (`qwen3.5`, `qwen3`, `deepseek-r1`, `gemma4`) can reason before answering. On a Pi that adds minutes. Switch it off:
  in Open WebUI under the model's *Advanced Params* (*think*), in the API with `"think": false`, in the terminal with `ollama run qwen3.5:4b --think=false`.
- **Measure the speed** of any model: `ollama run MODEL --verbose`, ask something, and read the *eval rate* line.
- **Memory**: one chat model plus the embedding model fit at once (`OLLAMA_MAX_LOADED_MODELS=2`). `ollama ps` shows what's loaded; `ollama stop MODEL` frees it.
- **Images**: in Open WebUI, attach a picture with the paperclip when a vision model (`gemma3:4b`, `qwen3.5:4b`, `gemma4:e2b`, `qwen3-vl:2b`) is selected.
- **Same name on both servers**: the `cpu` prefix in Open WebUI (README step 10) keeps them apart.

---

## Your own fine-tuned models

Small models (under 1B) can be fine-tuned with LoRA right on this Pi: see **[training/README.md](training/README.md)**.
Bigger ones are better trained on a GPU (your PC or Google Colab), exported as a GGUF file and added with a two-line Modelfile:

```bash
echo 'FROM ./my-model.Q4_K_M.gguf' > Modelfile
ollama create my-model -f Modelfile
```

The AI HAT can't run your own models: Hailo doesn't support compiling your own LLMs for it yet, and hailo-ollama can't load LoRA adapters.

---

## Finding and trying new models

**For the processor (Ollama)**

1. Browse `ollama.com/search`. Filter by **tools** (for n8n agents), **vision** (images) or **embedding**, and sort by newest.
2. Pick a size tag whose **download is under about 4 GB** for chat (under about 1 GB for embeddings). Bigger works, but slowly.
3. Try it: `ollama pull NAME:TAG`, then `ollama run NAME:TAG --verbose` and look at the *eval rate*.
4. Keep it: add a line to `models/cpu-models.txt` so `pull-models.sh` and your backups know about it.

Models from Hugging Face work too, if they're in GGUF format: `ollama pull hf.co/USER/REPO:Q4_K_M`.
If Ollama says the tag isn't available, use the exact ending of the GGUF file's name as the tag.

**For the AI HAT**

- `./scripts/pull-models.sh hat --list` shows what your HAT software offers. Add new names to `models/hat-models.txt`.
- Hailo's model list and change log show what newer HAT software adds:
  `github.com/hailo-ai/hailo_model_zoo_genai` → `docs/MODELS.rst` and `docs/CHANGELOG.rst`.
- Raspberry Pi's AI guide shows which version their packages install: `raspberrypi.com/documentation/computers/ai.html`.

---

## Sources

- Hailo GenAI model zoo, models and speeds: https://github.com/hailo-ai/hailo_model_zoo_genai/blob/main/docs/MODELS.rst
- Hailo GenAI model zoo, change log: https://github.com/hailo-ai/hailo_model_zoo_genai/blob/main/docs/CHANGELOG.rst
- Raspberry Pi AI software guide: https://www.raspberrypi.com/documentation/computers/ai.html
- Hailo staff, 5.1.1 is the supported version on the Pi: https://community.hailo.ai/t/bug-report-hailo-gen-ai-model-zoo-5-3-0-uninstallable-on-raspberry-pi-with-hailo-10h/19226
- Hand-installed HAT driver broken by a kernel update: https://community.hailo.ai/t/hailo-10l-pcie-drivers-broken-after-recent-rpi5-update/19301
- Pi 5 processor speeds: https://raspberry.tips/?p=8539 · https://bestllmfor.com/guide/llm-local-raspberry-pi-edge/ · https://specpicks.com/reviews/raspberry-pi-5-16gb-local-llm-models-2026 · https://tinyweights.dev/posts/run-llms-raspberry-pi-5/
- Ollama library: https://ollama.com/library/qwen3.5 · https://ollama.com/library/gemma4:e2b · https://registry.ollama.ai/models
- HAT vs processor test (Tom's Hardware): https://www.tomshardware.com/uk/raspberry-pi/raspberry-pi-ai-hat-plus-2-review
