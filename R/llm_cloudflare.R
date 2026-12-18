.cloudflare_base_url <- function(account_id) {
  .validate_non_empty_string(account_id, "account_id")
  if (!grepl("^[a-fA-F0-9]{32}$", account_id)) {
    stop("Supply a Cloudflare account ID via CLOUDFLARE_ACCOUNT_ID or account_id.", call. = FALSE)
  }
  paste0("https://api.cloudflare.com/client/v4/accounts/", account_id, "/ai")
}

.cloudflare_request <- function(url, api_key, body = NULL, timeout = 120) {
  if (is.character(api_key) && length(api_key) == 1L && !is.na(api_key) && !nzchar(api_key)) {
    stop("CLOUDFLARE_AI_TOKEN is not set.", call. = FALSE)
  }
  .validate_non_empty_string(api_key, "api_key")
  response <- .perform_json_request(url, headers = list(
    Authorization = paste("Bearer", api_key),
    "Content-Type" = "application/json"
  ), body = body, timeout = timeout)
  parsed <- .parse_json_response(response)
  .stop_for_json_response(response, parsed, "Cloudflare API request failed: ",
                          "Cloudflare API error", sensitive_values = api_key)
  json <- parsed$json
  if (!is.list(json)) stop("Cloudflare API returned an invalid JSON object.", call. = FALSE)
  if (identical(json$success, FALSE) || length(json$errors) > 0L) {
    stop("Cloudflare API error: ",
         .redact_sensitive_text(parsed$text, api_key), call. = FALSE)
  }
  json
}

.cloudflare_property <- function(row, name) {
  matches <- Filter(function(prop) identical(prop$property_id, name), row$properties)
  if (length(matches)) matches[[1L]]$value else NULL
}

.cloudflare_flag <- function(row, name) {
  value <- .cloudflare_property(row, name)
  if (is.null(value)) return(FALSE)
  !identical(tolower(as.character(value)), "false")
}

.cloudflare_model_table <- function(rows) {
  scalar <- function(value) if (length(value) == 1L) as.character(value) else NA_character_
  data.table::data.table(
    id = vapply(rows, function(row) scalar(row$id), character(1)),
    name = vapply(rows, function(row) scalar(row$name), character(1)),
    task = vapply(rows, function(row) scalar(row$task$name), character(1)),
    description = vapply(rows, function(row) scalar(row$description), character(1)),
    require_workers_paid = vapply(rows, .cloudflare_flag, logical(1), name = "require_workers_paid"),
    partner = vapply(rows, .cloudflare_flag, logical(1), name = "partner"),
    pricing = lapply(rows, .cloudflare_property, name = "price"),
    properties = lapply(rows, function(row) row$properties),
    tags = lapply(rows, function(row) row$tags)
  )
}

#' List Cloudflare Workers AI Models
#'
#' Retrieves the model catalog across all pages, preserving pricing and
#' capabilities in list columns. The catalog does not establish whether a
#' particular account has access to a model.
#'
#' @param account_id Cloudflare account identifier.
#' @param api_key Workers AI API token.
#' @param task Optional task name, for example `"Text Generation"` or
#'   `"Text Embeddings"`.
#' @param url Model search endpoint.
#' @param json_list If `TRUE`, return the parsed JSON response as a list.
#' @param timeout Maximum seconds per HTTP request.
#' @return A data.table of models, or a list with combined result records
#'   and pagination metadata when `json_list = TRUE`.
#' @export
list_cloudflare_models <- function(
  account_id = Sys.getenv("CLOUDFLARE_ACCOUNT_ID"),
  api_key = Sys.getenv("CLOUDFLARE_AI_TOKEN"),
  task = NULL,
  url = paste0(.cloudflare_base_url(account_id), "/models/search"),
  json_list = FALSE, timeout = 120
) {
  if (!is.null(task)) .validate_non_empty_string(task, "task")
  rows <- list()
  page <- 1L
  repeat {
    page_size <- 100L
    query <- paste0("page=", page, "&per_page=", page_size)
    if (!is.null(task)) query <- paste0(query, "&task=", utils::URLencode(task, reserved = TRUE))
    separator <- if (grepl("?", url, fixed = TRUE)) "&" else "?"
    response <- .cloudflare_request(paste0(url, separator, query), api_key, timeout = timeout)
    if (!isTRUE(response$success) || !is.list(response$result)) {
      stop("Cloudflare catalog returned no result list.", call. = FALSE)
    }
    rows <- c(rows, response$result)
    total <- response$result_info$total_count
    actual_size <- response$result_info$per_page
    if (is.null(actual_size)) actual_size <- page_size
    if ((!is.null(total) && page * actual_size >= total) ||
        (is.null(total) && length(response$result) < actual_size)) break
    page <- page + 1L
    if (page > 1000L) stop("Cloudflare catalog pagination exceeded 1000 pages.", call. = FALSE)
  }
  rows <- rows[!duplicated(vapply(rows, function(row) row$id, character(1)))]
  if (json_list) {
    return(list(success = TRUE, result = rows,
                result_info = list(count = length(rows), pages_fetched = page,
                                   reported_total_count = total)))
  }
  .cloudflare_model_table(rows)
}

#' List Cloudflare Free-Plan Model Candidates
#'
#' Filters catalog entries marked as requiring paid access or as partner
#' models. Cloudflare provides a shared daily free allowance; listed models
#' can have nonzero unit prices. Eligibility is based on catalog flags,
#' and does not verify quota, access restrictions, or billing status.
#' @inheritParams list_cloudflare_models
#' @return A data.table or an aggregated JSON list.
#' @export
list_cloudflare_free_models <- function(
  account_id = Sys.getenv("CLOUDFLARE_ACCOUNT_ID"),
  api_key = Sys.getenv("CLOUDFLARE_AI_TOKEN"),
  task = NULL,
  url = paste0(.cloudflare_base_url(account_id), "/models/search"),
  json_list = FALSE, timeout = 120
) {
  catalog <- list_cloudflare_models(account_id, api_key, task, url, TRUE, timeout)
  rows <- Filter(function(row) {
    !.cloudflare_flag(row, "require_workers_paid") && !.cloudflare_flag(row, "partner")
  }, catalog$result)
  if (json_list) {
    catalog$result <- rows
    catalog$result_info$count <- length(rows)
    return(catalog)
  }
  .cloudflare_model_table(rows)
}

#' Query a Cloudflare Workers AI Chat Model
#' @param prompt A non-empty text prompt.
#' @param model Model identifier.
#' @param system Optional system prompt.
#' @param temperature Optional sampling temperature.
#' @param max_tokens Optional positive integer output token limit.
#' @inheritParams list_cloudflare_models
#' @param url OpenAI-compatible chat endpoint.
#' @return Response text or the parsed JSON response.
#' @export
query_cloudflare <- function(
  prompt, model = "@cf/meta/llama-3.2-3b-instruct",
  system = NULL, temperature = NULL, max_tokens = 1024L,
  account_id = Sys.getenv("CLOUDFLARE_ACCOUNT_ID"),
  api_key = Sys.getenv("CLOUDFLARE_AI_TOKEN"),
  url = paste0(.cloudflare_base_url(account_id), "/v1/chat/completions"),
  json_list = FALSE, timeout = 120
) {
  .validate_non_empty_string(prompt, "prompt")
  model <- .resolve_model_arg(model)
  messages <- list(list(role = "user", content = prompt))
  if (!is.null(system)) {
    .validate_non_empty_string(system, "system")
    messages <- c(list(list(role = "system", content = system)), messages)
  }
  body <- list(model = model, messages = messages, stream = FALSE)
  if (!is.null(temperature)) {
    if (!is.numeric(temperature) || length(temperature) != 1L ||
        !is.finite(temperature) || temperature < 0) {
      stop("temperature must be a non-negative number.", call. = FALSE)
    }
    body$temperature <- temperature
  }
  if (!is.null(max_tokens)) {
    if (!is.numeric(max_tokens) || length(max_tokens) != 1L ||
        !is.finite(max_tokens) || max_tokens < 1 ||
        max_tokens > .Machine$integer.max || max_tokens != floor(max_tokens)) {
      stop("max_tokens must be a positive integer.", call. = FALSE)
    }
    body$max_tokens <- as.integer(max_tokens)
  }
  parsed <- .cloudflare_request(url, api_key, body, timeout)
  if (json_list) return(parsed)
  .extract_openai_chat_content(parsed, "Cloudflare")
}

#' Embed Text with Cloudflare Workers AI
#' @param input A non-empty character vector.
#' @param model Embedding model identifier.
#' @inheritParams list_cloudflare_models
#' @param url OpenAI-compatible embeddings endpoint.
#' @return Numeric matrix in input order or the parsed JSON response.
#' @export
embed_cloudflare <- function(
  input, model = "@cf/baai/bge-small-en-v1.5",
  account_id = Sys.getenv("CLOUDFLARE_ACCOUNT_ID"),
  api_key = Sys.getenv("CLOUDFLARE_AI_TOKEN"),
  url = paste0(.cloudflare_base_url(account_id), "/v1/embeddings"),
  json_list = FALSE, timeout = 120
) {
  .validate_character_vector(input, "input")
  model <- .resolve_model_arg(model)
  parsed <- .cloudflare_request(url, api_key,
    body = list(model = model, input = as.list(unname(input))), timeout = timeout)
  if (json_list) return(parsed)
  if (length(parsed$data) != length(input)) {
    stop("Cloudflare API returned an unexpected number of embeddings.", call. = FALSE)
  }
  indices <- vapply(parsed$data, function(row) {
    if (is.numeric(row$index) && length(row$index) == 1L) row$index else NA_real_
  }, numeric(1))
  if (!setequal(indices, seq_along(input) - 1L)) {
    stop("Cloudflare API returned invalid embedding indices.", call. = FALSE)
  }
  parsed$data <- parsed$data[order(indices)]
  .extract_openai_embedding_matrix(parsed, "Cloudflare")
}

#' Run a Cloudflare Workers AI JSON Model
#'
#' Sends model-specific JSON to the native run endpoint. Suitable for models
#' accepting and returning JSON, such as classifiers and rerankers.
#' @param model Model identifier.
#' @param body Named list of model-specific request fields.
#' @inheritParams list_cloudflare_models
#' @param url Native model run endpoint.
#' @return The result object or complete parsed response.
#' @export
run_cloudflare <- function(
  model, body,
  account_id = Sys.getenv("CLOUDFLARE_ACCOUNT_ID"),
  api_key = Sys.getenv("CLOUDFLARE_AI_TOKEN"),
  url = paste0(.cloudflare_base_url(account_id), "/run/", model),
  json_list = FALSE, timeout = 120
) {
  .validate_non_empty_string(model, "model")
  if (!is.list(body) || !length(body) || is.null(names(body)) ||
      any(!nzchar(names(body)))) stop("body must be a named list.", call. = FALSE)
  parsed <- .cloudflare_request(url, api_key, body, timeout)
  if (json_list) return(parsed)
  parsed$result
}
