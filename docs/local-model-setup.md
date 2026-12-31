# Local model setup

Choose one task. You do not need to install every runtime. These examples
come from CPU deployments on an Intel Mac. They illustrate interfaces, not
a list of models enforced by inferencer.

| Task | Reference checkpoint and model card | License | Approximate weights |
|---|---|---|---|
| [Chat](#chat) | [Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B-GGUF) | Apache-2.0 | 0.4 GB (Q4_0) |
| [Retrieval](#embeddings) | [Snowflake Arctic Embed XS](https://huggingface.co/Snowflake/snowflake-arctic-embed-xs) | Apache-2.0 | 90 MB |
| [Retrieval](#embeddings) | [E5-small-v2](https://huggingface.co/intfloat/e5-small-v2) | MIT | 133 MB |
| [Feature extraction](#embeddings) | [EdgeCoder-31M](https://huggingface.co/knowledgator/EdgeCoder-31M) | Apache-2.0 | 62 MB |
| [Detection](#ai-text-detection) | [Open Pangram EditLens RoBERTa](https://huggingface.co/pangram/editlens_roberta-large) | CC BY-NC-SA 4.0 | 1.3 GB |
| [Detection](#ai-text-detection) | [Voi 380M](https://huggingface.co/VoightKampffLabs/voi-slop-detect-380M) | Apache-2.0 | 433 MB |
| [Regression](#tabular-regression) | [EpICL S](https://huggingface.co/PotoSacho/epicl) | OpenMDW 1.1 | 133 MB |
| [Forecasting](#forecasting) | [Chronos-3 Tiny](https://huggingface.co/amazon/chronos-3-tiny) | Apache-2.0 | 50 MB |

These sizes exclude tokenizers, libraries, caches and working memory.
Allow several GB of disk space for Python environments. RAM use also
depends on context length, batch size and simultaneous workers. Start
with one process and short inputs. Review each model's terms before use.

## Preparation

Install [inferencer](../README.md#setup) and run `library(inferencer)` in R.
Commands below use macOS/Linux shell syntax and Python 3.11 with `venv`.
Run this once in the shell used for downloads. The separate download
environment keeps the [Hugging Face CLI](https://huggingface.co/docs/huggingface_hub/guides/cli)
independent of the model runtimes.

```sh
root="$HOME/inferencer-models"
mkdir -p "$root"
python3.11 -m venv "$root/downloader"
"$root/downloader/bin/python" -m pip install huggingface_hub
hf="$root/downloader/bin/hf"
```

If you reopen the shell, set `root` and `hf` again. Keep models outside the
R package directory so upgrades do not replace them. Downloads require a
network connection; the Python bridges load local files only. The revisions
below identify the tested encoder, regression and forecasting weights. For a reproducible
deployment, also record the runtime versions and the GGUF file checksum.

## Chat

Install [llama.cpp](https://github.com/ggml-org/llama.cpp/releases) for your
CPU and operating system. Extract the archive with its libraries intact and
put its directory on `PATH`. On systems with Homebrew, an alternative is
`brew install llama.cpp`. Check that `llama-server --help` works.

The small Q4_0 example uses a [community quantization from Unsloth](https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/tree/main).
For an upstream alternative, choose a GGUF from Qwen's model card above
and change the file name and repository accordingly.

```sh
"$hf" download unsloth/Qwen3-0.6B-GGUF Qwen3-0.6B-Q4_0.gguf --local-dir "$root/chat"
llama-server -m "$root/chat/Qwen3-0.6B-Q4_0.gguf" \
  --alias Qwen3-0.6B -t 2 -c 2048 --host 127.0.0.1 --port 8080
```

Leave the server running. In R:

```r
library(inferencer)
list_openai_compatible_models()
query_openai_compatible(
  "Define meticulous in one sentence.",
  model = "Qwen3-0.6B", temperature = 0, max_tokens = 256
)
```

The name is the server alias, not a hosted OpenAI model. Other servers
can implement the same chat interface. If the connection fails, check the
server log and port. For a different port, pass the full `url` ending in
`/v1/models` or `/v1/chat/completions` to the corresponding wrapper.
The 2048-token context includes the prompt and generated tokens. Stop the
server with Ctrl-C when finished.

## Embeddings

Use one environment for these three encoders. This example uses the
reference Transformers version. On Intel macOS, replace the pip install
line with the alternative below **before** installing dependencies.

```sh
enc="$root/embeddings"
python3.11 -m venv "$enc/env"
py="$enc/env/bin/python"
"$py" -m pip install torch "transformers==4.51.3" sentencepiece safetensors
```

Intel Mac alternative (the tested older CPU stack):

```sh
"$py" -m pip install "numpy<2" "torch==2.2.2" "transformers==4.51.3" sentencepiece safetensors
```

Download only the encoder you want. The helper includes tokenizer files
and safetensors weights, not alternate ONNX or PyTorch binary exports.

```sh
download_encoder() {
  "$hf" download "$1" --revision "$2" --local-dir "$enc/$3" \
    --include '*.json' 'model.safetensors' 'vocab.txt' 'spm.model'
}
download_encoder Snowflake/snowflake-arctic-embed-xs d8c86521100d3556476a063fc2342036d45c106f snowflake
download_encoder intfloat/e5-small-v2 ffb93f3bd4047442299a41ebb6fa998a38507c52 e5
download_encoder knowledgator/EdgeCoder-31M 7ca6725c36d460acb68df262e6b3aecb5dea4abe edgecoder
```

Start with Snowflake for English retrieval. The query prefix includes a
trailing space. The two passages have no prefix.

```r
library(inferencer)
enc <- path.expand("~/inferencer-models/embeddings")
py <- file.path(enc, "env/bin/python")
question <- "How can I reduce portfolio risk?"
docs <- c("Diversification reduces portfolio risk.", "Bread is made with flour.")
prefix <- "Represent this sentence for searching relevant passages: "
x <- embed_transformers_local(
  c(paste0(prefix, question), docs),
  model_dir = file.path(enc, "snowflake"), python = py,
  pooling = "cls", max_length = 512L
)
stopifnot(identical(dim(x), c(3L, 384L)), all(is.finite(x)))
scores <- drop(x[-1, , drop = FALSE] %*% x[1, ])
docs[order(scores, decreasing = TRUE)]
```

The rows are normalized, so their dot products give cosine similarity.
For another encoder, change **both** the input preparation and checkpoint:

```r
# E5: prefix both sides for asymmetric retrieval.
e5 <- embed_transformers_local(
  c(paste0("query: ", question), paste0("passage: ", docs)),
  model_dir = file.path(enc, "e5"), python = py, pooling = "mean"
)

# EdgeCoder: a mean-pooled feature extraction baseline.
edge <- embed_transformers_local(
  c(question, docs), model_dir = file.path(enc, "edgecoder"),
  python = py, pooling = "mean"
)
```

Never compare a query from one encoder with another encoder's index,
even when both produce 384 columns. Record checkpoint revision, pooling,
prefixes and truncation settings with the index. Re-embed both sides
when switching models and evaluate retrieval on representative queries.

For repeated batches, install `processx` in R and use
[`with_transformers_local()`](../README.md#local-text-encoders) with
`threads = 1L` or `2L`. The callback reuses one loaded encoder. The
one-shot function does not accept a thread count.

Other checkpoints must load with Transformers `AutoTokenizer` and
`AutoModel`, provide safetensors weights and token hidden states, and
work with mean or CLS pooling. For missing-file errors, confirm that
`model_dir` contains the config, weights and tokenizer, not their parent
directory. The bridge will not fetch missing files.

## AI text detection

Use a persistent directory outside the R library and OS caches. The example
below uses this layout:

```text
detectors/                  # AI_DETECTOR_DIR or root in detect_ai_local()
  models/pangram/            # EditLens checkpoint and tokenizer
  models/voi/                # Voi tokenizer and onnx/ files
  venv/bin/python            # default interpreter on macOS and Linux
  wasm/node_modules/          # onnxruntime-web for Voi only
```

If you already have this layout, skip installation and set
`AI_DETECTOR_DIR` to the absolute path of `detectors/` in `~/.Renviron`,
or pass it as `root` in R. Restart R after editing `~/.Renviron`.
You need only the selected model and its runtime. When relocating, recreate
the virtual environment at its destination rather than relying on old
absolute paths in its launchers.
Start with [Preparation](#preparation) for the download CLI.

```sh
det="$root/detectors"
python3.11 -m venv "$det/venv"
py="$det/venv/bin/python"
```

### Open Pangram

Request access on the [EditLens model page](https://huggingface.co/pangram/editlens_roberta-large)
and review the noncommercial license. Authenticate with a read token
through the CLI prompt, not in R code. The example uses the tested Intel
Mac CPU stack. On other platforms install a compatible CPU build of PyTorch.

```sh
"$py" -m pip install "numpy==1.26.4" "torch==2.2.2" "transformers==4.46.3" "emoji==2.14.1" safetensors
"$hf" auth login
"$hf" download pangram/editlens_roberta-large config.json model.safetensors \
  tokenizer.json tokenizer_config.json special_tokens_map.json merges.txt vocab.json \
  --revision f93e1ace74528cfb48f337ab2fe946fb71a728cb --local-dir "$det/models/pangram"
```

The [EditLens](https://github.com/pangramlabs/EditLens) score is the
expected index of four ordered buckets divided by three. Preprocessing
normalizes emoji, removes reasoning and selected introductory lines, then
normalizes case and whitespace. This is not a commercial Pangram score.

### Voi

Install Node.js and npm on PATH (tested with Node 20.19.6). The WebAssembly
runtime avoids the native ONNX compatibility issue on Intel macOS 12.
Keep the graph and its external data file together under `onnx/`.

```sh
"$py" -m pip install "tokenizers==0.20.3"
mkdir -p "$det/wasm"
npm install --prefix "$det/wasm" onnxruntime-web@1.31.1
"$hf" download VoightKampffLabs/voi-slop-detect-380M tokenizer.json \
  onnx/model_quantized.onnx onnx/model_quantized.onnx_data \
  --revision a109d591b8b62541f362d873765900380b2bd0ea --local-dir "$det/models/voi"
```

Voi replaces fenced code bodies before tokenization and applies a sigmoid
to its regression logit. It estimates AI editing contribution, not provenance.

### Check the installation

```r
Sys.setenv(AI_DETECTOR_DIR = path.expand("~/inferencer-models/detectors"))
texts <- c("The garden gate is open.", strrep("word ", 600))
# Run the line for each installed detector.
inferencer::detect_ai_local(texts, model = "pangram")
inferencer::detect_ai_local(texts, model = "voi")
```

The second row should have `truncated = TRUE`. Counts include special
tokens after preprocessing. The wrapper scores up to 512 tokens per text
and does not split long documents. It loads one model per call and runs
one inference thread. For larger batches increase `timeout` (seconds for
the entire call). Pass `python` explicitly for a different interpreter.
No credential is needed for scoring. See the [34-text pilot](../README.md#local-ai-text-detection)
for guidance on choosing a primary and secondary detector. Keep scores separate and inspect
the original text; false positives and false negatives are possible.

## Tabular regression

Install [EpICL](https://github.com/ElSacho/EpICL) with Python 3.11 and
PyTorch 2.6 or later. Use the download shell from Preparation. These
commands select the standard small regressor, not the latent or copula
variants. The weight directory must contain both the Kumo backbone and
the nested EpICL files.

```sh
tab="$root/tabular/epicl-small"
python3.11 -m venv "$tab/env"
"$tab/env/bin/python" -m pip install "git+https://github.com/ElSacho/EpICL.git@116c9c56b8a6967d7d736c54a539cd3f5286653a"
"$hf" download PotoSacho/epicl kumo-small.safetensors epicl-small/config.json \
  epicl-small/model.safetensors LICENSE --local-dir "$tab/model" \
  --revision f85bdc348901f63f3adcfc6d5353ba4ec4dc334c
```

On Intel macOS with the conda-forge CPU environment described below,
replace the venv creation command with
`"$root/forecasting/env/bin/python" -m venv --system-site-packages "$tab/env"`.
This shares PyTorch; keep the parent environment installed.

```r
tab <- path.expand("~/inferencer-models/tabular/epicl-small")
Sys.setenv(EPICL_MODEL_DIR = file.path(tab, "model"),
           EPICL_PYTHON = file.path(tab, "env/bin/python"))
x <- mtcars[, c("wt", "hp", "disp")]
out <- inferencer::predict_epicl_local(
  x[1:28, ], mtcars$mpg[1:28], x[29:32, ], n_estimators = 2L
)
stopifnot(nrow(out) == 4L, all(out$lower <= out$upper))
```

Each call loads the model and conditions on the training rows. Pass new
rows together. Start with a small context: the exact kernel has quadratic
memory cost in training rows. Fewer estimators reduce CPU work but change
the ensemble. See the [paper](https://arxiv.org/abs/2612.04473) for the
uncertainty decomposition.

## Forecasting

Keep Chronos separate from the older encoder stack. Choose **one** of
the following environments. For platforms with compatible PyTorch wheels:

```sh
fc="$root/forecasting"
python3.11 -m venv "$fc/env"
"$fc/env/bin/python" -m pip install "chronos-forecasting==3.0.0" "transformers==5.27.1"
```

On Intel macOS, if pip cannot resolve PyTorch 2.7 or newer, use the
[Micromamba installation instructions](https://mamba.readthedocs.io/en/latest/installation/micromamba-installation.html)
for macOS x86_64. The reference Intel Mac used this conda-forge CPU build:

```sh
fc="$root/forecasting"
micromamba create -y -p "$fc/env" -c conda-forge python=3.11 pip \
  'pytorch=2.7.1=*cpu_generic*' 'numpy>=2,<3'
"$fc/env/bin/python" -m pip install "chronos-forecasting==3.0.0" "transformers==5.27.1"
```

For either environment, check the [Chronos runtime](https://github.com/amazon-science/chronos-forecasting)
and download the checkpoint:

```sh
"$fc/env/bin/python" -c 'from chronos import Chronos3Pipeline'
"$hf" download amazon/chronos-3-tiny config.json model.safetensors \
  --revision 54f1ce6f9b179e4d276c025ba91ccb17c93df235 --local-dir "$fc/model"
```

```r
library(inferencer)
fc <- path.expand("~/inferencer-models/forecasting")
Sys.setenv(
  CHRONOS_MODEL_DIR = file.path(fc, "model"),
  CHRONOS_PYTHON = file.path(fc, "env/bin/python")
)
forecast <- forecast_chronos_local(
  as.numeric(AirPassengers), prediction_length = 12L, threads = 1L
)
stopifnot(nrow(forecast) == 12L, all(is.finite(forecast$median)))
head(forecast)
```

Use a compatible Chronos-3 checkpoint, not an arbitrary forecasting
model. Each call starts Python and loads the model. For several independent
series, pass a list of numeric vectors in one call. Matrix columns are
forecast jointly instead. If loading is slow, increase `timeout` in seconds.
If imports fail, check the selected Python executable rather than changing
your system Python.

## Edge speech synthesis is online

[edge-tts](https://github.com/rany2/edge-tts) installs a client, not local
voice weights. It sends text to Microsoft's online service. Do not use it
for inputs that must stay offline.

```sh
python3.11 -m venv "$root/speech"
"$root/speech/bin/python" -m pip install edge-tts
```

```r
Sys.setenv(EDGE_TTS_BIN = path.expand("~/inferencer-models/speech/bin/edge-tts"))
head(inferencer::list_edge_tts_voices())
```

See the [MP3 example](../README.md#edge-text-to-speech) for synthesis.
