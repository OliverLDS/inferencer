# inferencer

Use R to query hosted APIs and local model servers, embed text, generate
images and speech, score text with local AI detectors, predict tabular
targets or forecast time series on CPU. The package does not install Python
runtimes, model weights, or external commands.

**Running locally?** The [local model setup guide](docs/local-model-setup.md)
walks through downloads, installation and R checks for Qwen, Snowflake,
E5, EdgeCoder, Open Pangram, Voi, EpICL and Chronos.

[Setup](#setup) | [Discovery](#model-discovery) | [Text](#text-generation) |
[Embeddings](#embeddings) | [Images and multimodal input](#images-and-multimodal-input) |
[Speech](#speech) | [Detection](#local-ai-text-detection) |
[Regression](#local-tabular-regression) |
[Forecasting](#local-time-series-forecasting) |
[Shell](#shell-scripts) | [Agents](#ai-agent-integration)

## Setup

Install from CRAN, or run `R CMD INSTALL .` from the current checkout
if CRAN does not yet include the features described in [NEWS](NEWS.md).
Restart R after installation and check the loaded version.

```r
install.packages("inferencer")  # CRAN release
library(inferencer)
packageVersion("inferencer")
```

For hosted requests, set only the credentials you need in `~/.Renviron`
and restart R, or export them before launching R. For example:

```text
OPENROUTER_API_KEY=your_key_here
```

| Provider | Environment variables | R query and discovery |
|---|---|---|
| OpenAI | `OPENAI_API_KEY` | `query_openai`, `list_openai_models` |
| Gemini | `GEMINI_API_KEY` | `query_gemini`, `list_gemini_models` |
| Groq | `GROQ_API_KEY` | `query_groq`, `list_groq_models` |
| OpenRouter | `OPENROUTER_API_KEY` | `query_openrouter`, `list_openrouter_models` |
| Cerebras | `CEREBRAS_API_KEY` | `query_cerebras`, `list_cerebras_models` (public catalog) |
| Ollama Cloud | `OLLAMA_API_KEY` | `query_ollama`, `list_ollama_models` |
| Qwen | `DASHSCOPE_API_KEY` | `query_qwen`, `list_qwen_models` |
| Zhipu | `ZHIPUAI_API_KEY` | `query_zhipu`, `list_zhipu_models` |
| DeepSeek | `DEEPSEEK_API_KEY` | `query_deepseek`, `list_deepseek_models` |
| Moonshot | `MOONSHOT_API_KEY` | `query_moonshot`, `list_moonshot_models` |
| MiniMax | `MINIMAX_API_KEY` | `query_minimax`, `list_minimax_models` |
| Cloudflare Workers AI | `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_AI_TOKEN` | `query_cloudflare`, `list_cloudflare_models` |

The Cerebras catalog is public. Qwen and MiniMax default to international
endpoints. Set `QWEN_MODELS_URL`, `QWEN_API_URL`, `MINIMAX_MODELS_URL` and
`MINIMAX_API_URL` as appropriate for your account region.

## Model discovery

Catalogs return a `data.table` by default. Use `json_list = TRUE` on
provider listings for parsed responses. A listed model may require paid
access, and IDs in examples may change. Check availability and pricing
before sending data. The examples below are independent.

```r
head(list_gemini_models())
head(list_cerebras_models())
openrouter_json <- list_openrouter_models(json_list = TRUE)
```

### OpenRouter categories and benchmarks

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

To find OpenRouter models with zero listed input and output
token prices, check both fields. This does not rule out other charges.

```r
models <- list_openrouter_models()
zero_tokens <- vapply(models$pricing, function(p) {
  identical(as.numeric(p$prompt), 0) && identical(as.numeric(p$completion), 0)
}, logical(1))
models[zero_tokens]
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

### Cloudflare Workers AI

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
allocation. Prices remain available in the
`pricing` column; the filter does not check account eligibility, remaining
quota, or billing status. See the
[Workers AI pricing documentation](https://developers.cloudflare.com/workers-ai/platform/pricing/).

## Text generation

Most query functions take a prompt and return text. Use named arguments for
`model` and other controls because their positions vary by provider.
Use `json_list = TRUE` to inspect the parsed response.

```r
prompt <- "Explain retrieval-augmented generation in plain English."
query_openrouter(prompt)
query_gemini(prompt, temperature = 0.5)
query_cerebras(prompt)
query_ollama(prompt, model = "gpt-oss:120b")
query_groq(prompt, stream = TRUE)
```

Groq streaming buffers and assembles the SSE response before returning
text. It does not print tokens incrementally.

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

### OpenRouter routing and log probabilities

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

`query_fallback()` tries Gemini, OpenRouter, then Groq.
`query_china_fallback()` tries Qwen, Zhipu, DeepSeek, Moonshot, then
MiniMax. A failure can send the same prompt to another provider. Both
routes can incur charges. The timeout applies separately to each attempt
(default 120 seconds). If all fail, the error includes each provider's failure.

```r
result <- query_fallback("Explain PCA.", timeout = 60, json_list = TRUE)
result$provider
result$response
query_china_fallback("Explain PCA.", timeout = 60)
```

`query_china_free_fallback()` uses the curated route listed by
`list_china_free_models()`, currently only Zhipu's `glm-z1-flash`.
It excludes promotional credits. Check provider terms and rate limits.

### Local OpenAI-Compatible Servers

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

## Embeddings

Hosted embedding helpers return a numeric matrix with one row per input
by default. Choose **one** encoder for both documents and queries.
Rebuild the index when changing encoders, even if dimensions match.

```r
texts <- c("machine learning", "data science")
embed_gemini(texts)
embed_openrouter(texts)
embed_cloudflare(texts)
```

### Local text encoders

`embed_transformers_local()` runs a local Transformers text encoder on CPU
and returns one normalized vector per input. The model and tokenizer must
already be on disk, and the supplied Python environment must include PyTorch,
Transformers, and the tokenizer's dependencies.

```r
encoder <- path.expand("~/inferencer-models/embeddings/snowflake")
python <- path.expand("~/inferencer-models/embeddings/env/bin/python")
vectors <- embed_transformers_local(
  c("A paper abstract", "Another paper abstract"),
  model_dir = encoder, python = python, pooling = "cls",
  max_length = 512L
)
```

For a multi-batch run, use `with_transformers_local()` to reuse the model
and tokenizer. This helper requires the optional R package `processx`.
Pass its embedding callback into the indexing workflow so the caller can
choose the batch size and how long to pause between batches.

```r
text_batches <- list(c("First abstract", "Second abstract"), "Third abstract")
with_transformers_local(
  function(embed) {
    lapply(text_batches, embed)
  },
  model_dir = encoder, python = python, pooling = "cls",
  threads = 2L
)
```

Match the checkpoint's pooling (`"mean"` or `"cls"`), token limit and
query/document prefixes. Apply any required prefixes to the inputs yourself.

## Images and multimodal input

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

OpenRouter text-to-image:

```r
generate_image_openrouter(
  "A minimalist product photo of a mechanical keyboard on oak"
)
```

OpenRouter multimodal input (replace the URL and vision model ID):

```r
query_openrouter_content(
  content = list(
    list(type = "text", text = "What is in this image?"),
    list(type = "image_url", image_url = list(url = "https://example.com/cat.png"))
  ),
  model = "YOUR_VISION_MODEL_ID"
)
```

## Speech

### Gemini

Gemini TTS:

```r
audio_b64 <- query_gemini(
  prompt = paste(
    "TTS the following conversation between Joe and Jane:",
    "Joe: How is it going today Jane?",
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

### Edge Text-to-Speech

The optional [edge-tts](https://github.com/rany2/edge-tts) command provides
access to Microsoft's online speech synthesis service. Install it in a
Python environment and make the executable available on PATH, or set
`EDGE_TTS_BIN` to its location. An internet connection is required.

```r
voices <- list_edge_tts_voices()
generate_audio_edge_tts(
  "Welcome to the demo.",
  path = "speech.mp3",
  voice = "en-US-EmmaMultilingualNeural",
  rate = "-10%"
)
```

The audio wrapper writes an MP3 and returns the file path invisibly.
Set `overwrite = TRUE` to replace an existing file.

## Local AI text detection

Follow the [detector installation guide](docs/local-model-setup.md#ai-text-detection)
to configure `AI_DETECTOR_DIR`. It points to the directory containing
`models/`, not to an individual checkpoint. Run only the calls for the
detectors you installed.

```r
texts <- c("First passage to review.", "Another passage to review.")
detect_ai_local(texts)                 # Open Pangram EditLens RoBERTa
detect_ai_local(texts, model = "voi")  # Voi 380M, quantized
```

Both run offline and return one row per text. Higher scores indicate more
model-detected AI contribution, not the probability that AI wrote the text.
Do not average scores or use them as proof of authorship. If `truncated` is
true, only the first 512 tokens including special tokens were scored.
Open Pangram is not the commercial service; its weights have a noncommercial license.

**Which detector first?** For noncommercial work, start with Open Pangram
and use Voi as a separate second signal. In a 34-text pilot on an Intel i5
MacBook Pro, median scoring time was 0.66 seconds per text for Open Pangram
and 6.24 seconds for Voi. Both separated the eight human controls from the
eight base Gemma outputs by score. The runs used different thread settings
and other CPU activity overlapped part of the Voi run. These observations
support a workflow choice, not a general speed or accuracy ranking.

## Local tabular regression

After [setting up EpICL](docs/local-model-setup.md#tabular-regression),
use labeled rows to predict a numeric target for new rows. No fine-tuning
or server is required. Supply numeric features in the same order on both sides.

```r
x <- mtcars[, c("wt", "hp", "disp")]
predict_epicl_local(x[1:28, ], mtcars$mpg[1:28], x[29:32, ], threads = 1L)
```

Each row contains the predictive mean, a central prediction interval
(90% by default), and standard deviations for uncertainty about the
conditional mean and for observation noise. This is regression, not
classification or automatic time series forecasting.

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

## Shell scripts

Hosted helpers use zsh, curl and jq. Export the variables from
[Setup](#setup) in your shell (for example, `~/.zprofile` for zsh).
The scripts do not read `~/.Renviron`. Run them from `inst/shell/` or add
the installed directory to your path:

```sh
export PATH="$(Rscript -e 'cat(system.file("shell", package = "inferencer", mustWork = TRUE))'):$PATH"
```

| Provider | Query | Discovery |
|---|---|---|
| Gemini | `query_gemini` | `list_gemini_models` |
| Groq | `query_groq` | `list_groq_models` |
| OpenRouter | `query_openrouter` | `list_openrouter_models`, `list_openrouter_free_models` |
| Ollama Cloud | `query_ollama` | `list_ollama_models` |
| Cloudflare | `query_cloudflare` | `list_cloudflare_models`, `list_cloudflare_free_models` |

Provider queries take a prompt followed by an optional model. Use `--json`
before the prompt for the full response instead of text. `query_fallback`
takes only a prompt and optional `--json`. It uses each script's default
model in order (Gemini, OpenRouter, Groq) and exits nonzero if all fail.

```sh
query_fallback "Explain PCA."
query_openrouter "Write release notes in markdown." | render_markdown_terminal
query_openrouter --json "Define variance." "openrouter/free"
list_openrouter_free_models
list_cloudflare_models --json
list_cloudflare_free_models
query_cloudflare "Explain PCA briefly."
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
embedding and forecasting options.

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
