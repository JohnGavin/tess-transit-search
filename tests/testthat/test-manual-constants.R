testthat::local_edition(3)

# plans/0043-manual-constants.md (GitHub #51): every hand-entered constant has a source or a recorded waiver.
# (a) Each hand-entry marker in config.R or a tracked controls/*.csv is a waiver that names a GitHub issue.
# (b) The constants copied from a committed plan are read back from that plan.

# The marker is built from pieces so that this file holds none itself.
MARK <- paste0("#[[:space:]]*", "MANUAL")
WAIVER_WITH_ISSUE <- paste0(MARK, ", WAIVER \\([^)]*#[0-9]+")

# Files allowed to hold a marker without a GitHub issue, each with its reason.
MARKER_ALLOW <- c(
  "controls/article_claims.csv" = paste(
    "its issue number is the old local one of the frozen ISSUES.md; tracked under GitHub #51.",
    "Not edited: its hash is recorded in plans/forecast_history_sources.csv."
  )
)

marker_scope_files <- function(root) {
  out <- suppressWarnings(system2("git", c("-C", shQuote(root), "ls-files", "--", "config.R", shQuote("controls/*.csv")),
                                  stdout = TRUE, stderr = FALSE))
  status <- attr(out, "status")
  if (!is.null(status) && status != 0L) {
    cli::cli_abort(c("x" = "{.code git ls-files} failed (status {status}) in {.path {root}}",
                     "i" = "the scan needs a git checkout; this is INDETERMINATE, not a pass"))
  }
  as.character(out)
}

# "path:line" of every marker that is not a waiver naming an issue. An empty file set is an error, never a clean result.
unwaived_markers <- function(root, files, allow = names(MARKER_ALLOW)) {
  if (length(files) == 0L) {
    cli::cli_abort(c("x" = "No file to scan in {.path {root}}", "i" = "an empty file set is INDETERMINATE, not a pass"))
  }
  hits <- lapply(setdiff(files, allow), function(f) {
    lines <- readLines(file.path(root, f), warn = FALSE, encoding = "UTF-8")
    i <- which(grepl(MARK, lines) & !grepl(WAIVER_WITH_ISSUE, lines))
    if (length(i)) paste0(f, ":", i) else character()
  })
  as.character(unlist(hits))
}

test_that("every hand-entry marker in config.R and controls/*.csv is a waiver naming a GitHub issue", {
  files <- marker_scope_files(project_root)
  expect_true(all(c("config.R", names(MARKER_ALLOW)) %in% files))
  expect_identical(unwaived_markers(project_root, files), character(0))
  # the allow-list is not stale: each entry still holds a marker that would otherwise be reported
  for (f in names(MARKER_ALLOW)) {
    expect_gt(length(unwaived_markers(project_root, f, allow = character())), 0L)
  }
})

test_that("the marker scan is able to fail: unmarked fixtures are reported, an empty file set is an error", {
  tmp <- withr::local_tempdir()
  m <- paste0("# ", "MANUAL")
  writeLines(c(
    paste0("a <- 1 ", m, ": no source"),
    paste0("b <- 2 ", m, ", WAIVER (2026-12-16, #51): Source: x. Reason: y"),
    paste0(m, ", WAIVER (2026-12-16): no issue number, though #51 is mentioned later"),
    paste0(m, ": no source (see #9)")
  ), file.path(tmp, "config.R"))
  expect_identical(unwaived_markers(tmp, "config.R"), c("config.R:1", "config.R:3", "config.R:4"))
  expect_error(unwaived_markers(tmp, character()), "empty file set")
  # outside a git checkout the file set cannot be listed: an error, not an empty pass
  expect_error(marker_scope_files(tmp), "git ls-files")
})

# ---- constants copied from a committed plan ------------------------------------

plan_lines <- function(name, root = project_root) readLines(file.path(root, "plans", name), warn = FALSE, encoding = "UTF-8")

# The text of the one "- <label>." bullet of a plan, its wrapped lines joined.
plan_bullet <- function(lines, label) {
  start <- grep(paste0("^- ", label, "\\. "), lines)
  if (length(start) != 1L) {
    cli::cli_abort("Expected one bullet {label} in the plan, found {length(start)}.")
  }
  rest <- lines[-seq_len(start)]
  end <- which(!grepl("^  ", rest))
  n <- if (length(end)) end[1L] - 1L else length(rest)
  paste(c(lines[start], trimws(rest[seq_len(n)])), collapse = " ")
}

numbers_in <- function(x) as.numeric(regmatches(x, gregexpr("[0-9]+", x))[[1L]])

# Compared with identical(): all.equal() has a relative tolerance, under which two TIC ids that differ by 1 are equal.

# plan 0013, predictions P2 and P3 (leave) and P4 (stays)
plan_min_events <- function(lines) {
  tic <- function(label) {
    b <- plan_bullet(lines, label)
    numbers_in(regmatches(b, regexpr("TIC [0-9]+", b)))
  }
  list(single = c(tic("P2"), tic("P3")), stays = tic("P4"))
}

# plan 0015, prediction V7: the first bracketed list leaves, the second stays
plan_variable_flag <- function(lines) {
  b <- plan_bullet(lines, "V7")
  groups <- regmatches(b, gregexpr("\\([0-9]{6,}(, [0-9]{6,})*\\)", b))[[1L]]
  if (length(groups) != 2L) {
    cli::cli_abort("Expected two lists of stars in V7, found {length(groups)}.")
  }
  list(leave = numbers_in(groups[1L]), stay = numbers_in(groups[2L]))
}

# plan 0026, section "Signal B": the period in "nearest <P> d"
plan_signal_b_period <- function(lines) {
  from <- grep("^## Signal B ", lines)
  to <- grep("^## Limits", lines)
  if (length(from) != 1L || length(to) != 1L || to <= from) {
    cli::cli_abort("The Signal B section of the plan was not found.")
  }
  text <- paste(trimws(lines[from:to]), collapse = " ")
  found <- regmatches(text, gregexpr("nearest [0-9.]+ d", text))[[1L]]
  if (length(found) != 1L) {
    cli::cli_abort("Expected one 'nearest <period> d' in the Signal B section, found {length(found)}.")
  }
  as.numeric(gsub("[^0-9.]", "", found))
}

test_that("the constants copied from a committed plan equal what the plan says", {
  me <- plan_min_events(plan_lines("0013-min-events.md"))
  expect_identical(CONFIG$min_events_single, me$single)
  expect_identical(CONFIG$min_events_stays, me$stays)
  vf <- plan_variable_flag(plan_lines("0015-variable-flag.md"))
  expect_identical(CONFIG$variable_flag_leave, vf$leave)
  expect_identical(CONFIG$variable_flag_stay, vf$stay)
  expect_identical(CONFIG$signal_b_period_d, plan_signal_b_period(plan_lines("0026-s110-forecast.md")))
})

test_that("the plan read-back is able to fail: a changed value in a scratch copy is seen", {
  change <- function(lines, from, to) {
    out <- sub(from, to, lines, fixed = TRUE)
    expect_false(identical(out, lines))
    out
  }
  p13 <- plan_lines("0013-min-events.md")
  p15 <- plan_lines("0015-variable-flag.md")
  p26 <- plan_lines("0026-s110-forecast.md")
  single <- plan_min_events(change(p13, "- P2. TIC 139670098", "- P2. TIC 139670099"))$single
  expect_false(identical(CONFIG$min_events_single, single))
  stays <- plan_min_events(change(p13, "- P4. TIC 358108279", "- P4. TIC 358108270"))$stays
  expect_false(identical(CONFIG$min_events_stays, stays))
  leave <- plan_variable_flag(change(p15, "(180977390, 140899863,", "(180977391, 140899863,"))$leave
  expect_false(identical(CONFIG$variable_flag_leave, leave))
  stay <- plan_variable_flag(change(p15, "38707720, 139670098) are not flagged", "38707721, 139670098) are not flagged"))$stay
  expect_false(identical(CONFIG$variable_flag_stay, stay))
  # the period is not typed here: it is raised by one day in the copy of the plan's own "nearest" line
  i <- grep("nearest [0-9.]+ d", p26)[1L]
  typed <- regmatches(p26[i], regexpr("nearest [0-9.]+ d", p26[i]))
  p26[i] <- sub(typed, paste("nearest", CONFIG$signal_b_period_d + 1, "d"), p26[i], fixed = TRUE)
  expect_false(identical(CONFIG$signal_b_period_d, plan_signal_b_period(p26)))
  expect_error(plan_bullet(p13, "P99"), "found 0")
})
