import json
import os
import sys

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ.setdefault("TOKENIZERS_PARALLELISM", "false")

import torch
from transformers import AutoModel, AutoTokenizer


def load_encoder(model_dir, max_length):
    tokenizer = AutoTokenizer.from_pretrained(model_dir, local_files_only=True)
    model = AutoModel.from_pretrained(
        model_dir, local_files_only=True, use_safetensors=True
    ).eval()
    model_limit = getattr(model.config, "max_position_embeddings", None)
    if model_limit is not None:
        max_length = min(max_length, model_limit)

    return tokenizer, model, max_length


def embed(texts, tokenizer, model, max_length, pooling):
    result = [None] * len(texts)
    with torch.inference_mode():
        for offset in range(0, len(texts), 128):
            encoded = tokenizer(
                texts[offset : offset + 128],
                truncation=True,
                max_length=max_length,
            )
            # Batch similar lengths together to avoid running attention over padding.
            order = sorted(range(len(encoded["input_ids"])),
                           key=lambda index: len(encoded["input_ids"][index]))
            for start in range(0, len(order), 16):
                indices = order[start : start + 16]
                tokens = tokenizer.pad(
                    {name: [values[index] for index in indices]
                     for name, values in encoded.items()},
                    return_tensors="pt",
                )
                hidden = model(**tokens).last_hidden_state.float()
                if pooling == "cls":
                    pooled = hidden[:, 0]
                else:
                    mask = tokens["attention_mask"].unsqueeze(-1)
                    pooled = (hidden * mask).sum(dim=1) / mask.sum(dim=1).clamp_min(1)
                vectors = torch.nn.functional.normalize(pooled, dim=1).tolist()
                for index, vector in zip(indices, vectors):
                    result[offset + index] = vector
    return result


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "--worker":
        _, _, model_dir, max_length, threads, pooling = sys.argv
        torch.set_num_threads(int(threads))
        torch.set_num_interop_threads(1)
        encoder = load_encoder(model_dir, int(max_length))
        for line in sys.stdin.buffer:
            with open(json.loads(line), "rb") as request:
                result = embed(json.load(request), *encoder, pooling=pooling)
            print(json.dumps(result, allow_nan=False), flush=True)
    else:
        request = json.load(sys.stdin.buffer)
        encoder = load_encoder(request["model_dir"], request["max_length"])
        result = embed(request["input"], *encoder, pooling=request["pooling"])
        json.dump(result, sys.stdout, allow_nan=False)


if __name__ == "__main__":
    main()
