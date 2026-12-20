import json
import os
import sys

os.environ["HF_HUB_OFFLINE"] = "1"


def main():
    request = json.load(sys.stdin.buffer)
    threads = int(request["threads"])
    os.environ["OMP_NUM_THREADS"] = str(threads)
    os.environ["MKL_NUM_THREADS"] = str(threads)
    os.environ["OPENBLAS_NUM_THREADS"] = str(threads)

    import numpy as np
    import torch
    from chronos import Chronos3Pipeline

    torch.set_num_threads(threads)
    torch.set_num_interop_threads(1)
    pipeline = Chronos3Pipeline.from_pretrained(
        request["model_dir"], device_map="cpu", dtype=torch.float32,
        local_files_only=True, use_safetensors=True,
    )
    inputs = [np.asarray(group, dtype=np.float32) for group in request["groups"]]
    with torch.inference_mode():
        quantiles, medians = pipeline.predict_quantiles(
            inputs,
            prediction_length=request["prediction_length"],
            quantile_levels=request["quantile_levels"],
            context_length=request["context_length"],
            cross_learning=False,
        )

    records = []
    series = 0
    for group_quantiles, group_medians in zip(quantiles, medians):
        for values, median in zip(group_quantiles.tolist(), group_medians.tolist()):
            series += 1
            for step, (point, levels) in enumerate(zip(median, values), start=1):
                records.append([series, step, point, *levels])
    json.dump(records, sys.stdout, allow_nan=False)


if __name__ == "__main__":
    main()
