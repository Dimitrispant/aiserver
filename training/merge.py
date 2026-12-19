"""Merges the trained LoRA adapter into its base model, ready for conversion.

    python merge.py                                   # Qwen2.5-0.5B-Instruct + ./adapter
    python merge.py --base Qwen/Qwen3-0.6B

Use the same --base as for train.py. Writes the merged model to ./merged.
"""
import argparse

from peft import AutoPeftModelForCausalLM
from transformers import AutoTokenizer

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("--base", default="Qwen/Qwen2.5-0.5B-Instruct", help="same base model as in train.py")
parser.add_argument("--adapter", default="adapter", help="folder written by train.py")
parser.add_argument("--out", default="merged", help="folder for the merged model")
args = parser.parse_args()

model = AutoPeftModelForCausalLM.from_pretrained(args.adapter)
model.merge_and_unload().save_pretrained(args.out)
AutoTokenizer.from_pretrained(args.base).save_pretrained(args.out)
print(f"Merged model saved to ./{args.out}. Next: ./to-ollama.sh my-model")
