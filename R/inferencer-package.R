#' inferencer: Simple Unified Wrappers for Foundation Model Inference APIs
#'
#' Discover models, send text and multimodal requests, and generate embeddings,
#' images and speech. Hosted providers include OpenAI, Google Gemini, Groq,
#' OpenRouter, Cerebras, Ollama Cloud, Qwen, Zhipu, DeepSeek, Moonshot,
#' MiniMax and Cloudflare Workers AI.
#'
#' @details
#' Use [query_fallback()] for ordered text requests or [query_china_fallback()]
#' for an alternative provider order. Each attempt can send the prompt to a
#' different provider and may incur charges. Use [list_openrouter_benchmarks()]
#' to retrieve benchmark data directly.
#'
#' For a local or self-hosted chat server, see [query_openai_compatible()].
#' Local Python environments and model files are required for text embeddings
#' with [embed_transformers_local()], text detection with [detect_ai_local()],
#' tabular regression with
#' [predict_epicl_local()] and time series forecasting with
#' [forecast_chronos_local()]. [generate_audio_edge_tts()] uses an
#' external command and requires an internet connection.
#'
#' The optional shell commands and MCP server are installed under
#' `shell` and `mcp` in the package directory. See [shell-scripts] for the
#' command-line interface.
#'
#' @keywords internal
"_PACKAGE"

NULL
