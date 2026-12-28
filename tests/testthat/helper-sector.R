# Shared fixtures of the tests of plan 0049, step 1 (GitHub #85): the sector job list, layout, guard, log parser and verdicts.
# A test helper, not package code. Every number a test plants (limits, bytes, seconds) is made up for the test; the plan's own
# figures are read back from the plan text (s1_plan_flat()) so they are not typed a second time.

s1_plan_path <- function() file.path(project_root, "plans", "0049-sector-scale.md")

# The plan as one line of text with every run of white space collapsed to one space, so a sentence that the plan wraps over
# two lines is found by one pattern.
s1_plan_flat <- function() {
  paste(gsub("[[:space:]]+", " ", readLines(s1_plan_path(), warn = FALSE, encoding = "UTF-8")), collapse = " ")
}

# The capture groups of the first match of `pattern` in the plan (perl regex), as a character vector; an error when it is
# absent, so a plan edit that moves a figure fails the test rather than skipping it.
s1_plan_grab <- function(pattern) {
  txt <- s1_plan_flat()
  m <- regmatches(txt, regexec(pattern, txt, perl = TRUE))[[1L]]
  if (length(m) < 2L) {
    stop("the plan has no text matching: ", pattern)
  }
  m[-1L]
}

s1_num <- function(x) as.numeric(gsub(",", "", x))

s1_selection <- function() utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv), stringsAsFactors = FALSE)

s1_jobs <- function(selection = s1_selection(), size = CONFIG_CCD_FULL$shard_size, max_jobs = CONFIG_SECTOR$sector_matrix_max_jobs) {
  sector_job_list(selection, size, max_jobs, CONFIG_SECTOR$sector_stage_keys)
}

# every CONFIG* list of the global environment, as the pilot's scripts collect them
s1_all_configs <- function() {
  nm <- grep("^CONFIG", ls(globalenv()), value = TRUE)
  Filter(is.list, mget(nm, envir = globalenv()))
}

# a config with a dataset set (a made-up name, so these tests never depend on the live dataset name)
s1_cfg_with_repo <- function(repo = "someone/new-sector-dataset") utils::modifyList(CONFIG_SECTOR, list(sector_hf_repo = repo))

# a fake Hub: status of the dataset and of the prefix
s1_hub <- function(repo = 200L, prefix = 404L) {
  function(path) if (grepl("/tree/main/", path, fixed = TRUE)) prefix else repo
}

# ---- job tables as the log parser returns them (one row per job attempt) ---------------------------------------------------
# Columns are those of pilot_shards_table() (compute fields, then upload_ and readback_ fields) plus job, label and the
# job-record seconds. All values are made up and describe a healthy, small run unless a test changes them.
s1_job_table <- function(n = 4L, label = "a1") {
  m <- max(n, 1L)
  d <- data.frame(
    job = seq_len(m), label = label, shard = seq_len(m),
    n_stars = 250L, n_ok = 250L, n_usable = 200L, rows_kept = 1e6, bytes = 2e7,
    fetch_seconds = 400, write_seconds = 10, download_seconds = 300, manifest_seconds = 390,
    search_seconds = 600, n_search_ok = 200L, n_search_error = 0L, n_download_failed = 0L, n_failed_429 = 0L,
    setup_seconds = 90, setup_rss_bytes = 3e8, peak_rss_bytes = 9e8,
    started_utc = "2026-12-30T10:00:00Z", finished_utc = "2026-12-30T10:20:00Z",
    upload_status = "uploaded", upload_attempts = 1L, upload_seconds = 30, verify_seconds = 1, n_files = 4L, n_429_hf = 0L,
    upload_peak_rss_bytes = 5e8, upload_finished_utc = "2026-12-30T10:21:00Z",
    readback_state = "PASS", readback_seconds = 5, readback_peak_rss_bytes = 4e8, readback_finished_utc = "2026-12-30T10:22:00Z",
    n_failed_4xx = 0L, n_failed_5xx = 0L, n_failed_other = 0L,
    queue_seconds = 3, restore_seconds = 40, build_seconds = 20,
    stringsAsFactors = FALSE
  )
  if (n < 1L) d[0L, , drop = FALSE] else d
}

# a job record as the Actions API shapes it: created, started, then steps back to back
s1_iso <- function(t0, plus) format(as.POSIXct(t0, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC") + plus, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
s1_fake_job <- function(name, created = "2026-12-30T09:00:00Z", queue = 3, restore = 40, build = 20) {
  started <- s1_iso(created, queue)
  durs <- c("Set up job" = 1, "Restore the Nix store cache" = restore, "Build the Nix shell" = build, "Fetch, reduce, write and search the shard" = 900)
  steps <- list()
  t <- started
  for (nm in names(durs)) {
    end <- s1_iso(t, durs[[nm]])
    steps[[length(steps) + 1L]] <- list(name = nm, status = "completed", conclusion = "success", started_at = t, completed_at = end)
    t <- end
  }
  list(name = name, created_at = created, started_at = started, completed_at = t, steps = steps)
}
s1_jobs_json <- function(jobs) as.character(jsonlite::toJSON(list(total_count = length(jobs), jobs = jobs), auto_unbox = TRUE))

# ---- plan 0054: the readings table of the shared format (plans/sector_<stage key>_readings.csv) ----------------------------------------
# One row per round of a reading (`index` and `size_test`, five rounds each) and one row per structure check. All values are made up. The ten
# rounds are of ten different units (the size test's start after the five of reading 1), as the plan has it.
rd_rows <- function(reading = "index", seconds = rep(0.4, 5L), state = rep("read", 5L), n_points = rep(100, 5L), n_expected = rep(100, 5L),
                    stage = "one_camera") {
  data.frame(stage = stage, reading = reading, round = seq_along(seconds), tic_id = as.character(1000L + seq_along(seconds)),
             unit = (if (identical(reading, "size_test")) 5L else 0L) + 1L + seq_along(seconds), seconds = seconds, state = state, n_points = n_points, n_expected = n_expected,
             index_label = "idx-1", value = NA_character_, read_utc = "2026-12-30T10:00:00Z", stringsAsFactors = FALSE)
}
rd_struct <- function(values = c(inside_prefix = "PASS", unique_paths = "PASS", one_accepted_copy = "PASS", folder_entries = "PASS"), stage = "one_camera") {
  data.frame(stage = stage, reading = "structure", round = NA_integer_, tic_id = NA_character_, unit = NA_integer_, seconds = NA_real_,
             state = names(values), n_points = NA_real_, n_expected = NA_real_, index_label = NA_character_, value = unname(values),
             read_utc = NA_character_, stringsAsFactors = FALSE)
}
rd_table <- function(...) rbind(rd_rows("index"), rd_rows("size_test"), rd_struct(), ...)
