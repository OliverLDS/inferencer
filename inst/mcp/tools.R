# The MCP interface exposes an explicit subset of the R API. Credentials,
# executable paths and endpoint overrides belong to the server configuration.
mcp_tools <- function() {
  string <- function(description) list(type = "string", minLength = 1L, description = description)
  number <- function(description, minimum = 0) list(type = "number", minimum = minimum, description = description)
  integer <- function(description, minimum = 1L) list(type = "integer", minimum = minimum, maximum = .Machine$integer.max, description = description)
  boolean <- function(description) list(type = "boolean", description = description)
  choice <- function(values, description) c(string(description), list(enum = as.list(values)))
  text_array <- list(type = "array", minItems = 1L, items = string("Text"),
                     description = "Input texts in order.")
  properties <- list(
    prompt = string("User prompt."),
    input = text_array,
    model = string("Exact model identifier from the provider catalog."),
    system = string("System instructions."),
    instructions = string("System or developer instructions."),
    temperature = number("Sampling temperature."),
    top_p = c(number("Nucleus sampling probability."), list(maximum = 1)),
    max_tokens = integer("Maximum output tokens."),
    max_output_tokens = integer("Maximum output tokens, including reasoning."),
    timeout = list(type = "number", exclusiveMinimum = 0, maximum = 3600,
                   description = "Per-request timeout in seconds."),
    json_list = boolean("Return the complete parsed response."),
    task = string("Cloudflare task name, such as Text Generation or Text Embeddings."),
    source = choice(c("artificial-analysis", "design-arena", "openrouter"), "Benchmark source."),
    task_type = string("Provider-specific task type."),
    reasoning = boolean("Enable reasoning."),
    logprobs = boolean("Request token log probabilities."),
    top_logprobs = utils::modifyList(integer("Top token alternatives; requires logprobs.", 0L), list(maximum = 20L)),
    auto_router_cost_tier = choice(c("low", "medium", "high", "xhigh", "max"), "Auto Router cost tier; use with openrouter/auto."),
    session_id = string("OpenRouter routing session identifier."),
    dimensions = integer("Requested embedding dimensions if supported."),
    output_dimensionality = integer("Requested embedding dimensions if supported."),
    response_format = list(type = "object", description = "Server-specific JSON response format."),
    body = list(type = "object", description = "Model-specific JSON request body.")
  )
  registry <- list()
  add <- function(name, description, args = character(), required = character(),
                  overrides = list(), invoke = NULL) {
    fields <- properties[args]
    for (key in names(overrides)) fields[[key]] <- overrides[[key]]
    if (!length(fields)) fields <- structure(list(), names = character())
    schema <- list(type = "object", properties = fields, additionalProperties = FALSE)
    if (length(required)) schema$required <- as.list(required)
    if (is.null(invoke)) {
      fn <- getExportedValue("inferencer", name)
      stopifnot(all(names(fields) %in% names(formals(fn))))
      invoke <- function(args) do.call(fn, args)
    }
    registry[[name]] <<- list(
      tool = list(name = name, description = description, inputSchema = schema),
      invoke = invoke
    )
  }

  providers <- c(openai = "OpenAI", gemini = "Gemini", groq = "Groq",
                 openrouter = "OpenRouter", cerebras = "Cerebras",
                 ollama = "Ollama Cloud", qwen = "Qwen", zhipu = "Zhipu",
                 deepseek = "DeepSeek", moonshot = "Moonshot",
                 minimax = "MiniMax", cloudflare = "Cloudflare Workers AI")
  for (provider in names(providers)) {
    name <- paste0("list_", provider, "_models")
    args <- if (provider == "cloudflare") c("task", "timeout", "json_list") else "json_list"
    add(name, paste("List", providers[[provider]], "model IDs and available metadata."), args)
    # Offer only the common controls actually supported by each wrapper.
    name <- paste0("query_", provider)
    prompt_arg <- if (provider == "openai") "input" else "prompt"
    controls <- c("model", "system", "instructions", "temperature", "top_p",
                  "max_tokens", "max_output_tokens", "timeout", "json_list",
                  "reasoning", "logprobs", "top_logprobs", "auto_router_cost_tier", "session_id")
    args <- c(prompt_arg, intersect(controls, names(formals(getExportedValue("inferencer", name)))))
    override <- if (provider == "openai") list(input = string("Text input to the Responses API.")) else list()
    add(name, paste("Generate text using", providers[[provider]], ". May consume quota or incur charges."),
        args, prompt_arg, override)
  }
  for (category in c("audio", "embedding", "image", "multimodal", "video")) {
    add(paste0("list_openrouter_", category, "_models"),
        paste("List OpenRouter", category, "models."), "json_list")
  }
  add("list_openrouter_benchmarks", "Fetch OpenRouter benchmark scores and source metadata.",
      c("source", "task_type"),
      overrides = list(task_type = choice(c("intelligence", "coding", "agentic"), "Benchmark task type.")))
  add("list_cloudflare_free_models", "Find free-plan candidates; shared daily quota and account restrictions apply.",
      c("task", "timeout", "json_list"))
  add("list_china_free_models", "List the package's curated no-cost China provider models.")
  add("query_fallback", "Try Gemini, OpenRouter, then Groq. Provider quotas and billing apply.",
      c("prompt", "json_list", "timeout"), "prompt")
  add("query_china_fallback", "Try Qwen, Zhipu, DeepSeek, Moonshot, then MiniMax. Paid usage is possible.",
      c("prompt", "json_list", "timeout"), "prompt")
  add("query_china_free_fallback", "Try the curated no-cost China model; quota and availability apply.",
      c("prompt", "json_list", "timeout"), "prompt")
  add("embed_openrouter", "Embed texts via OpenRouter. Returns a matrix in API response order.",
      c("input", "model", "dimensions", "json_list"), "input")
  add("embed_gemini", "Embed texts via Gemini. Use the same model and task settings for related indexes.",
      c("input", "model", "task_type", "output_dimensionality", "json_list"), "input")
  add("embed_cloudflare", "Embed texts via Cloudflare. Returns a matrix in input order.",
      c("input", "model", "timeout", "json_list"), "input")
  add("run_cloudflare", "Run a Cloudflare model accepting and returning JSON. May incur charges.",
      c("model", "body", "timeout", "json_list"), c("model", "body"),
      invoke = function(args) {
        if (!grepl("^@?cf/[A-Za-z0-9_-][A-Za-z0-9._-]*/[A-Za-z0-9_-][A-Za-z0-9._:-]*$", args$model)) {
          stop("Supply a Cloudflare catalog model ID.", call. = FALSE)
        }
        do.call(inferencer::run_cloudflare, args)
      })
  add("list_openai_compatible_models", "List models on the server-configured local or self-hosted endpoint.",
      c("timeout", "json_list"), invoke = function(args) do.call(
        inferencer::list_openai_compatible_models, c(args, list(
          url = Sys.getenv("INFERENCER_MCP_MODELS_URL", "http://127.0.0.1:8080/v1/models"),
          api_key = mcp_optional_token()
        ))))
  add("query_openai_compatible", "Query the server-configured local or self-hosted endpoint.",
      c("prompt", "model", "system", "temperature", "max_tokens", "response_format", "timeout", "json_list"),
      c("prompt", "model"), invoke = function(args) do.call(
        inferencer::query_openai_compatible, c(args, list(
          url = Sys.getenv("INFERENCER_MCP_CHAT_URL", "http://127.0.0.1:8080/v1/chat/completions"),
          api_key = mcp_optional_token()
        ))))
  if (nzchar(Sys.getenv("INFERENCER_MCP_MODEL_DIR"))) {
    add("embed_transformers_local", "Embed texts using the configured local encoder. Pooling and model are fixed by the operator.",
        c("input", "timeout"), "input", invoke = function(args) {
          timeout <- if (is.null(args$timeout)) 120 else args$timeout
          inferencer::with_transformers_local(function(embed) embed(args$input),
            model_dir = Sys.getenv("INFERENCER_MCP_MODEL_DIR"),
            python = Sys.getenv("INFERENCER_MCP_PYTHON", "python3"),
            pooling = Sys.getenv("INFERENCER_MCP_POOLING", "mean"),
            max_length = as.integer(Sys.getenv("INFERENCER_MCP_MAX_LENGTH", "512")),
            threads = as.integer(Sys.getenv("INFERENCER_MCP_THREADS", "1")),
            timeout = timeout)
        })
  }
  if (nzchar(Sys.getenv("CHRONOS_MODEL_DIR"))) {
    add("forecast_chronos_local",
        "Forecast a regularly spaced numeric series using the configured local Chronos-3 checkpoint.",
        c("input", "timeout"), c("input", "prediction_length"),
        overrides = list(
          input = list(type = "array", minItems = 1L, items = list(type = "number"),
                       description = "Historical observations in chronological order."),
          prediction_length = integer("Number of future steps."),
          context_length = utils::modifyList(integer("Maximum recent history."), list(maximum = 32768L)),
          quantile_levels = list(type = "array", minItems = 1L, items = list(type = "number"),
                                 description = "Unique quantile levels from 0.001 to 0.999.")
        ), invoke = function(args) do.call(inferencer::forecast_chronos_local, c(args, list(
          threads = as.integer(Sys.getenv("INFERENCER_MCP_CHRONOS_THREADS", "1"))
        ))))
  }
  registry[sort(names(registry))]
}

mcp_optional_token <- function() {
  token <- Sys.getenv("INFERENCER_MCP_API_KEY")
  if (nzchar(token)) token else NULL
}

mcp_validate_arguments <- function(args, schema) {
  if (is.null(args)) args <- list()
  if (!is.list(args) || (length(args) && (is.null(names(args)) || anyDuplicated(names(args))))) {
    stop("arguments must be a JSON object with unique keys.", call. = FALSE)
  }
  unknown <- setdiff(names(args), names(schema$properties))
  if (length(unknown)) stop("Unsupported argument: ", paste(unknown, collapse = ", "), call. = FALSE)
  missing <- setdiff(unlist(schema$required), names(args))
  if (length(missing)) stop("Missing argument: ", paste(missing, collapse = ", "), call. = FALSE)
  for (name in names(args)) {
    rule <- schema$properties[[name]]
    value <- args[[name]]
    scalar <- length(value) == 1L && is.atomic(value) && !is.na(value)
    valid <- switch(rule$type,
      string = scalar && is.character(value) && nzchar(value),
      boolean = scalar && is.logical(value),
      number = scalar && is.numeric(value) && is.finite(value),
      integer = scalar && is.numeric(value) && is.finite(value) && value == floor(value),
      array = is.list(value) && is.null(names(value)) && length(value) > 0L &&
        all(vapply(value, function(x) {
          if (identical(rule$items$type, "number")) {
            is.numeric(x) && length(x) == 1L && is.finite(x)
          } else {
            is.character(x) && length(x) == 1L && nzchar(x)
          }
        }, logical(1))),
      object = is.list(value) && (!length(value) || !is.null(names(value))),
      FALSE
    )
    if (valid && !is.null(rule$enum)) valid <- value %in% unlist(rule$enum)
    if (valid && !is.null(rule$minimum)) valid <- value >= rule$minimum
    if (valid && !is.null(rule$maximum)) valid <- value <= rule$maximum
    if (valid && !is.null(rule$exclusiveMinimum)) valid <- value > rule$exclusiveMinimum
    if (!valid) stop("Invalid argument: ", name, call. = FALSE)
    if (rule$type == "array") args[[name]] <- unlist(value, use.names = FALSE)
    if (rule$type == "integer") args[[name]] <- as.integer(value)
  }
  args
}
