# Plan 0049, GitHub #85: the recorder of the sector gates (R/sector_record.R, scripts/record_sector_gate.R). Offline: every log, job
# record and Hub figure below is made up here, in the shape the Actions API and `gh` return them; nothing is fetched. The gate itself
# is decided by the verdict functions of R/sector_verdict.R; these tests check that the recorder feeds them the right tables and
# that each of its outcomes (PASS, FAIL, INDETERMINATE) can be reached.
testthat::local_edition(3)

rec_cfg <- function() c(CONFIG_PILOT, CONFIG_SECTOR)
rec_stage <- function() CONFIG_SECTOR$sector_stage_keys[1L]
rec_job_list <- function() s1_jobs()
rec_stage_jobs <- function() {
  jl <- rec_job_list()
  jl[jl$stage == rec_stage(), , drop = FALSE]
}
rec_baseline <- function() {
  sector_baseline(utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_branches)),
                  utils::read.csv(file.path(project_root, "plans", "actions_pilot_verdict.csv")))
}

rec_ctx <- function(out) {
  list(root = project_root, cfg = rec_cfg(), shard_size = CONFIG_CCD_FULL$shard_size, stages = CONFIG_SECTOR$sector_stage_keys,
       repo = CONFIG_SECTOR$sector_gh_repo, sector = CONFIG_PILOT$sector, tries = CONFIG_SECTOR$sector_gate_gh_tries,
       wait_s = CONFIG_SECTOR$sector_gate_gh_wait_s, out_dir = file.path(out, "plans"), run_log_csv = file.path(out, "plans", "run_log.csv"),
       data_dir = file.path(out, "data"), git_sha = "abc123def456")
}

# One shard job's raw log, as `gh api .../jobs/<id>/logs` returns it: a timestamp in front of every line, no job name.
rec_log_lines <- function(job, jl = rec_job_list(), f429 = 0L, upload = "uploaded", readback = "PASS", http = TRUE, fetch_scale = 0.5) {
  b <- rec_baseline()
  shard <- jl$shard[jl$job == job]
  t <- "2026-12-25T17:30:00.1234567Z "
  comp <- list(phase = "compute", shard = shard, n_stars = 250L, n_ok = 250L, n_usable = 200L, rows_kept = 1e6, bytes = 250 * 1e5,
               fetch_seconds = b$fetch_seconds * fetch_scale, write_seconds = 0, download_seconds = 10, manifest_seconds = 10,
               search_seconds = 600, n_search_ok = 200L, n_search_error = 0L, n_download_failed = f429, n_failed_429 = f429,
               setup_seconds = 90, setup_rss_bytes = 3e8, peak_rss_bytes = 9e8,
               started_utc = "2026-12-25T17:20:00Z", finished_utc = "2026-12-25T17:40:00Z")
  up <- list(phase = "upload", shard = shard, upload_status = upload, upload_attempts = 1L, upload_seconds = 30, verify_seconds = 1,
             n_files = 4L, n_429_hf = 0L, peak_rss_bytes = 5e8, finished_utc = "2026-12-25T17:41:00Z")
  rb <- list(phase = "readback", shard = shard, readback_state = readback, readback_seconds = 5, peak_rss_bytes = 4e8,
             finished_utc = "2026-12-25T17:42:00Z")
  c(paste0(t, "##[group]Run nix-shell default.nix --run 'sector shard step'"),
    paste0(t, "detector cam3-ccd2 shard ", shard, " of 110 : 250 stars"),
    paste0(t, pilot_json_line(comp)),
    if (http) paste0(t, sector_report_line(list(phase = "http", job = job, n_failed_429 = f429, n_failed_4xx = 0L, n_failed_5xx = 0L, n_failed_other = 0L))),
    paste0(t, pilot_json_line(up)), paste0(t, pilot_json_line(rb)), paste0(t, "##[endgroup]"))
}

rec_fake_job <- function(job, status = "completed", conclusion = "success", queue = 3, restore = 40, build = 20) {
  j <- s1_fake_job(paste("shard", job), queue = queue, restore = restore, build = build)
  j$id <- 5000L + job
  j$status <- status
  j$conclusion <- if (status == "completed") conclusion else NULL
  j
}
rec_pages <- function(jobs, per_page = 100L) {
  idx <- split(seq_along(jobs), ceiling(seq_along(jobs) / per_page))
  lapply(idx, function(i) s1_jobs_json(jobs[i]))
}

# A saved run folder: the job pages and one log per finished shard job. `edit(job)` returns the log lines of a job.
rec_make_dir <- function(dir, jobs = rec_stage_jobs()$job, log = function(j) rec_log_lines(j), status = function(j) "completed",
                         queue = function(j) 3) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  fake <- c(list(list(name = "preflight", id = 4999L, status = "completed", conclusion = "success", created_at = "2026-12-25T17:17:26Z",
                      started_at = "2026-12-25T17:17:29Z", steps = list())),
            lapply(jobs, function(j) rec_fake_job(j, status = status(j), queue = queue(j))))
  pages <- rec_pages(fake)
  for (k in seq_along(pages)) writeLines(pages[[k]], file.path(dir, sprintf("jobs_page%d.json", k)))
  for (j in jobs) if (status(j) == "completed") writeLines(log(j), file.path(dir, sprintf("shard-%d.log", j)))
  invisible(dir)
}

rec_read <- function(dir, label = "one-detector-1") sector_run_read(dir, label, rec_stage_jobs())

rec_gate <- function(tab, ...) {
  sector_gate_record(rec_stage(), tab, rec_job_list(), utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv)),
                     rec_baseline(), rec_cfg(),
                     sector_hosted_bytes(utils::read.csv(file.path(project_root, "plans", "ccd_full_run.csv")),
                                         utils::read.csv(file.path(project_root, "plans", "actions_pilot_shards.csv"))), ...)
}
rec_value <- function(g, part) g$table$value[g$table$part == part]

# ---- names and the pure pieces ---------------------------------------------------------------------------------------------------

test_that("the two tables of a stage are named for it, and a name that is not a stage key is refused", {
  p <- sector_record_paths("one_detector", "/x/plans", CONFIG_SECTOR$sector_stage_keys)
  expect_identical(unname(p), c("/x/plans/sector_one_detector_jobs.csv", "/x/plans/sector_one_detector_gate.csv"))
  expect_identical(names(p), c("jobs", "gate"))
  expect_error(sector_record_paths("stage_a", "/x", CONFIG_SECTOR$sector_stage_keys), "stage")
})

test_that("a raw job log gets the job name in front of every line, so the parser can attribute it", {
  x <- sector_prefix_job_log("shard 7", c("a", "b\r"))
  expect_identical(x, c("shard 7\tlog\ta", "shard 7\tlog\tb"))
  d <- sector_parse_log(sector_prefix_job_log("shard 3", rec_log_lines(3L)), label = "x", job_list = rec_job_list())
  expect_identical(d$job, 3L)
  expect_identical(d$upload_status, "uploaded")
  expect_identical(d$readback_state, "PASS")
})

test_that("the job pages are merged into one job list, and the states are read from it", {
  jobs <- lapply(c(1L, 2L, 3L), rec_fake_job)
  jobs[[3]] <- rec_fake_job(3L, status = "in_progress")
  one <- sector_merge_job_pages(c(s1_jobs_json(jobs[1:2]), s1_jobs_json(jobs[3])))
  st <- sector_job_states(one)
  expect_identical(st$job, 1:3)
  expect_identical(st$status, c("completed", "completed", "in_progress"))
  expect_identical(nrow(sector_job_records(one)), 3L)
  expect_error(sector_merge_job_pages(character()), "page")
  expect_error(sector_merge_job_pages("not json"), "job")
})

# ---- the gh call: a lost network waits and retries, a cap ends it ---------------------------------------------------------------------

test_that("a gh call that fails on the network waits and tries again; past the cap it says so and does not fail the gate", {
  waits <- numeric()
  slept <- function(s) waits <<- c(waits, s)
  n <- 0L
  flaky <- function(args) {
    n <<- n + 1L
    if (n < 3L) list(status = 1L, out = character(), err = "dial tcp: lookup api.github.com: no such host") else list(status = 0L, out = "ok", err = "")
  }
  r <- sector_gh_call("api x", flaky, tries = 3L, wait_s = 7, sleep_fn = slept)
  expect_true(r$ok)
  expect_identical(r$out, "ok")
  expect_identical(waits, c(7, 7))
  n <- 0L
  never <- function(args) {
    n <<- n + 1L
    list(status = 1L, out = character(), err = "connection reset by peer")
  }
  waits <- numeric()
  r2 <- sector_gh_call("api x", never, tries = 3L, wait_s = 7, sleep_fn = slept)
  expect_false(r2$ok)
  expect_identical(r2$reason_class, "network_cap")
  expect_identical(n, 3L)
})

test_that("a gh answer that is not a network loss is not retried, and an expired log is its own reason", {
  n <- 0L
  gone <- function(args) {
    n <<- n + 1L
    list(status = 1L, out = character(), err = "gh: Not Found (HTTP 404)")
  }
  r <- sector_gh_call("api x", gone, tries = 3L, wait_s = 1, sleep_fn = function(s) stop("must not wait"))
  expect_false(r$ok)
  expect_identical(n, 1L)
  expect_identical(r$reason_class, "gh_error")
  expired <- function(args) list(status = 1L, out = character(), err = "gh: Gone (HTTP 410)")
  expect_identical(sector_gh_call("api x", expired, tries = 3L, wait_s = 1, sleep_fn = function(s) NULL)$reason_class, "log_gone")
})

# ---- fetching a run into a folder ------------------------------------------------------------------------------------------------------

rec_fake_gh <- function(jobs, logs, calls = new.env()) {
  calls$n <- character()
  function(args) {
    a <- paste(args, collapse = " ")
    calls$n <- c(calls$n, a)
    if (grepl("/jobs?", a, fixed = TRUE)) {
      page <- as.integer(sub(".*page=([0-9]+).*", "\\1", a))
      pages <- rec_pages(jobs)
      return(list(status = 0L, out = if (page <= length(pages)) pages[[page]] else s1_jobs_json(list()), err = ""))
    }
    id <- as.integer(sub(".*jobs/([0-9]+)/logs.*", "\\1", a))
    list(status = 0L, out = logs(id - 5000L), err = "")
  }
}

test_that("a run is saved as its job pages and the logs of the finished shard jobs, 100 jobs a page, and a saved log is not fetched twice", {
  sj <- rec_stage_jobs()$job
  jobs <- c(list(list(name = "preflight", id = 4999L, status = "completed", conclusion = "success", created_at = "2026-12-25T17:17:26Z",
                      started_at = "2026-12-25T17:17:29Z", steps = list())),
            lapply(sj, function(j) rec_fake_job(j, status = if (j > 100L) "in_progress" else "completed")))
  calls <- new.env()
  gh <- rec_fake_gh(jobs, function(j) rec_log_lines(j), calls)
  dir <- file.path(withr::local_tempdir(), "run")
  r <- sector_fetch_run("123", "o/r", gh, tries = 2L, wait_s = 1, save_dir = dir, sleep_fn = function(s) NULL)
  expect_true(r$ok)
  expect_identical(length(list.files(dir, pattern = "^jobs_page")), 2L) # 111 jobs are two pages of at most 100
  expect_identical(length(list.files(dir, pattern = "^shard-.*[.]log$")), 100L) # the ten still running have no log yet
  n_before <- sum(grepl("logs", calls$n))
  r2 <- sector_fetch_run("123", "o/r", gh, tries = 2L, wait_s = 1, save_dir = dir, sleep_fn = function(s) NULL)
  expect_true(r2$ok)
  expect_identical(sum(grepl("logs", calls$n)), n_before) # resumed: nothing fetched again
  read <- rec_read(dir)
  expect_identical(read$outcome, "INDETERMINATE")
  expect_match(read$reason_class, "job_running")
})

test_that("a fetch that loses the network past its cap says network_cap and leaves what it saved", {
  down <- function(args) list(status = 1L, out = character(), err = "i/o timeout")
  dir <- file.path(withr::local_tempdir(), "run")
  r <- sector_fetch_run("123", "o/r", down, tries = 2L, wait_s = 1, save_dir = dir, sleep_fn = function(s) NULL)
  expect_false(r$ok)
  expect_identical(r$reason_class, "network_cap")
})

# ---- reading a saved run ---------------------------------------------------------------------------------------------------------------

test_that("a saved run of finished jobs is read into one row per job of the stage, with the job records joined", {
  dir <- withr::local_tempdir()
  rec_make_dir(dir)
  r <- rec_read(dir)
  expect_identical(r$outcome, "OK")
  expect_identical(nrow(r$tab), nrow(rec_stage_jobs()))
  expect_identical(r$tab$job, rec_stage_jobs()$job)
  expect_false(anyNA(r$tab$n_stars))
  expect_equal(unique(r$tab$queue_seconds), 3)
  expect_equal(unique(r$tab$restore_seconds), 40)
})

test_that("a job still running, a log that is missing and a log the parser rejects are each INDETERMINATE with their own reason class", {
  d1 <- withr::local_tempdir()
  rec_make_dir(d1, status = function(j) if (j == 4L) "in_progress" else "completed")
  r1 <- rec_read(d1)
  expect_identical(r1$outcome, "INDETERMINATE")
  expect_match(r1$reason_class, "job_running", fixed = TRUE)
  d2 <- withr::local_tempdir()
  rec_make_dir(d2)
  file.remove(file.path(d2, "shard-4.log"))
  r2 <- rec_read(d2)
  expect_match(r2$reason_class, "log_missing", fixed = TRUE)
  expect_identical(r2$missing, 4L)
  d3 <- withr::local_tempdir()
  rec_make_dir(d3, log = function(j) if (j == 5L) c("2026-12-25T17:30:00Z PILOT_TIMING {not json", "x") else rec_log_lines(j))
  r3 <- rec_read(d3)
  expect_match(r3$reason_class, "log_rejected", fixed = TRUE)
  expect_identical(r3$rejected, 5L)
  expect_true(is.na(r3$tab$n_stars[r3$tab$job == 5L])) # that job is unknown, never zero
  expect_false(is.na(r3$tab$n_stars[r3$tab$job == 6L])) # the other jobs are still read
})

test_that("a folder with no job page cannot be read", {
  r <- sector_run_read(withr::local_tempdir(), "x", rec_stage_jobs())
  expect_identical(r$outcome, "INDETERMINATE")
  expect_match(r$reason_class, "jobs_missing", fixed = TRUE)
})

# ---- the one-detector gate -----------------------------------------------------------------------------------------------------------

rec_tab <- function(...) {
  d <- withr::local_tempdir(.local_envir = parent.frame())
  rec_make_dir(d, ...)
  rec_read(d)$tab
}

test_that("a healthy dispatch is PASS, with every judged part PASS and the reported figures present", {
  g <- rec_gate(rec_tab())
  expect_identical(g$outcome, "PASS")
  expect_identical(sector_exit_code(g$outcome), 0L)
  judged <- g$table[g$table$kind == "judged", ]
  expect_true(all(judged$outcome == "PASS"))
  expect_true(all(c("item6_mast", "item4_commits", "item7_nix_start", "item8_job_seconds", "memory", "completeness", "search_errors",
                    "size", "logs", "gate") %in% judged$part))
  expect_true(all(c("failed_429_share", "fetch_ratio", "accepted_bytes", "bytes_per_star", "total_bytes", "budget_bytes") %in% g$table$part))
  expect_false(is.na(as.numeric(rec_value(g, "total_bytes"))))
})

test_that("a measured failure is FAIL: too many MAST 429s, a failed read back, an upload that did not happen, a job over the memory bound", {
  expect_identical(rec_gate(rec_tab(log = function(j) rec_log_lines(j, f429 = if (j <= 5L) 200L else 0L)))$outcome, "FAIL")
  expect_identical(rec_gate(rec_tab(log = function(j) rec_log_lines(j, readback = if (j == 9L) "FAIL" else "PASS")))$outcome, "FAIL")
  expect_identical(rec_gate(rec_tab(log = function(j) rec_log_lines(j, upload = if (j == 9L) "upload_failed" else "uploaded")))$outcome, "FAIL")
  g <- rec_gate(rec_tab(log = function(j) rec_log_lines(j, f429 = if (j <= 5L) 200L else 0L)))
  expect_identical(sector_exit_code(g$outcome), 1L)
  expect_identical(g$table$outcome[g$table$part == "item6_mast"], "FAIL")
})

test_that("a job that never reported makes the gate INDETERMINATE, and a measured FAIL outranks it", {
  nolog <- function(j) if (j == 9L) character() else rec_log_lines(j)
  g <- rec_gate(rec_tab(log = nolog))
  expect_identical(g$outcome, "INDETERMINATE")
  expect_identical(sector_exit_code(g$outcome), 3L)
  both <- rec_gate(rec_tab(log = function(j) if (j == 9L) character() else rec_log_lines(j, f429 = if (j <= 5L) 200L else 0L)))
  expect_identical(both$outcome, "FAIL")
})

test_that("a rejected or missing log keeps the gate from a PASS even when every other job is clean", {
  d <- withr::local_tempdir()
  rec_make_dir(d, log = function(j) if (j == 5L) "2026-12-25T17:30:00Z PILOT_TIMING {broken" else rec_log_lines(j))
  r <- rec_read(d)
  g <- rec_gate(r$tab)
  expect_identical(g$outcome, "INDETERMINATE")
  expect_match(g$table$reason_class[g$table$part == "logs"], "log_rejected", fixed = TRUE)
})

test_that("the size part reads the hosted bytes of the accepted copies, and an upload that was repeated leaves an orphan", {
  g <- rec_gate(rec_tab())
  jobs <- rec_stage_jobs()
  expect_equal(as.numeric(rec_value(g, "accepted_shards")), nrow(jobs))
  expect_equal(as.numeric(rec_value(g, "accepted_bytes")), nrow(jobs) * 250 * 1e5)
  expect_equal(as.numeric(rec_value(g, "orphan_bytes")), 0)
  expect_equal(as.numeric(rec_value(g, "repeat_share")), 0)
  # job 5 failed in the first dispatch and was accepted in a re-run under a new label
  a <- rec_tab(log = function(j) rec_log_lines(j, upload = if (j == 5L) "upload_failed" else "uploaded", readback = if (j == 5L) "INDETERMINATE" else "PASS"))
  b <- rec_tab(jobs = 5L)
  b$label <- "one-detector-1-r1"
  b$finished_utc <- "2026-12-26T10:00:00Z"
  b$readback_finished_utc <- "2026-12-26T10:00:00Z"
  g2 <- rec_gate(rbind(a, b))
  expect_equal(as.numeric(rec_value(g2, "orphan_bytes")), 250 * 1e5)
  expect_equal(as.numeric(rec_value(g2, "repeat_share")), 1 / nrow(jobs))
  expect_identical(g2$table$outcome[g2$table$part == "completeness"], "PASS") # accepted copies cure the first failure (plan 0049, gate A)
  expect_identical(g2$table$outcome[g2$table$part == "item4_commits"], "PASS")
})

test_that("a stage whose storage would pass the whole-account budget is read from the tables, and one that would not is FAIL", {
  tab <- rec_tab(log = function(j) rec_log_lines(j))
  tab$bytes <- tab$bytes * 100 # 100 times the bytes per star: the projection is far over the budget
  g <- rec_gate(tab)
  expect_identical(g$table$outcome[g$table$part == "size"], "FAIL")
  expect_identical(g$outcome, "FAIL")
})

test_that("the gate needs nothing from the private inputs file: the one-detector gate is the same with and without it", {
  held <- file.path(project_root, CONFIG_SECTOR$sector_inputs_path)
  expect_false(any(grepl("sector_read_inputs|sector_inputs_path|raw/private", readLines(file.path(project_root, "R", "sector_record.R"), warn = FALSE))))
  g <- rec_gate(rec_tab())
  expect_identical(g$outcome, "PASS")
  if (file.exists(held)) {
    expect_identical(rec_gate(rec_tab())$outcome, g$outcome)
  }
})

test_that("the start-up of a capped dispatch includes the wait for the cap, and the recorder reports the reading without that wait beside it", {
  waits <- function(j) 3 + 600 * ((j - 1L) %/% 10L) # a cap of 10: a job waits for the jobs before it
  d <- withr::local_tempdir()
  rec_make_dir(d, queue = waits)
  tab <- rec_read(d)$tab
  g <- rec_gate(tab, max_parallel = 10L)
  expect_identical(g$table$outcome[g$table$part == "item7_nix_start"], "FAIL") # the plan's rule, applied as written
  expect_identical(g$outcome, "FAIL")
  expect_equal(as.numeric(rec_value(g, "max_parallel_input")), 10)
  share <- as.numeric(rec_value(g, "startup_no_wait_share"))
  expect_lt(share, CONFIG_SECTOR$sector_nix_start_max_share) # restore plus build alone is within the share
  expect_equal(as.numeric(rec_value(g, "startup_no_wait_seconds")), 60)
  expect_identical(g$table$kind[g$table$part == "startup_no_wait_share"], "reported") # reported, never judged
  expect_false("max_parallel_input" %in% rec_gate(rec_tab())$table$part) # no cap given: no row
})

# ---- the tables ---------------------------------------------------------------------------------------------------------------------------

test_that("the gate table holds only outcome words, reason classes and figures, and no held number", {
  g <- rec_gate(rec_tab())
  expect_identical(names(g$table), SECTOR_GATE_FIELDS)
  expect_true(all(g$table$outcome %in% c(SECTOR_OUTCOMES, "REPORTED")))
  expect_true(all(g$table$kind %in% c("judged", "reported")))
  expect_identical(sum(g$table$part == "gate"), 1L)
})

test_that("the run log rows of a stage hold the step seconds and the hosted bytes, one set per label", {
  tab <- rec_tab()
  rows <- sector_run_log_rows(tab, "one-detector-1", 10L, "2026-12-25T20:00:00Z", "abc123")
  expect_true(all(rows$stage == SECTOR_RECORD_LOG_STAGE))
  expect_true(all(rows$run == "one-detector-1"))
  expect_true(all(c("setup", "fetch_write", "search", "upload", "readback", "startup", "job_total") %in% rows$step))
  expect_equal(rows$seconds_sum[rows$step == "setup"], 90 * nrow(tab))
  expect_equal(rows$bytes_out[rows$step == "upload"], sum(tab$bytes))
  expect_true(all(rows$n_workers == 10L))
  expect_error(sector_run_log_rows(tab, "other-label", 10L, "t", "s"), "label")
})

# ---- arguments and the main routine -------------------------------------------------------------------------------------------------------

test_that("the arguments are checked: a stage key, runs or folders with their labels, and no unknown flag", {
  ok <- sector_record_args(c("--stage=one_detector", "--run=123:one-detector-1"), CONFIG_SECTOR$sector_stage_keys)
  expect_null(ok$usage_error)
  expect_identical(ok$runs$id, "123")
  expect_identical(ok$runs$label, "one-detector-1")
  expect_identical(ok$mode, "record")
  two <- sector_record_args(c("--stage=one_detector", "--run=1:a-1", "--run=2:a-1-r1"), CONFIG_SECTOR$sector_stage_keys)
  expect_identical(two$runs$label, c("a-1", "a-1-r1"))
  fromdir <- sector_record_args(c("--stage=one_detector", "--from-dir=/x:one-detector-1", "--dry-run", "--max-parallel=10"), CONFIG_SECTOR$sector_stage_keys)
  expect_identical(fromdir$runs$dir, "/x")
  expect_true(fromdir$dry_run)
  expect_identical(fromdir$max_parallel, 10L)
  chk <- sector_record_args(c("--stage=one_detector", "--check"), CONFIG_SECTOR$sector_stage_keys)
  expect_identical(chk$mode, "check")
  bad <- list(c("--run=1:a"), c("--stage=stage_a", "--run=1:a"), c("--stage=one_detector"), c("--stage=one_detector", "--run=abc:a"),
              c("--stage=one_detector", "--run=1:Bad_Label"), c("--stage=one_detector", "--run=1:a", "--nope"),
              c("--stage=one_detector", "--run=1:a", "--max-parallel=0"), c("--stage=one_detector", "--run=1:a", "--from-dir=/x:a"),
              c("--stage=one_detector", "--check", "--run=1:a"))
  for (b in bad) expect_false(is.null(sector_record_args(b, CONFIG_SECTOR$sector_stage_keys)$usage_error), info = paste(b, collapse = " "))
})

rec_main_setup <- function() {
  out <- withr::local_tempdir(.local_envir = parent.frame())
  dir.create(file.path(out, "plans"))
  dir <- file.path(out, "saved")
  list(out = out, dir = dir)
}
rec_main <- function(s, extra = character(), ...) {
  opts <- sector_record_args(c("--stage=one_detector", paste0("--from-dir=", s$dir, ":one-detector-1"), extra), CONFIG_SECTOR$sector_stage_keys)
  sector_record_main(opts, rec_ctx(s$out), gh_fn = function(args) stop("no network in a test"), now = as.POSIXct("2026-12-25 20:00:00", tz = "UTC"), ...)
}

test_that("a label or a run id given twice is a usage error naming it; distinct labels stay accepted", {
  st <- CONFIG_SECTOR$sector_stage_keys
  same_label <- sector_record_args(c("--stage=one_detector", "--run=1:one-detector-1", "--run=2:one-detector-1"), st)
  expect_match(same_label$usage_error, "one-detector-1", fixed = TRUE)
  same_dir_label <- sector_record_args(c("--stage=one_detector", "--from-dir=/x:a-1", "--from-dir=/y:a-1"), st)
  expect_match(same_dir_label$usage_error, "a-1", fixed = TRUE)
  same_id <- sector_record_args(c("--stage=one_detector", "--run=7:a-1", "--run=7:a-2"), st)
  expect_match(same_id$usage_error, "7", fixed = TRUE)
  expect_null(sector_record_args(c("--stage=one_detector", "--run=1:a-1", "--run=2:a-1-r1"), st)$usage_error)
  s <- rec_main_setup()
  opts <- sector_record_args(c("--stage=one_detector", "--from-dir=/x:a-1", "--from-dir=/y:a-1"), st)
  expect_identical(sector_record_main(opts, rec_ctx(s$out), gh_fn = function(args) stop("no network in a test"))$exit, 2L)
})

test_that("a label the run log already holds refuses the whole recording: no row, no table, and the message is true", {
  s <- rec_main_setup()
  d1 <- file.path(s$out, "d1")
  d2 <- file.path(s$out, "d2")
  rec_make_dir(d1)
  rec_make_dir(d2)
  ctx <- rec_ctx(s$out)
  # the run log already holds the label "a-1"
  append_run_log(run_log_row(SECTOR_RECORD_LOG_STAGE, "a-1", "setup", 10L, 5L, 1, timestamp_utc = "2026-12-24T00:00:00Z", git_sha = "old"),
                 ctx$run_log_csv, ctx$data_dir)
  before <- unname(tools::md5sum(ctx$run_log_csv))
  opts <- sector_record_args(c("--stage=one_detector", paste0("--from-dir=", d1, ":one-detector-1"), paste0("--from-dir=", d2, ":a-1")),
                             CONFIG_SECTOR$sector_stage_keys)
  res <- sector_record_main(opts, ctx, gh_fn = function(args) stop("no network in a test"), now = as.POSIXct("2026-12-25 20:00:00", tz = "UTC"))
  expect_identical(res$exit, 2L)
  expect_identical(res$reason_class, "run_log_refused")
  expect_identical(unname(tools::md5sum(ctx$run_log_csv)), before)
  expect_false(any(file.exists(sector_record_paths("one_detector", ctx$out_dir, ctx$stages))))
  expect_match(res$message, "nothing was written", fixed = TRUE)
  # a recording of two new labels writes one set of rows per label
  s2 <- rec_main_setup()
  ctx2 <- rec_ctx(s2$out)
  opts2 <- sector_record_args(c("--stage=one_detector", paste0("--from-dir=", d1, ":one-detector-1"), paste0("--from-dir=", d2, ":one-detector-2")),
                              CONFIG_SECTOR$sector_stage_keys)
  sector_record_main(opts2, ctx2, gh_fn = function(args) stop("no network in a test"), now = as.POSIXct("2026-12-25 20:00:00", tz = "UTC"))
  rl <- utils::read.csv(ctx2$run_log_csv)
  expect_identical(sort(unique(rl$run)), c("one-detector-1", "one-detector-2"))
  expect_identical(as.vector(table(rl$run)), rep(7L, 2L))
})


test_that("a finished stage is recorded: two tables, the run log rows, the gate outcome and its exit code", {
  s <- rec_main_setup()
  rec_make_dir(s$dir)
  res <- rec_main(s)
  expect_identical(res$exit, 0L)
  expect_identical(res$outcome, "PASS")
  p <- sector_record_paths("one_detector", file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys)
  expect_true(all(file.exists(p)))
  jobs <- utils::read.csv(p[["jobs"]])
  expect_identical(nrow(jobs), nrow(rec_stage_jobs()))
  expect_true(all(c("stage", "run_id") %in% names(jobs)))
  rl <- utils::read.csv(file.path(s$out, "plans", "run_log.csv"))
  expect_true(all(rl$stage == SECTOR_RECORD_LOG_STAGE))
  # nothing is overwritten: a second recording is a usage error and changes no file
  before <- tools::md5sum(p)
  again <- rec_main(s)
  expect_identical(again$exit, 2L)
  expect_identical(unname(tools::md5sum(p)), unname(before))
})

test_that("a dispatch with a job still running writes nothing and exits 3", {
  s <- rec_main_setup()
  rec_make_dir(s$dir, status = function(j) if (j == 7L) "in_progress" else "completed")
  res <- rec_main(s)
  expect_identical(res$exit, 3L)
  expect_identical(res$outcome, "INDETERMINATE")
  expect_match(res$reason_class, "job_running", fixed = TRUE)
  expect_length(list.files(file.path(s$out, "plans")), 0L)
})

test_that("a dry run reads and prints the outcome and writes nothing", {
  s <- rec_main_setup()
  rec_make_dir(s$dir)
  res <- rec_main(s, "--dry-run")
  expect_identical(res$exit, 0L)
  expect_length(list.files(file.path(s$out, "plans")), 0L)
})

test_that("a failing stage is recorded with exit 1 and an INDETERMINATE one (a log the parser rejects) with exit 3", {
  s <- rec_main_setup()
  rec_make_dir(s$dir, log = function(j) rec_log_lines(j, f429 = if (j <= 5L) 200L else 0L))
  expect_identical(rec_main(s)$exit, 1L)
  s2 <- rec_main_setup()
  rec_make_dir(s2$dir, log = function(j) if (j == 5L) "2026-12-25T17:30:00Z PILOT_TIMING {broken" else rec_log_lines(j))
  r2 <- rec_main(s2)
  expect_identical(r2$exit, 3L)
  expect_match(r2$reason_class, "log_rejected", fixed = TRUE)
})

test_that("check mode recomputes from the committed tables: 0 when they agree, 1 when one is changed, 3 when one is absent", {
  s <- rec_main_setup()
  rec_make_dir(s$dir)
  rec_main(s)
  chk <- function(extra = character()) {
    sector_record_main(sector_record_args(c("--stage=one_detector", "--check", extra), CONFIG_SECTOR$sector_stage_keys), rec_ctx(s$out),
                       gh_fn = function(args) stop("no network in a test"))
  }
  expect_identical(chk()$exit, 0L)
  expect_identical(chk()$outcome, "PASS") # the gate outcome is printed, and is not the exit code of the check
  p <- sector_record_paths("one_detector", file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys)
  g <- readLines(p[["gate"]])
  writeLines(sub("PASS", "FAIL", g[length(g)], fixed = TRUE), p[["gate"]]) # a hand edit of the last row
  expect_identical(chk()$exit, 1L)
  writeLines(g, p[["gate"]])
  expect_identical(chk()$exit, 0L)
  j <- utils::read.csv(p[["jobs"]])
  j$n_search_error[3] <- 50
  utils::write.csv(j, p[["jobs"]], row.names = FALSE)
  expect_identical(chk()$exit, 1L) # the gate recomputed from the changed jobs table no longer equals the committed one
  file.remove(p[["gate"]])
  expect_identical(chk()$exit, 3L)
})

test_that("check mode also compares the jobs table with the one recomputed from the saved logs", {
  s <- rec_main_setup()
  rec_make_dir(s$dir)
  rec_main(s)
  p <- sector_record_paths("one_detector", file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys)
  with_dir <- function() {
    sector_record_main(sector_record_args(c("--stage=one_detector", "--check", paste0("--from-dir=", s$dir, ":one-detector-1")), CONFIG_SECTOR$sector_stage_keys),
                       rec_ctx(s$out), gh_fn = function(args) stop("no network in a test"))
  }
  expect_identical(with_dir()$exit, 0L)
  writeLines(rec_log_lines(3L, fetch_scale = 0.6), file.path(s$dir, "shard-3.log")) # a saved log that no longer matches the table
  expect_identical(with_dir()$exit, 1L)
})

test_that("a run id is fetched with gh, saved, and recorded; a lost network past the cap is exit 3 and writes nothing", {
  s <- rec_main_setup()
  sj <- rec_stage_jobs()$job
  jobs <- c(list(list(name = "preflight", id = 4999L, status = "completed", conclusion = "success", created_at = "2026-12-25T17:17:26Z",
                      started_at = "2026-12-25T17:17:29Z", steps = list())), lapply(sj, rec_fake_job))
  gh <- rec_fake_gh(jobs, function(j) rec_log_lines(j))
  opts <- sector_record_args(c("--stage=one_detector", "--run=123:one-detector-1", paste0("--save=", s$dir)), CONFIG_SECTOR$sector_stage_keys)
  res <- sector_record_main(opts, rec_ctx(s$out), gh_fn = gh, sleep_fn = function(x) NULL, now = as.POSIXct("2026-12-25 20:00:00", tz = "UTC"))
  expect_identical(res$exit, 0L)
  s2 <- rec_main_setup()
  down <- function(args) list(status = 1L, out = character(), err = "no such host")
  opts2 <- sector_record_args(c("--stage=one_detector", "--run=123:one-detector-1", paste0("--save=", s2$dir)), CONFIG_SECTOR$sector_stage_keys)
  r2 <- sector_record_main(opts2, rec_ctx(s2$out), gh_fn = down, sleep_fn = function(x) NULL)
  expect_identical(r2$exit, 3L)
  expect_match(r2$reason_class, "network_cap", fixed = TRUE)
  expect_length(list.files(file.path(s2$out, "plans")), 0L)
})

test_that("a later stage is recorded by chunk: without --chunk it is a usage error that says so, and a chunk the stage does not have is refused", {
  s <- rec_main_setup()
  opts <- sector_record_args(c("--stage=one_camera", paste0("--from-dir=", s$dir, ":one-camera-1")), CONFIG_SECTOR$sector_stage_keys)
  res <- sector_record_main(opts, rec_ctx(s$out), gh_fn = function(args) stop("no network in a test"))
  expect_identical(res$exit, 2L)
  expect_match(res$message, "chunk", fixed = TRUE)
  far <- sector_record_args(c("--stage=one_camera", "--chunk=999", paste0("--from-dir=", s$dir, ":one-camera-1")), CONFIG_SECTOR$sector_stage_keys)
  res2 <- sector_record_main(far, rec_ctx(s$out), gh_fn = function(args) stop("no network in a test"))
  expect_identical(res2$exit, 2L)
  expect_identical(res2$reason_class, "no_such_chunk")
})

test_that("the chunk reading is the combination of its seven parts, which are also available one by one (the recorder reports their figures)", {
  tab <- rec_tab()
  jobs <- rec_stage_jobs()$job
  parts <- sector_chunk_results(tab, jobs, rec_baseline(), rec_cfg())
  expect_identical(names(parts), c("item6_mast", "item4_commits", "item7_nix_start", "item8_job_seconds", "memory", "completeness", "search_errors"))
  whole <- sector_chunk_reading(tab, jobs, rec_baseline(), rec_cfg())
  expect_identical(whole$parts$part, names(parts))
  expect_identical(whole$outcome, sector_combine(parts)$outcome)
})

test_that("the card records are read from the committed tables of the stages that were recorded, and the others say nothing", {
  s <- rec_main_setup()
  rec_make_dir(s$dir)
  rec_main(s)
  r <- sector_card_records(file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys, rec_job_list())
  expect_identical(r$stage, CONFIG_SECTOR$sector_stage_keys)
  expect_identical(r$jobs_planned[1L], nrow(rec_stage_jobs()))
  expect_identical(r$jobs_hosted[1L], nrow(rec_stage_jobs()))
  expect_equal(r$stars[1L], nrow(rec_stage_jobs()) * 250)
  expect_equal(r$bytes[1L], nrow(rec_stage_jobs()) * 250 * 1e5)
  expect_identical(r$gate[1L], "PASS")
  expect_true(all(is.na(r$jobs_hosted[-1L])))
  expect_true(all(is.na(r$gate[-1L])))
  expect_identical(r$jobs_planned[-1L], as.integer(table(rec_job_list()$stage)[CONFIG_SECTOR$sector_stage_keys[-1L]]))
})

test_that("a job list whose page argument is ignored (every page full) ends INDETERMINATE and not in a loop", {
  # planted from a real mistake: `&` in the url ran unquoted in a shell, so every page was page 1
  sj <- rec_stage_jobs()$job[1:100]
  page <- s1_jobs_json(lapply(sj, function(j) rec_fake_job(j, status = "completed")))
  gh <- function(args) list(status = 0L, out = page, err = "")
  dir <- file.path(withr::local_tempdir(), "run")
  r <- sector_fetch_run("123", "o/r", gh, tries = 1L, wait_s = 0, save_dir = dir, sleep_fn = function(s) NULL)
  expect_false(r$ok)
  expect_identical(r$reason_class, "jobs_unreadable")
  expect_lte(length(list.files(dir, pattern = "^jobs_page")), SECTOR_MAX_JOB_PAGES)
})

# ---- review round: the run id, the cap, a log that could not be fetched, a run with no shard job, an unexpected error ---------------

rec_run_jobs <- function(status = function(j) "completed") {
  c(list(list(name = "preflight", id = 4999L, status = "completed", conclusion = "success", created_at = "2026-12-25T17:17:26Z",
              started_at = "2026-12-25T17:17:29Z", steps = list())),
    lapply(rec_stage_jobs()$job, function(j) rec_fake_job(j, status = status(j))))
}
rec_check <- function(s, extra = character()) {
  sector_record_main(sector_record_args(c("--stage=one_detector", "--check", extra), CONFIG_SECTOR$sector_stage_keys), rec_ctx(s$out),
                     gh_fn = function(args) stop("no network in a test"))
}

test_that("a stage recorded with --run keeps its run id with the saved run: --check against the saved folder is 0 until a log or the table is altered", {
  s <- rec_main_setup()
  gh <- rec_fake_gh(rec_run_jobs(), function(j) rec_log_lines(j))
  opts <- sector_record_args(c("--stage=one_detector", "--run=123:one-detector-1", paste0("--save=", s$dir)), CONFIG_SECTOR$sector_stage_keys)
  expect_identical(sector_record_main(opts, rec_ctx(s$out), gh_fn = gh, sleep_fn = function(x) NULL, now = as.POSIXct("2026-12-25 20:00:00", tz = "UTC"))$exit, 0L)
  p <- sector_record_paths("one_detector", file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys)
  expect_true(all(utils::read.csv(p[["jobs"]])$run_id == 123))
  from_dir <- paste0("--from-dir=", s$dir, ":one-detector-1")
  expect_identical(rec_check(s, from_dir)$exit, 0L)
  good <- readLines(file.path(s$dir, "shard-3.log"))
  writeLines(rec_log_lines(3L, fetch_scale = 0.6), file.path(s$dir, "shard-3.log"))
  expect_identical(rec_check(s, from_dir)$exit, 1L)
  writeLines(good, file.path(s$dir, "shard-3.log"))
  expect_identical(rec_check(s, from_dir)$exit, 0L)
  j <- utils::read.csv(p[["jobs"]])
  j$n_search_error[3] <- 50
  utils::write.csv(j, p[["jobs"]], row.names = FALSE)
  expect_identical(rec_check(s, from_dir)$exit, 1L)
})

test_that("a run saved by a fetch and recorded later with --from-dir keeps its run id", {
  s <- rec_main_setup()
  gh <- rec_fake_gh(rec_run_jobs(), function(j) rec_log_lines(j))
  expect_true(sector_fetch_run("123", "o/r", gh, tries = 1L, wait_s = 0, save_dir = s$dir, sleep_fn = function(x) NULL)$ok)
  expect_identical(rec_main(s)$exit, 0L)
  p <- sector_record_paths("one_detector", file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys)
  expect_true(all(utils::read.csv(p[["jobs"]])$run_id == 123))
  expect_identical(rec_check(s, paste0("--from-dir=", s$dir, ":one-detector-1"))$exit, 0L)
})

test_that("--check reads the cap from the committed gate table; a --max-parallel given with --check is a usage error", {
  s <- rec_main_setup()
  rec_make_dir(s$dir)
  expect_identical(rec_main(s, "--max-parallel=10")$exit, 0L)
  expect_identical(rec_check(s)$exit, 0L)
  p <- sector_record_paths("one_detector", file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys)
  g <- readLines(p[["gate"]])
  expect_true(any(grepl("max_parallel_input", g, fixed = TRUE)))
  g2 <- g
  g2[length(g2)] <- sub("PASS", "FAIL", g2[length(g2)], fixed = TRUE) # a hand edit of the last row
  writeLines(g2, p[["gate"]])
  expect_identical(rec_check(s)$exit, 1L)
  writeLines(g, p[["gate"]])
  expect_identical(rec_check(s)$exit, 0L)
  r <- rec_check(s, "--max-parallel=10")
  expect_identical(r$exit, 2L)
  expect_match(r$message, "max-parallel", fixed = TRUE)
  # a stage recorded without the flag has no such row, and a plain check of it still passes
  s2 <- rec_main_setup()
  rec_make_dir(s2$dir)
  rec_main(s2)
  expect_identical(rec_check(s2)$exit, 0L)
})

test_that("a log that could not be fetched for a possibly transient reason is exit 3, names the job and the gh error, writes nothing, and a later run records", {
  s <- rec_main_setup()
  base <- rec_fake_gh(rec_run_jobs(), function(j) rec_log_lines(j))
  flaky <- function(args) {
    # job 7 (the fake Actions id of a job is 5000 + its number, so 5007): its number is not a prefix of 5007 nor of any other id here
    if (any(grepl("jobs/5007/logs", args, fixed = TRUE))) list(status = 1L, out = character(), err = "gh: Server Error (HTTP 500)") else base(args)
  }
  opts <- sector_record_args(c("--stage=one_detector", "--run=123:one-detector-1", paste0("--save=", s$dir)), CONFIG_SECTOR$sector_stage_keys)
  res <- sector_record_main(opts, rec_ctx(s$out), gh_fn = flaky, sleep_fn = function(x) NULL)
  expect_identical(res$exit, 3L)
  expect_identical(res$outcome, "INDETERMINATE")
  expect_match(res$message, "job 7:", fixed = TRUE) # the shard number, with its boundary: not job 70, 5007 or the Actions id
  expect_no_match(res$message, "5007", fixed = TRUE)
  expect_no_match(res$message, "job 5", fixed = TRUE)
  expect_match(res$message, "gh_error", fixed = TRUE)
  expect_match(res$message, "HTTP 500", fixed = TRUE)
  expect_length(list.files(file.path(s$out, "plans")), 0L)
  again <- sector_record_main(opts, rec_ctx(s$out), gh_fn = base, sleep_fn = function(x) NULL, now = as.POSIXct("2026-12-25 20:00:00", tz = "UTC"))
  expect_identical(again$exit, 0L)
})

test_that("only a log that is really gone (HTTP 410) is recorded as missing", {
  s <- rec_main_setup()
  base <- rec_fake_gh(rec_run_jobs(), function(j) rec_log_lines(j))
  gone <- function(args) {
    if (any(grepl("jobs/5005/logs", args, fixed = TRUE))) list(status = 1L, out = character(), err = "gh: Gone (HTTP 410)") else base(args)
  }
  opts <- sector_record_args(c("--stage=one_detector", "--run=123:one-detector-1", paste0("--save=", s$dir)), CONFIG_SECTOR$sector_stage_keys)
  res <- sector_record_main(opts, rec_ctx(s$out), gh_fn = gone, sleep_fn = function(x) NULL, now = as.POSIXct("2026-12-25 20:00:00", tz = "UTC"))
  expect_identical(res$exit, 3L)
  expect_match(res$reason_class, "log_missing", fixed = TRUE)
  expect_true(all(file.exists(sector_record_paths("one_detector", file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys))))
})

test_that("a run that lists no shard job ends exit 3 with no table", {
  s <- rec_main_setup()
  gh <- rec_fake_gh(rec_run_jobs()[1L], function(j) rec_log_lines(j))
  opts <- sector_record_args(c("--stage=one_detector", "--run=123:one-detector-1", paste0("--save=", s$dir)), CONFIG_SECTOR$sector_stage_keys)
  res <- sector_record_main(opts, rec_ctx(s$out), gh_fn = gh, sleep_fn = function(x) NULL)
  expect_identical(res$exit, 3L)
  expect_identical(res$outcome, "INDETERMINATE")
  expect_match(res$reason_class, "no_shard_job", fixed = TRUE)
  expect_length(list.files(file.path(s$out, "plans")), 0L)
  r <- sector_run_read(s$dir, "one-detector-1", rec_stage_jobs())
  expect_identical(r$reason_class, "no_shard_job")
})

test_that("an unexpected error prints its message and exits 3, never the gate-FAIL code 1", {
  s <- rec_main_setup()
  boom <- function(args) stop("a made-up failure in the gh call")
  opts <- sector_record_args(c("--stage=one_detector", "--run=123:one-detector-1", paste0("--save=", s$dir)), CONFIG_SECTOR$sector_stage_keys)
  expect_message(res <- sector_record_run(opts, rec_ctx(s$out), gh_fn = boom), "a made-up failure in the gh call", fixed = TRUE)
  expect_identical(res$exit, 3L)
  expect_identical(res$outcome, "INDETERMINATE")
  expect_identical(res$reason_class, "unexpected_error")
  expect_length(list.files(file.path(s$out, "plans")), 0L)
  ok <- sector_record_run(sector_record_args(c("--stage=one_detector", "--check"), CONFIG_SECTOR$sector_stage_keys), rec_ctx(s$out),
                          gh_fn = boom)
  expect_identical(ok$exit, 3L) # the committed tables are absent: a reasoned 3, not an error
  expect_identical(ok$reason_class, "table_absent")
})

# ---- second review round ---------------------------------------------------------------------------------------------------------------

test_that("--out is one non-empty folder: given twice or empty it is a usage error, once it is passed on, absent it is NA", {
  st <- CONFIG_SECTOR$sector_stage_keys
  base <- c("--stage=one_detector", "--run=1:a-1")
  expect_false(is.null(sector_record_args(c(base, "--out=/x", "--out=/y"), st)$usage_error))
  expect_false(is.null(sector_record_args(c(base, "--out="), st)$usage_error))
  expect_match(sector_record_args(c(base, "--out="), st)$usage_error, "--out", fixed = TRUE)
  one <- sector_record_args(c(base, "--out=/x"), st)
  expect_null(one$usage_error)
  expect_identical(one$out, "/x")
  none <- sector_record_args(base, st)
  expect_null(none$usage_error)
  expect_true(is.na(none$out))
  expect_identical(sector_record_main(sector_record_args(c(base, "--out="), st), rec_ctx(withr::local_tempdir()), gh_fn = function(a) stop("no network"))$exit, 2L)
})

test_that("a log is saved under a temporary name and renamed when complete: a leftover from a killed run is ignored and overwritten", {
  sj <- rec_stage_jobs()$job
  gh <- rec_fake_gh(rec_run_jobs(), function(j) rec_log_lines(j))
  dir <- file.path(withr::local_tempdir(), "run")
  dir.create(dir)
  planted <- file.path(dir, "shard-5.log.part") # what a killed run leaves: a truncated write under the temporary name
  writeLines("2026-12-25T17:30:00Z a truncated li", planted)
  r <- sector_fetch_run("123", "o/r", gh, tries = 1L, wait_s = 0, save_dir = dir, sleep_fn = function(s) NULL)
  expect_true(r$ok)
  expect_identical(readLines(file.path(dir, "shard-5.log")), rec_log_lines(5L))
  expect_false(file.exists(planted))
  expect_identical(list.files(dir, pattern = "[.]part$"), character())
  expect_length(list.files(dir, pattern = "^shard-.*[.]log$"), length(sj))
  # a fully saved log is not fetched again
  calls <- new.env()
  gh2 <- rec_fake_gh(rec_run_jobs(), function(j) rec_log_lines(j), calls)
  expect_true(sector_fetch_run("123", "o/r", gh2, tries = 1L, wait_s = 0, save_dir = dir, sleep_fn = function(s) NULL)$ok)
  expect_false(any(grepl("logs", calls$n)))
})

test_that("a log whose write fails leaves no file under the final name, so it is fetched again next time", {
  gh <- rec_fake_gh(rec_run_jobs(), function(j) rec_log_lines(j))
  dir <- file.path(withr::local_tempdir(), "run")
  dir.create(file.path(dir, "shard-1.log.part"), recursive = TRUE) # the temporary name is taken by a folder: the write cannot happen
  expect_error(suppressWarnings(sector_fetch_run("123", "o/r", gh, tries = 1L, wait_s = 0, save_dir = dir, sleep_fn = function(s) NULL)))
  expect_false(file.exists(file.path(dir, "shard-1.log")))
})

test_that("a save folder that holds another run is refused with exit 2, naming both ids, and nothing is fetched or written", {
  s <- rec_main_setup()
  gh <- rec_fake_gh(rec_run_jobs(), function(j) rec_log_lines(j))
  opts <- sector_record_args(c("--stage=one_detector", "--run=123:one-detector-1", paste0("--save=", s$dir)), CONFIG_SECTOR$sector_stage_keys)
  expect_identical(sector_record_main(opts, rec_ctx(s$out), gh_fn = gh, sleep_fn = function(x) NULL, now = as.POSIXct("2026-12-25 20:00:00", tz = "UTC"))$exit, 0L)
  before <- tools::md5sum(list.files(s$dir, full.names = TRUE))
  s2 <- rec_main_setup()
  opts2 <- sector_record_args(c("--stage=one_detector", "--run=456:one-detector-1", paste0("--save=", s$dir)), CONFIG_SECTOR$sector_stage_keys)
  res <- sector_record_main(opts2, rec_ctx(s2$out), gh_fn = function(args) stop("must not fetch"), sleep_fn = function(x) NULL)
  expect_identical(res$exit, 2L)
  expect_match(res$message, "123", fixed = TRUE)
  expect_match(res$message, "456", fixed = TRUE)
  expect_identical(trimws(readLines(file.path(s$dir, "run_id.txt"))), "123")
  expect_identical(tools::md5sum(list.files(s$dir, full.names = TRUE)), before)
  expect_length(list.files(file.path(s2$out, "plans")), 0L)
  # the same run again resumes: nothing refused
  s3 <- rec_main_setup()
  again <- sector_record_main(opts, rec_ctx(s3$out), gh_fn = gh, sleep_fn = function(x) NULL, now = as.POSIXct("2026-12-25 20:00:00", tz = "UTC"))
  expect_identical(again$exit, 0L)
})

# A job record edited in place: `f(job)` returns the changed record of the shard job with that number.
rec_edit_job <- function(jobs, num, f) {
  at <- which(vapply(jobs, function(j) identical(j$name, paste("shard", num)), logical(1)))
  jobs[[at]] <- f(jobs[[at]])
  jobs
}
rec_no_log_jobs <- function() {
  jobs <- rec_run_jobs()
  jobs <- rec_edit_job(jobs, 7L, function(j) { # cancelled before a runner took it: no start, no step
    j$conclusion <- "cancelled"
    j$started_at <- NULL
    j$completed_at <- NULL
    j$steps <- list()
    j
  })
  jobs <- rec_edit_job(jobs, 8L, function(j) rec_fake_job(8L, conclusion = "skipped")) # a skipped job
  jobs <- rec_edit_job(jobs, 9L, function(j) { # finished, but the record lists no step at all
    j$steps <- list()
    j
  })
  rec_edit_job(jobs, 10L, function(j) { # finished, every step skipped
    j$steps <- lapply(j$steps, function(s) { s$conclusion <- "skipped"; s })
    j
  })
}

test_that("a finished job that the record says never produced a log is not fetched and is read as log_missing, with the reason named", {
  jobs <- rec_no_log_jobs()
  calls <- new.env()
  base <- rec_fake_gh(jobs, function(j) rec_log_lines(j), calls)
  always_500 <- function(args) {
    if (any(grepl("jobs/500(7|8|9)/logs|jobs/5010/logs", args))) list(status = 1L, out = character(), err = "gh: Server Error (HTTP 500)") else base(args)
  }
  dir <- file.path(withr::local_tempdir(), "run")
  r <- sector_fetch_run("123", "o/r", always_500, tries = 1L, wait_s = 0, save_dir = dir, sleep_fn = function(s) NULL)
  expect_true(r$ok) # no fetch was tried for those four, so no error to end on
  expect_false(any(grepl("jobs/500(7|8|9)/logs|jobs/5010/logs", calls$n)))
  expect_false(any(file.exists(file.path(dir, sprintf("shard-%d.log", 7:10)))))
  read <- rec_read(dir)
  expect_identical(read$missing, 7:10)
  expect_match(read$reason_class, "log_missing", fixed = TRUE)
  expect_true(all(read$tab$read_state[read$tab$job %in% 7:10] == "log_missing"))
  expect_true(all(is.na(read$tab$n_stars[read$tab$job %in% 7:10]))) # unknown, never zero
  expect_match(paste(read$detail, collapse = " "), "job 7: .*cancelled")
  expect_match(paste(read$detail, collapse = " "), "job 8: .*skipped")
  expect_match(paste(read$detail, collapse = " "), "job 9: .*no step")
  expect_match(paste(read$detail, collapse = " "), "job 10: .*no step")
  # the gate reads it by the existing rules: could not decide, never FAIL
  g <- rec_gate(read$tab)
  expect_identical(g$outcome, "INDETERMINATE")
  expect_match(g$table$reason_class[g$table$part == "logs"], "log_missing", fixed = TRUE)
})

test_that("a job record with no steps field at all is not taken for a job without a log: its log is fetched", {
  jobs <- rec_edit_job(rec_run_jobs(), 7L, function(j) {
    j$steps <- NULL
    j
  })
  calls <- new.env()
  gh <- rec_fake_gh(jobs, function(j) rec_log_lines(j), calls)
  dir <- file.path(withr::local_tempdir(), "run")
  expect_true(sector_fetch_run("123", "o/r", gh, tries = 1L, wait_s = 0, save_dir = dir, sleep_fn = function(s) NULL)$ok)
  expect_true(file.exists(file.path(dir, "shard-7.log")))
})

test_that("a job cancelled after its steps ran is fetched and read like any fetched log; only a job with no step that ran is not", {
  jobs <- rec_edit_job(rec_run_jobs(), 7L, function(j) { # a hand-cancelled run or a timeout: the earlier steps ran, the last was cancelled
    j$conclusion <- "cancelled"
    n <- length(j$steps)
    j$steps <- lapply(seq_len(n), function(i) { j$steps[[i]]$conclusion <- if (i == n) "cancelled" else "success"; j$steps[[i]] })
    j
  })
  calls <- new.env()
  gh <- rec_fake_gh(jobs, function(j) rec_log_lines(j), calls)
  dir <- file.path(withr::local_tempdir(), "run")
  expect_true(sector_fetch_run("123", "o/r", gh, tries = 1L, wait_s = 0, save_dir = dir, sleep_fn = function(s) NULL)$ok)
  expect_true(any(grepl("jobs/5007/logs", calls$n)))
  expect_true(file.exists(file.path(dir, "shard-7.log")))
  read <- rec_read(dir)
  expect_false(7L %in% read$missing)
  expect_identical(read$tab$read_state[read$tab$job == 7L], read$tab$read_state[read$tab$job == 6L])
  expect_false(grepl("job 7:", paste(read$detail, collapse = " "), fixed = TRUE))
})

test_that("a dispatch with jobs that never produced a log is recorded with exit 3 and the gate INDETERMINATE", {
  s <- rec_main_setup()
  gh <- rec_fake_gh(rec_no_log_jobs(), function(j) rec_log_lines(j))
  opts <- sector_record_args(c("--stage=one_detector", "--run=123:one-detector-1", paste0("--save=", s$dir)), CONFIG_SECTOR$sector_stage_keys)
  res <- sector_record_main(opts, rec_ctx(s$out), gh_fn = gh, sleep_fn = function(x) NULL, now = as.POSIXct("2026-12-25 20:00:00", tz = "UTC"))
  expect_identical(res$exit, 3L)
  expect_identical(res$outcome, "INDETERMINATE")
  expect_match(res$reason_class, "log_missing", fixed = TRUE)
  p <- sector_record_paths("one_detector", file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys)
  expect_true(all(file.exists(p)))
  jobs <- utils::read.csv(p[["jobs"]])
  expect_identical(sum(jobs$read_state == "log_missing"), 4L)
})

# ---- plan 0053: batches, one chunk of a stage, the fill, and the stage 1 tables as committed -------------------------------------------------
test_that("the two committed stage 1 tables are reproduced exactly by --check, whatever the code now reads", {
  real <- rec_ctx(project_root)
  real$out_dir <- file.path(project_root, "plans")
  res <- sector_record_main(sector_record_args(c("--stage=one_detector", "--check"), CONFIG_SECTOR$sector_stage_keys), real,
                            gh_fn = function(args) stop("no network in a test"))
  expect_identical(res$exit, 0L, info = paste(res$reason_class, res$message))
  jobs <- utils::read.csv(file.path(project_root, "plans", "sector_one_detector_jobs.csv"))
  expect_identical(nrow(jobs), 110L)
  expect_false(any(c("runner_job", "upload_bytes", "unit_state") %in% names(jobs))) # the old table gets no new column
})

test_that("a chunk and the fill have their own tables, named for them, and a name that is neither is refused", {
  st <- CONFIG_SECTOR$sector_stage_keys
  p <- sector_record_paths("rest_of_sector", "/x/plans", st, chunk = 3L)
  expect_identical(unname(p), c("/x/plans/sector_rest_of_sector_chunk3_jobs.csv", "/x/plans/sector_rest_of_sector_chunk3_gate.csv"))
  f <- sector_record_paths(SECTOR_FILL_STAGE, "/x/plans", st)
  expect_identical(unname(f), c("/x/plans/sector_one_detector_results_jobs.csv", "/x/plans/sector_one_detector_results_gate.csv"))
  expect_error(sector_record_paths("one_detector", "/x/plans", st, chunk = 0L), "chunk")
  expect_error(sector_record_paths("nonsense", "/x/plans", st), "stage")
  expect_identical(unname(sector_record_paths("one_detector", "/x/plans", st)), c("/x/plans/sector_one_detector_jobs.csv", "/x/plans/sector_one_detector_gate.csv"))
  a <- sector_record_args(c("--stage=rest_of_sector", "--chunk=2", "--run=1:a-1"), st)
  expect_null(a$usage_error)
  expect_identical(a$chunk, 2L)
  expect_false(is.null(sector_record_args(c("--stage=rest_of_sector", "--run=1:a-1"), st)$usage_error)) # a later stage names its chunk
  expect_false(is.null(sector_record_args(c("--stage=one_detector", "--chunk=1", "--run=1:a-1"), st)$usage_error)) # stage 1 is recorded as before
  expect_null(sector_record_args(c(paste0("--stage=", SECTOR_FILL_STAGE), "--run=1:a-1"), st)$usage_error)
})

test_that("the states of a run's jobs are read for batches as well as one-unit jobs, and a batch log is saved under its own name", {
  jobs <- list(rec_fake_job(1L), list(name = "batch 2", id = 7002L, status = "completed", conclusion = "success", created_at = "2026-12-30T10:00:00Z",
                                      started_at = "2026-12-30T10:00:05Z", steps = list()))
  st <- sector_job_states(sector_merge_job_pages(s1_jobs_json(jobs)))
  expect_identical(st$kind, c("shard", "batch"))
  expect_identical(st$number, c(1L, 2L))
  expect_identical(sector_prefix_job_log("batch 2", "x"), "batch 2\tlog\tx")
  expect_identical(sector_job_log_file("batch", 2L), "batch-2.log")
  expect_identical(sector_job_log_file("shard", 7L), "shard-7.log")
})
