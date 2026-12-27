# Step 1 of plan 0049 (GitHub #85): the parser of the job logs and job records (items 6, 7 and 8). Offline: every log line below is
# built here from made-up numbers with the same functions the shard job prints them with; nothing is fetched.
testthat::local_edition(3)

compute_fields <- function(shard, n_stars = 250L, n_ok = 250L, n_usable = 200L, search_ok = 200L, search_err = 0L, failed = 0L, f429 = 0L) {
  list(phase = "compute", shard = shard, n_stars = n_stars, n_ok = n_ok, n_usable = n_usable, rows_kept = 1e6, bytes = 2e7,
       fetch_seconds = 400, write_seconds = 10, download_seconds = 300, manifest_seconds = 390, search_seconds = 600,
       n_search_ok = search_ok, n_search_error = search_err, n_download_failed = failed, n_failed_429 = f429,
       setup_seconds = 90, setup_rss_bytes = 3e8, peak_rss_bytes = 9e8,
       started_utc = "2026-12-30T10:00:00Z", finished_utc = "2026-12-30T10:20:00Z")
}
upload_fields <- function(shard, status = "uploaded", attempts = 1L) {
  list(phase = "upload", shard = shard, upload_status = status, upload_attempts = attempts, upload_seconds = 30, verify_seconds = 1,
       n_files = 4L, n_429_hf = 0L, peak_rss_bytes = 5e8, finished_utc = "2026-12-30T10:21:00Z")
}
readback_fields <- function(shard, state = "PASS") {
  list(phase = "readback", shard = shard, readback_state = state, readback_seconds = 5, peak_rss_bytes = 4e8,
       finished_utc = "2026-12-30T10:22:00Z")
}
http_fields <- function(job, f429 = 0L, f4xx = 0L, f5xx = 0L, other = 0L) {
  list(phase = "http", job = job, n_failed_429 = f429, n_failed_4xx = f4xx, n_failed_5xx = f5xx, n_failed_other = other)
}
# the lines `gh run view --log` shows for one job: "<job name>\t<step>\t<time> <line>"
job_lines <- function(job, shard = job, upload = TRUE, readback = TRUE, http = TRUE, compute = compute_fields(shard)) {
  pre <- function(step) sprintf("shard %d\t%s\t2026-12-30T10:00:00Z ", job, step)
  c(paste0(pre("Fetch"), pilot_json_line(compute)),
    if (http) paste0(pre("Fetch"), sector_report_line(http_fields(job))),
    if (upload) paste0(pre("Upload"), pilot_json_line(upload_fields(shard))),
    if (readback) paste0(pre("Read"), pilot_json_line(readback_fields(shard))),
    sprintf("shard %d\tFetch\t2026-12-30T10:00:01Z some other line", job))
}

test_that("the parser gives one row per job with the compute, upload and read-back fields, keyed by the job and its label", {
  lines <- c(job_lines(5L, shard = 2L), job_lines(6L, shard = 3L), "preflight\tplan\tZ plan line without a tag")
  d <- sector_parse_log(lines, label = "a1")
  expect_identical(d$job, c(5L, 6L))
  expect_identical(d$shard, c(2L, 3L))
  expect_identical(unique(d$label), "a1")
  expect_equal(d$n_search_ok, c(200, 200))
  expect_identical(d$upload_status, c("uploaded", "uploaded"))
  expect_equal(d$upload_attempts, c(1, 1))
  expect_identical(d$readback_state, c("PASS", "PASS"))
  expect_equal(d$upload_peak_rss_bytes, c(5e8, 5e8)) # each phase keeps its own peak memory
  expect_equal(d$readback_peak_rss_bytes, c(4e8, 4e8))
  expect_equal(d$peak_rss_bytes, c(9e8, 9e8))
  expect_equal(d$n_failed_429, c(0, 0))
  expect_true(all(c("n_failed_4xx", "n_failed_5xx", "n_failed_other") %in% names(d)))
})

test_that("a phase a job did not print is NA, a job that printed nothing is absent, and expected jobs are listed with NA", {
  d <- sector_parse_log(c(job_lines(5L, upload = FALSE, readback = FALSE), job_lines(6L)), label = "a1")
  expect_true(is.na(d$upload_status[d$job == 5L]))
  expect_true(is.na(d$readback_state[d$job == 5L]))
  expect_identical(d$upload_status[d$job == 6L], "uploaded")
  e <- sector_parse_log(job_lines(5L), label = "a1", expected_jobs = c(5L, 6L, 7L))
  expect_identical(e$job, c(5L, 6L, 7L))
  expect_true(all(is.na(e$n_stars[e$job %in% c(6L, 7L)]))) # not reported: unknown, never zero
  expect_false(is.na(e$n_stars[e$job == 5L]))
  expect_identical(nrow(sector_parse_log(character(), label = "a1")), 0L)
  expect_identical(nrow(sector_parse_log("no tagged line here", label = "a1")), 0L)
})

test_that("a line the parser cannot read, a repeated phase and a job whose shard disagrees with the job list are errors that name the job", {
  expect_error(sector_parse_log("shard 5\tx\tZ PILOT_TIMING {not json", label = "a1"), "not a JSON object")
  expect_error(sector_parse_log(c(job_lines(5L), job_lines(5L)), label = "a1"), "second")
  jl <- s1_jobs()
  ok <- sector_parse_log(job_lines(7L, shard = jl$shard[jl$job == 7L]), label = "a1", job_list = jl)
  expect_identical(ok$job, 7L)
  expect_error(sector_parse_log(job_lines(7L, shard = jl$shard[jl$job == 7L] + 1L), label = "a1", job_list = jl), "job 7")
  expect_error(sector_parse_log(job_lines(nrow(jl) + 5L), label = "a1", job_list = jl), "job list")
})

test_that("the MAST failures of a shard are counted by HTTP class, and the classes add up to the failed stars", {
  man <- data.frame(
    tic_id = 1:9,
    status = c("ok", "download_failed", "download_failed", "download_failed", "download_failed", "download_failed", "ok", "download_failed", "no_data"),
    message = c(NA, "HTTP 429 too many requests", "HTTP 429", "HTTP 404 not found", "HTTP 503 unavailable", "timeout after 60 s", NA,
                "HTTP 500", "x"),
    stringsAsFactors = FALSE)
  k <- sector_http_classes(man)
  expect_identical(names(k), c("n_failed_429", "n_failed_4xx", "n_failed_5xx", "n_failed_other"))
  expect_equal(unname(k), c(2, 1, 2, 1))
  expect_equal(sum(k), sum(man$status == "download_failed"))
  expect_equal(k[["n_failed_429"]], pilot_final_429(man)) # the same count as the pilot's, so the two cannot disagree
  expect_equal(unname(sector_http_classes(man[man$status == "ok", ])), c(0, 0, 0, 0))
  expect_equal(unname(sector_http_classes(man[0, ])), c(0, 0, 0, 0))
  expect_equal(unname(sector_http_classes(NULL)), c(0, 0, 0, 0))
  # a failed star with no message, or a status of 1xx, 2xx or 3xx, is "other": it is counted, never dropped
  odd <- data.frame(status = "download_failed", message = c(NA, "HTTP 302 moved"), stringsAsFactors = FALSE)
  expect_equal(unname(sector_http_classes(odd)), c(0, 0, 0, 2))
})

test_that("the report line is a tagged JSON object, and the HTTP classes of a job are read back from it", {
  line <- sector_report_line(http_fields(9L, f429 = 2L, f5xx = 1L))
  expect_match(line, paste0("^", SECTOR_REPORT_TAG, " \\{"))
  failing <- compute_fields(9L, failed = 3L, f429 = 2L)
  d <- sector_parse_log(job_lines(9L, http = FALSE, compute = failing), label = "a1")
  expect_true(is.na(d$n_failed_4xx)) # no report line: the class counts are unknown, not zero
  lines <- c(job_lines(9L, http = FALSE, compute = failing), paste0("shard 9\tFetch\tZ ", sector_report_line(http_fields(9L, f429 = 2L, f5xx = 1L))))
  d2 <- sector_parse_log(lines, label = "a1")
  expect_equal(c(d2$n_failed_429, d2$n_failed_4xx, d2$n_failed_5xx, d2$n_failed_other), c(2, 0, 1, 0))
  expect_error(sector_parse_log(c(lines, lines[length(lines)]), label = "a1"), "second")
  # the 429 count of the report line and of the compute line are one number: a disagreement is an error, not a pick
  clash <- c(job_lines(9L, http = FALSE), paste0("shard 9\tFetch\tZ ", sector_report_line(http_fields(9L, f429 = 2L))))
  expect_error(sector_parse_log(clash, label = "a1"), "disagree")
})

test_that("job records give runner wait, cache restore and shell build seconds per job number, and the table joins them to the log", {
  recs <- s1_jobs_json(list(s1_fake_job("preflight"), s1_fake_job("shard 5", queue = 7, restore = 49, build = 19),
                            s1_fake_job("shard 6", queue = 4, restore = 31, build = 20)))
  r <- sector_job_records(recs)
  expect_identical(r$job, c(5L, 6L))
  expect_equal(r$queue_seconds, c(7, 4))
  expect_equal(r$restore_seconds, c(49, 31))
  expect_equal(r$build_seconds, c(19, 20))
  tab <- sector_job_table(sector_parse_log(c(job_lines(5L), job_lines(6L), job_lines(8L)), label = "a1"), r)
  expect_identical(tab$job, c(5L, 6L, 8L))
  expect_equal(tab$queue_seconds, c(7, 4, NA)) # no record for job 8: unknown
  expect_equal(tab$startup_seconds, c(75, 55, NA)) # wait + restore + build
  expect_error(sector_job_records("not json"), "jobs")
})

test_that("job seconds are the pilot's sum of setup, fetch, write, search, upload, listing and read back, and NA when a part is unknown", {
  tab <- sector_job_table(sector_parse_log(c(job_lines(5L), job_lines(6L, upload = FALSE)), label = "a1"), sector_job_records(s1_jobs_json(list(s1_fake_job("shard 5")))))
  expect_equal(tab$job_seconds, c(90 + 400 + 10 + 600 + 30 + 1 + 5, NA))
  expect_equal(sector_job_seconds(tab), tab$job_seconds)
  expect_equal(pilot_job_seconds(tab), tab$job_seconds) # one formula, shared with the pilot's verdict
})

test_that("the parser reads the real pilot log lines too (the same tag), so the sector reuses the pilot's parser and its checks", {
  d <- sector_parse_log(job_lines(3L, shard = 3L), label = "x1")
  p <- pilot_parse_log(job_lines(3L, shard = 3L)[1])
  expect_identical(d$n_stars, p$compute$n_stars)
  expect_identical(d$shard, p$compute$shard)
})

# ---- plan 0053: a runner job that runs several units (job name "batch <n>") --------------------------------------------------------
# The log lines of a unit carry its number (`unit`), because two units of one job can have the same shard number on different detectors.
# A batch prints one SECTOR_REPORT setup line naming the units it was given. Logs of the old one-unit jobs ("shard <n>") parse as above.
zero_counts <- function() list(counts = as.list(stats::setNames(rep(0L, length(SECTOR_RESULT_COUNTS)), SECTOR_RESULT_COUNTS)))
b_pre <- function(batch, step = "Fetch") sprintf("batch %d\t%s\t2026-12-30T10:00:00Z ", batch, step)
b_unit_lines <- function(batch, unit, shard, n_stars = 250L, upload = TRUE, results = TRUE, bytes = 6e6) {
  c(paste0(b_pre(batch), sector_unit_line(unit, compute_fields(shard, n_stars = n_stars))),
    paste0(b_pre(batch), sector_report_line(http_fields(unit))),
    if (upload) paste0(b_pre(batch, "Upload"), sector_unit_line(unit, c(upload_fields(shard), list(bytes = bytes, layers = "cadences_10min,cadences_30min,status,search")))),
    if (upload) paste0(b_pre(batch, "Read"), sector_unit_line(unit, readback_fields(shard))),
    if (upload && results) paste0(b_pre(batch, "Read"), sector_results_line(unit, zero_counts())),
    sprintf("batch %d\tFetch\t2026-12-30T10:00:01Z some other line", batch))
}
b_lines <- function(batch, units, shards = rep(1L, length(units)), skip = integer(), setup_seconds = 80, ...) {
  c(paste0(b_pre(batch, "Setup"), sector_setup_line(batch, units, setup_seconds)),
    unlist(lapply(seq_along(units), function(i) if (units[i] %in% skip) character() else b_unit_lines(batch, units[i], shards[i], ...))))
}

test_that("a batch log gives one row per unit, keyed by the unit number, with the runner job, its setup seconds, the uploaded bytes and the results counts", {
  d <- sector_parse_log(b_lines(2L, c(11L, 12L, 13L), shards = c(1L, 2L, 3L)), label = "a1")
  expect_identical(d$job, c(11L, 12L, 13L))
  expect_identical(d$shard, c(1L, 2L, 3L))
  expect_identical(unique(d$runner_job), "batch 2")
  expect_equal(d$batch_setup_seconds, rep(80, 3L))
  expect_equal(d$upload_bytes, rep(6e6, 3L)) # the bytes of the files uploaded, read from the upload line
  expect_identical(unique(d$layers), "cadences_10min,cadences_30min,status,search")
  expect_identical(d$unit_state, rep("reported", 3L))
  expect_identical(d$upload_status, rep("uploaded", 3L))
  expect_identical(d$readback_state, rep("PASS", 3L))
  expect_equal(d$n_failed_429, rep(0, 3L))
  expect_true(all(paste0("results_", SECTOR_RESULT_COUNTS) %in% names(d)))
  expect_equal(d$results_status_missing, rep(0, 3L))
  # a unit that printed no results line has them unknown, not zero
  e <- sector_parse_log(b_lines(2L, 11L, results = FALSE), label = "a1")
  expect_true(is.na(e$results_status_missing))
})

test_that("two units with the same shard number on two detectors in one job each keep their own lines", {
  lines <- c(paste0(b_pre(1L, "Setup"), sector_setup_line(1L, c(5L, 105L), 70)),
             b_unit_lines(1L, 5L, 1L, n_stars = 250L), b_unit_lines(1L, 105L, 1L, n_stars = 177L))
  d <- sector_parse_log(lines, label = "a1")
  expect_identical(d$job, c(5L, 105L))
  expect_identical(d$shard, c(1L, 1L))
  expect_identical(d$n_stars, c(250L, 177L))
  jl <- s1_jobs()
  ok <- sector_parse_log(lines, label = "a1", job_list = data.frame(job = c(5L, 105L), shard = c(1L, 1L)))
  expect_identical(ok$job, c(5L, 105L))
  expect_error(sector_parse_log(lines, label = "a1", job_list = data.frame(job = c(5L, 105L), shard = c(1L, 2L))), "unit 105")
})

test_that("a unit of ten that crashed is named: nine rows are read, the tenth is listed as not reported, with unknown counts", {
  units <- 1:10
  d <- sector_parse_log(b_lines(1L, units, skip = 10L), label = "a1")
  expect_identical(d$job, 1:10)
  expect_identical(d$unit_state, c(rep("reported", 9L), "not_reported"))
  expect_true(is.na(d$n_stars[10L]))
  expect_true(is.na(d$upload_status[10L]))
  expect_true(is.na(d$results_status_missing[10L]))
  expect_equal(d$batch_setup_seconds, rep(80, 10L)) # the batch's setup is known whatever a unit did
  expect_false(anyNA(d$n_stars[1:9]))
})

test_that("a unit the batch was not given, a unit reported twice in one label, and a line without a unit number in a batch are errors that name them", {
  base <- b_lines(1L, 1:3)
  stray <- c(base, b_unit_lines(1L, 99L, 1L))
  expect_error(sector_parse_log(stray, label = "a1"), "unit 99")
  twice <- c(b_lines(1L, 1:3), b_lines(2L, 3:4))
  expect_error(sector_parse_log(twice, label = "a1"), "unit 3")
  nounit <- c(base, paste0(b_pre(1L), pilot_json_line(compute_fields(2L))))
  expect_error(sector_parse_log(nounit, label = "a1"), "unit number")
  nosetup <- b_unit_lines(1L, 1L, 1L)
  expect_error(sector_parse_log(nosetup, label = "a1"), "setup")
  expect_error(sector_parse_log(c(base, paste0(b_pre(1L, "Setup"), sector_setup_line(1L, 1:3, 80))), label = "a1"), "second")
})

test_that("a log of old one-unit jobs still parses as it did, and has none of the new columns", {
  d <- sector_parse_log(c(job_lines(5L, shard = 2L), job_lines(6L, shard = 3L)), label = "a1")
  expect_identical(d$job, c(5L, 6L))
  expect_false(any(c("runner_job", "upload_bytes", "unit_state", "results_status_missing") %in% names(d)))
  mixed <- c(job_lines(5L, shard = 2L), b_lines(1L, 6L, shards = 3L))
  expect_error(sector_parse_log(mixed, label = "a1"), "mix") # one run is of one kind
})

test_that("job records of a batch are keyed by its name, and the table joins each unit to the record of its runner job", {
  recs <- s1_jobs_json(list(s1_fake_job("preflight"), s1_fake_job("batch 1", queue = 7, restore = 49, build = 19),
                            s1_fake_job("batch 2", queue = 4, restore = 31, build = 20), s1_fake_job("shard 9", queue = 5, restore = 10, build = 10)))
  r <- sector_job_records(recs)
  expect_identical(r$runner_job, c("batch 1", "batch 2", "shard 9"))
  expect_identical(r$job, c(NA, NA, 9L))
  d <- sector_parse_log(c(b_lines(1L, 1:2), b_lines(2L, 3:4)), label = "a1")
  tab <- sector_job_table(d, r)
  expect_equal(tab$queue_seconds, c(7, 7, 4, 4))
  expect_equal(tab$startup_seconds, c(75, 75, 55, 55)) # wait + restore + build, of the runner job
  expect_equal(tab$job_seconds, pilot_job_seconds(d)) # the seconds of the unit itself
  old <- sector_job_table(sector_parse_log(job_lines(9L), label = "a1"), r)
  expect_equal(old$startup_seconds, 25)
})

# ---- review round: the fill's own line --------------------------------------------------------------------------------------------------
fill_res <- function(state = "ok", failed = 0L, usable = 0L) {
  list(state = state, counts = list(n_stars = 6L, n_usable = 4L, n_search_ok = 4L, n_search_error = 0L, n_refetched = 2L,
                                    n_refetch_usable = usable, n_refetch_failed = failed))
}

test_that("the fill's line is read into the unit's row: stars fetched again, how many failed, how many now have rows, and the unit's state", {
  lines <- c(paste0(b_pre(1L, "Setup"), sector_setup_line(1L, 1:3, 80)),
             paste0(b_pre(1L), sector_fill_line(1L, fill_res(usable = 2L))), b_unit_lines(1L, 1L, 1L),
             b_unit_lines(1L, 3L, 1L)) # unit 3 printed no fill line; unit 2 printed nothing
  d <- sector_parse_log(lines, label = "a1")
  expect_identical(d$job, 1:3)
  expect_identical(d$fill_state, c("ok", NA, NA))
  expect_identical(d$fill_n_refetched, c(2, NA, NA))
  expect_identical(d$fill_n_refetch_failed, c(0, NA, NA))
  expect_identical(d$fill_n_refetch_usable, c(2, NA, NA))
  expect_identical(d$unit_state, c("reported", "not_reported", "reported"))
})

test_that("a unit that stopped INDETERMINATE (a star fetched again was not ok) printed only its fill line: it is reported, with its reason and unknown counts", {
  lines <- c(paste0(b_pre(1L, "Setup"), sector_setup_line(1L, 1:2, 80)), b_unit_lines(1L, 1L, 1L),
             paste0(b_pre(1L), sector_fill_line(2L, fill_res("indeterminate", failed = 2L))))
  d <- sector_parse_log(lines, label = "a1")
  expect_identical(d$unit_state, c("reported", "reported"))
  expect_identical(d$fill_state, c(NA, "indeterminate"))
  expect_identical(d$fill_n_refetch_failed, c(NA, 2))
  expect_true(is.na(d$upload_status[2L]))
  expect_true(is.na(d$results_status_missing[2L])) # unknown, never zero
  expect_error(sector_parse_log(c(lines, paste0(b_pre(1L), sector_fill_line(2L, fill_res()))), label = "a1"), "second")
})
