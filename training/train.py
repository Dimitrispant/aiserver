"""LoRA fine-tuning of a small (under 1B) model on the Pi's processor.

    cd ~/ai-server/training && source .venv/bin/activate
    python train.py                                   # data.jsonl + Qwen2.5-0.5B-Instruct
    python train.py --base Qwen/Qwen3-0.6B --epochs 2

Writes the trained adapter (a few MB) to ./adapter. For a few hundred examples
this takes from under an hour to a few hours with all 4 cores busy, so run it
inside tmux (see README.md). The progress bar shows the time left.
"""
import argparse

import torch
from datasets import load_dataset
from peft import LoraConfig
from trl import SFTConfig, SFTTrainer

parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
parser.add_argument("--base", default="Qwen/Qwen2.5-0.5B-Instruct", help="Hugging Face model to start from")
parser.add_argument("--data", default="data.jsonl", help="training examples, one conversation per line")
parser.add_argument("--epochs", type=float, default=3, help="passes over the data (default 3)")
parser.add_argument("--max-length", type=int, default=512, help="longest example in tokens; longer ones are cut")
parser.add_argument("--out", default="adapter", help="folder for the trained adapter")
args = parser.parse_args()

torch.set_num_threads(4)  # the Pi 5 has 4 cores

trainer = SFTTrainer(
    model=args.base,
    train_dataset=load_dataset("json", data_files=args.data, split="train"),
    args=SFTConfig(
        output_dir="out",
        num_train_epochs=args.epochs,
        per_device_train_batch_size=2,
        gradient_accumulation_steps=4,
        learning_rate=2e-4,
        max_length=args.max_length,
        bf16=False,                      # train in 32-bit: what the Pi's processor handles well
        gradient_checkpointing=False,    # small models fit in 16 GB; this keeps it faster
        model_init_kwargs={"dtype": torch.float32},
        logging_steps=5,
        save_strategy="epoch",
        report_to="none",
    ),
    peft_config=LoraConfig(
        r=16,
        lora_alpha=32,
        lora_dropout=0.05,
        target_modules="all-linear",
        task_type="CAUSAL_LM",
    ),
)
trainer.train()
trainer.save_model(args.out)
print(f"\nAdapter saved to ./{args.out}. Next: python merge.py --base {args.base}")
