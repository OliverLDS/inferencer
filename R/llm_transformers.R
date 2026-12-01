#' Embed Text with a Local Transformers Encoder
#'
#' Runs a local text encoder on CPU, pools its token vectors, and normalizes
#' each result to unit length.
#' The checkpoint must contain Safetensors weights and work with
#' Transformers' standard `AutoModel` and `AutoTokenizer` classes.
#' The model is loaded once per call. Pass multiple texts to amortize loading.
#'
#' @param input Non-empty character vector of texts.
#' @param model_dir Local directory containing the model and tokenizer.
#' @param python Python executable with torch, transformers, and the tokenizer
#'   dependencies installed.
#' @param max_length Maximum tokens per text, including special tokens.
#' @param timeout Maximum seconds for the Python process.
#' @param pooling Token pooling method. Use `"mean"` for attention-masked mean
#'   pooling or `"cls"` for the first token.
#' @return A numeric matrix with one row per input, in input order.
#' @export
embed_transformers_local <- function(input, model_dir, python = "python3",
  max_length = 512L, timeout = 120, pooling = c("mean", "cls")) {
  .validate_character_vector(input, "input")
  .validate_local_encoder(model_dir, python, max_length)
  timeout <- .validate_timeout(timeout)
  pooling <- match.arg(pooling)
  script <- system.file("python", "embed_transformers.py", package = "inferencer", mustWork = TRUE)
  error_file <- tempfile()
  on.exit(unlink(error_file), add = TRUE)
  payload <- jsonlite::toJSON(
    list(input = as.list(unname(input)), model_dir = normalizePath(model_dir),
         max_length = as.integer(max_length), pooling = pooling),
    auto_unbox = TRUE
  )
  output <- suppressWarnings(system2(
    path.expand(python), shQuote(script), input = enc2utf8(payload), stdout = TRUE,
    stderr = error_file, timeout = ceiling(timeout)
  ))
  status <- attr(output, "status")
  if (!is.null(status) && status != 0L) {
    detail <- if (status == 124L) "Python process timed out." else .local_encoder_stderr(error_file)
    stop("Local embedding failed (exit ", status, "): ", detail, call. = FALSE)
  }
  .local_embedding_matrix(paste(output, collapse = "\n"), length(input))
}

.validate_local_encoder <- function(model_dir, python, max_length) {
  .validate_non_empty_string(model_dir, "model_dir")
  .validate_non_empty_string(python, "python")
  if (!dir.exists(model_dir)) {
    stop("Local model directory does not exist: ", model_dir, call. = FALSE)
  }
  if (!is.numeric(max_length) || length(max_length) != 1L ||
      !is.finite(max_length) || max_length < 1 || max_length > .Machine$integer.max ||
      max_length != floor(max_length)) {
    stop("`max_length` must be a positive integer.", call. = FALSE)
  }
}

.local_encoder_stderr <- function(path) {
  if (file.exists(path)) paste(readLines(path, warn = FALSE), collapse = "\n") else ""
}

.local_embedding_matrix <- function(output, count) {
  result <- jsonlite::fromJSON(output)
  if (!is.matrix(result) || !is.numeric(result) || nrow(result) != count ||
      ncol(result) == 0L || any(!is.finite(result))) {
    stop("Local encoder returned an invalid embedding matrix.", call. = FALSE)
  }
  result
}

#' Reuse a Local Transformers Encoder Across Batches
#'
#' Runs `run(embed)` with an embedding function backed by one Python process.
#' The worker closes when the callback returns, fails, or is interrupted.
#' Batches use the same pooling and normalization as [embed_transformers_local()].
#'
#' @inheritParams embed_transformers_local
#' @param run Function taking one argument, the batch embedding function.
#' @param threads Number of CPU threads for PyTorch.
#' @param timeout Maximum seconds per batch, including startup on the first call.
#' @return The value returned by `run()`.
#' @export
with_transformers_local <- function(run, model_dir, python = "python3",
  max_length = 512L, threads = 2L, timeout = 120, pooling = c("mean", "cls")) {
  stopifnot(is.function(run))
  .validate_local_encoder(model_dir, python, max_length)
  timeout <- .validate_timeout(timeout)
  pooling <- match.arg(pooling)
  if (!is.numeric(threads) || length(threads) != 1L || !is.finite(threads) ||
      threads < 1 || threads > .Machine$integer.max || threads != floor(threads)) {
    stop("`threads` must be a positive integer.", call. = FALSE)
  }
  if (!requireNamespace("processx", quietly = TRUE)) {
    stop("Install `processx` to reuse a local encoder worker.", call. = FALSE)
  }

  script <- system.file("python", "embed_transformers.py", package = "inferencer", mustWork = TRUE)
  request_file <- tempfile()
  error_file <- tempfile()
  worker <- NULL
  on.exit(unlink(c(request_file, error_file)), add = TRUE, after = FALSE)
  on.exit({
    if (!is.null(worker) && worker$is_alive()) worker$kill()
  }, add = TRUE, after = FALSE)
  closed <- FALSE
  on.exit(closed <- TRUE, add = TRUE)

  run(function(input) {
    if (closed) stop("Local encoder scope has closed.", call. = FALSE)
    .validate_character_vector(input, "input")
    if (is.null(worker)) {
      worker <<- processx::process$new(
        path.expand(python), c(script, "--worker", normalizePath(model_dir),
                  as.character(max_length), as.character(threads), pooling),
        stdin = "|", stdout = "|", stderr = error_file
      )
    }
    ok <- FALSE
    on.exit(if (!ok && worker$is_alive()) worker$kill(), add = TRUE)
    if (!worker$is_alive()) {
      stop("Local encoder stopped: ", .local_encoder_stderr(error_file), call. = FALSE)
    }

    # Send a file path so a large batch cannot fill the worker's stdin pipe.
    writeLines(enc2utf8(jsonlite::toJSON(as.list(unname(input)), auto_unbox = TRUE)),
               request_file, useBytes = TRUE)
    path <- jsonlite::toJSON(request_file, auto_unbox = TRUE)
    if (length(worker$write_input(enc2utf8(paste0(path, "\n"))))) {
      stop("Could not send request to local encoder.", call. = FALSE)
    }
    deadline <- proc.time()[["elapsed"]] + timeout
    repeat {
      output <- worker$read_output_lines(n = 1L)
      if (length(output)) break
      if (!worker$is_alive()) {
        stop("Local encoder stopped: ", .local_encoder_stderr(error_file), call. = FALSE)
      }
      remaining <- deadline - proc.time()[["elapsed"]]
      if (remaining <= 0) stop("Local embedding batch timed out.", call. = FALSE)
      worker$poll_io(as.integer(min(100, ceiling(remaining * 1000))))
    }
    result <- .local_embedding_matrix(output, length(input))
    ok <- TRUE
    result
  })
}
