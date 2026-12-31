#' Forecast Time Series with a Local Chronos-3 Model
#'
#' Runs a downloaded Chronos-3 checkpoint on CPU through the optional Python
#' package `chronos-forecasting` (version 3 or later). Forecasts use a regular
#' observation grid and are returned as future step indices.
#'
#' @param input Numeric vector of past observations, a list of numeric vectors
#'   for independent series, or a numeric matrix with time in rows and jointly
#'   forecast series in columns. Missing observations may be represented by
#'   `NA`. Each series must have a finite observation in the retained context.
#' @param prediction_length Number of future steps to forecast.
#' @param model_dir Local Chronos-3 checkpoint directory. Defaults to
#'   `Sys.getenv("CHRONOS_MODEL_DIR")`.
#' @param python Python executable in the Chronos environment. Defaults to
#'   `Sys.getenv("CHRONOS_PYTHON", unset = "python3")`.
#' @param quantile_levels Unique levels between 0.001 and 0.999, inclusive.
#' @param context_length Maximum number of recent observations per series.
#'   Defaults to 1024 for CPU inference; maximum 32768.
#' @param threads Number of CPU threads, default one.
#' @param timeout Maximum seconds for model loading and forecasting.
#'
#' @return A data.table with one row per series and future step, a median
#'   forecast, and one column per requested quantile (for example `q0.1`).
#' @export
forecast_chronos_local <- function(
  input, prediction_length,
  model_dir = Sys.getenv("CHRONOS_MODEL_DIR"),
  python = Sys.getenv("CHRONOS_PYTHON", unset = "python3"),
  quantile_levels = c(0.1, 0.5, 0.9),
  context_length = 1024L, threads = 1L, timeout = 120
) {
  .local_positive_integer(prediction_length, "prediction_length")
  .local_positive_integer(context_length, "context_length", 32768L)
  .local_positive_integer(threads, "threads")
  .validate_non_empty_string(model_dir, "model_dir")
  .validate_non_empty_string(python, "python")
  if (!dir.exists(model_dir)) stop("Local model directory does not exist: ", model_dir, call. = FALSE)
  timeout <- .validate_timeout(timeout)
  if (!is.numeric(quantile_levels) || !length(quantile_levels) ||
      any(!is.finite(quantile_levels)) || any(quantile_levels < 0.001 | quantile_levels > 0.999) ||
      anyDuplicated(quantile_levels)) {
    stop("quantile_levels must be unique numbers between 0.001 and 0.999.", call. = FALSE)
  }

  joint <- is.matrix(input)
  if (joint) {
    series <- lapply(seq_len(ncol(input)), function(i) input[, i])
    names(series) <- colnames(input)
  } else if (is.numeric(input) && is.null(dim(input))) {
    series <- list(input)
  } else if (is.list(input) && !is.data.frame(input)) {
    series <- input
  } else {
    stop("input must be a numeric vector, list of numeric vectors, or numeric matrix.", call. = FALSE)
  }
  if (!length(series)) stop("input must contain at least one series.", call. = FALSE)
  labels <- names(series)
  series <- lapply(seq_along(series), function(i) {
    values <- series[[i]]
    if (!is.numeric(values) || is.complex(values) || !is.null(dim(values)) || !length(values) ||
        any(is.infinite(values))) {
      stop("Series ", i, " must contain numeric observations without infinities.", call. = FALSE)
    }
    values <- utils::tail(values, context_length)
    if (!any(is.finite(values))) stop("Series ", i, " has no finite context.", call. = FALSE)
    as.list(unname(values))
  })
  if (is.null(labels)) labels <- paste0("series_", seq_along(series))
  if (anyNA(labels) || any(!nzchar(labels)) || anyDuplicated(labels)) {
    stop("Series names must be unique and non-empty.", call. = FALSE)
  }
  groups <- if (joint) list(unname(series)) else lapply(unname(series), list)
  quantile_levels <- sort(quantile_levels)
  payload <- list(
    groups = groups, model_dir = normalizePath(model_dir),
    prediction_length = as.integer(prediction_length),
    quantile_levels = as.list(quantile_levels),
    context_length = as.integer(context_length), threads = as.integer(threads)
  )
  result <- .chronos_request(payload, python, timeout)
  steps <- rep(seq_len(prediction_length), times = length(series))
  ids <- rep(seq_along(series), each = prediction_length)
  if (!is.matrix(result) || !is.numeric(result) ||
      nrow(result) != length(steps) || ncol(result) != length(quantile_levels) + 3L ||
      any(!is.finite(result)) || any(result[, 1L] != ids) || any(result[, 2L] != steps)) {
    stop("Chronos returned an invalid forecast matrix.", call. = FALSE)
  }
  output <- data.table::data.table(series = labels[ids], step = steps, median = result[, 3L])
  for (i in seq_along(quantile_levels)) {
    output[[paste0("q", format(quantile_levels[[i]], digits = 15, scientific = FALSE, trim = TRUE))]] <-
      result[, i + 3L]
  }
  output
}

.chronos_request <- function(payload, python, timeout) {
  .local_python_request(payload, python, timeout, "forecast_chronos.py", "Chronos forecast")
}

.local_positive_integer <- function(value, name, maximum = .Machine$integer.max) {
  if (!is.numeric(value) || length(value) != 1L || !is.finite(value) ||
      value < 1 || value > maximum || value != floor(value)) {
    stop(name, " must be a positive integer up to ", maximum, ".", call. = FALSE)
  }
}

.local_python_json <- function(payload) {
  enc2utf8(jsonlite::toJSON(payload, auto_unbox = TRUE, na = "null", null = "null", digits = NA))
}

.local_python_request <- function(payload, python, timeout, file, operation) {
  script <- system.file("python", file, package = "inferencer", mustWork = TRUE)
  error_file <- tempfile()
  on.exit(unlink(error_file), add = TRUE)
  output <- suppressWarnings(system2(
    path.expand(python), shQuote(script),
    input = .local_python_json(payload),
    stdout = TRUE, stderr = error_file, timeout = ceiling(timeout)
  ))
  status <- attr(output, "status")
  if (!is.null(status) && status != 0L) {
    detail <- if (status == 124L) "Python process timed out." else .local_encoder_stderr(error_file)
    stop("Local ", operation, " failed (exit ", status, "): ", detail, call. = FALSE)
  }
  jsonlite::fromJSON(paste(output, collapse = "\n"))
}
