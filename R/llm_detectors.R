#' Score Text with a Local AI Detector
#'
#' Scores each text offline with Open Pangram EditLens RoBERTa or quantized
#' Voi 380M. These are model-specific diagnostics, not probabilities of AI
#' authorship. Do not average them or use them as proof of origin.
#'
#' @param input Non-empty character vector, one text per element.
#' @param model Detector name: `"pangram"` (default) or `"voi"`.
#' @param root Installation directory containing `models/pangram` or
#'   `models/voi`, and the runtimes described below. Defaults to
#'   `Sys.getenv("AI_DETECTOR_DIR")`.
#' @param python Python executable. Defaults to `venv/bin/python` under root.
#' @param timeout Maximum seconds for loading and scoring the entire input.
#'
#' @details Pangram uses PyTorch, Transformers and emoji. Voi uses Python
#'   tokenizers and Node.js on PATH with onnxruntime-web under
#'   `wasm/node_modules`. Both use one CPU inference thread and load once
#'   per call. No weights or runtimes are downloaded.
#'
#' @return A data.table in input order with `model`, `score`, `token_count`
#'   (after preprocessing, before truncation) and `truncated`. At most 512
#'   tokens including special tokens are scored. Pangram returns a normalized
#'   expected bucket index; Voi returns a sigmoid regression score. Both
#'   range from zero to one with higher values indicating more detected AI
#'   contribution. Open Pangram is not the commercial Pangram service.
#' @export
detect_ai_local <- function(input, model = c("pangram", "voi"),
                            root = Sys.getenv("AI_DETECTOR_DIR"),
                            python = file.path(root, "venv", "bin", "python"),
                            timeout = 120) {
  model <- match.arg(model)
  .validate_character_vector(input, "input")
  if (!is.null(dim(input)) || any(!nzchar(trimws(input)))) {
    stop("input must be a vector of non-blank texts.", call. = FALSE)
  }
  .validate_non_empty_string(root, "root")
  .validate_non_empty_string(python, "python")
  timeout <- .validate_timeout(timeout)
  if (!dir.exists(file.path(root, "models", model))) {
    stop("Missing models/", model, " under the detector root.", call. = FALSE)
  }
  payload <- list(input = as.list(unname(input)), root = normalizePath(root), model = model)
  rows <- .local_python_request(payload, python, timeout, "detect_ai.py", "AI detection")
  if (!is.data.frame(rows) || nrow(rows) != length(input) ||
      !is.numeric(rows$score) || any(!is.finite(rows$score)) ||
      any(rows$score < 0 | rows$score > 1) || !is.integer(rows$token_count) ||
      anyNA(rows$token_count) || any(rows$token_count < 1L)) {
    stop("Invalid local detector output.", call. = FALSE)
  }
  data.table::data.table(model = model, score = rows$score,
                         token_count = rows$token_count, truncated = rows$token_count > 512L)
}
