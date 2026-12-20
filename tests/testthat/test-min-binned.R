testthat::local_edition(3)

# plans/0047-min-binned-points.md (GitHub #77), tests 1 to 4 as revised by F1 to F9: the evidence for `min_binned_points`.
# Every check has three outcomes (PASS, FAIL, INDETERMINATE); each is seen red below on a fixture built to turn it red.

mb_min <- 200L
mb_bin_s <- 600
mb_summary <- function(ok = c(930, 4000, 4061), too_few = 0L, no_good = 2L, err = 0L, other = 0L) {
  st <- c(rep("ok", length(ok)), rep("too_few_points", too_few), rep("no_good_rows", no_good), rep("search_error", err), rep("mystery", other))
  n <- c(ok, rep(NA_integer_, too_few), rep(NA_integer_, no_good), rep(NA_integer_, err), rep(NA_integer_, other))
  data.frame(tic_id = seq_along(st), search_status = st, n_binned = as.integer(n), stringsAsFactors = FALSE)
}
mb_row <- function(summary, cadence_s = 200, ...) {
  min_binned_evidence(summary, run = "fixture", stage = "fx", min_points = mb_min, bin_seconds = mb_bin_s, cadence_s = cadence_s, ...)
}

test_that("1a. no star excluded: the unchanged range runs from 1 to the fewest searched count, and the counts add up", {
  r <- mb_row(mb_summary())
  expect_identical(names(r), MIN_BINNED_COLUMNS)
  expect_identical(nrow(r), 1L)
  expect_identical(r$range_status, "ok")
  expect_identical(c(r$range_lo, r$range_hi, r$fewest), c(1, 930, 930))
  expect_identical(c(r$n_stars, r$n_reached, r$n_ok, r$n_stopped_before, r$n_search_error, r$n_excluded), c(5L, 3L, 3L, 2L, 0L, 0L))
  expect_identical(r$median, 4000)
  expect_gte(r$p01, r$fewest)
})

test_that("1b. one excluded star is counted and the lower end of the range is INDETERMINATE (its count is NA), the upper end is the fewest searched", {
  r <- mb_row(mb_summary(too_few = 1L))
  expect_identical(r$n_excluded, 1L)
  expect_identical(r$n_reached, 4L)
  expect_identical(r$range_status, "lower_end_indeterminate")
  expect_true(is.na(r$range_lo))
  expect_identical(r$range_hi, 930)
})

test_that("1c. every star stopped before the check, or a search_error, or a star below the minimum that was searched, is INDETERMINATE and never a pass", {
  none <- mb_row(mb_summary(ok = integer(), no_good = 4L))
  expect_identical(none$range_status, "INDETERMINATE")
  expect_identical(none$n_reached, 0L)
  expect_true(all(is.na(c(none$range_lo, none$range_hi, none$fewest))))
  err <- mb_row(mb_summary(err = 1L))
  expect_identical(err$range_status, "INDETERMINATE")
  expect_identical(c(err$n_search_error, err$n_reached, err$n_stopped_before), c(1L, 3L, 2L)) # an error is neither reached nor stopped
  unk <- mb_row(mb_summary(other = 1L)) # a status this code does not know is could-not-decide too
  expect_identical(unk$range_status, "INDETERMINATE")
  expect_identical(unk$n_search_error, 1L)
  low <- mb_row(mb_summary(ok = c(150, 4000))) # searched with fewer points than the configured minimum: the run used another value
  expect_identical(low$range_status, "INDETERMINATE")
})

test_that("1d. a missing column or a bad argument is an error, not a result", {
  expect_error(mb_row(mb_summary()[, c("tic_id", "search_status")]), "n_binned")
  expect_error(mb_row(mb_summary()[, c("tic_id", "n_binned")]), "search_status")
  expect_error(min_binned_evidence(mb_summary(), run = "x", stage = "y", min_points = -1, bin_seconds = 600, cadence_s = 200), "min_points")
  expect_error(min_binned_evidence(list(), run = "x", stage = "y", min_points = 200L, bin_seconds = 600, cadence_s = 200), "data frame")
})

test_that("1e. the time meaning is min_points times the longer of the bin and the cadence (F1): 200 s and 600 s give the same, 1800 s gives three times", {
  d <- function(cad) mb_row(mb_summary(), cadence_s = cad)$time_days
  expect_equal(d(200), 200 * 600 / 86400)
  expect_equal(d(600), d(200))
  expect_equal(d(1800), 200 * 1800 / 86400)
  expect_equal(round(d(1800), 2), 4.17)
  expect_true(is.na(d(NA_real_)))
})

test_that("1f. the input's checksum and its stage are recorded in the row", {
  r <- mb_row(mb_summary(), source_file = "data/x.parquet", input_sha256 = strrep("a", 64))
  expect_identical(c(r$stage, r$source_file, r$input_sha256), c("fx", "data/x.parquet", strrep("a", 64)))
})

test_that("2. the fresh sectors: a fetch with no cadence left is stopped before, a short light curve is excluded, anything else reached (F3)", {
  fetch <- data.frame(sector = 6L, tic_id = 1:6, status = c("ok", "ok", "ok", "ok", "http_404", "ok"),
                      n_binned = c(761L, 381L, 150L, NA, NA, 900L), exptime_s = c(1800, 1800, 1800, NA, NA, 1800), stringsAsFactors = FALSE)
  s <- min_binned_fresh_summary(fetch, mb_min)
  expect_identical(s$search_status, c("ok", "ok", "too_few_points", "no_good_rows", "no_data", "ok"))
  expect_identical(s$n_binned[c(1, 2, 6)], c(761L, 381L, 900L))
  expect_identical(min_binned_fresh_cadence(fetch), 1800)
  expect_true(is.na(min_binned_fresh_cadence(fetch[0, ])))
  expect_error(min_binned_fresh_summary(fetch[, c("sector", "status")], mb_min), "n_binned")
})

# ---- M2: the control star's sector 6 ------------------------------------------------------------------------------------------------------
# Two orbits of 1800 s cadences, each shorter than the segment minimum at the reference cadence, with a gap between them.
mb_cadences <- function(n_orbit = c(600, 600), cadence_s = 1800) {
  step <- cadence_s / 86400
  t <- numeric()
  start <- 0
  for (n in n_orbit) {
    t <- c(t, start + (seq_len(n) - 1) * step)
    start <- max(t) + 1
  }
  set.seed(1)
  data.frame(time = t, flux = 1 + stats::rnorm(length(t), 0, 1e-4), flux_err = 1e-4)
}
mb_cfg <- function(min_binned = 200L, seg_min = 720L) {
  list(bin_minutes = 10, seg_gap_days = 0.5, seg_min_points = seg_min, seg_edge_trim_days = 0.05, min_binned_points = min_binned)
}
mb_control <- function(cad, cfg, scaled, stored_status, stored_n) {
  min_binned_control_row(cad, cfg, data.frame(search_status = stored_status, n_binned = stored_n, stringsAsFactors = FALSE), scaled = scaled,
                         exptime_s = 1800, ref_exptime_s = 200, run = "ctl", stage = "ctl", source_file = "f", input_sha256 = strrep("b", 64))
}

test_that("3a. M2: with the segment minimum unscaled every segment is dropped, no point is left, and the code says the segment rule did it", {
  r <- mb_control(mb_cadences(), mb_cfg(), FALSE, "too_few_points", NA_integer_)
  expect_identical(names(r), MIN_BINNED_COLUMNS)
  expect_identical(c(r$measured_cadences, r$measured_binned), c(0L, 0L))
  expect_identical(r$cause, "segment_rule")
  expect_identical(c(r$n_excluded, r$n_reached), c(1L, 1L))
})

test_that("3b. M2: with the segment minimum scaled to the cadence the star is searched, and the recomputed count equals the stored one", {
  cad <- mb_cadences()
  n <- nrow(min_binned_prepare(cad, scale_search_cfg(mb_cfg(), 1800, 200)))
  expect_gt(n, 200L)
  r <- mb_control(cad, mb_cfg(), TRUE, "ok", as.integer(n))
  expect_identical(r$cause, "none")
  expect_identical(r$measured_binned, as.integer(n))
  expect_identical(r$range_status, "ok")
})

test_that("3c. M2: points left but fewer than the minimum is the minimum's doing; a stored status or count that the recompute does not reproduce is INDETERMINATE", {
  short <- mb_cadences(n_orbit = c(900, 900))
  r <- mb_control(short, mb_cfg(min_binned = 5000L, seg_min = 100L), FALSE, "too_few_points", NA_integer_)
  expect_gt(r$measured_binned, 0L)
  expect_identical(r$cause, "minimum")
  bad <- mb_control(mb_cadences(), mb_cfg(), FALSE, "ok", 999L) # the store says searched; the recompute says none left
  expect_identical(bad$cause, "INDETERMINATE")
  expect_identical(bad$range_status, "INDETERMINATE")
  n <- nrow(min_binned_prepare(mb_cadences(), scale_search_cfg(mb_cfg(), 1800, 200)))
  off <- mb_control(mb_cadences(), mb_cfg(), TRUE, "ok", as.integer(n) + 1L) # a count that differs by one
  expect_identical(off$cause, "INDETERMINATE")
})

test_that("3d. M2 without its inputs is INDETERMINATE and says why", {
  r <- min_binned_control_row(NULL, mb_cfg(), NULL, scaled = FALSE, exptime_s = 1800, ref_exptime_s = 200, run = "ctl", stage = "ctl", source_file = NA_character_, input_sha256 = NA_character_)
  expect_identical(r$cause, "INDETERMINATE")
  expect_identical(r$range_status, "INDETERMINATE")
  expect_match(r$note, "not checked|absent|no cadences")
  expect_identical(names(r), MIN_BINNED_COLUMNS)
  nc <- min_binned_not_checked_row("Sector 110", "s110", "no local output")
  expect_identical(names(nc), MIN_BINNED_COLUMNS)
  expect_identical(nc$range_status, "not_checked")
  expect_match(nc$note, "no local output")
})

# ---- the committed table -------------------------------------------------------------------------------------------------------------------
mb_table <- function() utils::read.csv(file.path(project_root, MIN_BINNED_TABLE_FOR_TESTS), stringsAsFactors = FALSE, na.strings = "NA")
MIN_BINNED_TABLE_FOR_TESTS <- "plans/min_binned_evidence.csv"

test_that("4a. the committed table has the columns, one row per run, a checksum for every row read from a file, and the configured value (storeless)", {
  d <- mb_table()
  expect_identical(names(d), MIN_BINNED_COLUMNS)
  expect_identical(anyDuplicated(d$run), 0L)
  expect_true(all(nzchar(d$stage)))
  expect_true(all(d$min_points == CONFIG$min_binned_points))
  expect_true(all(d$bin_seconds == CONFIG$bin_minutes * 60))
  from_file <- d$range_status != "not_checked"
  expect_true(all(grepl("^[0-9a-f]{64}$", d$input_sha256[from_file])))
  expect_true(all(d$range_status %in% c("ok", "lower_end_indeterminate", "INDETERMINATE", "not_checked")))
  # the time meaning of every row follows its cadence (F1)
  has <- !is.na(d$cadence_s)
  expect_equal(d$time_days[has], d$min_points[has] * pmax(d$bin_seconds[has], d$cadence_s[has]) / 86400)
  # the runs of the plan: the two sector-98 runs, the two fresh sectors, the control star both ways, Sector 110
  expect_gte(sum(d$stage == "1c"), 1L)
  expect_gte(sum(d$stage == "ccd_search"), 1L)
  expect_gte(sum(d$stage == "confirm_fresh"), 2L)
  expect_gte(sum(d$stage == "other_years"), 2L)
  expect_true(any(d$range_status == "not_checked"))
  # a row's range is the claim its counts make
  ok <- d[d$range_status == "ok", ]
  expect_true(all(ok$n_excluded == 0L & ok$range_lo == 1 & ok$range_hi == ok$fewest))
})

test_that("4b. the committed table agrees with min_binned_evidence() run on the local inputs (skipped, with the reason, where the gitignored inputs are absent)", {
  skip_if_not_installed("nanoparquet")
  dir <- Sys.getenv("MIN_BINNED_DATA_DIR", file.path(project_root, "data"))
  stars <- file.path(dir, "hf_stage", "stars.parquet")
  ccd <- file.path(dir, "ccd_search", "search_results.parquet")
  skip_if_not(file.exists(stars) && file.exists(ccd), "the gitignored data/ inputs (data/hf_stage/stars.parquet, data/ccd_search/search_results.parquet) are not in this checkout")
  d <- mb_table()
  for (x in list(list(f = stars, stage = "1c"), list(f = ccd, stage = "ccd_search"))) {
    s <- min_binned_read_summary(x$f)
    got <- min_binned_evidence(s, run = "r", stage = x$stage, min_points = CONFIG$min_binned_points, bin_seconds = CONFIG$bin_minutes * 60, cadence_s = CONFIG$confirm_ref_exptime_s)
    want <- d[d$stage == x$stage, ]
    expect_identical(nrow(want), 1L)
    for (col in c("n_stars", "n_reached", "n_ok", "n_stopped_before", "n_search_error", "n_excluded", "fewest", "median", "range_lo", "range_hi", "range_status")) {
      expect_equal(got[[col]], want[[col]], info = paste(x$stage, col))
    }
    expect_identical(unname(file_sha256(x$f)), want$input_sha256)
  }
})

test_that("4c. the table is frozen evidence: it is in FROZEN_EVIDENCE and no code writes or names it (models_frozen_problems stays PASS)", {
  expect_true(MIN_BINNED_TABLE_FOR_TESTS %in% FROZEN_EVIDENCE)
  expect_true(MIN_BINNED_TABLE_FOR_TESTS %in% unlist(prep_cfg()$tables))
  expect_identical(models_frozen_problems(unlist(prep_cfg()$tables, use.names = FALSE), FROZEN_EVIDENCE, project_root, prep_cfg()$scan), character(0))
  # red: a code file that names the table is a problem
  root <- prep_fix_root()
  prep_fix_edit(root, "scripts/record_run.R", function(l) c(l, "x <- \"plans/min_binned_evidence.csv\""))
  bad <- models_frozen_problems(unlist(prep_cfg()$tables, use.names = FALSE), FROZEN_EVIDENCE, root, prep_cfg()$scan)
  expect_match(bad, "record_run.R.*min_binned_evidence", all = FALSE)
  # red: a table that is not in the list
  expect_match(models_frozen_problems(unlist(prep_cfg()$tables, use.names = FALSE), setdiff(FROZEN_EVIDENCE, MIN_BINNED_TABLE_FOR_TESTS), project_root, prep_cfg()$scan),
               "min_binned_evidence.csv is not in FROZEN_EVIDENCE", all = FALSE)
})

# ---- the script ----------------------------------------------------------------------------------------------------------------------------
test_that("5. scripts/record_min_binned.R exits 2 on a missing input or a wrong number of arguments, and names the output path only as an argument", {
  skip_if(!nzchar(Sys.which("Rscript")), "Rscript is not on the path")
  script <- file.path(project_root, "scripts", "record_min_binned.R")
  expect_true(file.exists(script))
  run <- function(args) suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c("--vanilla", shQuote(script), args), stdout = FALSE, stderr = FALSE))
  expect_identical(run(character()), 2L)
  tmp <- withr::local_tempdir()
  gone <- file.path(tmp, "not_there")
  expect_identical(run(c(file.path(tmp, "out.csv"), gone, gone, gone, gone, gone, gone)), 2L)
  expect_false(file.exists(file.path(tmp, "out.csv"))) # nothing is written on a refusal
  txt <- paste(readLines(script, warn = FALSE), collapse = "\n")
  expect_false(grepl("min_binned_evidence.csv", txt, fixed = TRUE)) # F4: the output path is an argument
})
