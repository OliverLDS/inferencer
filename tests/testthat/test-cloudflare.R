test_that("Cloudflare catalog follows sparse pages and filters paid and partner models", {
  model <- function(id, properties = list()) {
    list(id = id, name = paste0("@cf/test/", id),
         task = list(name = "Text Generation"), properties = properties)
  }
  pages <- list(
    list(success = TRUE, result = list(
      model("free", list(list(property_id = "price", value = list(list(price = 0.1))))),
      model("paid", list(list(property_id = "require_workers_paid", value = "true")))
    ), result_info = list(total_count = 300L, per_page = 100L)),
    list(success = TRUE, result = list(), result_info = list(total_count = 300L, per_page = 100L)),
    list(success = TRUE, result = list(
      model("partner", list(list(property_id = "partner", value = TRUE))),
      model("free2", list(list(property_id = "require_workers_paid", value = FALSE)))
    ), result_info = list(total_count = 300L, per_page = 100L))
  )
  urls <- character()
  testthat::local_mocked_bindings(
    .cloudflare_request = function(url, api_key, timeout) {
      urls <<- c(urls, url)
      page <- as.integer(sub(".*[?&]page=([0-9]+).*", "\\1", url))
      pages[[page]]
    }
  )
  url <- "https://example.test/models/search"
  all <- list_cloudflare_models(api_key = "test", url = url, task = "Text Generation")
  expect_s3_class(all, "data.table")
  expect_equal(nrow(all), 4L)
  expect_length(urls, 3L)
  expect_true(all(grepl("task=Text%20Generation", urls, fixed = TRUE)))
  expect_equal(all$pricing[[1]][[1]]$price, 0.1)
  free <- list_cloudflare_free_models(api_key = "test", url = url)
  expect_equal(free$id, c("free", "free2"))
  raw <- list_cloudflare_free_models(api_key = "test", url = url, json_list = TRUE)
  expect_equal(raw$result_info$count, 2L)
  expect_length(raw$result, 2L)
})

test_that("Cloudflare inference constructs requests and orders embeddings", {
  bodies <- list()
  testthat::local_mocked_bindings(
    .cloudflare_request = function(url, api_key, body, timeout) {
      bodies[[length(bodies) + 1L]] <<- body
      if (grepl("embeddings", url)) {
        return(list(data = list(
          list(index = 1L, embedding = list(3, 4)),
          list(index = 0L, embedding = list(1, 2))
        )))
      }
      if (grepl("chat", url)) return(list(choices = list(list(message = list(content = "ok")))))
      list(success = TRUE, result = list(label = "POSITIVE"))
    }
  )
  id <- paste(rep("a", 32), collapse = "")
  expect_equal(query_cloudflare("hello", account_id = id, api_key = "test", system = "brief"), "ok")
  expect_equal(bodies[[1]]$messages[[1]]$role, "system")
  expect_equal(embed_cloudflare(c("a", "b"), account_id = id, api_key = "test"),
               matrix(c(1, 2, 3, 4), nrow = 2L, byrow = TRUE))
  expect_equal(bodies[[2]]$input, list("a", "b"))
  expect_equal(run_cloudflare("@cf/test/model", list(text = "hello"), account_id = id,
                             api_key = "test")$label, "POSITIVE")
})

test_that("Cloudflare envelope failures are surfaced and credentials redacted", {
  testthat::local_mocked_bindings(
    .perform_json_request = function(url, headers, body, timeout) {
      structure(list(status = 200L,
        body = '{"success":false,"errors":[{"message":"bad token secret-token"}]}'),
        class = "httr2_response")
    }
  )
  testthat::local_mocked_bindings(
    resp_status = function(resp) resp$status,
    resp_body_string = function(resp) resp$body,
    .package = "httr2"
  )
  expect_error(list_cloudflare_models(url = "https://example.test", api_key = "secret-token"),
               "bad token \\[REDACTED\\]")
})
