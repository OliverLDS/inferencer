#' Predict Numeric Targets with Local EpICL
#'
#' Runs EpICL in-context regression on CPU using previously downloaded weights.
#' Each call fits the supplied context and predicts all new rows together.
#' No model is downloaded. Requires the optional Python package epicl.
#'
#' @param x Numeric training matrix or numeric data frame with at least two rows.
#'   Missing feature values are allowed. Encode categorical features first.
#' @param y Finite numeric target vector with one value per training row.
#' @param newdata Numeric matrix or data frame with the same columns as x,
#'   including names and order. Supply a two-dimensional object even for one row.
#' @param model_dir Local weights root containing the Kumo weights and EpICL
#'   subdirectory for the selected size.
#' @param python Python executable with epicl installed.
#' @param size Standard EpICL checkpoint size, small or large.
#' @param coverage Nominal central prediction interval coverage, between 0 and 1.
#' @param n_estimators Positive ensemble size or NULL for the upstream default.
#' @param threads Positive CPU thread count.
#' @param timeout Maximum seconds for the Python process, including model load.
#'
#' @return A data.table in newdata order with predictive mean (`prediction`),
#'   central interval for a new observation (`lower`, `upper`), uncertainty
#'   about the conditional mean (`epistemic_sd`) and observation noise
#'   (`aleatoric_sd`), both expressed as standard deviations.
#' @export
predict_epicl_local <- function(
  x, y, newdata, model_dir = Sys.getenv("EPICL_MODEL_DIR"),
  python = Sys.getenv("EPICL_PYTHON", unset = "python3"),
  size = c("small", "large"), coverage = 0.9, n_estimators = NULL,
  threads = 1L, timeout = 120
) {
  size <- match.arg(size)
  .local_positive_integer(threads, "threads")
  if (!is.null(n_estimators)) .local_positive_integer(n_estimators, "n_estimators")
  timeout <- .validate_timeout(timeout)
  if (!is.numeric(coverage) || length(coverage) != 1L || !is.finite(coverage) ||
      coverage <= 0 || coverage >= 1) {
    stop("coverage must be strictly between 0 and 1.", call. = FALSE)
  }
  features <- function(z, name) {
    if (is.data.frame(z)) z <- as.matrix(z)
    if (!is.matrix(z) || !is.numeric(z) || !length(z) || any(is.infinite(z))) {
      stop(name, " must be a non-empty numeric table without infinities.", call. = FALSE)
    }
    z
  }
  x <- features(x, "x")
  if (nrow(x) < 2L) stop("x must contain at least two training rows.", call. = FALSE)
  newdata <- features(newdata, "newdata")
  if (ncol(x) != ncol(newdata) || !identical(colnames(x), colnames(newdata))) {
    stop("newdata columns must match x in number, names and order.", call. = FALSE)
  }
  if (!is.numeric(y) || !is.null(dim(y)) || length(y) != nrow(x) || any(!is.finite(y))) {
    stop("y must have one finite numeric target per training row.", call. = FALSE)
  }
  .validate_non_empty_string(model_dir, "model_dir")
  .validate_non_empty_string(python, "python")
  if (!dir.exists(model_dir)) stop("Local model directory does not exist: ", model_dir, call. = FALSE)
  payload <- list(
    x = unname(x), y = as.list(unname(y)), newdata = unname(newdata),
    model_dir = normalizePath(model_dir), size = size, coverage = coverage,
    n_estimators = n_estimators, threads = as.integer(threads)
  )
  result <- .local_python_request(payload, python, timeout, "predict_epicl.py", "EpICL regression")
  if (!is.matrix(result) || !is.numeric(result) || nrow(result) != nrow(newdata) ||
      ncol(result) != 5L || any(!is.finite(result)) ||
      any(result[, 2L] > result[, 3L]) || any(result[, 4:5] < 0)) {
    stop("EpICL returned an invalid prediction matrix.", call. = FALSE)
  }
  colnames(result) <- c("prediction", "lower", "upper", "epistemic_sd", "aleatoric_sd")
  data.table::as.data.table(result)
}
