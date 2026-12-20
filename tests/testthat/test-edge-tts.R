test_that("voice discovery parses fixed-width columns including empty fields", {
  header <- sprintf("%-20s  %-8s  %-20s  %-20s",
                    "Name", "Gender", "ContentCategories", "VoicePersonalities")
  separator <- paste(strrep("-", c(20, 8, 20, 20)), collapse = "  ")
  lines <- c(header, separator,
    sprintf("%-20s  %-8s  %-20s  %-20s", "en-US-TestNeural", "Female", "", "Friendly, Calm"),
    sprintf("%-20s  %-8s  %-20s  %-20s", "en-GB-TestNeural", "Male", "General", ""))
  testthat::local_mocked_bindings(.edge_tts_call = function(executable, args, timeout) lines)
  result <- list_edge_tts_voices()
  expect_s3_class(result, "data.table")
  expect_equal(result$name, c("en-US-TestNeural", "en-GB-TestNeural"))
  expect_equal(result$content_categories, c("", "General"))
  expect_equal(result$voice_personalities, c("Friendly, Calm", ""))
  expect_error(.parse_edge_tts_voices("error"), "unrecognized")
})

test_that("Edge TTS safely passes text and signed controls and preserves outputs on failure", {
  path <- tempfile("speech with spaces ", fileext = ".mp3")
  on.exit(unlink(path), add = TRUE)
  captured <- NULL
  text <- "A quote: \"hello\"; $(example)\nSecond line."
  testthat::local_mocked_bindings(
    .edge_tts_call = function(executable, args, timeout) {
      captured <<- args
      expect_equal(readLines(args[match("--file", args) + 1L], encoding = "UTF-8"),
                   strsplit(text, "\n", fixed = TRUE)[[1L]])
      writeBin(as.raw(c(73, 68, 51, 1)), args[match("--write-media", args) + 1L])
      character()
    }
  )
  expect_equal(generate_audio_edge_tts(text, path, rate = "-10%", pitch = "-2Hz"), path)
  expect_true("--rate=-10%" %in% captured)
  expect_true("--pitch=-2Hz" %in% captured)
  expect_equal(file.info(path)$size, 4)
  expect_error(generate_audio_edge_tts(text, path), "already exists")
  expect_error(generate_audio_edge_tts(text, tempfile(fileext = ".wav")), "mp3 extension")
  expect_error(generate_audio_edge_tts(text, path, rate = "bad"), "rate")
  expect_error(generate_audio_edge_tts(NA_character_, path), "text")

  testthat::local_mocked_bindings(
    .edge_tts_call = function(executable, args, timeout) {
      writeBin(as.raw(1), args[match("--write-media", args) + 1L])
      stop("request failed")
    }
  )
  expect_error(generate_audio_edge_tts(text, path, overwrite = TRUE), "request failed")
  expect_equal(file.info(path)$size, 4)
})
