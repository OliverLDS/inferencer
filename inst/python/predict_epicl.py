"""Run one local EpICL regression, keeping the prediction cache across summaries."""
import json
import os
import sys


def main():
    req = json.load(sys.stdin)
    os.environ["HF_HUB_OFFLINE"] = "1"
    for key in ("OMP_NUM_THREADS", "OPENBLAS_NUM_THREADS", "MKL_NUM_THREADS", "VECLIB_MAXIMUM_THREADS"):
        os.environ[key] = str(req["threads"])

    import numpy as np
    from epicl import EpICLRegressor

    model = EpICLRegressor(
        weights=req["model_dir"], size=req["size"], device="cpu",
        n_estimators=req["n_estimators"], n_jobs=req["threads"],
    )
    model.fit(np.asarray(req["x"], dtype=float), np.asarray(req["y"], dtype=float))
    query = np.asarray(req["newdata"], dtype=float)
    mean = model.predict(query)
    lower, upper = model.predict_interval(query, coverage=req["coverage"])
    rows = np.column_stack((mean, lower, upper, model.predict_epistemic(query),
                            model.predict_aleatoric(query)))
    json.dump(rows.tolist(), sys.stdout, allow_nan=False)


if __name__ == "__main__":
    main()
