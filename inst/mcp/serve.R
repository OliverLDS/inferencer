#!/usr/bin/env Rscript
# Run from an installed inferencer package directory.
suppressPackageStartupMessages(library(inferencer))
directory <- system.file("mcp", package = "inferencer", mustWork = TRUE)
source(file.path(directory, "tools.R"), local = TRUE)
source(file.path(directory, "server.R"), local = TRUE)
input <- file("stdin", open = "r")
tryCatch(mcp_serve(input, stdout()), finally = close(input))
