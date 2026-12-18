# Optional MCP stdio server. This file has no side effects when sourced.
mcp_redact <- function(text) {
  env <- Sys.getenv()
  keys <- grepl("(_API_KEY|_TOKEN|_SECRET|_PASSWORD)$", names(env))
  values <- unique(unname(env[keys]))
  values <- values[nchar(values) >= 8L]
  for (value in values) text <- gsub(value, "[REDACTED]", text, fixed = TRUE)
  text
}

mcp_json <- function(value) {
  jsonlite::toJSON(value, auto_unbox = TRUE, null = "null", na = "null",
                   dataframe = "rows", matrix = "rowmajor", digits = NA)
}

mcp_result <- function(value, error = FALSE) {
  text <- if (is.character(value) && length(value) == 1L) value else as.character(mcp_json(value))
  list(content = list(list(type = "text", text = mcp_redact(text))), isError = error)
}

mcp_handler <- function(registry = mcp_tools()) {
  initialized <- FALSE
  ready <- FALSE
  versions <- c("2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05")
  info <- list(name = "inferencer", version = as.character(utils::packageVersion("inferencer")))
  function(request) {
    id <- if (is.list(request)) request[["id", exact = TRUE]] else NULL
    fail <- function(code, message) {
      list(jsonrpc = "2.0", id = id, error = list(code = code, message = message))
    }
    if (!is.list(request) || !identical(request$jsonrpc, "2.0") ||
        !is.character(request$method) || length(request$method) != 1L ||
        (!is.null(id) && (!is.atomic(id) || length(id) != 1L ||
                         !(is.character(id) || is.numeric(id))))) {
      return(fail(-32600L, "Invalid Request"))
    }
    method <- request$method
    params <- request$params
    # Notifications never receive a reply.
    if (!"id" %in% names(request)) {
      if (identical(method, "notifications/initialized") && initialized) ready <<- TRUE
      return(NULL)
    }
    success <- function(result) list(jsonrpc = "2.0", id = id, result = result)
    if (!is.null(params) && !is.list(params)) return(fail(-32602L, "Invalid params"))
    if (identical(method, "initialize")) {
      version <- params$protocolVersion
      if (!is.character(version) || length(version) != 1L) return(fail(-32602L, "Invalid protocolVersion"))
      initialized <<- TRUE
      ready <<- FALSE
      return(success(list(protocolVersion = if (version %in% versions) version else versions[[1L]],
                          capabilities = list(tools = list(listChanged = FALSE)),
                          serverInfo = info,
                          instructions = "Discover models before inference. Hosted calls may consume quota or incur charges. Credentials are configured in the server environment.")))
    }
    if (identical(method, "ping")) return(success(structure(list(), names = character())))
    if (!method %in% c("tools/list", "tools/call")) return(fail(-32601L, "Method not found"))
    if (!ready) return(fail(-32002L, "Server is not initialized"))
    if (identical(method, "tools/list")) {
      return(success(list(tools = unname(lapply(registry, function(entry) entry$tool)))))
    }
    name <- params$name
    if (!is.character(name) || length(name) != 1L || !name %in% names(registry)) {
      return(fail(-32602L, "Unknown tool"))
    }
    entry <- registry[[name]]
    result <- tryCatch({
      args <- mcp_validate_arguments(params$arguments, entry$tool$inputSchema)
      # Never allow an R function's printed diagnostics onto protocol stdout.
      invisible(utils::capture.output(value <- entry$invoke(args)))
      mcp_result(value)
    }, error = function(e) mcp_result(conditionMessage(e), error = TRUE))
    success(result)
  }
}

mcp_serve <- function(input, output, registry = mcp_tools()) {
  handle <- mcp_handler(registry)
  repeat {
    line <- readLines(input, n = 1L, warn = FALSE, encoding = "UTF-8")
    if (!length(line)) break
    if (!nzchar(trimws(line))) next
    response <- tryCatch({
      request <- tryCatch(jsonlite::fromJSON(line, simplifyVector = FALSE),
                          error = function(e) e)
      if (inherits(request, "error")) {
        list(jsonrpc = "2.0", id = NULL, error = list(code = -32700L, message = "Parse error"))
      } else {
        handle(request)
      }
    }, error = function(e) {
      list(jsonrpc = "2.0", id = NULL, error = list(code = -32603L, message = "Internal error"))
    })
    if (!is.null(response)) {
      writeLines(enc2utf8(mcp_json(response)), output, useBytes = TRUE)
      flush(output)
    }
  }
  invisible(NULL)
}
