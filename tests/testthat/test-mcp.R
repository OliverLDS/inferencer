test_that("MCP catalog advertises valid, restricted tool schemas", {
  env <- new.env()
  sys.source(system.file("mcp", "tools.R", package = "inferencer", mustWork = TRUE), env)
  sys.source(system.file("mcp", "server.R", package = "inferencer", mustWork = TRUE), env)
  registry <- env$mcp_tools()
  expect_true(all(c("query_cloudflare", "list_cloudflare_free_models",
                    "query_openrouter", "embed_cloudflare") %in% names(registry)))
  for (entry in registry) {
    expect_false(any(names(entry$tool$inputSchema$properties) %in%
                       c("api_key", "url", "account_id", "python", "model_dir")))
  }
  schema <- registry$query_cloudflare$tool$inputSchema
  expect_error(env$mcp_validate_arguments(list(prompt = "hi", api_key = "secret"), schema),
               "Unsupported argument")
  expect_error(env$mcp_validate_arguments(list(max_tokens = 10), schema), "Missing argument")
  expect_error(env$mcp_validate_arguments(list(prompt = "hi", max_tokens = 1.5), schema),
               "Invalid argument")
  expect_equal(env$mcp_validate_arguments(list(input = list("a", "b")),
                                          registry$embed_cloudflare$tool$inputSchema)$input,
               c("a", "b"))
})

test_that("MCP stdio handles discovery, calls, parse errors and notifications", {
  env <- new.env()
  sys.source(system.file("mcp", "tools.R", package = "inferencer", mustWork = TRUE), env)
  sys.source(system.file("mcp", "server.R", package = "inferencer", mustWork = TRUE), env)
  registry <- env$mcp_tools()
  registry$query_cloudflare$invoke <- function(args) {
    cat("diagnostic output")
    paste("reply:", args$prompt)
  }
  requests <- c(
    '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}',
    '{"jsonrpc":"2.0","method":"notifications/initialized"}',
    '{"jsonrpc":"2.0","id":2,"method":"tools/list"}',
    '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_china_free_models"}}',
    '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"query_cloudflare","arguments":{"prompt":"hi"}}}',
    '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"query_cloudflare","arguments":{"prompt":"hi","api_key":"secret"}}}',
    '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"system"}}',
    'invalid JSON',
    '{"jsonrpc":"2.0","id":7,"method":"ping"}'
  )
  input <- textConnection(requests)
  output <- textConnection("replies", "w", local = TRUE)
  on.exit({ close(input); close(output) }, add = TRUE)
  env$mcp_serve(input, output, registry)
  messages <- lapply(replies, jsonlite::fromJSON, simplifyVector = FALSE)
  expect_length(messages, 8L)
  expect_equal(messages[[1]]$result$protocolVersion, "2025-11-25")
  expect_length(messages[[2]]$result$tools, length(registry))
  expect_match(messages[[3]]$result$content[[1]]$text, "glm-z1-flash")
  expect_equal(messages[[4]]$result$content[[1]]$text, "reply: hi")
  expect_true(messages[[5]]$result$isError)
  expect_equal(messages[[6]]$error$code, -32602L)
  expect_equal(messages[[7]]$error$code, -32700L)
  expect_equal(messages[[8]]$id, 7L)
})

test_that("MCP local Chronos tool accepts numeric history without runtime overrides", {
  previous <- Sys.getenv("CHRONOS_MODEL_DIR", unset = NA_character_)
  on.exit(if (is.na(previous)) Sys.unsetenv("CHRONOS_MODEL_DIR") else
    Sys.setenv(CHRONOS_MODEL_DIR = previous), add = TRUE)
  Sys.setenv(CHRONOS_MODEL_DIR = tempdir())
  env <- new.env()
  sys.source(system.file("mcp", "tools.R", package = "inferencer", mustWork = TRUE), env)
  schema <- env$mcp_tools()$forecast_chronos_local$tool$inputSchema
  args <- env$mcp_validate_arguments(list(input = list(1, 2, 3), prediction_length = 2), schema)
  expect_equal(args$input, c(1, 2, 3))
  expect_identical(args$prediction_length, 2L)
  expect_error(env$mcp_validate_arguments(list(input = list("1"), prediction_length = 2), schema),
               "Invalid argument")
  expect_error(env$mcp_validate_arguments(list(input = list(1), prediction_length = 2,
                                               python = "other"), schema), "Unsupported argument")
})
