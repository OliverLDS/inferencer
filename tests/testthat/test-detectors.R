test_that("local detection preserves order, model and pre-truncation counts", {
  root <- tempfile()
  dir.create(file.path(root, "models", "pangram"), recursive = TRUE)
  dir.create(file.path(root, "models", "voi"))
  on.exit(unlink(root, recursive = TRUE))
  testthat::local_mocked_bindings(
    .local_python_request = function(payload, python, timeout, file, operation) {
      expect_equal(file, "detect_ai.py")
      expect_equal(payload$root, normalizePath(root))
      expect_equal(timeout, 60)
      expect_equal(python, file.path(root, "venv", "bin", "python"))
      if (payload$model == "voi") {
        expect_equal(payload$input, list("one"))
        return(data.frame(score = 0.4, token_count = 50L))
      }
      expect_equal(payload$input, list("one", "two"))
      data.frame(score = c(0, 1), token_count = c(512L, 513L))
    }
  )
  out <- detect_ai_local(c(a = "one", b = "two"), root = root, timeout = 60)
  expect_s3_class(out, "data.table")
  expect_named(out, c("model", "score", "token_count", "truncated"))
  expect_equal(out$model, rep("pangram", 2))
  expect_equal(out$score, c(0, 1))
  expect_identical(out$truncated, c(FALSE, TRUE))
  expect_equal(detect_ai_local("one", "voi", root, timeout = 60)$model, "voi")
})

test_that("local detection rejects invalid requests and malformed responses", {
  root <- tempfile()
  expect_error(detect_ai_local(" ", root = root), "non-blank")
  expect_error(detect_ai_local(NA_character_, root = root), "input")
  expect_error(detect_ai_local("one", "unknown", root), "arg")
  expect_error(detect_ai_local("one", root = root), "Missing models")
  dir.create(file.path(root, "models", "pangram"), recursive = TRUE)
  on.exit(unlink(root, recursive = TRUE))
  testthat::local_mocked_bindings(
    .local_python_request = function(...) data.frame(score = 2, token_count = 8L)
  )
  expect_error(detect_ai_local("one", root = root), "Invalid local detector")
})
