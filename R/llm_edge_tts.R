.edge_tts_call <- function(executable, args, timeout) {
  .validate_non_empty_string(executable, "executable")
  command <- Sys.which(path.expand(executable))
  if (!nzchar(command)) {
    stop("edge-tts executable not found. Install edge-tts or set EDGE_TTS_BIN.", call. = FALSE)
  }
  timeout <- .validate_timeout(timeout)
  error_file <- tempfile()
  on.exit(unlink(error_file), add = TRUE)
  output <- suppressWarnings(system2(
    command, shQuote(args), stdout = TRUE, stderr = error_file,
    timeout = ceiling(timeout)
  ))
  status <- attr(output, "status")
  if (!is.null(status) && status != 0L) {
    detail <- if (status == 124L) "Request timed out." else .local_encoder_stderr(error_file)
    stop("edge-tts failed (exit ", status, "): ", detail, call. = FALSE)
  }
  output
}

#' List Edge Text-to-Speech Voices
#'
#' Runs the optional `edge-tts` command to discover Microsoft's available
#' online speech synthesis voices. Internet access is required.
#'
#' @param executable Path to the edge-tts command, or its name on PATH.
#' @param timeout Maximum seconds for the command.
#' @return A data.table with voice names, genders, content categories and
#'   voice personalities.
#' @export
list_edge_tts_voices <- function(
  executable = Sys.getenv("EDGE_TTS_BIN", unset = "edge-tts"), timeout = 60
) {
  lines <- .edge_tts_call(executable, "--list-voices", timeout)
  .parse_edge_tts_voices(lines)
}

.parse_edge_tts_voices <- function(lines) {
  separator <- which(grepl("^\\s*-+(\\s+-+){3}\\s*$", lines, perl = TRUE))
  if (!length(separator) || separator[[1L]] < 2L) {
    stop("edge-tts returned an unrecognized voice list.", call. = FALSE)
  }
  separator <- separator[[1L]]
  starts <- gregexpr("-+", lines[[separator]])[[1L]]
  ends <- starts + attr(starts, "match.length") - 1L
  headers <- trimws(substring(lines[[separator - 1L]], starts, ends))
  if (!identical(headers, c("Name", "Gender", "ContentCategories", "VoicePersonalities"))) {
    stop("edge-tts returned an unrecognized voice list header.", call. = FALSE)
  }
  rows <- lines[seq_along(lines) > separator & nzchar(trimws(lines))]
  columns <- lapply(seq_along(starts), function(i) trimws(substr(rows, starts[[i]], ends[[i]])))
  data.table::data.table(name = columns[[1L]], gender = columns[[2L]],
                         content_categories = columns[[3L]], voice_personalities = columns[[4L]])
}

#' Generate MP3 Audio with Edge Text-to-Speech
#'
#' Synthesizes speech using the optional `edge-tts` command and Microsoft's
#' online service. Text is passed via a temporary UTF-8 file. The destination
#' is replaced only after successful synthesis.
#'
#' @param text Non-empty text to synthesize.
#' @param path Destination MP3 file path; the parent directory must exist.
#' @param voice Voice identifier from [list_edge_tts_voices()].
#' @param rate Signed integer percentage, such as `"+10%"` or `"-15%"`.
#' @param pitch Signed integer adjustment in Hz, such as `"+0Hz"`.
#' @param volume Signed integer percentage adjustment.
#' @param overwrite Whether to replace an existing destination file.
#' @inheritParams list_edge_tts_voices
#' @return Invisibly returns the expanded destination path.
#' @export
generate_audio_edge_tts <- function(
  text, path, voice = "en-US-EmmaMultilingualNeural",
  rate = "+0%", pitch = "+0Hz", volume = "+0%",
  overwrite = FALSE,
  executable = Sys.getenv("EDGE_TTS_BIN", unset = "edge-tts"), timeout = 120
) {
  .validate_non_empty_string(text, "text")
  .validate_non_empty_string(path, "path")
  .validate_non_empty_string(voice, "voice")
  for (name in c("rate", "pitch", "volume")) {
    value <- get(name)
    pattern <- if (name == "pitch") "^[+-][0-9]+Hz$" else "^[+-][0-9]+%$"
    if (!is.character(value) || length(value) != 1L || is.na(value) || !grepl(pattern, value)) {
      stop(name, " must be a signed integer with the appropriate unit.", call. = FALSE)
    }
  }
  if (!is.logical(overwrite) || length(overwrite) != 1L || is.na(overwrite)) {
    stop("overwrite must be TRUE or FALSE.", call. = FALSE)
  }
  path <- path.expand(path)
  if (tolower(tools::file_ext(path)) != "mp3") stop("path must have an .mp3 extension.", call. = FALSE)
  if (!dir.exists(dirname(path))) stop("Output directory does not exist.", call. = FALSE)
  if (dir.exists(path) || (!overwrite && file.exists(path))) {
    stop("Output path already exists.", call. = FALSE)
  }
  input_file <- tempfile(fileext = ".txt")
  audio_file <- tempfile(tmpdir = dirname(path), fileext = ".mp3")
  on.exit(unlink(c(input_file, audio_file)), add = TRUE)
  writeLines(enc2utf8(text), input_file, useBytes = TRUE)
  .edge_tts_call(executable, c(
    "--file", input_file, paste0("--voice=", voice),
    paste0("--rate=", rate), paste0("--pitch=", pitch), paste0("--volume=", volume),
    "--write-media", normalizePath(audio_file, mustWork = FALSE)
  ), timeout)
  if (!file.exists(audio_file) || file.info(audio_file)$size <= 0) {
    stop("edge-tts returned no audio.", call. = FALSE)
  }
  if (!overwrite && file.exists(path)) stop("Output path already exists.", call. = FALSE)
  if (!file.rename(audio_file, path)) stop("Could not move MP3 to the output path.", call. = FALSE)
  invisible(path)
}
