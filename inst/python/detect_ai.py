"""Local detector inference. Only scores and token counts leave the bridge."""
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys

os.environ.update(HF_HUB_OFFLINE="1", TOKENIZERS_PARALLELISM="false",
                  OMP_NUM_THREADS="1", MKL_NUM_THREADS="1", OPENBLAS_NUM_THREADS="1")


def clean_pangram(text, emoji):
    # EditLens header and reasoning removal precede case/space normalization.
    text = emoji.demojize(text)
    if "</think>" in text:
        text = text.split("</think>")[1].strip()
    lines = [line for line in text.split("\n") if line.strip()]
    if len(lines) > 1:
        header = re.sub(r"^[^a-zA-Z0-9]*", "", lines[0])
        if header.startswith(("Sure", "Here", "Abstract", "Title", "I'm happy to help", "Certainly")):
            text = " ".join(lines[1:])
    return " ".join(text.lower().split())


def pangram(folder, texts):
    import emoji
    import torch
    from transformers import AutoModelForSequenceClassification, AutoTokenizer

    torch.set_num_threads(1)
    tokenizer = AutoTokenizer.from_pretrained(folder, local_files_only=True)
    model = AutoModelForSequenceClassification.from_pretrained(
        folder, local_files_only=True, use_safetensors=True
    ).float().eval()
    with torch.inference_mode():
        for raw in texts:
            text = clean_pangram(raw, emoji)
            count = len(tokenizer.encode(text, truncation=False, verbose=False))
            tokens = tokenizer(text, truncation=True, max_length=512, return_tensors="pt")
            logits = model(**tokens).logits[0]
            if logits.numel() != 4:
                raise ValueError("Expected the four-bucket EditLens checkpoint")
            probs = logits.double().softmax(0).tolist()
            yield dict(score=sum(i * p for i, p in enumerate(probs)) / 3, token_count=count)


def voi(root, folder, texts):
    from tokenizers import Tokenizer

    tokenizer = Tokenizer.from_file(str(folder / "tokenizer.json"))
    tokenizer.no_padding()
    rows = []
    for raw in texts:
        text = re.sub(r"```.*?```", "``` ```", raw, flags=re.S)
        tokenizer.no_truncation()
        count = len(tokenizer.encode(text).ids)
        tokenizer.enable_truncation(max_length=512)
        enc = tokenizer.encode(text)
        rows.append(dict(ids=enc.ids, mask=enc.attention_mask, token_count=count))
    worker = Path(__file__).with_name("detect_voi.cjs")
    result = subprocess.run(["node", str(worker), str(root)], input=json.dumps(rows),
                            text=True, stdout=subprocess.PIPE, check=True)
    for row, logit in zip(rows, json.loads(result.stdout), strict=True):
        if not math.isfinite(logit):
            raise ValueError("Non-finite Voi output")
        e = math.exp(-abs(logit))
        yield dict(score=(1 if logit >= 0 else e) / (1 + e), token_count=row["token_count"])


if __name__ == "__main__":
    req = json.load(sys.stdin.buffer)
    root = Path(req["root"])
    folder = root / "models" / req["model"]
    scores = (pangram(folder, req["input"]) if req["model"] == "pangram"
              else voi(root, folder, req["input"]))
    json.dump(list(scores), sys.stdout, allow_nan=False)
