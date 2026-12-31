# Historical submission: inferencer 0.2.0

These results apply to the 0.2.0 submission, not the development tree.
Replace them with fresh checks and submission notes before resubmitting.

## R CMD check results

0 errors | 0 warnings | 0 notes

The source tarball passes a complete local `R CMD check` on macOS. A local
`R CMD check --as-cran` run under R 4.2.3 reaches the package checks but hangs
in that R version's S3-registration subprocess, as it did for the previous
release. Current R-devel checks are therefore also run through win-builder and
R-hub.

Additional checks:

* R-hub R-devel passed on Linux, Windows, and macOS:
  https://github.com/OliverLDS/inferencer/actions/runs/30815021557
* The 0.2.0 source was accepted by win-builder R-devel; its result is delivered
  asynchronously to the maintainer email.

## Submission notes

This is an update to CRAN version 0.1.4.5.

This resubmission addresses CRAN's metadata request by single-quoting software
and company names in `DESCRIPTION` and adding links to the providers' official
documentation.

Version 0.2.0 adds direct OpenAI Responses API and model-discovery wrappers,
OpenRouter log-probability controls, buffered Groq SSE response assembly, and a
shared internal transport for OpenAI-compatible chat endpoints. Provider-
specific exported wrappers remain available.

inferencer provides lightweight wrappers for hosted foundation model inference
APIs. User-facing API calls require provider-specific API keys configured in
environment variables such as `OPENAI_API_KEY`, `GEMINI_API_KEY`,
`GROQ_API_KEY`, `OPENROUTER_API_KEY`, `CEREBRAS_API_KEY`, and `OLLAMA_API_KEY`.

Examples do not call live APIs. The normal test suite uses mocked HTTP
responses, and live-provider smoke tests require an explicit opt-in environment
variable, so CRAN checks do not depend on external services, API keys, quotas,
or network availability.

The package also ships optional command-line helper scripts under `inst/shell`.
They are not required for R package functionality. The zsh scripts depend on
external `zsh`, `curl`, and `jq` commands, while the local-model Node.js script
requires Node.js 18 or later when users run them.
