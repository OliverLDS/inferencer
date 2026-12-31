test_that("EpICL passes local settings and preserves a single prediction row", {
  testthat::local_mocked_bindings(
    .local_python_request = function(payload, python, timeout, file, operation) {
      expect_equal(file, "predict_epicl.py")
      expect_equal(python, "custom-python")
      expect_equal(timeout, 30)
      expect_equal(payload$size, "small")
      expect_identical(payload$threads, 1L)
      expect_null(payload$n_estimators)
      encoded <- .local_python_json(payload)
      expect_match(encoded, '"n_estimators":null', fixed = TRUE)
      expect_match(encoded, '"newdata":[[2]]', fixed = TRUE)
      expect_equal(payload$coverage, 0.8)
      expect_equal(payload$y, list(2, 3, 4))
      expect_true(is.na(payload$x[2, 1]))
      expect_equal(dim(payload$newdata), c(1L, 1L))
      matrix(c(3, 1, 5, 0.5, 1), nrow = 1)
    }
  )
  out <- predict_epicl_local(data.frame(a = c(1, NA, 3)), 2:4, data.frame(a = 2),
                             tempdir(), "custom-python", coverage = 0.8, timeout = 30)
  expect_s3_class(out, "data.table")
  expect_named(out, c("prediction", "lower", "upper", "epistemic_sd", "aleatoric_sd"))
  expect_equal(out$prediction, 3)
})

test_that("EpICL rejects incompatible tables and malformed results", {
  x <- cbind(a = 1:3, b = 4:6)
  run <- function(newdata = x, y = 1:3, ...) {
    predict_epicl_local(x, y, newdata, model_dir = tempdir(), ...)
  }
  expect_error(run(x[, 2:1]), "columns")
  expect_error(predict_epicl_local(x[1, , drop = FALSE], 1, x), "at least two")
  expect_error(run(data.frame(a = letters[1:2])), "numeric table")
  expect_error(run(y = 1:2), "finite numeric")
  expect_error(run(y = c(1, NA, 3)), "finite numeric")
  expect_error(run(coverage = 1), "coverage")
  expect_error(run(n_estimators = 0), "n_estimators")
  expect_error(run(threads = 1.5), "threads")
  testthat::local_mocked_bindings(
    .local_python_request = function(...) matrix(-1, 3, 5)
  )
  expect_error(run(), "invalid prediction")
})
