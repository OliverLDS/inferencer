test_that("Chronos returns forecast rows with the requested series and quantiles", {
  captured <- NULL
  testthat::local_mocked_bindings(
    .chronos_request = function(payload, python, timeout) {
      captured <<- payload
      matrix(c(1, 1, 11, 10, 12,
               1, 2, 12, 11, 13,
               2, 1, 21, 20, 22,
               2, 2, 22, 21, 23), byrow = TRUE, ncol = 5)
    }
  )
  x <- forecast_chronos_local(list(a = c(1, NA, 3), b = 4:6),
    prediction_length = 2L, model_dir = tempdir(), quantile_levels = c(0.9, 0.1),
    context_length = 2L)
  expect_s3_class(x, "data.table")
  expect_equal(x$series, c("a", "a", "b", "b"))
  expect_equal(x$step, c(1L, 2L, 1L, 2L))
  expect_equal(x$median, c(11, 12, 21, 22))
  expect_equal(x$q0.1, c(10, 11, 20, 21))
  expect_equal(captured$groups, list(list(list(NA_real_, 3)), list(list(5L, 6L))))
  expect_equal(captured$quantile_levels, list(0.1, 0.9))
  matrix_input <- cbind(a = 1:3, b = 4:6)
  forecast_chronos_local(matrix_input, 2L, model_dir = tempdir(),
                         quantile_levels = c(0.1, 0.9))
  expect_equal(captured$groups, list(list(as.list(1:3), as.list(4:6))))
})

test_that("Chronos rejects invalid inputs and malformed forecast results", {
  expect_error(forecast_chronos_local(c(NA_real_, NA_real_), 1L, model_dir = tempdir()),
               "no finite context")
  expect_error(forecast_chronos_local(c(1, Inf), 1L, model_dir = tempdir()),
               "without infinities")
  expect_error(forecast_chronos_local(1:3, 0, model_dir = tempdir()), "prediction_length")
  expect_error(forecast_chronos_local(1:3, 1L, model_dir = tempdir(),
                                     quantile_levels = c(0, 1)), "quantile_levels")
  testthat::local_mocked_bindings(.chronos_request = function(...) matrix(0, 1, 6))
  expect_error(forecast_chronos_local(1:3, 1L, model_dir = tempdir()), "invalid forecast matrix")
})
