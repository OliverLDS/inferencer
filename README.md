# inferencer

`inferencer` is a lightweight R package for calling hosted and local foundation
model inference APIs through a simple and mostly consistent interface. It also
ships with a small shell companion for selected hosted providers when you want
terminal usage without writing R code.

It currently supports:

- OpenAI
- Google Gemini
- Groq
- OpenRouter
- Cerebras
- Ollama Cloud
- Qwen / Alibaba Cloud Model Studio
- Zhipu AI
- DeepSeek
- Moonshot AI / Kimi
- MiniMax
- Cloudflare Workers AI

The package is intentionally minimal. It focuses on a few common tasks:

1. listing available models from each provider
2. sending simple prompt-based inference requests
3. requesting embeddings
4. working with image-generation and multimodal model inputs

It also includes Gemini TTS support through `query_gemini()` plus
`write_gemini_audio()`, OpenRouter and Gemini embedding helpers, Gemini and
OpenRouter image-generation helpers, and lower-level multimodal wrappers for
non-text inputs. It also includes `query_fallback()` on the R side for simple
ordered fallback across Gemini, OpenRouter, and Groq.

More advanced provider-specific parameters may be added gradually in future versions.

## Basic setup

Set your API keys first:

```r
Sys.setenv(GEMINI_API_KEY = "your_key_here")
Sys.setenv(OPENAI_API_KEY = "your_key_here")
Sys.setenv(GROQ_API_KEY = "your_key_here")
Sys.setenv(OPENROUTER_API_KEY = "your_key_here")
Sys.setenv(CEREBRAS_API_KEY = "your_key_here")
Sys.setenv(OLLAMA_API_KEY = "your_key_here")
Sys.setenv(DASHSCOPE_API_KEY = "your_key_here")
Sys.setenv(ZHIPUAI_API_KEY = "your_key_here")
Sys.setenv(DEEPSEEK_API_KEY = "your_key_here")
Sys.setenv(MOONSHOT_API_KEY = "your_key_here")
Sys.setenv(MINIMAX_API_KEY = "your_key_here")
```

Load the package:

```r
library(inferencer)
```

## AI Agent Integration

The repository provides [llms.txt](llms.txt) as an overview of model
discovery, credentials, function contracts, and pricing considerations
for AI agents. The optional [MCP server](inst/mcp/README.md) exposes
selected R functions through discoverable JSON Schema tools.

To obtain the installed MCP server path:

```r
system.file("mcp", "serve.R", package = "inferencer", mustWork = TRUE)
```

Configure your MCP client to run that script with `Rscript`. It uses the
package's existing dependencies and the credentials available to the
server process. See the MCP setup guide for client configuration and local
encoder options.

## Cloudflare Workers AI

Set `CLOUDFLARE_ACCOUNT_ID` and `CLOUDFLARE_AI_TOKEN` in `~/.Renviron` for R,
or export them in `~/.zprofile` for the shell scripts. Launch R from a shell
that exports these variables to reuse the shell configuration.

```r
models <- list_cloudflare_models()
free_chat <- list_cloudflare_free_models(task = "Text Generation")
free_embeddings <- list_cloudflare_free_models(task = "Text Embeddings")
query_cloudflare("Explain principal component analysis briefly.")
embed_cloudflare(c("first document", "second document"))
run_cloudflare("@cf/huggingface/distilbert-sst-2-int8", list(text = "Helpful"))
```

The free-model list excludes entries flagged as requiring paid access or
as partner models. It identifies candidates for the shared daily free
allocation, currently 10,000 Neurons. Prices remain available in the
`pricing` column; the filter does not check account eligibility, remaining
quota, or billing status. See the
[Workers AI pricing documentation](https://developers.cloudflare.com/workers-ai/platform/pricing/).

```sh
list_cloudflare_models --json
list_cloudflare_free_models
query_cloudflare "Explain PCA briefly."
```

## Edge Text-to-Speech

The optional [edge-tts](https://github.com/rany2/edge-tts) command provides
access to Microsoft's online speech synthesis service. Install it in a
Python environment and make the executable available on PATH, or set
`EDGE_TTS_BIN` to its location. An internet connection is required.

```r
voices <- list_edge_tts_voices()
generate_audio_edge_tts(
  "Welcome to Cognaptus.",
  path = "speech.mp3",
  voice = "en-US-EmmaMultilingualNeural",
  rate = "-10%"
)
```

The audio wrapper writes an MP3 and returns the file path invisibly.
Set `overwrite = TRUE` to replace an existing file.

## Local Time Series Forecasting

`forecast_chronos_local()` runs an installed Amazon Chronos-3 checkpoint on
CPU. Install Python 3.11+, `chronos-forecasting>=3.0` and its compatible
PyTorch runtime, then download a checkpoint such as
[amazon/chronos-3-tiny](https://huggingface.co/amazon/chronos-3-tiny).
Intel macOS users may need a conda-forge CPU build of PyTorch because newer
official pip wheels are unavailable for that architecture.

```r
forecast_chronos_local(
  as.numeric(AirPassengers),
  prediction_length = 12L,
  model_dir = "/path/to/chronos-3-tiny/model",
  python = "/path/to/chronos-environment/bin/python",
  quantile_levels = c(0.1, 0.5, 0.9),
  threads = 1L
)
```

Set `CHRONOS_MODEL_DIR` and `CHRONOS_PYTHON` to reuse a local installation.
Input can also be a list of independent numeric series or a matrix with
one jointly forecast series per column. The input grid must be regular;
missing observations can be represented by NA. The returned table contains
future step indices, median forecasts and requested quantiles. The default
context uses the latest 1024 observations, and the Python process runs offline.

## Local Text Embeddings

`embed_transformers_local()` runs a local Transformers text encoder on CPU
and returns one normalized vector per input. The model and tokenizer must
already be on disk, and the supplied Python environment must include PyTorch,
Transformers, and the tokenizer's dependencies.

```r
vectors <- inferencer::embed_transformers_local(
  c("A paper abstract", "A literature search query"),
  model_dir = "/path/to/edgecoder-31m/model",
  python = "/path/to/edgecoder-31m/.venv/bin/python",
  max_length = 512L
)
```

For a multi-batch run, use `with_transformers_local()` to reuse the model
and tokenizer. This helper requires the optional R package `processx`.
Pass its embedding callback into the indexing workflow so the caller can
choose the batch size and how long to pause between batches.

```r
inferencer::with_transformers_local(
  function(embed) {
    lapply(text_batches, embed)
  },
  model_dir = "/path/to/edgecoder-31m/model",
  python = "/path/to/edgecoder-31m/.venv/bin/python",
  threads = 2L
)
```

The published EdgeCoder-31M checkpoint can be used for feature extraction.
Its model card reports retrieval benchmarks for a fine-tuned checkpoint.
Keep a separate index for vectors from this encoder and use the same
checkpoint and token limit for indexing and searching.

## Local OpenAI-Compatible Servers

`query_openai_compatible()` and `list_openai_compatible_models()` support any
local or self-hosted server that implements OpenAI-compatible `/v1/models` and
`/v1/chat/completions` endpoints, including `llama.cpp`, vLLM, LM Studio, and
LocalAI. Their defaults target an unauthenticated server on
`http://127.0.0.1:8080`; no model runtime, launch command, or model path is
bundled with this package.

```r
local_models <- list_openai_compatible_models()

reply <- query_openai_compatible(
  prompt = "Define meticulous.",
  system = "Return JSON only.",
  model = "Qwen3-0.6B",
  response_format = list(
    type = "json_schema",
    json_schema = list(
      name = "vocabulary_entry",
      strict = TRUE,
      schema = list(type = "object")
    )
  ),
  temperature = 0,
  max_tokens = 120
)
```

Supply `api_key` for a protected deployment, or override `url` when the server
uses another address or port.

## Shell scripts

The package includes optional executable `zsh` helpers in `inst/shell`. They
are kept inside `inferencer` because they mirror the R wrappers closely and
stay small enough not to justify a separate package.

The shell layer currently includes query helpers, model-listing helpers, and a
terminal markdown renderer:

- `query_gemini`, `query_groq`, `query_openrouter`, `query_ollama`, `query_fallback`
- `query_local_llm` for a local model server
- `list_gemini_models`, `list_groq_models`, `list_openrouter_models`, `list_openrouter_free_models`, `list_ollama_models`
- `render_markdown_terminal`

Run scripts from the repo:

```sh
inst/shell/query_openrouter "Summarize retrieval-augmented generation."
```

`query_local_llm` is a Node.js 18+ script. It targets a local server's
OpenAI-compatible chat endpoint at `http://127.0.0.1:8080` by default and uses
`Qwen3-0.6B-Q4_0` unless a model is supplied. It accepts generic request
options:

```sh
inst/shell/query_local_llm \
  --system "Return a JSON object only." \
  --temperature 0 \
  --max-tokens 120 \
  --timeout 120 \
  --response-format '{"type":"json_object"}' \
  "Define meticulous." \
  "Qwen3-0.6B-Q4_0"
```

Use `LOCAL_LLM_API_URL`, `LOCAL_LLM_API_KEY`, `LOCAL_LLM_MODEL`, and
`LOCAL_LLM_TIMEOUT` to change its endpoint, optional authentication, model
default, or request timeout. Pass `--json` to print the full server response.

Or add the installed shell directory to `PATH`:

```r
system.file("shell", package = "inferencer")
```

```sh
export PATH="$(Rscript -e 'cat(system.file(\"shell\", package = \"inferencer\"))'):$PATH"
```

Shell API keys should live in `.zprofile`, not `.Renviron`, but they use the
same names as the R wrappers:

```sh
export GEMINI_API_KEY="your_key_here"
export GROQ_API_KEY="your_key_here"
export OPENROUTER_API_KEY="your_key_here"
export CEREBRAS_API_KEY="your_key_here"
export OLLAMA_API_KEY="your_key_here"
```

Example shell usage:

```sh
query_openrouter "Summarize the main uses of retrieval-augmented generation."
query_gemini "Write three title ideas for a data engineering memo." "gemini-2.5-flash"
query_ollama "Explain principal component analysis in one paragraph." "gpt-oss:120b"
query_fallback "Draft a concise status update for today's analysis."
query_openrouter --json "Return a short JSON object."
query_openrouter "Write release notes in markdown." | render_markdown_terminal
list_openrouter_free_models
list_openrouter_models --json
```

Each `query_*` shell helper takes:

1. prompt as the first argument
2. optional model as the second argument

By default, query scripts print response text. With `--json`, they print the
full parsed JSON payload.

`query_fallback` uses this fixed order with each function's default model:

1. `query_gemini`
2. `query_openrouter`
3. `query_groq`

If all three calls fail, it exits with a non-zero status.

## List available models

### OpenAI

```r
openai_models <- list_openai_models()
head(openai_models)
```

### Gemini

```r
gemini_models <- list_gemini_models()
head(gemini_models)
```

Parsed JSON list:

```r
gemini_json <- list_gemini_models(json_list = TRUE)
```

### Groq

```r
groq_models <- list_groq_models()
head(groq_models)
```

### OpenRouter

```r
openrouter_models <- list_openrouter_models()
head(openrouter_models)
```

Parsed JSON list:

```r
openrouter_json <- list_openrouter_models(json_list = TRUE)
```

Refresh benchmark results directly from OpenRouter's benchmarks endpoint:

```r
or_benchmarks <- list_openrouter_benchmarks(
  source = "artificial-analysis",
  task_type = "coding"
)
head(or_benchmarks)
```

`extract_openrouter_benchmarks()` remains available to inspect benchmark fields
already present in a saved models response, but it is not the recommended
interface for refreshing benchmark data:

```r
or_benchmarks <- extract_openrouter_benchmarks(openrouter_json)
head(or_benchmarks)
```

Filter model categories from the general catalog:

```r
openrouter_embedding_models <- list_openrouter_embedding_models()
openrouter_image_models <- list_openrouter_image_models()
openrouter_audio_models <- list_openrouter_audio_models()
openrouter_multimodal_models <- list_openrouter_multimodal_models()
```

List video generation models and their supported capabilities:

```r
openrouter_video_models <- list_openrouter_video_models()
head(openrouter_video_models)
```

### Ollama Cloud

```r
ollama_models <- list_ollama_models()
head(ollama_models)
```

### Providers Hosted in Mainland China

```r
qwen_models <- list_qwen_models()
zhipu_models <- list_zhipu_models()
deepseek_models <- list_deepseek_models()
moonshot_models <- list_moonshot_models()
minimax_models <- list_minimax_models()
```

Qwen and MiniMax accounts are region-specific. The defaults use their
international endpoints; set `QWEN_MODELS_URL`, `QWEN_API_URL`,
`MINIMAX_MODELS_URL`, and `MINIMAX_API_URL` when using a different account
region, including mainland-China endpoints.

## Query models

### OpenAI

OpenAI requests use the Responses API:

```r
query_openai("Explain retrieval-augmented generation in plain English.")
```

Use structured Responses API input or inspect the complete response:

```r
response <- query_openai(
  input = list(
    list(
      role = "user",
      content = list(list(type = "input_text", text = "Summarize this topic."))
    )
  ),
  json_list = TRUE
)
```

### Gemini

```r
query_gemini("Explain what a large language model is in simple terms.")
```

Specify model and generation settings:

```r
query_gemini(
  prompt = "Write three short taglines for an AI consulting firm.",
  model = "gemini-2.5-flash",
  temperature = 0.8,
  top_p = 0.95
)
```

Gemini TTS:

```r
audio_b64 <- query_gemini(
  prompt = paste(
    "TTS the following conversation between Joe and Jane:",
    "Joe: Hows it going today Jane?",
    "Jane: Not too bad, how about you?"
  ),
  model = "gemini-2.5-flash-preview-tts",
  response_modalities = "AUDIO",
  speech_config = list(
    multiSpeakerVoiceConfig = list(
      speakerVoiceConfigs = list(
        list(
          speaker = "Joe",
          voiceConfig = list(
            prebuiltVoiceConfig = list(voiceName = "Kore")
          )
        ),
        list(
          speaker = "Jane",
          voiceConfig = list(
            prebuiltVoiceConfig = list(voiceName = "Puck")
          )
        )
      )
    )
  )
)

write_gemini_audio(audio_b64, "out.wav", format = "wav")
```

Gemini embeddings:

```r
embed_gemini(c("machine learning", "data science"))
```

Gemini text-to-image:

```r
img_b64 <- generate_image_gemini("A watercolor skyline at sunrise")
```

Gemini multimodal input:

```r
query_gemini_content(
  parts = list(
    list(text = "Describe this audio clip."),
    list(inlineData = list(mimeType = "audio/mp3", data = "BASE64_AUDIO_HERE"))
  )
)
```

### Groq

```r
query_groq("Summarize the difference between R and Python in 5 bullet points.")
```

Specify model:

```r
query_groq(
  prompt = "Give me a concise explanation of vector databases.",
  model = "llama-3.3-70b-versatile",
  temperature = 0.2,
  max_tokens = 300
)
```

Request an SSE response and assemble its text:

```r
query_groq("Explain vector databases briefly.", stream = TRUE)
```

Groq SSE responses are currently buffered and parsed before the function
returns. This does not print tokens incrementally to the terminal.

### OpenRouter

```r
query_openrouter("What are the main use cases of retrieval-augmented generation?")
```

Use a free model:

```r
query_openrouter(
  prompt = "Rewrite this in a more professional tone: our app is pretty good at searching files",
  model = "stepfun/step-3.5-flash:free",
  temperature = 0
)
```

Use OpenRouter's task-aware Auto Router explicitly when paid routing is
acceptable. `auto_router_cost_tier` selects its cost band, while `session_id`
helps related requests retain the selected model:

```r
query_openrouter(
  prompt = "Summarize the first section of this report.",
  model = "openrouter/auto",
  auto_router_cost_tier = "low",
  session_id = "report-summary-2026-09"
)
```

The default remains `openrouter/free`; Auto Router bills at the selected
model's rate. Use `json_list = TRUE` to inspect the response `model` field.

Request token log probabilities and retain the complete response:

```r
response <- query_openrouter(
  "Classify this review as positive or negative.",
  logprobs = TRUE,
  top_logprobs = 5,
  json_list = TRUE
)
```

### Fallback

```r
query_fallback("Explain retrieval-augmented generation in plain English.")
```

### Providers Hosted in Mainland China

```r
query_qwen("Explain retrieval-augmented generation in plain English.")
query_zhipu("Explain retrieval-augmented generation in plain English.")
query_deepseek("Explain retrieval-augmented generation in plain English.")
query_moonshot("Explain retrieval-augmented generation in plain English.")
query_minimax("Explain retrieval-augmented generation in plain English.")
```

Use domestic-provider fallback when global provider APIs are unavailable from a
given network. Its fixed order is Qwen, Zhipu, DeepSeek, Moonshot, then
MiniMax. Each provider attempt has an independent timeout.

```r
query_china_fallback(
  "Explain retrieval-augmented generation in plain English.",
  timeout = 60
)
```

`query_china_free_fallback()` never intentionally calls a paid model. At
present, it uses only Zhipu's documented permanently free `glm-z1-flash`;
`list_china_free_models()` exposes this curated policy. New-user promotional
quotas from other providers are not included because they expire or are
account-specific.

```r
query_china_free_fallback("Explain retrieval-augmented generation in plain English.")
```

OpenRouter embeddings:

```r
embed_openrouter(c("alpha", "beta"))
```

OpenRouter text-to-image:

```r
generate_image_openrouter(
  "A minimalist product photo of a mechanical keyboard on oak"
)
```

OpenRouter multimodal input:

```r
query_openrouter_content(
  content = list(
    list(type = "text", text = "What is in this image?"),
    list(type = "image_url", image_url = list(url = "https://example.com/cat.png"))
  ),
  model = "meta-llama/llama-3.3-70b-instruct:free"
)
```

### Cerebras

```r
query_cerebras("Explain inflation targeting in one paragraph.")
```

Current public model catalog:

```r
cerebras_models <- list_cerebras_models()
```

Use `list_cerebras_models()` to inspect the current public model catalog before
pinning a model ID, because Cerebras public models may refresh frequently.

Specify model:

```r
query_cerebras(
  prompt = "Write a short introduction to algorithmic trading.",
  model = "gemma-4-31b"
)
```

### Ollama Cloud

```r
query_ollama("Explain why the sky is blue.")
```

Specify model:

```r
query_ollama(
  prompt = "Give me a concise explanation of principal component analysis.",
  model = "gpt-oss:120b"
)
```

## Example workflow: compare outputs across providers

```r
prompt <- "Explain retrieval-augmented generation in plain English."

list(
  gemini = query_gemini(prompt),
  groq = query_groq(prompt),
  openrouter = query_openrouter(prompt),
  cerebras = query_cerebras(prompt),
  ollama = query_ollama(prompt)
)
```

## Live provider smoke tests

The normal test suite mocks HTTP requests and never consumes API quota. Release
validation can opt into four live behavior checks for OpenAI Responses,
OpenRouter log probabilities, buffered Groq SSE assembly, and Cerebras' shared
OpenAI-compatible transport:

```sh
Rscript tools/smoke-test-live-providers.R
```

The script requires the corresponding provider keys. Override the default live
test models with `INFERENCER_OPENROUTER_LOGPROBS_MODEL` and
`INFERENCER_GROQ_STREAM_MODEL` when provider availability changes.

## Example workflow: inspect free or low-cost model candidates

### Cerebras public models as parsed JSON

```r
cb_json <- list_cerebras_models(json_list = TRUE)
names(cb_json)
```

### Gemini models as parsed JSON

```r
gm_json <- list_gemini_models(json_list = TRUE)
names(gm_json)
```

### Gemini model families currently visible in the API

- TTS:
  - `gemini-2.5-flash-preview-tts`
  - `gemini-2.5-pro-preview-tts`
- Embeddings:
  - `gemini-embedding-001`
  - `gemini-embedding-2-preview`
- Text-to-image:
  - `imagen-4.0-generate-001`
  - `imagen-4.0-ultra-generate-001`
  - `imagen-4.0-fast-generate-001`

Note: provider support differs by modality and model family. Model IDs and
capabilities should still be checked against the live provider model catalogs.

### OpenRouter free models

```r
or_models <- list_openrouter_models()
or_models[, pricing.prompt := sapply(pricing, `[[`, "prompt")]
or_models[pricing.prompt == 0]
```

### OpenRouter free model notes

- Verified current free embedding model:
  - `nvidia/llama-nemotron-embed-vl-1b-v2:free`
- OpenRouter free model availability changes frequently.
- Free TTS or free text-to-image model IDs should be checked from the current
  OpenRouter models catalog before use.
