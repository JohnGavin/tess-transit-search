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

# ---- review round: the size of a chunk counts what is already stored; the card reads chunks ------------------------------------------------
# the job list as the recorder cuts it: chunks of the units one dispatch covers
rec_chunk_list <- function() s1_jobs(max_jobs = CONFIG_SECTOR$sector_chunk_units)
rec_cam <- function() CONFIG_SECTOR$sector_stage_keys[2L]
rec_cur_layers <- function() c(CONFIG_SECTOR$sector_stored_layers, SECTOR_RESULT_LAYERS)
rec_cur_text <- function() paste(rec_cur_layers(), collapse = ",")
# a job table of copies of `units`: the compute line wrote `bytes` per unit, the upload carried `upload_bytes`
rec_copy_tab <- function(units, bytes = 3e6, upload_bytes = 1e6, layers = rec_cur_text(), label = "c1", n_stars = 250L) {
  jl <- rec_chunk_list()
  d <- s1_job_table(length(units), label = label)
  d$job <- as.integer(units)
  d$shard <- jl$shard[match(units, jl$job)]
  d$bytes <- bytes
  d$n_stars <- n_stars
  d$upload_bytes <- upload_bytes
  d$layers <- layers
  d
}
rec_hosted <- function() {
  sector_hosted_bytes(utils::read.csv(file.path(project_root, "plans", "ccd_full_run.csv")), utils::read.csv(file.path(project_root, "plans", "actions_pilot_shards.csv")))
}
rec_stage1_table <- function() utils::read.csv(file.path(project_root, "plans", "sector_one_detector_jobs.csv"), stringsAsFactors = FALSE)
rec_size_gate <- function(chunk_tab, jobs, cfg = rec_cfg(), ...) {
  sector_gate_record(rec_cam(), chunk_tab, rec_chunk_list(), utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv)), rec_baseline(), cfg,
                     rec_hosted(), jobs = jobs, current_layers = rec_cur_layers(), ...)
}
rec_judged <- function(g, part) g$table$outcome[g$table$part == part & g$table$kind == "judged"]

test_that("the copy summary counts the bytes uploaded, not the bytes the compute line wrote; the current layers pick the copies the rate comes from", {
  jl <- rec_chunk_list()
  cam <- jl$job[jl$stage == rec_cam()][1:6]
  now <- rec_copy_tab(cam[1:3]) # stored with the current layers: the compute line says 3e6, the upload carried 1e6
  four <- rec_copy_tab(cam[4:5], layers = paste(names(SHARD_LAYERS), collapse = ","), upload_bytes = 9e6) # stored with four layers
  failed <- rec_copy_tab(cam[1], label = "c2", upload_bytes = 7e5)
  failed$upload_status <- "upload_failed"
  failed$readback_state <- NA
  s <- sector_copy_summary(rbind(now, four, failed), jl, cam[1:5], current_layers = rec_cur_layers())
  expect_equal(s$bytes, 3 * 1e6 + 2 * 9e6)
  expect_equal(s$orphan_bytes, 7e5) # the failed attempt's own uploaded bytes
  expect_equal(s$current$bytes, 3e6)
  expect_equal(s$current$stars, 750)
  expect_identical(s$current$shards, 3L)
  expect_identical(s$shards, 5L)
  # a table with no upload_bytes column (the stage 1 kind) still counts `bytes`
  old <- now[, setdiff(names(now), c("upload_bytes", "layers"))]
  expect_equal(sector_copy_summary(old, jl, cam[1:3])$bytes, 3 * 3e6)
  expect_null(sector_copy_summary(old, jl, cam[1:3])$current)
})

test_that("the size of a chunk counts the bytes already stored in full (stage 1, the fill, earlier chunks) and does not project their stars again", {
  jl <- rec_chunk_list()
  sel <- utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv))
  stage1 <- rec_stage1_table()
  cam <- jl$job[jl$stage == rec_cam() & jl$chunk == 1L][1:10]
  chunk <- rec_copy_tab(cam)
  s1_bytes <- sum(stage1$bytes)
  s1_stars <- sum(stage1$n_stars)
  total <- sum(sel$n_stars)
  expect_gt(s1_bytes, 1e9)
  by_hand <- function(extra_bytes = 0, extra_stars = 0, extra_shards = 0, rate = list(bytes = 1e7, stars = 2500, shards = 10), ...) {
    sector_item4_size(1e7 + extra_bytes, 2500 + extra_stars, 10 + extra_shards, stars_left = total - 2500 - extra_stars, shards_left = nrow(jl) - 10 - extra_shards,
                      orphan_bytes = 0, repeat_share = 0, hosted_before = rec_hosted()$total, cfg = rec_cfg(), rate = rate, ...)
  }
  lower <- function(g) as.numeric(rec_value(g, "lower_bound_bytes"))
  alone <- rec_size_gate(chunk, cam)
  expect_equal(lower(alone), by_hand()$lower_bound_bytes) # no earlier table: the chunk by itself, as before
  with_s1 <- rec_size_gate(chunk, cam, prior = list(stage1 = stage1))
  expect_equal(lower(with_s1), by_hand(s1_bytes, s1_stars, nrow(stage1))$lower_bound_bytes) # stage 1's bytes in full, its stars and shards not projected again
  # the fill adds bytes and no stars or shards
  fill <- rec_copy_tab(1:3, upload_bytes = 5e5, layers = "status,search", label = "f1")
  with_fill <- rec_size_gate(chunk, cam, prior = list(stage1 = stage1, fill = fill))
  expect_equal(lower(with_fill) - lower(with_s1), 1.5e6)
  # an earlier chunk of the stage: its bytes in full, its stars and shards not projected again, and its copies add to the rate
  earlier <- rec_copy_tab(jl$job[jl$stage == rec_cam() & jl$chunk == 1L][11:20], upload_bytes = 2e6)
  with_chunk <- rec_size_gate(chunk, cam, prior = list(stage1 = stage1, chunks = list(earlier)))
  expect_equal(lower(with_chunk), by_hand(s1_bytes + 2e7, s1_stars + 2500, nrow(stage1) + 10, rate = list(bytes = 3e7, stars = 5000, shards = 20))$lower_bound_bytes)
})

test_that("an earlier chunk with no committed table makes the size rule INDETERMINATE and says so, unless the known part is already over the bound", {
  jl <- rec_chunk_list()
  cam <- jl$job[jl$stage == rec_cam() & jl$chunk == 1L][1:10]
  chunk <- rec_copy_tab(cam)
  g <- rec_size_gate(chunk, cam, prior = list(stage1 = rec_stage1_table(), missing = "one_camera chunk 1"))
  expect_identical(rec_judged(g, "size"), "INDETERMINATE")
  expect_match(g$table$reason_class[g$table$part == "size" & g$table$kind == "judged"], "earlier_chunk_not_recorded", fixed = TRUE)
  small <- utils::modifyList(rec_cfg(), list(sector_hf_free_private_gb = 1))
  over <- rec_size_gate(chunk, cam, cfg = small, prior = list(stage1 = rec_stage1_table(), missing = "one_camera chunk 1"))
  expect_identical(rec_judged(over, "size"), "FAIL")
  none <- rec_size_gate(chunk, cam, prior = list(stage1 = rec_stage1_table(), missing = character()))
  expect_identical(rec_judged(none, "size"), "PASS")
})

test_that("the tables an earlier chunk left are found by their names, and one that is absent is named", {
  out <- withr::local_tempdir()
  st <- CONFIG_SECTOR$sector_stage_keys
  jl <- rec_chunk_list()
  none <- sector_prior_tables(out, rec_cam(), 3L, st, jl)
  expect_null(none$stage1)
  expect_true(st[1L] %in% none$missing)
  expect_identical(sum(grepl("^one_camera chunk", none$missing)), 2L) # chunks 1 and 2 are before chunk 3
  file.copy(file.path(project_root, "plans", "sector_one_detector_jobs.csv"), file.path(out, "sector_one_detector_jobs.csv"))
  utils::write.csv(rec_copy_tab(jl$job[jl$stage == rec_cam() & jl$chunk == 1L][1:5]), sector_record_paths(rec_cam(), out, st, chunk = 1L)[["jobs"]], row.names = FALSE)
  p <- sector_prior_tables(out, rec_cam(), 3L, st, jl)
  expect_identical(nrow(p$stage1), 110L)
  expect_length(p$chunks, 1L)
  expect_identical(p$missing, "one_camera chunk 2")
  expect_null(p$fill) # the fill is optional: its absence is not a gap
  expect_identical(sector_prior_tables(out, rec_cam(), 1L, st, jl)$missing, character())
  # the third stage's chunk 1 comes after every chunk of the second stage
  third <- sector_prior_tables(out, st[3L], 1L, st, jl)
  expect_identical(sum(grepl("^one_camera chunk", third$missing)), max(jl$chunk[jl$stage == rec_cam()]) - 1L)
})

test_that("the card reads the chunk tables of a later stage: partial progress shows hosted jobs, and the stage's gate only when every chunk is recorded", {
  out <- withr::local_tempdir()
  st <- CONFIG_SECTOR$sector_stage_keys
  jl <- rec_chunk_list()
  n_chunks <- max(jl$chunk[jl$stage == rec_cam()])
  write_chunk <- function(k, outcome = "PASS") {
    units <- jl$job[jl$stage == rec_cam() & jl$chunk == k]
    p <- sector_record_paths(rec_cam(), out, st, chunk = k)
    utils::write.csv(cbind(stage = rec_cam(), rec_copy_tab(units)), p[["jobs"]], row.names = FALSE)
    utils::write.csv(data.frame(stage = rec_cam(), part = "gate", kind = "judged", outcome = outcome, reason_class = "ok", value = ""), p[["gate"]], row.names = FALSE)
    length(units)
  }
  none <- sector_card_records(out, st, jl)
  expect_true(is.na(none$jobs_hosted[2L]))
  n1 <- write_chunk(1L)
  part <- sector_card_records(out, st, jl)
  expect_identical(part$jobs_hosted[2L], n1) # not NA: the chunk's hosted jobs
  expect_equal(part$stars[2L], n1 * 250)
  expect_equal(part$bytes[2L], n1 * 1e6) # the bytes uploaded
  expect_true(is.na(part$gate[2L])) # one chunk of five: no gate for the stage yet
  expect_identical(part$jobs_planned[2L], sum(jl$stage == rec_cam()))
  for (k in 2:n_chunks) write_chunk(k, if (k == 2L) "INDETERMINATE" else "PASS")
  full <- sector_card_records(out, st, jl)
  expect_identical(full$jobs_hosted[2L], sum(jl$stage == rec_cam()))
  expect_identical(full$gate[2L], "INDETERMINATE") # the worst chunk
  write_chunk(2L, "FAIL")
  expect_identical(sector_card_records(out, st, jl)$gate[2L], "FAIL")
  write_chunk(2L, "PASS")
  expect_identical(sector_card_records(out, st, jl)$gate[2L], "PASS")
  expect_true(is.na(full$jobs_hosted[3L])) # the third stage has no table
})

# ---- review round: a chunk and the fill recorded offline from saved batch logs ---------------------------------------------------------
# The logs below are printed by the same functions the job script prints its lines with (sector_setup_line, sector_unit_line,
# sector_fill_line, sector_results_line, ...), so the printed form and the parser are tested against each other.
rec_res <- function(n_ok = 200L, n_err = 0L, exp_ok = 200L, exp_err = 0L) {
  ids <- 1:250
  st <- data.frame(tic_id = ids, shard = 1L, status = "ok", message = NA_character_, rows_kept = ifelse(ids <= 200L, 5, 0), magnitude = 12, camera = 1L,
                   ccd = 3L, source = "fetched", stringsAsFactors = FALSE)
  se <- data.frame(tic_id = 1:200, shard = 1L, search_status = c(rep("ok", n_ok), rep("search_error", n_err)), message = NA_character_, stringsAsFactors = FALSE)
  sector_results_compare(ids, st, se, data.frame(tic_id = 1:200, n = 5), list(n_stars = 250L, n_usable = 200L, n_searched = 200L, n_search_ok = exp_ok,
                                                                           n_search_error = exp_err))
}
rec_fill_res <- function(state = "ok", failed = 0L) {
  list(state = state, counts = list(n_stars = 250L, n_usable = 200L, n_search_ok = 200L, n_search_error = 0L, n_refetched = 2L, n_refetch_usable = 0L,
                                    n_refetch_failed = failed))
}
# the lines of one unit; `mode` "stage" prints a compute line (a stage), "fill" prints the fill line instead (the fill of stage 1)
rec_unit_lines <- function(unit, shard, mode = "stage", res = rec_res(), fill = NULL, upload_bytes = 1e6, layers = rec_cur_text(), when = "2026-12-30",
                           n_stars = 250L, n_usable = 200L) {
  t <- "2026-12-30T10:00:00.1234567Z "
  comp <- list(phase = "compute", shard = shard, n_stars = n_stars, n_ok = n_stars, n_usable = n_usable, rows_kept = 1e6, bytes = 4e6,
               fetch_seconds = rec_baseline()$fetch_seconds * 0.5, write_seconds = 0, download_seconds = 10, manifest_seconds = 10, search_seconds = 600,
               n_search_ok = n_usable, n_search_error = 0L, n_download_failed = 0L, n_failed_429 = 0L, setup_seconds = 0, setup_rss_bytes = 3e8,
               peak_rss_bytes = 9e8, started_utc = paste0(when, "T10:00:00Z"), finished_utc = paste0(when, "T10:20:00Z"))
  up <- list(phase = "upload", shard = shard, upload_status = "uploaded", upload_attempts = 1L, upload_seconds = 30, verify_seconds = 1, n_files = 4L,
             n_429_hf = 0L, peak_rss_bytes = 5e8, finished_utc = paste0(when, "T10:21:00Z"), bytes = upload_bytes)
  rb <- list(phase = "readback", shard = shard, readback_state = "PASS", readback_seconds = 5, peak_rss_bytes = 4e8, finished_utc = paste0(when, "T10:22:00Z"))
  stopped <- !is.null(fill) && identical(fill$state, "indeterminate") # the unit printed its fill line and stopped
  paste0(t, c(if (identical(mode, "stage")) sector_unit_line(unit, comp), if (!is.null(fill)) sector_fill_line(unit, fill),
              if (identical(mode, "stage")) sector_report_line(c(list(phase = "http", job = unit), as.list(sector_http_classes(NULL)))),
              if (!stopped) c(sector_unit_line(unit, c(up, list(layers = layers))), sector_unit_line(unit, rb), sector_results_line(unit, res))))
}
rec_batch_lines <- function(batch, units, mode = "stage", skip = integer(), each = function(u) list(), setup_seconds = 80, when = "2026-12-30",
                            jl = rec_chunk_list()) {
  c(paste0("2026-12-30T10:00:00.1234567Z ", sector_setup_line(batch, units, setup_seconds)),
    unlist(lapply(units, function(u) {
      if (u %in% skip) character() else do.call(rec_unit_lines, c(list(u, jl$shard[jl$job == u], mode = mode, when = when), each(u)))
    })))
}
rec_groups <- function(units, per = CONFIG_SECTOR$sector_shards_per_job) {
  g <- split(units, ceiling(seq_along(units) / per))
  stats::setNames(unname(g), names(g))
}
# the units of the k-th runner job of a chunk (8 units each today: the setting, not a typed number)
rec_batch_units <- function(units, k, per = CONFIG_SECTOR$sector_shards_per_job) units[((k - 1L) * per + 1L):(k * per)]
rec_fake_batch <- function(n, status = "completed") {
  j <- s1_fake_job(paste("batch", n))
  j$id <- 7000L + n
  j$status <- status
  j$conclusion <- if (identical(status, "completed")) "success" else NULL
  j
}
# a saved run folder of batch jobs: the job pages and one log per finished batch whose log `has_log`
rec_make_batch_dir <- function(dir, groups, log = function(n, units) rec_batch_lines(n, units), has_log = function(n) TRUE, status = function(n) "completed", job = function(n, j) j) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  nums <- as.integer(names(groups))
  fake <- c(list(list(name = "preflight", id = 6999L, status = "completed", conclusion = "success", created_at = "2026-12-30T09:00:00Z",
                      started_at = "2026-12-30T09:00:03Z", steps = list())), lapply(nums, function(n) job(n, rec_fake_batch(n, status(n)))))
  pages <- rec_pages(fake)
  for (k in seq_along(pages)) writeLines(pages[[k]], file.path(dir, sprintf("jobs_page%d.json", k)))
  for (i in seq_along(nums)) if (status(nums[i]) == "completed" && has_log(nums[i])) writeLines(log(nums[i], groups[[i]]), file.path(dir, sprintf("batch-%d.log", nums[i])))
  invisible(dir)
}
rec_batch_setup <- function(stage1_table = TRUE, frame = parent.frame()) {
  out <- withr::local_tempdir(.local_envir = frame)
  dir.create(file.path(out, "plans"))
  if (stage1_table) {
    for (f in c("sector_one_detector_jobs.csv", "sector_one_detector_gate.csv")) file.copy(file.path(project_root, "plans", f), file.path(out, "plans", f))
  }
  list(out = out, dir = file.path(out, "saved"))
}
rec_batch_main <- function(s, stage, runs, chunk = NA_integer_, extra = character()) {
  args <- c(paste0("--stage=", stage), if (!is.na(chunk)) paste0("--chunk=", chunk), paste0("--from-dir=", names(runs), ":", unname(runs)), extra)
  sector_record_main(sector_record_args(args, CONFIG_SECTOR$sector_stage_keys), rec_ctx(s$out), gh_fn = function(args) stop("no network in a test"),
                     now = as.POSIXct("2026-12-31 20:00:00", tz = "UTC"))
}
rec_chunk1 <- function() {
  jl <- rec_chunk_list()
  jl$job[jl$stage == rec_cam() & jl$chunk == 1L]
}
rec_read_table <- function(s, stage, chunk = NA_integer_, which = "jobs") {
  utils::read.csv(sector_record_paths(stage, file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys, chunk)[[which]], stringsAsFactors = FALSE)
}

rec_one <- function(dir, label) stats::setNames(label, dir)

# a batch job record whose steps are the given ones (name, conclusion); the upload step is the one the workflow names "Upload the finished units ..."
rec_with_steps <- function(...) function(n, j) {
  j$steps <- lapply(list(...), function(s) list(name = s[[1L]], status = "completed", conclusion = s[[2L]]))
  j
}
rec_upload_ran <- rec_with_steps(c("Set up the runner job", "success"), c("Upload the finished units to the sector dataset", "success"))
rec_upload_skipped <- rec_with_steps(c("Set up the runner job", "success"), c("Upload the finished units to the sector dataset", "skipped"))
rec_upload_absent <- rec_with_steps(c("Set up the runner job", "success"))
rec_never_started <- function(n, j) {
  j$conclusion <- "skipped"
  j$steps <- list()
  j
}

test_that("a clean chunk of a later stage, read from saved batch logs, is PASS: one row per unit, and the bytes stored before it are reported", {
  s <- rec_batch_setup()
  units <- rec_chunk1()
  expect_identical(length(units), CONFIG_SECTOR$sector_chunk_units)
  rec_make_batch_dir(s$dir, rec_groups(units))
  res <- rec_batch_main(s, rec_cam(), rec_one(s$dir, "one-camera-1"), chunk = 1L)
  expect_identical(res$exit, 0L, info = paste(res$outcome, res$reason_class, res$message))
  expect_identical(res$outcome, "PASS")
  jobs <- rec_read_table(s, rec_cam(), 1L)
  expect_identical(nrow(jobs), length(units)) # one row per unit of the chunk
  expect_setequal(jobs$job, units)
  expect_identical(unique(jobs$unit_state), "reported")
  expect_setequal(unique(jobs$runner_job), paste("batch", seq_len(CONFIG_SECTOR$sector_max_runner_jobs)))
  expect_true(all(jobs$read_state == "ok"))
  expect_equal(unique(jobs$upload_bytes), 1e6) # the bytes uploaded, from the upload line
  gate <- rec_read_table(s, rec_cam(), 1L, "gate")
  expect_identical(gate$outcome[gate$part == "results" & gate$kind == "judged"], "PASS")
  expect_identical(gate$outcome[gate$part == "size" & gate$kind == "judged"], "PASS")
  expect_equal(as.numeric(gate$value[gate$part == "stored_before_bytes"]), sum(rec_stage1_table()$bytes))
  # the committed tables are what the check reproduces
  chk <- sector_record_main(sector_record_args(c(paste0("--stage=", rec_cam()), "--chunk=1", "--check", paste0("--from-dir=", s$dir, ":one-camera-1")),
                                               CONFIG_SECTOR$sector_stage_keys), rec_ctx(s$out), gh_fn = function(args) stop("no network in a test"))
  expect_identical(chk$exit, 0L, info = chk$message)
})

test_that("a batch whose log is missing: the chunk is INDETERMINATE, and each of its units has a row that says it was not reported and why", {
  s <- rec_batch_setup()
  units <- rec_chunk1()
  rec_make_batch_dir(s$dir, rec_groups(units), has_log = function(n) n != 4L, job = rec_upload_ran) # the upload ran, so the lost log may hold files
  res <- rec_batch_main(s, rec_cam(), rec_one(s$dir, "one-camera-1"), chunk = 1L)
  expect_identical(res$exit, 3L)
  expect_identical(res$outcome, "INDETERMINATE")
  expect_match(res$reason_class, "log_missing", fixed = TRUE)
  jobs <- rec_read_table(s, rec_cam(), 1L)
  expect_identical(nrow(jobs), length(units))
  gone <- jobs$job %in% rec_batch_units(units, 4L) # batch 4 holds its own units (25 to 32 at 8 a job): they are known by elimination, not by the log
  expect_identical(sum(gone), as.integer(CONFIG_SECTOR$sector_shards_per_job))
  expect_true(all(jobs$read_state[gone] == "log_missing"))
  expect_true(all(jobs$unit_state[gone] == "not_reported"))
  expect_true(all(is.na(jobs$n_stars[gone]))) # unknown, never zero
  expect_true(all(jobs$read_state[!gone] == "ok"))
  # a re-run that covers those units cures their completeness, results and logs; the lost log may still have stored files nobody counted,
  # so the size is not decided (unread_batch) and the chunk cannot read PASS
  again <- file.path(s$out, "again")
  rec_make_batch_dir(again, rec_groups(rec_batch_units(units, 4L)), log = function(n, u) rec_batch_lines(n, u, when = "2026-12-31"))
  s2 <- rec_batch_setup()
  res2 <- rec_batch_main(s2, rec_cam(), c(rec_one(s$dir, "one-camera-1"), rec_one(again, "one-camera-2")), chunk = 1L)
  expect_identical(res2$exit, 3L, info = paste(res2$outcome, res2$reason_class, res2$message))
  expect_identical(res2$outcome, "INDETERMINATE")
  expect_match(res2$reason_class, "unread_batch", fixed = TRUE)
  gate2 <- rec_read_table(s2, rec_cam(), 1L, "gate")
  judged2 <- function(part) gate2$outcome[gate2$part == part & gate2$kind == "judged"]
  for (part in c("completeness", "results", "logs")) expect_identical(judged2(part), "PASS", info = part)
  expect_identical(judged2("size"), "INDETERMINATE")
  expect_match(gate2$reason_class[gate2$part == "size" & gate2$kind == "judged"], "unread_batch", fixed = TRUE)
  expect_equal(as.numeric(gate2$value[gate2$part == "unread_batches"]), 1) # one batch log was never read
})

test_that("a first run with one unit that crashed plus an `only` re-run of it under a new label is PASS: the re-run adds the one row it was given, not a chunk of unknowns", {
  s <- rec_batch_setup()
  units <- rec_chunk1()
  rec_make_batch_dir(s$dir, rec_groups(units), log = function(n, u) rec_batch_lines(n, u, skip = units[7L]))
  alone <- rec_batch_main(s, rec_cam(), rec_one(s$dir, "one-camera-1"), chunk = 1L, extra = "--dry-run")
  expect_identical(alone$exit, 3L) # the unit that crashed is not reported, and nothing cures it yet
  expect_match(alone$reason_class, "unit_not_reported", fixed = TRUE)
  fix <- file.path(s$out, "rerun")
  rec_make_batch_dir(fix, rec_groups(units[7L]), log = function(n, u) rec_batch_lines(n, u, when = "2026-12-31"))
  res <- rec_batch_main(s, rec_cam(), c(rec_one(s$dir, "one-camera-1"), rec_one(fix, "one-camera-2")), chunk = 1L)
  expect_identical(res$exit, 0L, info = paste(res$outcome, res$reason_class, res$message))
  expect_identical(res$outcome, "PASS")
  jobs <- rec_read_table(s, rec_cam(), 1L)
  expect_identical(nrow(jobs), length(units) + 1L) # the units of the first run (one not reported) and the re-run's one row
  expect_identical(sum(jobs$label == "one-camera-2"), 1L)
  expect_identical(jobs$job[jobs$label == "one-camera-2"], units[7L])
  expect_false(anyNA(jobs$runner_job)) # no row of a unit nobody was given
  expect_identical(sum(jobs$unit_state == "not_reported"), 1L) # the earlier attempt stays on record
  rl <- utils::read.csv(file.path(s$out, "plans", "run_log.csv"))
  expect_setequal(unique(rl$run), c("one-camera-1", "one-camera-2"))
})

rec_fill_units <- function() rec_chunk_list()$job[rec_chunk_list()$stage == CONFIG_SECTOR$sector_stage_keys[1L]]
rec_fill_each <- function(u) list(fill = rec_fill_res(), upload_bytes = 5e5, layers = "status,search")

test_that("a recorded fill: PASS when every unit's counts agree; the stars fetched again, how many failed and how many now have rows are in the table", {
  s <- rec_batch_setup(stage1_table = FALSE)
  units <- rec_fill_units()
  expect_identical(length(units), 110L)
  rec_make_batch_dir(s$dir, rec_groups(units, 11L), log = function(n, u) rec_batch_lines(n, u, mode = "fill", each = rec_fill_each))
  res <- rec_batch_main(s, SECTOR_FILL_STAGE, rec_one(s$dir, "one-detector-fill-1"))
  expect_identical(res$exit, 0L, info = paste(res$outcome, res$reason_class, res$message))
  expect_identical(res$outcome, "PASS")
  expect_true(all(file.exists(sector_record_paths(SECTOR_FILL_STAGE, file.path(s$out, "plans"), CONFIG_SECTOR$sector_stage_keys))))
  jobs <- rec_read_table(s, SECTOR_FILL_STAGE)
  expect_identical(nrow(jobs), 110L)
  expect_true(all(jobs$fill_n_refetched == 2))
  expect_true(all(jobs$fill_state == "ok"))
  gate <- rec_read_table(s, SECTOR_FILL_STAGE, which = "gate")
  expect_identical(gate$outcome[gate$part == "results" & gate$kind == "judged"], "PASS")
  expect_equal(as.numeric(gate$value[gate$part == "stars_refetched"]), 220)
  expect_equal(as.numeric(gate$value[gate$part == "refetch_failed"]), 0)
  expect_equal(as.numeric(gate$value[gate$part == "refetch_usable"]), 0)
})

test_that("a recorded fill whose search counts differ from the committed job table is FAIL, with the count named in the line the recorder reads", {
  s <- rec_batch_setup(stage1_table = FALSE)
  units <- rec_fill_units()
  each <- function(u) utils::modifyList(rec_fill_each(u), list(res = if (u == 50L) rec_res(n_ok = 199L, n_err = 1L) else rec_res())) # one search now has an error where stage 1 had none
  rec_make_batch_dir(s$dir, rec_groups(units, 11L), log = function(n, u) rec_batch_lines(n, u, mode = "fill", each = each))
  expect_match(paste(readLines(file.path(s$dir, "batch-5.log")), collapse = "\n"), "\"results_compute_mismatch\":2", fixed = TRUE) # visible in the log line
  res <- rec_batch_main(s, SECTOR_FILL_STAGE, rec_one(s$dir, "one-detector-fill-1"))
  expect_identical(res$exit, 1L)
  expect_identical(res$outcome, "FAIL")
  expect_match(res$reason_class, "compute_mismatch", fixed = TRUE)
})

test_that("a fill unit left INDETERMINATE (a star fetched again was not ok) reaches the recorder as INDETERMINATE with that reason, and a re-run of that unit cures it", {
  s <- rec_batch_setup(stage1_table = FALSE)
  units <- rec_fill_units()
  each <- function(u) utils::modifyList(rec_fill_each(u), if (u == 60L) list(fill = rec_fill_res("indeterminate", failed = 2L)) else list())
  rec_make_batch_dir(s$dir, rec_groups(units, 11L), log = function(n, u) rec_batch_lines(n, u, mode = "fill", each = each))
  res <- rec_batch_main(s, SECTOR_FILL_STAGE, rec_one(s$dir, "one-detector-fill-1"), extra = "--dry-run")
  expect_identical(res$exit, 3L)
  expect_identical(res$outcome, "INDETERMINATE")
  expect_match(res$reason_class, "refetch_not_ok", fixed = TRUE)
  fix <- file.path(s$out, "rerun")
  rec_make_batch_dir(fix, rec_groups(60L), log = function(n, u) rec_batch_lines(n, u, mode = "fill", each = rec_fill_each, when = "2026-12-31"))
  res2 <- rec_batch_main(s, SECTOR_FILL_STAGE, c(rec_one(s$dir, "one-detector-fill-1"), rec_one(fix, "one-detector-fill-2")))
  expect_identical(res2$exit, 0L, info = paste(res2$outcome, res2$reason_class, res2$message))
})

# ---- last review round: bytes known to be nothing, unread batches, the tables a chunk counted, the run log of batches ----------------------
rec_judged_row <- function(gate, part) gate[gate$part == part & gate$kind == "judged", ]

test_that("an attempt known to have uploaded nothing counts 0 bytes (a unit that printed nothing, a fill unit that stopped); an unknown stays NA", {
  jl <- rec_chunk_list()
  d <- rec_copy_tab(1:4)
  d$unit_state <- "reported"
  d$read_state <- "ok"
  d$fill_state <- NA_character_
  d$upload_status[2L] <- NA # the fill unit stopped: its fill line says indeterminate, and no upload line follows
  d$readback_state[2L] <- NA
  d$upload_bytes[2L] <- NA
  d$fill_state[2L] <- "indeterminate"
  d$upload_status[3L] <- NA # a compute line and no upload line: the upload may have happened before the log ended
  d$upload_bytes[3L] <- NA
  d$unit_state[4L] <- "not_reported"
  d$upload_status[4L] <- NA
  d$upload_bytes[4L] <- NA
  expect_equal(sector_copy_table(d, jl)$bytes, c(1e6, 0, NA, 0))
  d$read_state[2L] <- "log_rejected" # a log that was not read says nothing
  expect_true(is.na(sector_copy_table(d, jl)$bytes[2L]))
})

test_that("a fill unit left INDETERMINATE and run again uploaded nothing the first time: a later chunk's size is not undecided for orphan_bytes_unknown", {
  s <- rec_batch_setup()
  units <- rec_fill_units()
  each <- function(u) utils::modifyList(rec_fill_each(u), if (u == 60L) list(fill = rec_fill_res("indeterminate", failed = 2L)) else list())
  rec_make_batch_dir(s$dir, rec_groups(units, 11L), log = function(n, u) rec_batch_lines(n, u, mode = "fill", each = each))
  fix <- file.path(s$out, "rerun")
  rec_make_batch_dir(fix, rec_groups(60L), log = function(n, u) rec_batch_lines(n, u, mode = "fill", each = rec_fill_each, when = "2026-12-31"))
  rf <- rec_batch_main(s, SECTOR_FILL_STAGE, c(rec_one(s$dir, "one-detector-fill-1"), rec_one(fix, "one-detector-fill-2")))
  expect_identical(rf$exit, 0L, info = paste(rf$outcome, rf$reason_class, rf$message))
  fill_jobs <- rec_read_table(s, SECTOR_FILL_STAGE)
  first <- fill_jobs$job == 60L & fill_jobs$label == "one-detector-fill-1"
  expect_identical(sum(first), 1L)
  expect_identical(fill_jobs$fill_state[first], "indeterminate")
  expect_equal(sector_copy_table(fill_jobs, rec_chunk_list())$bytes[first], 0)
  c1 <- file.path(s$out, "chunk1")
  rec_make_batch_dir(c1, rec_groups(rec_chunk1()))
  g <- rec_batch_main(s, rec_cam(), rec_one(c1, "one-camera-1"), chunk = 1L)
  size <- rec_judged_row(rec_read_table(s, rec_cam(), 1L, "gate"), "size")
  expect_false(grepl("orphan_bytes_unknown", size$reason_class, fixed = TRUE))
  expect_identical(size$outcome, "PASS", info = size$reason_class)
  expect_identical(g$exit, 0L, info = paste(g$outcome, g$reason_class, g$message))
})

test_that("unread batches: the size rule names them undecided and a known part over the bound is still FAIL", {
  jl <- rec_chunk_list()
  cam <- jl$job[jl$stage == rec_cam() & jl$chunk == 1L][1:10]
  chunk <- rec_copy_tab(cam)
  prior <- list(stage1 = rec_stage1_table(), missing = character())
  none <- rec_size_gate(chunk, cam, prior = prior, unread_batches = 0L)
  expect_identical(rec_judged(none, "size"), "PASS")
  expect_equal(as.numeric(rec_value(none, "unread_batches")), 0)
  one <- rec_size_gate(chunk, cam, prior = prior, unread_batches = 1L)
  expect_identical(rec_judged(one, "size"), "INDETERMINATE")
  expect_match(one$table$reason_class[one$table$part == "size" & one$table$kind == "judged"], "unread_batch", fixed = TRUE)
  expect_equal(as.numeric(rec_value(one, "unread_batches")), 1)
  # an earlier table that had unread batches counts as well
  earlier <- rec_size_gate(chunk, cam, prior = c(prior, list(unread = 2)), unread_batches = 0L)
  expect_identical(rec_judged(earlier, "size"), "INDETERMINATE")
  small <- utils::modifyList(rec_cfg(), list(sector_hf_free_private_gb = 1))
  over <- rec_size_gate(chunk, cam, cfg = small, prior = prior, unread_batches = 1L)
  expect_identical(rec_judged(over, "size"), "FAIL")
  # a table of one-unit jobs (stage 1) has no such row and is not touched
  expect_false("unread_batches" %in% rec_gate(rec_tab())$table$part)
})

test_that("the number of unread batches of a chunk survives into the size reading of the next chunk, read from the committed gate table", {
  s <- rec_batch_setup()
  jl <- rec_chunk_list()
  units <- rec_chunk1()
  rec_make_batch_dir(s$dir, rec_groups(units), has_log = function(n) n != 4L, job = rec_upload_ran) # the upload ran, so the lost log may hold files
  again <- file.path(s$out, "again")
  rec_make_batch_dir(again, rec_groups(rec_batch_units(units, 4L)), log = function(n, u) rec_batch_lines(n, u, when = "2026-12-31"))
  r1 <- rec_batch_main(s, rec_cam(), c(rec_one(s$dir, "one-camera-1"), rec_one(again, "one-camera-2")), chunk = 1L)
  expect_identical(r1$exit, 3L)
  expect_equal(as.numeric(rec_read_table(s, rec_cam(), 1L, "gate")$value[rec_read_table(s, rec_cam(), 1L, "gate")$part == "unread_batches"]), 1)
  second <- jl$job[jl$stage == rec_cam() & jl$chunk == 2L]
  d2 <- file.path(s$out, "chunk2")
  rec_make_batch_dir(d2, rec_groups(second))
  r2 <- rec_batch_main(s, rec_cam(), rec_one(d2, "one-camera-3"), chunk = 2L)
  gate2 <- rec_read_table(s, rec_cam(), 2L, "gate")
  expect_equal(as.numeric(gate2$value[gate2$part == "unread_batches"]), 0) # this chunk lost none
  size2 <- rec_judged_row(gate2, "size")
  expect_identical(size2$outcome, "INDETERMINATE") # the earlier chunk's lost log may hold files nobody counted
  expect_match(size2$reason_class, "unread_batch", fixed = TRUE)
  expect_identical(r2$exit, 3L)
})

test_that("--check of a chunk loads exactly the earlier tables it counted: a table added later does not break it, a changed or an absent counted table does", {
  s <- rec_batch_setup()
  st <- CONFIG_SECTOR$sector_stage_keys
  rec_make_batch_dir(s$dir, rec_groups(rec_chunk1()))
  res <- rec_batch_main(s, rec_cam(), rec_one(s$dir, "one-camera-1"), chunk = 1L)
  expect_identical(res$exit, 0L, info = paste(res$outcome, res$reason_class, res$message))
  gate <- rec_read_table(s, rec_cam(), 1L, "gate")
  expect_identical(gate$value[gate$part == "prior_tables"], "sector_one_detector_jobs.csv") # the names of the tables counted, a reported row
  expect_identical(gate$kind[gate$part == "prior_tables"], "reported")
  chk <- function() {
    sector_record_main(sector_record_args(c(paste0("--stage=", rec_cam()), "--chunk=1", "--check"), st), rec_ctx(s$out),
                       gh_fn = function(args) stop("no network in a test"))
  }
  expect_identical(chk()$exit, 0L)
  # the fill is recorded after the chunk: it was not counted, so the check is as before
  fill <- file.path(s$out, "fill")
  rec_make_batch_dir(fill, rec_groups(rec_fill_units(), 11L), log = function(n, u) rec_batch_lines(n, u, mode = "fill", each = rec_fill_each))
  rf <- rec_batch_main(s, SECTOR_FILL_STAGE, rec_one(fill, "one-detector-fill-1"))
  expect_identical(rf$exit, 0L, info = paste(rf$outcome, rf$reason_class, rf$message))
  after <- chk()
  expect_identical(after$exit, 0L, info = paste(after$reason_class, after$message))
  # the content of a counted table changes: found
  p1 <- file.path(s$out, "plans", "sector_one_detector_jobs.csv")
  t1 <- utils::read.csv(p1, stringsAsFactors = FALSE)
  t1$bytes[1L] <- t1$bytes[1L] + 1e9
  utils::write.csv(t1, p1, row.names = FALSE)
  expect_identical(chk()$exit, 1L)
  file.copy(file.path(project_root, "plans", "sector_one_detector_jobs.csv"), p1, overwrite = TRUE)
  expect_identical(chk()$exit, 0L)
  # a counted table that is gone: the check cannot decide
  unlink(p1)
  gone <- chk()
  expect_identical(gone$exit, 3L)
  expect_identical(gone$outcome, "INDETERMINATE")
})

test_that("the run log rows of a table of batches count the start-up and the setup once for each runner job, not once for each unit", {
  s <- rec_batch_setup()
  rec_make_batch_dir(s$dir, rec_groups(rec_chunk1()))
  res <- rec_batch_main(s, rec_cam(), rec_one(s$dir, "one-camera-1"), chunk = 1L)
  expect_identical(res$exit, 0L, info = paste(res$outcome, res$reason_class, res$message))
  rl <- utils::read.csv(file.path(s$out, "plans", "run_log.csv"))
  rl <- rl[rl$run == "one-camera-1", ]
  secs <- function(step) rl$seconds_sum[rl$step == step]
  expect_equal(secs("setup"), CONFIG_SECTOR$sector_max_runner_jobs * 80) # ten runner jobs, each with the 80 s its setup line printed
  expect_equal(secs("startup"), CONFIG_SECTOR$sector_max_runner_jobs * 63) # the wait, the restore and the build of a job: 3 + 40 + 20 s, once for all its units
  jobs <- rec_read_table(s, rec_cam(), 1L)
  expect_false(is.na(secs("job_total")))
  expect_equal(secs("job_total"), sum(sector_runner_jobs(jobs)$job_seconds))
  # the old tables of one-unit jobs are counted as they were
  one <- rec_tab()
  old <- sector_run_log_rows(one, "one-detector-1", 10L, "2026-12-25T20:00:00Z", "abc123")
  expect_equal(old$seconds_sum[old$step == "setup"], sum(one$setup_seconds))
  expect_equal(old$seconds_sum[old$step == "startup"], sum(one$startup_seconds))
  expect_equal(old$seconds_sum[old$step == "startup"], 63 * nrow(one)) # each one-unit job pays its own start-up
})

# ---- fixes after review 18893 and 18871: a batch that never started, the run log total, a log with no result line ------------------------
test_that("a batch that never started (its record says no step ran) cannot have stored anything: 0 unread, still log_missing; a lost log of a finished batch counts 1", {
  s <- rec_batch_setup()
  groups <- rec_groups(rec_chunk1())
  rec_make_batch_dir(s$dir, groups, has_log = function(n) n != 4L, job = function(n, j) if (n == 4L) rec_never_started(n, j) else j)
  r <- sector_run_read(s$dir, "one-camera-1", rec_chunk_list())
  expect_identical(r$problem, "log_missing")
  expect_identical(r$unread, 0L)
  expect_match(r$detail, "batch 4", fixed = TRUE)
  lost <- file.path(s$out, "lost")
  rec_make_batch_dir(lost, groups, has_log = function(n) n != 4L, job = rec_upload_ran)
  expect_identical(sector_run_read(lost, "one-camera-1", rec_chunk_list())$unread, 1L) # finished, log lost: it may have uploaded
  bad <- file.path(s$out, "bad")
  rec_make_batch_dir(bad, groups, log = function(n, u) if (n == 4L) "no tagged line at all" else rec_batch_lines(n, u), job = rec_upload_ran)
  expect_identical(sector_run_read(bad, "one-camera-1", rec_chunk_list())$unread, 1L) # a rejected log still counts
  # through the recorder: a re-run covers the units of the never-started batch and nothing is left unread, so the size is decided
  again <- file.path(s$out, "again")
  rec_make_batch_dir(again, rec_groups(rec_batch_units(rec_chunk1(), 4L)), log = function(n, u) rec_batch_lines(n, u, when = "2026-12-31"))
  res <- rec_batch_main(s, rec_cam(), c(rec_one(s$dir, "one-camera-1"), rec_one(again, "one-camera-2")), chunk = 1L)
  gate <- rec_read_table(s, rec_cam(), 1L, "gate")
  expect_equal(as.numeric(gate$value[gate$part == "unread_batches"]), 0)
  expect_identical(rec_judged_row(gate, "size")$outcome, "PASS", info = paste(res$outcome, res$reason_class))
})

test_that("the run log total of a table of batches is empty when any runner job of the label has unknown seconds, never a partial sum", {
  s <- rec_batch_setup()
  rec_make_batch_dir(s$dir, rec_groups(rec_chunk1()))
  res <- rec_batch_main(s, rec_cam(), rec_one(s$dir, "one-camera-1"), chunk = 1L)
  expect_identical(res$exit, 0L)
  jobs <- rec_read_table(s, rec_cam(), 1L)
  whole <- sector_run_log_rows(jobs, "one-camera-1", 10L, "2026-12-31T20:00:00Z", "abc123")
  expect_false(is.na(whole$seconds_sum[whole$step == "job_total"]))
  jobs$search_seconds[1L] <- NA # one unit of one runner job has unknown seconds
  part <- sector_run_log_rows(jobs, "one-camera-1", 10L, "2026-12-31T20:00:00Z", "abc123")
  expect_true(is.na(part$seconds_sum[part$step == "job_total"]))
  expect_true(anyNA(sector_runner_jobs(jobs)$job_seconds)) # the runner jobs themselves are unchanged
  expect_false(all(is.na(sector_runner_jobs(jobs)$job_seconds)))
})

test_that("a finished batch log with no result line is log_rejected, names the batch and says it has no setup line; it counts as unread unless the record shows the upload did not run", {
  s <- rec_batch_setup()
  groups <- rec_groups(rec_chunk1())
  empty <- function(n, u) if (n == 4L) c("2026-12-30T10:00:00.1234567Z setup failed") else rec_batch_lines(n, u)
  read_with <- function(job, name) {
    d <- file.path(s$out, name)
    rec_make_batch_dir(d, groups, log = empty, job = function(n, j) if (n == 4L) job(n, j) else j)
    sector_run_read(d, "one-camera-1", rec_chunk_list())
  }
  ran <- read_with(rec_upload_ran, "ran")
  expect_identical(ran$problem, "log_rejected")
  expect_identical(ran$unread, 1L)
  expect_match(ran$detail, "batch 4.*no setup line")
  expect_true(all(sector_batch_columns() %in% names(ran$tab)))
  expect_identical(read_with(rec_upload_skipped, "skipped")$unread, 0L)
  expect_identical(read_with(rec_upload_absent, "absent")$unread, 0L)
  expect_identical(read_with(function(n, j) { j$steps <- NULL; j }, "nosteps")$unread, 1L) # no steps field: unknown, counted
  expect_identical(read_with(rec_upload_skipped, "skipped2")$problem, "log_rejected")
  # every batch of the run like that: still a table with the batch columns
  all_bad <- file.path(s$out, "allbad")
  rec_make_batch_dir(all_bad, groups, log = function(n, u) "setup failed", job = rec_upload_ran)
  r <- sector_run_read(all_bad, "one-camera-1", rec_chunk_list())
  expect_identical(nrow(r$tab), 0L)
  expect_true(all(sector_batch_columns() %in% names(r$tab)))
  expect_identical(r$unread, length(groups) * 1L)
})

# ---- fixes after review 18929 and 18928: the run log total beside a lost log, a lost log of a batch whose upload did not run -----------------
test_that("the run log total of a label is empty when any of its batches that ran was never read, also when another label cured its units; a batch that never started leaves it a number", {
  groups <- rec_groups(rec_chunk1())
  total <- function(s, label) {
    rl <- utils::read.csv(file.path(s$out, "plans", "run_log.csv"))
    rl$seconds_sum[rl$run == label & rl$step == "job_total"]
  }
  again <- function(s) {
    d <- file.path(s$out, "again")
    rec_make_batch_dir(d, rec_groups(rec_batch_units(rec_chunk1(), 4L)), log = function(n, u) rec_batch_lines(n, u, when = "2026-12-31"))
    d
  }
  # the log of a finished batch is lost and a re-run under another label covers its units
  s <- rec_batch_setup()
  rec_make_batch_dir(s$dir, groups, has_log = function(n) n != 4L, job = rec_upload_ran)
  rec_batch_main(s, rec_cam(), c(rec_one(s$dir, "one-camera-1"), rec_one(again(s), "one-camera-2")), chunk = 1L)
  expect_length(total(s, "one-camera-1"), 1L)
  expect_true(is.na(total(s, "one-camera-1"))) # the seconds of batch 4 are unknown: a partial sum is never shown
  expect_false(is.na(total(s, "one-camera-2")))
  # the same when the batch was stopped before its upload: it stored nothing, but it used seconds nobody read; its log lost, then rejected
  for (rejected in c(FALSE, TRUE)) {
    s3 <- rec_batch_setup()
    rec_make_batch_dir(s3$dir, groups, has_log = function(n) rejected || n != 4L,
                       log = function(n, u) if (n == 4L) "setup failed" else rec_batch_lines(n, u),
                       job = function(n, j) if (n == 4L) rec_upload_skipped(n, j) else j)
    rec_batch_main(s3, rec_cam(), c(rec_one(s3$dir, "one-camera-1"), rec_one(again(s3), "one-camera-2")), chunk = 1L)
    expect_true(is.na(total(s3, "one-camera-1")))
    expect_false(is.na(total(s3, "one-camera-2")))
  }
  # a batch that never started used no seconds: the total stays a number
  s2 <- rec_batch_setup()
  rec_make_batch_dir(s2$dir, groups, has_log = function(n) n != 4L, job = function(n, j) if (n == 4L) rec_never_started(n, j) else j)
  rec_batch_main(s2, rec_cam(), c(rec_one(s2$dir, "one-camera-1"), rec_one(again(s2), "one-camera-2")), chunk = 1L)
  expect_false(is.na(total(s2, "one-camera-1")))
  expect_false(is.na(total(s2, "one-camera-2")))
})

test_that("a lost log of a batch whose upload step did not run adds 0 to unread, as a rejected log does, and stays log_missing; a record with no step list counts 1", {
  s <- rec_batch_setup()
  groups <- rec_groups(rec_chunk1())
  lost <- function(job, name) {
    d <- file.path(s$out, name)
    rec_make_batch_dir(d, groups, has_log = function(n) n != 4L, job = function(n, j) if (n == 4L) job(n, j) else j)
    sector_run_read(d, "one-camera-1", rec_chunk_list())
  }
  skipped <- lost(rec_upload_skipped, "skipped")
  expect_identical(skipped$problem, "log_missing")
  expect_identical(skipped$unread, 0L)
  expect_identical(lost(rec_upload_absent, "absent")$unread, 0L)
  expect_identical(lost(rec_upload_ran, "ran")$unread, 1L)
  expect_identical(lost(function(n, j) { j$steps <- NULL; j }, "nosteps")$unread, 1L)
})

test_that("a chunk and the fill whose batch logs have no result line are INDETERMINATE through the recorder, with no R error", {
  s <- rec_batch_setup()
  rec_make_batch_dir(s$dir, rec_groups(rec_chunk1()), log = function(n, u) "setup failed", job = rec_upload_ran)
  res <- rec_batch_main(s, rec_cam(), rec_one(s$dir, "one-camera-1"), chunk = 1L, extra = "--dry-run")
  expect_identical(res$exit, 3L, info = paste(res$outcome, res$reason_class, res$message))
  expect_identical(res$outcome, "INDETERMINATE")
  expect_match(res$reason_class, "log_rejected", fixed = TRUE)
  sf <- rec_batch_setup(stage1_table = FALSE)
  rec_make_batch_dir(sf$dir, rec_groups(rec_fill_units(), 11L), log = function(n, u) "setup failed", job = rec_upload_ran)
  resf <- rec_batch_main(sf, SECTOR_FILL_STAGE, rec_one(sf$dir, "one-detector-fill-1"), extra = "--dry-run")
  expect_identical(resf$exit, 3L, info = paste(resf$outcome, resf$reason_class, resf$message))
  expect_identical(resf$outcome, "INDETERMINATE")
  expect_match(resf$reason_class, "log_rejected", fixed = TRUE)
})

# ---- plan 0054: the closing of the one-camera stage (scripts/record_sector_gate.R --stage=one_camera --close) ----------------------------
# The plans folder of stage 1 and the five recorded chunks of stage 2 (made-up batch logs, recorded by the recorder itself) is built once and
# copied for each test. The held numbers below are made up and written to a file in a temporary folder, as the real ones are kept in one.
cl_cache <- new.env()
cl_n_chunks <- function() max(rec_chunk_list()$chunk[rec_chunk_list()$stage == rec_cam()])
# the starts of all three stages: one for every chunk of every stage (2 + 6 + 25 = 33 at 80 units a chunk)
cl_n_starts <- function() nrow(unique(rec_chunk_list()[c("stage", "chunk")]))
cl_record_chunk <- function(out, k, label, log = function(n, u) rec_batch_lines(n, u)) {
  jl <- rec_chunk_list()
  units <- jl$job[jl$stage == rec_cam() & jl$chunk == k]
  dir <- file.path(out, paste0("saved-", label))
  rec_make_batch_dir(dir, rec_groups(units), log = log)
  utils::capture.output(res <- rec_batch_main(list(out = out, dir = dir), rec_cam(), rec_one(dir, label), chunk = k))
  unlink(dir, recursive = TRUE)
  res
}
cl_build <- function() {
  out <- tempfile("close-")
  dir.create(file.path(out, "plans"), recursive = TRUE)
  for (f in c("sector_one_detector_jobs.csv", "sector_one_detector_gate.csv")) file.copy(file.path(project_root, "plans", f), file.path(out, "plans", f))
  for (k in seq_len(cl_n_chunks())) {
    res <- cl_record_chunk(out, k, paste0("one-camera-", k))
    stopifnot(identical(res$exit, 0L))
  }
  out
}
cl_copy <- function(frame = parent.frame()) {
  if (is.null(cl_cache$out)) {
    cl_cache$out <- cl_build()
    withr::defer(unlink(cl_cache$out, recursive = TRUE), envir = testthat::teardown_env())
  }
  out <- withr::local_tempdir(.local_envir = frame)
  file.copy(file.path(cl_cache$out, intersect(c("plans", "data"), list.files(cl_cache$out))), out, recursive = TRUE)
  out
}
cl_plans <- function(out) file.path(out, "plans")
cl_paths <- function(out) sector_close_paths(rec_cam(), cl_plans(out), CONFIG_SECTOR$sector_stage_keys)
cl_write_readings <- function(out, tbl = rd_table()) {
  # the way the timing script writes it (sector_index_readings_write(): no quotes, empty for NA), so the reader's types hold
  utils::write.csv(tbl, cl_paths(out)[["readings"]], row.names = FALSE, quote = FALSE, na = "")
}
cl_chunk_tables <- function(out) {
  dplyr::bind_rows(lapply(seq_len(cl_n_chunks()), function(k) {
    utils::read.csv(sector_record_paths(rec_cam(), cl_plans(out), CONFIG_SECTOR$sector_stage_keys, chunk = k)[["jobs"]], stringsAsFactors = FALSE)
  }))
}
# the made-up held inputs: a file in a temporary folder, read by the same reader the script uses
cl_held <- function(limit = 31L, reserve = 5L, frame = parent.frame()) {
  p <- file.path(withr::local_tempdir(.local_envir = frame), "inputs.csv")
  writeLines(c(paste(SECTOR_INPUT_FIELDS, collapse = ","), sprintf("concurrent_job_limit,%d,READ,a made-up page,2026-12-24", limit),
               sprintf("job_reserve,%d,DECIDED,made-up,2026-12-24", reserve)), p)
  sector_read_inputs(p)
}
cl_no_held <- function() list(state = "absent", limit = NA_real_, reserve = NA_real_, limit_incomplete = FALSE)
# the budget W that lets `rounds` rounds of the median job of the made-up chunks through, and no more
cl_wall <- function(out, rounds) rounds * sector_item1_round_seconds(cl_chunk_tables(out), CONFIG_SECTOR$sector_shards_per_job)$seconds / 3600 + 0.01
cl_close <- function(out, held = cl_held(frame = parent.frame()), extra = character(), cfg = list(), now = as.POSIXct("2027-01-05 12:00:00", tz = "UTC")) {
  ctx <- rec_ctx(out)
  ctx$held <- held
  ctx$cfg <- utils::modifyList(ctx$cfg, cfg)
  opts <- sector_record_args(c("--stage=one_camera", "--close", extra), CONFIG_SECTOR$sector_stage_keys)
  txt <- utils::capture.output(res <- sector_record_main(opts, ctx, gh_fn = function(args) stop("no network in a test"), now = now))
  c(res, list(text = txt))
}
cl_read <- function(out, which) utils::read.csv(cl_paths(out)[[which]], stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
cl_judged <- function(gate, part) gate$outcome[gate$part == part & gate$kind == "judged"]
cl_value <- function(gate, part) gate$value[gate$part == part & gate$kind == "reported"]

test_that("the closing mode's arguments: the one-camera stage only, no run, no folder, no chunk, no cap; the other stages say why", {
  st <- CONFIG_SECTOR$sector_stage_keys
  ok <- sector_record_args(c("--stage=one_camera", "--close"), st)
  expect_null(ok$usage_error)
  expect_identical(ok$mode, "close")
  expect_false(ok$check)
  expect_true(sector_record_args(c("--stage=one_camera", "--close", "--check", "--dry-run", "--out=/x"), st)$check)
  for (bad in list(c("--stage=one_detector", "--close"), c(paste0("--stage=", SECTOR_FILL_STAGE), "--close"), c("--stage=one_camera", "--close", "--run=1:a-1"),
                   c("--stage=one_camera", "--close", "--from-dir=/x:a-1"), c("--stage=one_camera", "--close", "--chunk=1"),
                   c("--stage=one_camera", "--close", "--max-parallel=4"), c("--stage=one_camera", "--close", "--save=/x"))) {
    expect_false(is.null(sector_record_args(bad, st)$usage_error), info = paste(bad, collapse = " "))
  }
  rest <- sector_record_args(c("--stage=rest_of_sector", "--close"), st)
  expect_match(rest$usage_error, "not built", fixed = TRUE) # the closing of the last stage is a later step
  # the other modes are as they were
  expect_false(is.null(sector_record_args(c("--stage=one_camera", "--check"), st)$usage_error)) # a chunk is still required without --close
  expect_identical(sector_record_args(c("--stage=one_camera", "--chunk=2", "--check"), st)$mode, "check")
  expect_identical(sector_record_args(c("--stage=one_detector", "--run=1:a-1"), st)$mode, "record")
  # through the main routine a usage error is exit 2 and nothing is written
  out <- withr::local_tempdir()
  ctx <- rec_ctx(out)
  res <- sector_record_main(sector_record_args(c("--stage=one_detector", "--close"), st), ctx, gh_fn = function(args) stop("no network in a test"))
  expect_identical(res$exit, 2L)
})

test_that("a stage is closed: every chunk's own reading, every unit accepted, the size over everything stored, item 1 and item 3; two tables are written", {
  out <- cl_copy()
  cl_write_readings(out)
  r <- cl_close(out, cfg = list(sector_wall_budget_hours = cl_wall(out, cl_n_starts())))
  expect_identical(r$exit, 0L, info = paste(r$outcome, r$reason_class, r$message))
  expect_identical(r$outcome, "PASS")
  p <- cl_paths(out)
  expect_identical(basename(unname(p)), c("sector_one_camera_close_gate.csv", "sector_one_camera_item1.csv", "sector_one_camera_readings.csv"))
  gate <- cl_read(out, "gate")
  expect_identical(names(gate), SECTOR_GATE_FIELDS) # the columns of the other gate tables
  for (k in seq_len(cl_n_chunks())) expect_identical(cl_judged(gate, paste0("chunk", k)), "PASS", info = k)
  for (part in c("units", "size", "item1", "item3_structural", "item3_partial_reading", "item3_partial_size")) expect_identical(cl_judged(gate, part), "PASS", info = part)
  expect_identical(cl_judged(gate, "item3"), "PARTIAL") # the index covers one camera: it neither passes nor blocks
  expect_identical(cl_judged(gate, "gate"), "PASS")
  item1 <- cl_read(out, "item1")
  expect_identical(names(item1), c("stage", "outcome", "reason_class", "time_vs_W", "read_date"))
  expect_identical(nrow(item1), 1L)
  expect_identical(unlist(item1[1L, ], use.names = FALSE), c("one_camera", "PASS", "ok", "AT_MOST_W", "2027-01-05"))
  # the size rule counts everything stored over the whole stage: stage 1's bytes and 436 units of 1e6 bytes uploaded
  expect_equal(as.numeric(cl_value(gate, "stored_bytes")), sum(rec_stage1_table()$bytes) + 436 * 1e6)
  # item 1's median: first runs of full runner jobs of the chunks (5 chunks of 10 jobs and 4 full jobs of the sixth: 436 = 5 x 80 + 4 x 8 + 4)
  expect_equal(as.numeric(cl_value(gate, "item1_first_full_jobs")), 54)
  expect_equal(as.numeric(cl_value(gate, "item1_starts")), 33) # 2 + 6 + 25 chunks: 110, 436 and 1,977 units at 80 a chunk
  # the hours the starts took, from the public times: 6 starts of 1,463 s (the first job 143 s before its first unit, the last read back 22 minutes after it)
  expect_equal(as.numeric(cl_value(gate, "stage2_hours_took")), round(cl_n_chunks() * 1463 / 3600, 2))
  expect_equal(as.numeric(cl_value(gate, "stage2_hours_took_all_units")), round(cl_n_chunks() * 1463 / 3600 / 436 * nrow(rec_chunk_list()), 2))
  expect_identical(cl_value(gate, "stage2_hours_basis"), "started_utc")
  expect_identical(cl_judged(gate, "gate"), r$outcome)
})

test_that("the largest read time is taken over the rounds that were read only: a Hub that refused one round does not hide the other four", {
  one_429 <- rd_rows("index", seconds = c(0.4, NA, 0.7, 0.3, 0.5), state = c("read", "hub_429", rep("read", 3L)))
  expect_equal(sector_close_max_seconds(one_429, "index"), 0.7)
  tab <- rbind(one_429, rd_rows("size_test", seconds = c(0.2, 0.9, 0.1, 0.3, 0.4)), rd_struct())
  expect_equal(sector_close_max_seconds(tab, "size_test"), 0.9)
  expect_equal(sector_close_max_seconds(tab, "index"), 0.7) # the rows of the other reading and of the structure checks are not in it
  # a round that was read and has no time is not a number to leave out
  expect_true(is.na(sector_close_max_seconds(rd_rows("index", seconds = c(0.4, NA, 0.7, 0.3, 0.5)), "index")))
  # no round was read, or no table: NA
  expect_true(is.na(sector_close_max_seconds(rd_rows("index", seconds = rep(NA_real_, 5L), state = rep("hub_unreachable", 5L)), "index")))
  expect_true(is.na(sector_close_max_seconds(NULL, "index")))
  expect_true(is.na(sector_close_max_seconds(data.frame(), "index")))
})

test_that("the closing refuses to overwrite, and a dry run reads and prints and writes nothing", {
  out <- cl_copy()
  cl_write_readings(out)
  cfg <- list(sector_wall_budget_hours = cl_wall(out, cl_n_starts()))
  dry <- cl_close(out, extra = "--dry-run", cfg = cfg)
  expect_identical(dry$exit, 0L)
  expect_false(any(file.exists(cl_paths(out)[c("gate", "item1")])))
  expect_true(any(grepl("GATE", dry$text, fixed = TRUE)))
  cl_close(out, cfg = cfg)
  before <- unname(tools::md5sum(cl_paths(out)[c("gate", "item1")]))
  again <- cl_close(out, cfg = cfg)
  expect_identical(again$exit, 2L)
  expect_identical(again$reason_class, "table_exists")
  expect_identical(unname(tools::md5sum(cl_paths(out)[c("gate", "item1")])), before)
})

test_that("a chunk that was not recorded makes the gate INDETERMINATE and names it; nothing is written", {
  out <- cl_copy()
  cl_write_readings(out)
  unlink(sector_record_paths(rec_cam(), cl_plans(out), CONFIG_SECTOR$sector_stage_keys, chunk = 3L))
  r <- cl_close(out, extra = "--dry-run", cfg = list(sector_wall_budget_hours = 1e6))
  expect_identical(r$exit, 3L)
  expect_identical(r$outcome, "INDETERMINATE")
  expect_match(r$reason_class, "chunk3", fixed = TRUE)
  expect_identical(cl_judged(r$table, "chunk3"), "INDETERMINATE")
  expect_identical(r$table$reason_class[r$table$part == "chunk3"], "chunk_not_recorded")
  expect_identical(cl_judged(r$table, "chunk2"), "PASS")
  expect_identical(cl_judged(r$table, "units"), "INDETERMINATE") # its units have no accepted copy in any table
  expect_match(r$table$reason_class[r$table$part == "size" & r$table$kind == "judged"], "earlier_chunk_not_recorded", fixed = TRUE)
  wrote <- cl_close(out, cfg = list(sector_wall_budget_hours = 1e6))
  expect_identical(wrote$exit, 3L)
  expect_false(any(file.exists(cl_paths(out)[c("gate", "item1")]))) # a close with an input missing is not recorded: it could not be written again
  expect_match(wrote$message, "nothing is written", fixed = TRUE)
})

test_that("a chunk's own FAIL stays a FAIL at the gate, and a unit that failed its upload is not accepted", {
  out <- cl_copy()
  cl_write_readings(out)
  p5 <- sector_record_paths(rec_cam(), cl_plans(out), CONFIG_SECTOR$sector_stage_keys, chunk = cl_n_chunks())
  unlink(p5)
  failed <- FALSE
  bad_log <- function(n, u) {
    lines <- rec_batch_lines(n, u)
    if (n == 1L) {
      at <- grep("\"upload_status\":\"uploaded\"", lines, fixed = TRUE)[1L]
      lines[at] <- sub("\"upload_status\":\"uploaded\"", "\"upload_status\":\"upload_failed\"", lines[at], fixed = TRUE)
      failed <<- !identical(lines[at], rec_batch_lines(n, u)[at])
    }
    lines
  }
  res <- cl_record_chunk(out, cl_n_chunks(), "one-camera-5b", log = bad_log)
  expect_true(failed) # the planted failure is in the log
  expect_identical(res$exit, 1L, info = paste(res$outcome, res$reason_class))
  r <- cl_close(out)
  expect_identical(r$exit, 1L)
  expect_identical(r$outcome, "FAIL")
  expect_identical(cl_judged(r$table, paste0("chunk", cl_n_chunks())), "FAIL")
  expect_false(identical(r$table$reason_class[r$table$part == paste0("chunk", cl_n_chunks()) & r$table$kind == "judged"], "chunk_gate_differs"))
  expect_identical(cl_judged(r$table, "units"), "FAIL")
  expect_identical(cl_judged(r$table, "chunk1"), "PASS") # the chunks that passed are not averaged into it, and it is not averaged into them
  expect_true(all(file.exists(cl_paths(out)[c("gate", "item1")]))) # a FAIL is recorded as it is
})

test_that("a unit whose rows say it did not report leaves the gate INDETERMINATE through its chunk and the units part", {
  out <- cl_copy()
  cl_write_readings(out)
  unlink(sector_record_paths(rec_cam(), cl_plans(out), CONFIG_SECTOR$sector_stage_keys, chunk = cl_n_chunks()))
  jl <- rec_chunk_list()
  units <- jl$job[jl$stage == rec_cam() & jl$chunk == cl_n_chunks()]
  res <- cl_record_chunk(out, cl_n_chunks(), "one-camera-5c", log = function(n, u) rec_batch_lines(n, u, skip = if (n == 1L) units[3L] else integer()))
  expect_identical(res$exit, 3L)
  r <- cl_close(out, cfg = list(sector_wall_budget_hours = 1e6))
  expect_identical(r$exit, 3L)
  expect_identical(r$outcome, "INDETERMINATE")
  expect_identical(cl_judged(r$table, "units"), "INDETERMINATE")
  expect_identical(cl_judged(r$table, paste0("chunk", cl_n_chunks())), "INDETERMINATE")
  expect_identical(cl_judged(r$table, "chunk1"), "PASS")
})

test_that("a chunk whose committed gate table is not what its committed jobs table gives is a FAIL with its own reason", {
  out <- cl_copy()
  cl_write_readings(out)
  p2 <- sector_record_paths(rec_cam(), cl_plans(out), CONFIG_SECTOR$sector_stage_keys, chunk = 2L)[["gate"]]
  g <- utils::read.csv(p2, stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
  g$value[g$part == "accepted_stars"] <- "1"
  utils::write.csv(g, p2, row.names = FALSE)
  r <- cl_close(out, cfg = list(sector_wall_budget_hours = 1e6))
  expect_identical(r$exit, 1L)
  expect_identical(cl_judged(r$table, "chunk2"), "FAIL")
  expect_identical(r$table$reason_class[r$table$part == "chunk2" & r$table$kind == "judged"], "chunk_gate_differs")
  expect_identical(cl_judged(r$table, "chunk1"), "PASS")
})

test_that("item 3 is judged from the readings table: a 429 or an unreachable Hub is INDETERMINATE, a round at the target is FAIL, no table is INDETERMINATE and not written", {
  cfg <- list(sector_wall_budget_hours = 1e6)
  out <- cl_copy()
  cl_write_readings(out, rbind(rd_rows("index", seconds = c(0.4, NA, 0.4, 0.4, 0.4), state = c("read", "hub_429", rep("read", 3L))), rd_rows("size_test"), rd_struct()))
  r <- cl_close(out, cfg = cfg)
  expect_identical(r$exit, 3L)
  expect_identical(cl_judged(r$table, "item3_partial_reading"), "INDETERMINATE")
  expect_match(r$table$reason_class[r$table$part == "item3_partial_reading"], "index_hub_429", fixed = TRUE)
  expect_true(all(file.exists(cl_paths(out)[c("gate", "item1")]))) # a measurement that was not decided is recorded
  out2 <- cl_copy()
  cl_write_readings(out2, rbind(rd_rows("index"), rd_rows("size_test", seconds = c(0.4, NA, 0.4, 0.4, CONFIG_SECTOR$sector_index_read_target_s),
                                                           state = c("read", "hub_unreachable", rep("read", 3L))), rd_struct()))
  r2 <- cl_close(out2, cfg = cfg)
  expect_identical(r2$exit, 1L) # the round at exactly the target fails the gate even beside an unreachable round
  expect_identical(cl_judged(r2$table, "item3_partial_size"), "FAIL")
  out3 <- cl_copy()
  r3 <- cl_close(out3, cfg = cfg) # no readings table at all
  expect_identical(r3$exit, 3L)
  expect_match(r3$reason_class, "readings_not_recorded", fixed = TRUE)
  expect_false(any(file.exists(cl_paths(out3)[c("gate", "item1")])))
  out4 <- cl_copy()
  cl_write_readings(out4, rbind(rd_rows("index"), rd_rows("size_test"), rd_struct(c(inside_prefix = "PASS", unique_paths = "FAIL", one_accepted_copy = "PASS", folder_entries = "PASS"))))
  expect_identical(cl_close(out4, cfg = cfg)$exit, 1L)
})

test_that("item 1 at the closing: the held number and the cap give the jobs at once, the outcome is a word, and a held input that cannot be read stops the recording", {
  out <- cl_copy()
  cl_write_readings(out)
  w <- cl_wall(out, cl_n_starts()) # 33 rounds: one for every start when ten jobs run at once
  # a held number above the cap: ten at once, 33 rounds, at most W
  expect_identical(cl_close(out, held = cl_held(31L, 5L), extra = "--dry-run", cfg = list(sector_wall_budget_hours = w))$outcome, "PASS")
  # a held number of 4 (8 minus 4): 95 rounds (3 + 1, then 3 x 5 + 2, then 3 x 24 + 2), above the same W
  low <- cl_close(out, held = cl_held(8L, 4L), extra = "--dry-run", cfg = list(sector_wall_budget_hours = w))
  expect_identical(low$outcome, "FAIL")
  expect_identical(cl_judged(low$table, "item1"), "FAIL")
  expect_identical(low$table$reason_class[low$table$part == "item1"], "wall_over_W")
  expect_identical(cl_value(low$table, "item1_time_vs_W"), "ABOVE_W")
  # a cap below the held number
  capped <- cl_close(out, held = cl_held(31L, 5L), extra = "--dry-run", cfg = list(sector_wall_budget_hours = w, sector_max_runner_jobs = 5L))
  expect_identical(capped$outcome, "FAIL") # five at once: more rounds than the 33 that W allows
  # no held input, an unreadable one, an incomplete one: INDETERMINATE with a reason class and no number, and nothing is written
  for (h in list(cl_no_held(), list(state = "unreadable", limit = NA_real_, reserve = NA_real_, limit_incomplete = FALSE),
                 list(state = "ok", limit = NA_real_, reserve = 5, limit_incomplete = TRUE))) {
    r <- cl_close(out, held = h, cfg = list(sector_wall_budget_hours = w))
    expect_identical(r$exit, 3L)
    expect_identical(cl_judged(r$table, "item1"), "INDETERMINATE")
    expect_false(grepl("[0-9]", r$table$reason_class[r$table$part == "item1"]))
    expect_identical(cl_value(r$table, "item1_time_vs_W"), "NOT_DECIDED")
    expect_false(any(file.exists(cl_paths(out)[c("gate", "item1")])))
  }
  expect_identical(cl_close(out, held = NULL, extra = "--dry-run")$exit, 3L) # no held list at all is no held input
})

test_that("the held number, the reserve and the hours derived from them reach no output, no file, no message and no result", {
  out <- cl_copy()
  cl_write_readings(out)
  held <- cl_held(31L, 5L)
  w <- cl_wall(out, cl_n_starts())
  r <- cl_close(out, held = held, cfg = list(sector_wall_budget_hours = w))
  expect_identical(r$exit, 0L)
  # the hours item 1 derives from the held number: 33 rounds of the median job
  hours <- sector_item1_one_camera_gate(sector_parallel_slots(held), utils::modifyList(rec_cfg(), list(sector_wall_budget_hours = w)),
                                        sector_item1_starts(rec_chunk_list(), CONFIG_SECTOR$sector_shards_per_job)$runner_jobs,
                                        sector_item1_round_seconds(cl_chunk_tables(out), CONFIG_SECTOR$sector_shards_per_job)$seconds)$private$hours
  expect_equal(hours, cl_n_starts() * sector_item1_round_seconds(cl_chunk_tables(out), CONFIG_SECTOR$sector_shards_per_job)$seconds / 3600)
  # everything the closing says or writes, in one folder, and the scan of the held keys with its made-up values
  scan <- withr::local_tempdir()
  writeLines(c(r$text, r$message, r$reason_class, capture.output(str(r))), file.path(scan, "output.txt"))
  for (f in c("gate", "item1")) file.copy(cl_paths(out)[[f]], file.path(scan, paste0(f, ".csv")))
  files <- list.files(scan)
  expect_identical(sort(files), c("gate.csv", "item1.csv", "output.txt"))
  values <- sector_held_values(held)
  expect_identical(sort(names(values)), c("concurrent_job_limit", "job_reserve", "usable_jobs"))
  expect_identical(sector_held_leaks(scan, files, values), character(0))
  text <- paste(unlist(lapply(file.path(scan, files), readLines)), collapse = "\n")
  expect_false(grepl(format(hours, digits = 7), text, fixed = TRUE)) # not the hours, in any of the figures that carry them
  expect_false(grepl("private", text, fixed = TRUE))
  expect_false(grepl("raw/", text, fixed = TRUE))
  # the scan can fail: the same files with the value written beside its key are found
  writeLines(c(readLines(file.path(scan, "output.txt")), "The reserve of jobs is 5."), file.path(scan, "output.txt"))
  expect_identical(length(sector_held_leaks(scan, files, values)), 1L)
  # a held input that is refused says so without the numbers it holds
  bad <- list(state = "ok", limit = 31, reserve = 31, limit_incomplete = FALSE)
  refused <- cl_close(out, held = bad, extra = "--dry-run")
  expect_identical(refused$exit, 3L)
  expect_false(grepl("31", paste(c(refused$text, refused$message, refused$reason_class), collapse = " "), fixed = TRUE))
})

test_that("a held number BELOW the cap: the hours, the rounds and the jobs at once it gives reach no output and no table, and no row reports them, in the record run, the dry run and --check", {
  out <- cl_copy()
  cl_write_readings(out)
  low <- cl_held(8L, 4L) # 8 minus 4: four jobs at once, below the cap of 10, so what is derived from it differs from every public figure
  w <- cl_wall(out, cl_n_starts())
  cfg <- list(sector_wall_budget_hours = w)
  starts <- sector_item1_starts(rec_chunk_list(), CONFIG_SECTOR$sector_shards_per_job)$runner_jobs
  round_s <- sector_item1_round_seconds(cl_chunk_tables(out), CONFIG_SECTOR$sector_shards_per_job)$seconds
  private <- sector_item1_one_camera_gate(sector_parallel_slots(low), utils::modifyList(rec_cfg(), cfg), starts, round_s)$private
  expect_equal(private$jobs_at_once, 4)
  expect_equal(sum(ceiling(starts / 4)), 95) # counted by hand: the starts of 10, 4, ... jobs, as the comment of the item 1 test has it
  expect_equal(private$rounds, 95)
  expect_equal(private$hours, 95 * round_s / 3600)
  expect_gt(private$hours, w) # it is a FAIL, ABOVE_W
  # every way the hours (and the rounds) could be written: 0 to 7 and 15 decimals, with and without the trailing zeros
  forms <- function(x) {
    f <- c(vapply(c(0:7, 15L), function(d) formatC(x, format = "f", digits = d), ""), format(x, digits = 7), format(x, digits = 15), as.character(x),
           vapply(0:7, function(d) as.character(round(x, d)), ""))
    trimmed <- ifelse(grepl(".", f, fixed = TRUE), sub("[.]$", "", sub("0+$", "", f)), f)
    unique(c(f, trimmed))
  }
  # a figure is found only as a whole number: not inside a longer number, and not as the whole-number part of a decimal
  has_whole <- function(x, text) grepl(paste0("(?<![0-9.])", gsub(".", "[.]", x, fixed = TRUE), "(?![0-9]|[.][0-9])"), text, perl = TRUE)
  expect_true(has_whole("30.12", "x,30.12") && has_whole("30", "is 30.") && has_whole("30", "30,AT_MOST_W"))
  expect_false(has_whole("30", "130 and 30.5 and 0.30 and 2030"))
  derived <- unique(c(forms(private$hours), forms(private$rounds)))
  expect_true(all(c(formatC(private$hours, format = "f", digits = 0), formatC(private$hours, format = "f", digits = 1), formatC(private$hours, format = "f", digits = 2)) %in% derived))
  found <- function(texts) derived[vapply(derived, function(x) any(has_whole(x, texts)), logical(1))]
  reported_parts <- c("stage_units", "item1_starts", "item1_first_full_jobs", "item1_round_seconds", "item1_time_vs_W", "stage2_hours_took", "stage2_hours_took_all_units",
                      "stage2_hours_basis", "stored_bytes", "orphan_bytes", "total_bytes", "lower_bound_bytes", "budget_bytes", "index_read_max_seconds", "size_test_read_max_seconds")
  everything <- function(res, files = character()) {
    c(res$text, res$message, res$reason_class, utils::capture.output(str(res)), unlist(lapply(res$table, as.character)), unlist(lapply(files, readLines)))
  }
  before <- list.files(out, recursive = TRUE)
  dry <- cl_close(out, held = low, extra = "--dry-run", cfg = cfg)
  expect_identical(dry$exit, 1L)
  expect_identical(list.files(out, recursive = TRUE), before) # a dry run writes nothing
  rec <- cl_close(out, held = low, cfg = cfg)
  expect_identical(rec$exit, 1L)
  written <- cl_paths(out)[c("gate", "item1")]
  expect_identical(sort(setdiff(list.files(out, recursive = TRUE), before)), sort(file.path("plans", basename(written)))) # the record run writes these two tables and nothing else
  chk <- cl_close(out, held = low, extra = "--check", cfg = cfg)
  expect_identical(chk$outcome, "FAIL")
  # the same held number read again does not move what was recorded: --check says the tables are as they were
  expect_false(grepl("item 1", chk$message, fixed = TRUE))
  gate <- cl_read(out, "gate")
  for (tbl in list(dry$table, rec$table, chk$table, gate)) {
    # the reported rows are exactly these fifteen: a new row for the rounds, the jobs at once or the hours of the held number fails here
    expect_identical(sort(unique(tbl$part[tbl$kind == "reported"])), sort(reported_parts))
  }
  expect_identical(cl_value(gate, "item1_time_vs_W"), "ABOVE_W") # the public words stay
  expect_equal(as.numeric(cl_value(gate, "item1_starts")), 33)
  expect_equal(as.numeric(cl_value(gate, "stage2_hours_took")), round(cl_n_chunks() * 1463 / 3600, 2))
  expect_identical(found(everything(dry)), character(0))
  expect_identical(found(everything(rec, written)), character(0))
  expect_identical(found(everything(chk)), character(0))
  expect_identical(found(unlist(lapply(written, readLines))), character(0))
  # the search can find: the hours written into the output are found, in each of the ways they might be written
  expect_identical(found(paste0("hours,", formatC(private$hours, format = "f", digits = 0))), formatC(private$hours, format = "f", digits = 0))
  expect_true(length(found(paste0("x ", format(private$hours, digits = 7)))) >= 1L)
})

test_that("--check recomputes from the committed tables: the same answer with and without the inputs file, item 1 compared where it can be recomputed", {
  out <- cl_copy()
  cl_write_readings(out)
  w <- cl_wall(out, cl_n_starts())
  cfg <- list(sector_wall_budget_hours = w)
  rec <- cl_close(out, held = cl_held(31L, 5L), cfg = cfg)
  expect_identical(rec$exit, 0L)
  with_file <- cl_close(out, held = cl_held(31L, 5L), extra = "--check", cfg = cfg)
  without <- cl_close(out, held = cl_no_held(), extra = "--check", cfg = cfg)
  expect_identical(with_file$exit, 0L, info = with_file$message)
  expect_identical(without$exit, 0L, info = without$message)
  expect_identical(with_file$outcome, without$outcome) # item 1 is read from its committed row when the file is absent
  expect_identical(with_file$outcome, "PASS")
  expect_identical(without$text, with_file$text)
  # an unreadable or incomplete file is as good as none for the same answer
  expect_identical(cl_close(out, held = list(state = "unreadable", limit = NA_real_, reserve = NA_real_, limit_incomplete = FALSE), extra = "--check", cfg = cfg)$exit, 0L)
  expect_identical(cl_close(out, held = NULL, extra = "--check", cfg = cfg)$exit, 0L)
  # a different held number, where the file can be read, gives a different item 1: the tables differ from the recomputation
  moved <- cl_close(out, held = cl_held(8L, 4L), extra = "--check", cfg = cfg)
  expect_identical(moved$exit, 1L)
  expect_match(moved$message, "item 1", fixed = TRUE)
  expect_false(any(grepl("[0-9]+ rounds|jobs at once", c(moved$text, moved$message))))
  # the committed item 1 row altered: the gate table no longer equals the recomputation, with or without the file
  it <- cl_paths(out)[["item1"]]
  d <- cl_read(out, "item1")
  d$outcome <- "FAIL"
  utils::write.csv(d, it, row.names = FALSE)
  expect_identical(cl_close(out, held = cl_no_held(), extra = "--check", cfg = cfg)$exit, 1L)
  expect_identical(cl_close(out, held = cl_held(31L, 5L), extra = "--check", cfg = cfg)$exit, 1L)
  d$outcome <- "PASS"
  utils::write.csv(d, it, row.names = FALSE)
  expect_identical(cl_close(out, held = cl_no_held(), extra = "--check", cfg = cfg)$exit, 0L)
  # the committed gate table altered
  g <- cl_read(out, "gate")
  g$outcome[g$part == "size"] <- "FAIL"
  utils::write.csv(g, cl_paths(out)[["gate"]], row.names = FALSE)
  expect_identical(cl_close(out, held = cl_no_held(), extra = "--check", cfg = cfg)$exit, 1L)
})

test_that("--check cannot read a table that is gone: exit 3, naming it", {
  out <- cl_copy()
  cl_write_readings(out)
  cfg <- list(sector_wall_budget_hours = cl_wall(out, cl_n_starts()))
  expect_identical(cl_close(out, extra = "--check", cfg = cfg)$exit, 3L) # nothing was recorded yet
  cl_close(out, cfg = cfg)
  unlink(cl_paths(out)[["item1"]])
  r <- cl_close(out, extra = "--check", cfg = cfg)
  expect_identical(r$exit, 3L)
  expect_match(r$message, "sector_one_camera_item1.csv", fixed = TRUE)
  out2 <- cl_copy()
  cl_write_readings(out2)
  cfg2 <- list(sector_wall_budget_hours = cl_wall(out2, cl_n_starts()))
  cl_close(out2, cfg = cfg2)
  unlink(sector_record_paths(rec_cam(), cl_plans(out2), CONFIG_SECTOR$sector_stage_keys, chunk = 2L))
  r2 <- cl_close(out2, extra = "--check", cfg = cfg2)
  expect_identical(r2$exit, 3L)
  unlink(cl_paths(out2)[["readings"]])
  expect_identical(cl_close(out2, extra = "--check")$exit, 3L)
})

test_that("the size rule at the closing counts everything stored, over the whole stage, and a stage over the budget is FAIL", {
  out <- cl_copy()
  cl_write_readings(out)
  small <- cl_close(out, extra = "--dry-run", cfg = list(sector_wall_budget_hours = 1e6, sector_hf_free_private_gb = 1))
  expect_identical(cl_judged(small$table, "size"), "FAIL")
  expect_match(small$table$reason_class[small$table$part == "size" & small$table$kind == "judged"], "over_budget", fixed = TRUE)
  expect_identical(small$outcome, "FAIL")
  # an earlier chunk's table that nobody wrote is not a smaller store, it is not decided (the size part names it)
  expect_equal(as.numeric(cl_value(small$table, "stored_bytes")), sum(rec_stage1_table()$bytes) + 436 * 1e6)
})

# ---- plan 0054 review round: the readings table the closing reads, the exit codes, the size rule ----------------------------------------------
test_that("a readings table that is there but unusable counts as absent: nothing is written (exit 3), and a later close with a good file succeeds", {
  out <- cl_copy()
  p <- cl_paths(out)[["readings"]]
  cfg <- list(sector_wall_budget_hours = cl_wall(out, cl_n_starts()))
  good <- rd_table()
  with_col <- function(f) {
    x <- good
    f(x)
  }
  unusable <- list(
    "an empty file" = function() file.create(p),
    "a column missing" = function() cl_write_readings(out, good[, setdiff(names(good), "n_expected")]),
    "text where a time is" = function() cl_write_readings(out, with_col(function(x) {
      x$seconds <- as.character(x$seconds)
      x$seconds[1L] <- "fast"
      x
    })),
    "a round missing" = function() cl_write_readings(out, good[-2L, ]),
    "a state that is not one of the five" = function() cl_write_readings(out, with_col(function(x) {
      x$state[1L] <- "whatever"
      x
    })),
    "a time on a round that was not read" = function() cl_write_readings(out, with_col(function(x) {
      x$state[2L] <- "hub_429"
      x
    })),
    "a read round with no unit" = function() cl_write_readings(out, with_col(function(x) {
      x$unit[3L] <- NA_integer_
      x
    })))
  for (nm in names(unusable)) {
    unusable[[nm]]()
    expect_true(file.exists(p), info = nm)
    r <- cl_close(out, cfg = cfg)
    expect_identical(r$exit, 3L, info = nm)
    expect_identical(r$outcome, "INDETERMINATE", info = nm)
    expect_identical(r$table$reason_class[r$table$part == "item3_partial_reading"], "readings_unreadable", info = nm)
    expect_false(any(file.exists(cl_paths(out)[c("gate", "item1")])), info = nm) # nothing was recorded: it could not be written again
    expect_match(r$message, "readings", fixed = TRUE, info = nm)
    expect_identical(cl_close(out, extra = "--dry-run", cfg = cfg)$exit, 3L, info = nm)
  }
  cl_write_readings(out) # the good file, over the bad one
  ok <- cl_close(out, cfg = cfg)
  expect_identical(ok$exit, 0L, info = paste(ok$outcome, ok$reason_class, ok$message))
  expect_true(all(file.exists(cl_paths(out)[c("gate", "item1")])))
  expect_identical(cl_judged(ok$table, "item3_partial_reading"), "PASS")
})

test_that("a measurement that was made and not decided (the Hub unreachable, HTTP 429) is a real result: recorded, exit 3, not an absent input", {
  cfg <- list(sector_wall_budget_hours = 1e6)
  for (st in c("hub_unreachable", "hub_429")) {
    out <- cl_copy()
    cl_write_readings(out, rbind(rd_rows("index", seconds = c(0.4, NA, 0.4, 0.4, 0.4), state = c("read", st, rep("read", 3L))), rd_rows("size_test"), rd_struct()))
    r <- cl_close(out, cfg = cfg)
    expect_identical(r$exit, 3L, info = st)
    expect_identical(r$table$reason_class[r$table$part == "item3_partial_reading"], paste0("index_", st), info = st)
    expect_true(all(file.exists(cl_paths(out)[c("gate", "item1")])), info = st)
    expect_identical(cl_judged(cl_read(out, "gate"), "gate"), "INDETERMINATE", info = st)
  }
  # a read that failed while the Hub answered is a real result too, with no star known (the reader met an index it could not read)
  out <- cl_copy()
  failed <- rd_rows("index", seconds = rep(NA_real_, 5L), state = rep("read_error", 5L), n_points = rep(NA_real_, 5L), n_expected = rep(NA_real_, 5L))
  failed$tic_id <- NA_character_
  failed$unit <- NA_integer_
  cl_write_readings(out, rbind(failed, rd_rows("size_test"), rd_struct()))
  r <- cl_close(out, cfg = cfg)
  expect_identical(r$exit, 1L)
  expect_identical(cl_judged(r$table, "item3_partial_reading"), "FAIL")
  expect_true(all(file.exists(cl_paths(out)[c("gate", "item1")]))) # a FAIL is recorded as it is
})

test_that("ten rounds that were all read must be of ten different units: a unit twice is INDETERMINATE with its own reason, and is recorded", {
  out <- cl_copy()
  same <- rbind(rd_rows("index"), transform(rd_rows("size_test"), unit = rd_rows("index")$unit), rd_struct())
  cl_write_readings(out, same)
  r <- cl_close(out, cfg = list(sector_wall_budget_hours = 1e6))
  expect_identical(r$exit, 3L)
  expect_identical(r$table$reason_class[r$table$part == "item3_partial_reading"], "readings_units_not_distinct")
  expect_identical(cl_judged(r$table, "item3_partial_size"), "INDETERMINATE")
  expect_true(all(file.exists(cl_paths(out)[c("gate", "item1")])))
})

test_that("nothing is written because an input is missing: the exit is always 3, also beside a measured FAIL, which is still printed; a dry run keeps the outcome's code", {
  cfg <- list(sector_wall_budget_hours = 1e6)
  slow <- rbind(rd_rows("index"), rd_rows("size_test", seconds = c(0.4, 0.4, 3, 0.4, 0.4)), rd_struct())
  # the held input is missing
  out <- cl_copy()
  cl_write_readings(out, slow)
  r <- cl_close(out, held = cl_no_held(), cfg = cfg)
  expect_identical(r$outcome, "FAIL") # the measured FAIL is not hidden
  expect_identical(r$exit, 3L)
  expect_true(any(grepl("GATE (one_camera closing): FAIL", r$text, fixed = TRUE)))
  expect_true(any(grepl("item3_partial_size +FAIL", r$text)))
  expect_match(r$message, "nothing is written", fixed = TRUE)
  expect_false(any(file.exists(cl_paths(out)[c("gate", "item1")])))
  dry <- cl_close(out, held = cl_no_held(), extra = "--dry-run", cfg = cfg)
  expect_identical(dry$outcome, "FAIL")
  expect_identical(dry$exit, 1L)
  # a chunk that was not recorded
  unlink(sector_record_paths(rec_cam(), cl_plans(out), CONFIG_SECTOR$sector_stage_keys, chunk = 2L))
  r2 <- cl_close(out, cfg = cfg)
  expect_identical(r2$outcome, "FAIL")
  expect_identical(r2$exit, 3L)
  expect_identical(cl_close(out, extra = "--dry-run", cfg = cfg)$exit, 1L)
  # the readings table is absent
  out3 <- cl_copy()
  cl_write_readings(out3, slow)
  unlink(cl_paths(out3)[["readings"]])
  expect_identical(cl_close(out3, cfg = list(sector_wall_budget_hours = 1e6, sector_hf_free_private_gb = 1))$exit, 3L) # a FAIL of the size rule, readings absent
  # with every input there the same FAIL is exit 1 and is recorded
  out4 <- cl_copy()
  cl_write_readings(out4, slow)
  r4 <- cl_close(out4, cfg = cfg)
  expect_identical(r4$exit, 1L)
  expect_true(all(file.exists(cl_paths(out4)[c("gate", "item1")])))
})

test_that("the size rule of the closing and of a chunk's record is read by one function, and the chunk's record is as it was", {
  jl <- rec_chunk_list()
  cam <- jl$job[jl$stage == rec_cam()][1:6]
  tab <- rec_copy_tab(cam[1:3])
  g <- rec_size_gate(tab, cam[1:3])
  selection <- utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv))
  s <- sector_copy_summary(tab, jl, cam[1:3], rec_cur_layers())
  r <- sector_size_reading(s, NULL, NULL, jl, selection, rec_hosted(), rec_cfg(), rec_cur_layers())
  expect_identical(r$size$outcome, rec_judged(g, "size"))
  expect_identical(r$size$reason_class, g$table$reason_class[g$table$part == "size" & g$table$kind == "judged"])
  expect_equal(r$size$total_bytes, as.numeric(rec_value(g, "total_bytes")))
  expect_equal(r$st$bytes, as.numeric(rec_value(g, "accepted_bytes")))
  # the unread batches of this recording and of the earlier tables make it undecided, as in the record
  unread <- sector_size_reading(s, NULL, 2L, jl, selection, rec_hosted(), rec_cfg(), rec_cur_layers())
  expect_match(unread$size$reason_class, "unread_batch", fixed = TRUE)
  g2 <- rec_size_gate(tab, cam[1:3], unread_batches = 2L)
  expect_identical(unread$size$reason_class, g2$table$reason_class[g2$table$part == "size" & g2$table$kind == "judged"])
  expect_identical(unread$size$outcome, rec_judged(g2, "size"))
  # a prior table of the chunks before it, from the committed tables, is counted by both
  prior_tab <- rec_copy_tab(cam[4:6], label = "c0")
  prior <- list(stage1 = rec_stage1_table(), fill = NULL, chunks = list(prior_tab), missing = character(), counted = c("a", "b"), unread = c(0, 0))
  with_prior <- sector_size_reading(s, prior, NULL, jl, selection, rec_hosted(), rec_cfg(), rec_cur_layers())
  g3 <- rec_size_gate(tab, cam[1:3], prior = prior)
  expect_identical(with_prior$size$outcome, rec_judged(g3, "size"))
  expect_equal(with_prior$size$total_bytes, as.numeric(rec_value(g3, "total_bytes")))
})

test_that("the closing works after stage 1's tables as they are committed today: the one-detector tables and the fill's two labels", {
  fill <- file.path(project_root, "plans", "sector_one_detector_results_jobs.csv")
  fill_gate <- file.path(project_root, "plans", "sector_one_detector_results_gate.csv")
  expect_true(all(file.exists(fill, fill_gate)))
  fill_tab <- utils::read.csv(fill, stringsAsFactors = FALSE)
  expect_setequal(unique(fill_tab$label), c("one-detector-fill-1", "one-detector-fill-2"))
  expect_setequal(unique(rec_stage1_table()$label), "one-detector-1")
  out <- cl_copy()
  file.copy(c(fill, fill_gate), cl_plans(out))
  cl_write_readings(out)
  r <- cl_close(out, cfg = list(sector_wall_budget_hours = cl_wall(out, cl_n_starts())))
  expect_identical(r$exit, 0L, info = paste(r$outcome, r$reason_class, r$message))
  gate <- cl_read(out, "gate")
  expect_identical(cl_judged(gate, "size"), "PASS")
  expect_identical(cl_judged(gate, "gate"), "PASS")
  # what the fill stored counts on top of stage 1 and the chunks
  fill_bytes <- sector_copy_summary(fill_tab, rec_chunk_list(), unique(fill_tab$job))$bytes
  expect_gt(fill_bytes, 0)
  expect_equal(as.numeric(cl_value(gate, "stored_bytes")), sum(rec_stage1_table()$bytes) + 436 * 1e6 + fill_bytes)
  # the same tables give the index its units: a unit's light-curve label is stage 1's, its status label the fill's
  jl <- rec_chunk_list()
  tabs <- sector_index_tables_load(file.path(project_root, "plans"), CONFIG_SECTOR$sector_stage_keys, jl)
  acc <- sector_index_accepted(tabs$lc, tabs$fill, jl, CONFIG_SECTOR$sector_stage_keys, sector_index_required(jl, CONFIG_SECTOR$sector_stage_keys, "one_detector"))
  expect_identical(nrow(acc$units), 110L)
  expect_setequal(acc$units$lc_label, "one-detector-1")
  expect_identical(sort(unique(acc$units$status_label)), c("one-detector-fill-1", "one-detector-fill-2"))
  expect_identical(sum(acc$units$status_label == "one-detector-fill-1"), 1L) # the fill's first label covers one unit, its second the other 109
})

# ---- plan 0054, the whole way on made-up data ---------------------------------------------------------------------------------------------------
# A small sector: three detectors of 5, 7 and 9 stars, one star to a unit (shard size 1), so 21 units: stage 1 is units 1 to 5, stage 2 units
# 6 to 14 in three chunks of three, stage 3 the rest. Two units make one runner job. The committed job tables of stage 1, its fill and the
# three chunks are written the way the recorder writes them (the chunks by the recorder itself, from made-up batch logs); the star index
# is built from made-up status files on a fake Hub, written, "uploaded" to it, read back, timed with a fake clock (each round in the same
# process, through the line a child process prints), the readings table is written by the functions of the timing script, and the closing
# runs on it. Nothing here uses the network, a child process or a sleep.
e2e_stages <- function() CONFIG_SECTOR$sector_stage_keys
e2e_cfg <- function() utils::modifyList(rec_cfg(), list(sector_chunk_units = 3L, sector_shards_per_job = 2L, sector_hf_repo = "someone/new-sector-dataset"))
e2e_jobs <- function() sector_job_list(si_selection(), 1L, 3L, e2e_stages())
e2e_ctx <- function(root) {
  list(root = root, cfg = e2e_cfg(), shard_size = 1L, stages = e2e_stages(), repo = CONFIG_SECTOR$sector_gh_repo, sector = CONFIG_PILOT$sector,
       tries = CONFIG_SECTOR$sector_gate_gh_tries, wait_s = CONFIG_SECTOR$sector_gate_gh_wait_s, out_dir = file.path(root, "plans"),
       run_log_csv = file.path(root, "plans", "run_log.csv"), data_dir = file.path(root, "data"), git_sha = "abc123def456")
}
e2e_res <- function(n = 1L) {
  ids <- seq_len(n)
  st <- data.frame(tic_id = ids, shard = 1L, status = "ok", message = NA_character_, rows_kept = 5, magnitude = 12, camera = 2L, ccd = 1L, source = "fetched",
                   stringsAsFactors = FALSE)
  se <- data.frame(tic_id = ids, shard = 1L, search_status = "ok", message = NA_character_, stringsAsFactors = FALSE)
  sector_results_compare(ids, st, se, data.frame(tic_id = ids, n = 5), list(n_stars = n, n_usable = n, n_searched = n, n_search_ok = n, n_search_error = 0L))
}
e2e_batch_lines <- function(batch, units) rec_batch_lines(batch, units, each = function(u) list(res = e2e_res(1L), n_stars = 1L, n_usable = 1L), jl = e2e_jobs())
e2e_record_chunk <- function(root, k) {
  jl <- e2e_jobs()
  units <- jl$job[jl$stage == rec_cam() & jl$chunk == k]
  dir <- file.path(root, paste0("saved-", k))
  rec_make_batch_dir(dir, rec_groups(units, per = 2L), log = function(n, u) e2e_batch_lines(n, u))
  opts <- sector_record_args(c(paste0("--stage=", rec_cam()), paste0("--chunk=", k), paste0("--from-dir=", dir, ":one-camera-", k)), e2e_stages())
  utils::capture.output(res <- sector_record_main(opts, e2e_ctx(root), gh_fn = function(args) stop("no network in a test"), now = as.POSIXct("2026-12-31 20:00:00", tz = "UTC")))
  unlink(dir, recursive = TRUE)
  res
}
e2e_cache <- new.env()
e2e_build <- function() {
  root <- tempfile("e2e-")
  plans <- file.path(root, "plans")
  dir.create(plans, recursive = TRUE)
  for (f in c("ccd_full_branches.csv", "actions_pilot_verdict.csv", "actions_pilot_shards.csv", "ccd_full_run.csv")) file.copy(file.path(project_root, "plans", f), file.path(plans, f))
  utils::write.csv(si_selection(), file.path(plans, "ccd_slice_selection.csv"), row.names = FALSE)
  st <- e2e_stages()
  for (spec in list(list(stage = st[1L], tab = si_table(1:5, "one-detector-1", rep(1, 5))),
                    list(stage = SECTOR_FILL_STAGE, tab = si_table(1:5, "one-detector-fill-1", rep(1, 5), layers = "status,search")))) {
    paths <- sector_record_paths(spec$stage, plans, st)
    utils::write.csv(cbind(stage = spec$stage, spec$tab), paths[["jobs"]], row.names = FALSE)
    utils::write.csv(data.frame(stage = spec$stage, part = "gate", kind = "judged", outcome = "PASS", reason_class = "ok", value = ""), paths[["gate"]], row.names = FALSE)
  }
  for (k in 1:3) {
    res <- e2e_record_chunk(root, k)
    stopifnot(identical(res$exit, 0L))
  }
  root
}
e2e_copy <- function(frame = parent.frame()) {
  if (is.null(e2e_cache$root)) {
    e2e_cache$root <- e2e_build()
    withr::defer(unlink(e2e_cache$root, recursive = TRUE), envir = testthat::teardown_env())
  }
  root <- withr::local_tempdir(.local_envir = frame)
  file.copy(file.path(e2e_cache$root, "plans"), root, recursive = TRUE)
  root
}

# A fake Hub: files by URL (a made-up status file and a 10-minute file for each unit of stages 1 and 2), `drop` the URLs that answer 404 and
# `limit` the ones that answer 429. It also answers the listing of the sector's folder. The per-star file of each unit (the one star's part, a made-up
# range in the status file) is in `parts`, outside the listing, and is read by `range(url, start, bytes)` only (plan 0054, fold of 2026-12-31).
e2e_bytes <- function(df) {
  p <- withr::local_tempfile(fileext = ".parquet")
  nanoparquet::write_parquet(df, p)
  readBin(p, "raw", file.size(p))
}
e2e_hub <- function(root) {
  jl <- e2e_jobs()
  st <- e2e_stages()
  cfg <- e2e_cfg()
  tabs <- sector_index_tables_load(file.path(root, "plans"), st, jl)
  acc <- sector_index_accepted(tabs$lc, tabs$fill, jl, st, sector_index_required(jl, st, "one_camera"))
  hub <- new.env()
  hub$files <- list()
  hub$drop <- character()
  hub$limit <- character()
  hub$parts <- list()
  url_of <- function(path) sector_hub_url(cfg$sector_hf_repo, path)
  for (i in seq_len(nrow(acc$units))) {
    u <- acc$units[i, ]
    status <- si_status(u$job, 1L, u$camera, u$ccd, shard = u$shard)
    part <- si_cad_bytes(status) # the star's part of the per-star file: the file holds that one part, from byte 0
    hub$parts[[url_of(paste0(sector_stage_prefix(cfg$sector_prefix_root, CONFIG_PILOT$sector, u$lc_label), "/", sector_perstar_real_file_rel(u$detector, u$shard)))]] <- part
    status$part_start <- 0
    status$part_bytes <- length(part)
    hub$files[[url_of(unname(sector_shard_paths(cfg$sector_prefix_root, CONFIG_PILOT$sector, u$status_label, u$camera, u$ccd, u$shard, layers = "status")))]] <- e2e_bytes(status)
    hub$files[[url_of(sector_index_cadence_path(cfg$sector_prefix_root, CONFIG_PILOT$sector, u$lc_label, u$detector, u$shard))]] <- si_cad_bytes(status)
  }
  hub$put <- function(path, file) hub$files[[url_of(path)]] <- readBin(file, "raw", file.size(file))
  hub$get <- function(url) {
    if (url %in% hub$limit) return(list(status = 429L, content = raw()))
    hit <- hub$files[[url]]
    if (is.null(hit) || url %in% hub$drop) list(status = 404L, content = raw()) else list(status = 200L, content = hit)
  }
  hub$range <- function(url, start, bytes) {
    if (url %in% hub$limit) return(list(status = 429L, content = raw()))
    hit <- hub$parts[[url]]
    if (is.null(hit) || url %in% hub$drop) list(status = 404L, content = raw()) else list(status = 206L, content = hit[(start + 1):(start + bytes)])
  }
  hub$tree <- function(url) {
    paths <- sub(url_of(""), "", names(hub$files), fixed = TRUE)
    items <- lapply(paths, function(p) list(type = "file", path = p, size = 10))
    list(status = 200L, headers = character(), body = charToRaw(as.character(jsonlite::toJSON(items, auto_unbox = TRUE))))
  }
  hub
}
e2e_index_ctx <- function(dir) {
  list(cfg = e2e_cfg(), sector = CONFIG_PILOT$sector, label = "index-a", size_label = "size-test-a", scope = "one_camera", stages = e2e_stages(), job_list = e2e_jobs(),
       selection = si_selection(), shard_size = 1L, configs = s1_all_configs(), code_paths = character(), dir = dir, tries = 3L, wait_s = 7,
       seed = CONFIG_SECTOR$sector_index_seed, rounds = CONFIG_SECTOR$sector_index_rounds)
}
e2e_index_fns <- function(root, hub) {
  list(tables = function() sector_index_tables_load(file.path(root, "plans"), e2e_stages(), e2e_jobs()), get_fn = hub$get,
       hub_fn = function(path) if (grepl("/tree/main/", path, fixed = TRUE)) 404L else 200L,
       upload_fn_of = function(prefix) function(dir, message, append) {
         for (f in list.files(dir, recursive = TRUE)) hub$put(paste0(prefix, "/", f), file.path(dir, f))
         list(status = 0L, stdout = "", stderr = "")
       },
       sleep_fn = function(s) NULL)
}
# build, upload and read back the index and the made-up index; returns the staged index
e2e_publish <- function(root, hub) {
  dir <- withr::local_tempdir(.local_envir = parent.frame())
  fns <- e2e_index_fns(root, hub)
  for (phase in SECTOR_INDEX_PHASES) {
    txt <- utils::capture.output(res <- sector_index_run(phase, e2e_index_ctx(dir), fns))
    stopifnot(identical(res$exit, 0L))
  }
  as.data.frame(nanoparquet::read_parquet(file.path(dir, "index", "star_index.parquet")))
}
# the timing script's work, with a fake clock and no child process: writes plans/sector_one_camera_readings.csv and returns the table
e2e_time <- function(root, hub) {
  cfg <- e2e_cfg()
  jl <- e2e_jobs()
  st <- e2e_stages()
  repo <- cfg$sector_hf_repo
  got <- sector_index_fetch(hub$get, sector_hub_url(repo, sector_index_whole_path(cfg$sector_prefix_root, CONFIG_PILOT$sector, "index-a")), "not_built")
  stopifnot(is.na(got$state))
  real <- list(state = "read", data = sector_index_parse(got$content))
  spawn <- function(spec) {
    res <- sector_index_child_run(spec, hub$get, hub$range, now_fn = si_clock(0.5), utc_fn = function() "2026-12-31T09:00:00Z")
    sector_index_child_parse(sector_index_child_line(res))
  }
  rounds <- sector_index_time_rounds(real, jl, cfg$sector_index_rounds, cfg$sector_index_seed, sum(si_selection()$n_stars), "size-test-a", repo,
                                     cfg$sector_prefix_root, CONFIG_PILOT$sector, "index-a", spawn)
  listing <- sector_hub_listing(repo, sector_prefix(cfg$sector_prefix_root, CONFIG_PILOT$sector), hub$tree)
  tabs <- sector_index_tables_load(file.path(root, "plans"), st, jl)
  acc <- sector_index_accepted(tabs$lc, tabs$fill, jl, st, sector_index_required(jl, st, rec_cam()))
  structure <- sector_index_structure(acc, jl, cfg$sector_prefix_root, CONFIG_PILOT$sector, c("index-a", "size-test-a"), listing, cfg)
  tab <- sector_index_readings_table(rec_cam(), "index-a", "size-test-a", rounds$index, rounds$size_test, structure$checks)
  stopifnot(identical(sector_index_readings_check(tab, cfg$sector_index_rounds)$outcome, "PASS"))
  sector_index_readings_write(tab, sector_index_readings_path(rec_cam(), file.path(root, "plans")))
  tab
}
e2e_close <- function(root, held = cl_held(frame = parent.frame()), extra = character(), cfg = list(), now = as.POSIXct("2027-01-05 12:00:00", tz = "UTC")) {
  ctx <- e2e_ctx(root)
  ctx$held <- held
  ctx$cfg <- utils::modifyList(ctx$cfg, cfg)
  opts <- sector_record_args(c(paste0("--stage=", rec_cam()), "--close", extra), e2e_stages())
  txt <- utils::capture.output(res <- sector_record_main(opts, ctx, gh_fn = function(args) stop("no network in a test"), now = now))
  c(res, list(text = txt))
}
e2e_files <- function(root) file.path(root, "plans", sprintf("sector_%s_%s.csv", rec_cam(), c("close_gate", "item1")))
# the closing, then --check with the inputs file and without it: the same answer
e2e_close_and_check <- function(root, exit) {
  r <- e2e_close(root, held = cl_held(frame = parent.frame()))
  expect_identical(r$exit, exit, info = paste(r$outcome, r$reason_class, r$message))
  expect_true(all(file.exists(e2e_files(root)))) # recorded, whatever the outcome
  with_file <- e2e_close(root, held = cl_held(frame = parent.frame()), extra = "--check")
  without <- e2e_close(root, held = cl_no_held(), extra = "--check")
  expect_identical(c(with_file$exit, without$exit), c(0L, 0L), info = paste(with_file$message, without$message))
  expect_identical(with_file$outcome, r$outcome)
  expect_identical(without$outcome, r$outcome)
  expect_identical(without$text, with_file$text)
  r
}

test_that("the whole way: tables as committed, the index built, uploaded and read back, timed, the readings table written, the stage closed, and --check with and without the inputs file", {
  root <- e2e_copy()
  hub <- e2e_hub(root)
  index <- e2e_publish(root, hub)
  expect_identical(nrow(index), 14L) # one star in each of the 14 units of stages 1 and 2
  expect_false(anyDuplicated(index$tic_id) > 0L)
  tab <- e2e_time(root, hub)
  expect_identical(nrow(tab), 14L)
  expect_identical(tab$state[tab$reading != "structure"], rep("read", 10L))
  expect_identical(anyDuplicated(tab$unit[tab$reading != "structure"]), 0L) # ten different units
  expect_equal(tab$seconds[tab$reading == "index"], rep(0.5, 5L)) # the fake clock steps half a second
  expect_identical(tab$value[tab$reading == "structure"], rep("PASS", 4L))
  expect_identical(sector_index_readings_check(sector_index_readings_read(sector_index_readings_path(rec_cam(), file.path(root, "plans"))), 5L)$outcome, "PASS")
  r <- e2e_close_and_check(root, 0L)
  expect_identical(r$outcome, "PASS")
  gate <- utils::read.csv(e2e_files(root)[[1L]], stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
  for (k in 1:3) expect_identical(cl_judged(gate, paste0("chunk", k)), "PASS", info = k)
  for (part in c("units", "size", "item1", "item3_structural", "item3_partial_reading", "item3_partial_size")) expect_identical(cl_judged(gate, part), "PASS", info = part)
  expect_identical(cl_judged(gate, "item3"), "PARTIAL")
  expect_identical(cl_value(gate, "index_read_max_seconds"), "0.5")
  expect_identical(cl_judged(gate, "gate"), "PASS")
})

test_that("the same with one per-star file missing on the fake Hub: a failed read, item 3 is FAIL, and the FAIL is recorded", {
  root <- e2e_copy()
  hub <- e2e_hub(root)
  index <- e2e_publish(root, hub)
  jl <- e2e_jobs()
  first <- sector_index_pick(index, jl, 10L, CONFIG_SECTOR$sector_index_seed, ranged = TRUE)[1L, ] # the star of round 1 of reading 1
  hub$drop <- sector_hub_url(e2e_cfg()$sector_hf_repo, paste0(sector_stage_prefix(CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, first$label), "/", sector_perstar_real_file_rel(first$detector, first$shard)))
  tab <- e2e_time(root, hub)
  expect_identical(tab$state[tab$reading == "index"], c("read_error", rep("read", 4L))) # the Hub answered 404 on the file: a failed read
  expect_true(is.na(tab$seconds[1L]))
  r <- e2e_close_and_check(root, 1L)
  expect_identical(r$outcome, "FAIL")
  expect_identical(cl_judged(r$table, "item3_partial_reading"), "FAIL")
  expect_identical(cl_judged(r$table, "item3_partial_size"), "PASS")
  expect_identical(cl_judged(r$table, "item3_structural"), "PASS")
  expect_identical(cl_judged(utils::read.csv(e2e_files(root)[[1L]], stringsAsFactors = FALSE, colClasses = "character"), "gate"), "FAIL")
})

test_that("the same with one HTTP 429 on a per-star file: item 3 is INDETERMINATE, and that is recorded", {
  root <- e2e_copy()
  hub <- e2e_hub(root)
  index <- e2e_publish(root, hub)
  jl <- e2e_jobs()
  second <- sector_index_pick(index, jl, 10L, CONFIG_SECTOR$sector_index_seed, ranged = TRUE)[2L, ] # the star of round 2 of reading 1
  hub$limit <- sector_hub_url(e2e_cfg()$sector_hf_repo, paste0(sector_stage_prefix(CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, second$label), "/", sector_perstar_real_file_rel(second$detector, second$shard)))
  tab <- e2e_time(root, hub)
  expect_identical(tab$state[tab$reading == "index"], c("read", "hub_429", rep("read", 3L)))
  r <- e2e_close_and_check(root, 3L)
  expect_identical(r$outcome, "INDETERMINATE")
  expect_identical(r$table$reason_class[r$table$part == "item3_partial_reading"], "index_hub_429")
  expect_identical(cl_judged(r$table, "item3_partial_size"), "PASS")
})
