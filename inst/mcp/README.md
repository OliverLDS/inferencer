# Inferencer MCP server

An optional local stdio Model Context Protocol server for an installed
inferencer package. It implements the 2025-11-25 handshake and negotiates
earlier handshake versions (2025-06-18, 2025-03-26, and 2024-11-05).
The server uses R and the package's existing dependencies, and supports
tool discovery and execution. See the
[MCP specification](https://modelcontextprotocol.io/specification/2025-11-25).

## Launch

Find the installed script and the R executable:

```r
system.file("mcp", "serve.R", package = "inferencer", mustWork = TRUE)
Sys.which("Rscript")
```

Use these paths in your MCP client configuration. For clients using the
`mcpServers` JSON format:

```json
{
  "mcpServers": {
    "inferencer": {
      "command": "/absolute/path/to/Rscript",
      "args": ["--vanilla", "/absolute/path/to/inferencer/mcp/serve.R"]
    }
  }
}
```

The example uses `--vanilla` and therefore requires credentials to be supplied
in the inherited process environment or the client's secure environment
configuration. To use your normal R startup configuration, including
`~/.Renviron`, omit `--vanilla`. A GUI client does not necessarily inherit
variables from `~/.zprofile`. Consult the repository's `llms.txt` for the
provider-specific variable names.

The process reads newline-delimited JSON-RPC from stdin and writes replies
to stdout. The client normally manages the process lifetime. No HTTP
listener or model download is started.

## Tools

`tools/list` returns the installed server's allowlist with JSON Schema argument
definitions. Tool names match the R functions. The catalog includes hosted
model discovery, text generation, benchmark retrieval, text embeddings,
Cloudflare JSON inference, and provider fallback. Text results are returned
as MCP text content; tables, matrices and parsed provider responses are
serialized as JSON text. Execution errors return `isError: true`.

Not every R export is an MCP tool. For example, use the Edge TTS wrappers
from R rather than supplying output paths through MCP. Local embedding
and forecasting tools appear only when their model directories are configured.

The caller can select a model and supported inference parameters. API tokens,
account IDs, arbitrary endpoint URLs, filesystem paths, and executable
commands are controlled by the server operator. There is no generic R
evaluation tool. Provider calls may incur charges or send caller-supplied
content to the selected provider. Configure a trusted local client and
appropriate provider keys, account quotas and spending limits.

## Local model configuration

Use the [local model setup guide](https://github.com/OliverLDS/inferencer/blob/main/docs/local-model-setup.md)
to test the runtime from R first. Configure the server with absolute paths
to the same interpreter and checkpoint.

For OpenAI-compatible endpoints the server uses these optional environment
variables:

| Variable | Default |
|---|---|
| INFERENCER_MCP_MODELS_URL | http://127.0.0.1:8080/v1/models |
| INFERENCER_MCP_CHAT_URL | http://127.0.0.1:8080/v1/chat/completions |
| INFERENCER_MCP_API_KEY | Empty (unauthenticated) |

To expose the optional `embed_transformers_local` tool, configure the
following environment variables before starting the server. It uses
`with_transformers_local()` and requires the optional R package
`processx` and an existing Python model environment.

| Variable | Default |
|---|---|
| INFERENCER_MCP_MODEL_DIR | Unset; tool disabled |
| INFERENCER_MCP_PYTHON | python3 |
| INFERENCER_MCP_POOLING | mean |
| INFERENCER_MCP_MAX_LENGTH | 512 |
| INFERENCER_MCP_THREADS | 1 |

Supply the model's appropriate query prefix with the input text. For example,
Snowflake Arctic Embed XS uses CLS pooling and the prefix
`Represent this sentence for searching relevant passages: ` for queries.
Pass several texts per tool call to reuse one worker for that batch.
For multi-batch indexing, prefer the persistent R callback API.

## Local time series forecasting

Set `CHRONOS_MODEL_DIR` to an installed Chronos-3 checkpoint directory and
`CHRONOS_PYTHON` to its Python executable to expose
`forecast_chronos_local`. The tool accepts a single numeric history array,
prediction length, optional quantile levels and context length.
`INFERENCER_MCP_CHRONOS_THREADS` controls CPU threads (default one).
