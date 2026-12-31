# Plan 0053 (GitHub #85), step 1: the results of every unit of the whole-sector run are kept (a status file and a search file), the stored
# layers are chosen by the stage, a runner job runs several units, and a check reads the hosted files back. Offline: every table, file
# and Hub answer below is made up here; nothing is fetched or uploaded. Each rule of the check is planted with the input that must turn
# it red, next to the input that keeps it green.
testthat::local_edition(3)

# ---- made-up tables, as the hosted files and the check see them ----------------------------------------------------------------
r_ids <- function(n = 10L) 1000 + seq_len(n)
r_status <- function(ids, rows = 5, status = "ok", source = "fetched") {
  data.frame(tic_id = ids, shard = 1L, status = status, message = NA_character_, rows_kept = rows, magnitude = 12, camera = 1L, ccd = 3L,
             source = source, stringsAsFactors = FALSE)
}
r_search <- function(ids, st = "ok") {
  data.frame(tic_id = ids, shard = 1L, search_status = st, message = NA_character_, stringsAsFactors = FALSE)
}
r_lc <- function(ids, n = 5) data.frame(tic_id = ids, n = rep(n, length(ids)))
r_expect <- function(n = 10L) list(n_stars = n, n_usable = n, n_searched = n)
r_cmp <- function(assigned = r_ids(), status = r_status(assigned), search = r_search(assigned), lc = r_lc(assigned), expect = r_expect()) {
  sector_results_compare(assigned, status, search, lc, expect)
}

test_that("a unit with a status row and a search row for every star it should have is PASS, and every count is a whole zero", {
  r <- r_cmp()
  expect_identical(r$outcome, "PASS")
  expect_identical(r$reason_class, "ok")
  expect_identical(r$counts$n_assigned, 10L)
  expect_identical(r$counts$n_usable, 10L)
  expect_identical(r$counts$n_searched, 10L)
  zero <- setdiff(names(r$counts), c("n_assigned", "n_usable", "n_searched"))
  expect_gt(length(zero), 6L)
  for (k in zero) expect_identical(r$counts[[k]], 0L, info = k)
})

test_that("each rule of the check turns red on the input that breaks it, and names its class", {
  ids <- r_ids()
  bad <- list(
    status_missing = r_cmp(status = r_status(ids)[-3L, ]), # an assigned star with no status row
    status_duplicate = r_cmp(status = rbind(r_status(ids), r_status(ids[2L]))), # two status rows
    status_unexpected = r_cmp(status = rbind(r_status(ids), r_status(9999))), # a status row for a star not assigned
    search_missing = r_cmp(search = r_search(ids)[-4L, ]), # a usable star with no search row
    search_duplicate = r_cmp(search = rbind(r_search(ids), r_search(ids[5L]))), # two search rows
    search_unexpected = r_cmp(search = rbind(r_search(ids), r_search(9999))), # a search row for a star that is not usable
    search_empty_status = r_cmp(search = {
      s <- r_search(ids)
      s$search_status[2L] <- ""
      s
    }),
    rows_mismatch = r_cmp(status = r_status(ids, rows = c(0, rep(5, 9L)))), # a star with a light curve whose status row says 0 rows
    compute_mismatch = r_cmp(expect = list(n_stars = 10L, n_usable = 9L, n_searched = 10L)) # the counts differ from the unit's compute line
  )
  # each of the three counts of the compute line is a count of its own: planted alone, with everything else matching
  for (e in list(list(n_stars = 11L, n_usable = 10L, n_searched = 10L), list(n_stars = 10L, n_usable = 10L, n_searched = 9L))) {
    one <- r_cmp(expect = e)
    expect_identical(one$outcome, "FAIL", info = deparse(e))
    expect_identical(one$counts$compute_mismatch, 1L, info = deparse(e))
  }
  for (nm in names(bad)) {
    expect_identical(bad[[nm]]$outcome, "FAIL", info = nm)
    expect_match(bad[[nm]]$reason_class, nm, fixed = TRUE, info = nm)
    expect_gt(bad[[nm]]$counts[[nm]], 0L)
  }
  # an empty status is empty whether it is "", NA or only spaces
  for (v in list(NA_character_, "", "  ")) {
    s <- r_search(ids)
    s$search_status[1L] <- v
    expect_identical(r_cmp(search = s)$outcome, "FAIL", info = deparse(v))
  }
  # a status row that says NA rows for a star that was read, and a status row that says rows for a star with no light curve
  expect_identical(r_cmp(status = r_status(ids, rows = c(NA, rep(5, 9L))))$outcome, "FAIL")
  expect_identical(r_cmp(lc = r_lc(ids[-1L]), search = r_search(ids[-1L]), expect = list(n_stars = 10L, n_usable = 9L, n_searched = 9L))$outcome, "FAIL")
})

test_that("a search error that is recorded counts as recorded: the unit is PASS (how many are allowed stays with the 2 percent rule)", {
  s <- r_search(r_ids())
  s$search_status[c(2L, 7L)] <- "search_error"
  s$message[c(2L, 7L)] <- "the search stopped"
  expect_identical(r_cmp(search = s)$outcome, "PASS")
})

test_that("a unit with no usable star is PASS: a status row for each star, no light curve, no search row", {
  ids <- r_ids(5L)
  none <- r_cmp(assigned = ids, status = r_status(ids, rows = 0, status = "download_failed"), search = r_search(ids)[0L, ], lc = r_lc(ids)[0L, ],
                expect = list(n_stars = 5L, n_usable = 0L, n_searched = 0L))
  expect_identical(none$outcome, "PASS")
  expect_identical(none$counts$n_usable, 0L)
  # the same unit with one search row is a search row for a star that is not usable
  extra <- r_cmp(assigned = ids, status = r_status(ids, rows = 0, status = "download_failed"), search = r_search(ids[1L]), lc = r_lc(ids)[0L, ],
                 expect = list(n_stars = 5L, n_usable = 0L, n_searched = 0L))
  expect_identical(extra$outcome, "FAIL")
})

test_that("a star the light-curve file holds that was never assigned is a FAIL of its own", {
  ids <- r_ids()
  r <- r_cmp(lc = r_lc(c(ids, 7777)), search = r_search(c(ids, 7777)), expect = list(n_stars = 10L, n_usable = 11L, n_searched = 11L))
  expect_identical(r$outcome, "FAIL")
  expect_match(r$reason_class, "usable_unassigned", fixed = TRUE)
})

test_that("a part that could not be read is INDETERMINATE and its counts are NA, never 0; a measured FAIL elsewhere outranks it", {
  ids <- r_ids()
  no_status <- r_cmp(status = NULL)
  expect_identical(no_status$outcome, "INDETERMINATE")
  expect_true(is.na(no_status$counts$status_missing))
  expect_true(is.na(no_status$counts$rows_mismatch))
  expect_identical(no_status$counts$search_missing, 0L) # what could be read is still judged
  expect_identical(r_cmp(lc = NULL)$outcome, "INDETERMINATE")
  expect_identical(r_cmp(search = NULL)$outcome, "INDETERMINATE")
  expect_identical(r_cmp(expect = NULL)$outcome, "INDETERMINATE") # the unit's compute line is missing: the unit did not report
  mixed <- r_cmp(status = NULL, search = rbind(r_search(ids), r_search(ids[5L])))
  expect_identical(mixed$outcome, "FAIL")
  expect_match(mixed$reason_class, "search_duplicate", fixed = TRUE)
})

test_that("the outcome of a set of counts: FAIL outranks INDETERMINATE, INDETERMINATE outranks PASS, and NA is never read as 0", {
  ok <- r_cmp()$counts
  expect_identical(sector_results_outcome(ok)$outcome, "PASS")
  unsure <- ok
  unsure$search_missing <- NA_integer_
  expect_identical(sector_results_outcome(unsure)$outcome, "INDETERMINATE")
  expect_match(sector_results_outcome(unsure)$reason_class, "search_missing", fixed = TRUE)
  both <- unsure
  both$status_duplicate <- 2L
  expect_identical(sector_results_outcome(both)$outcome, "FAIL")
  expect_error(sector_results_outcome(ok[-1L]), "count")
})

# ---- the layers that are stored -------------------------------------------------------------------------------------------------
test_that("the stored layers of the stages still to run are the two averages and their per-star file; stage 1 keeps all four; the fill stores none of them", {
  st <- CONFIG_SECTOR$sector_stage_keys
  stored <- CONFIG_SECTOR$sector_stored_layers
  expect_identical(stored, c("cadences_10min", "cadences_30min", "by_star_10min")) # plan 0054, last fold: the owner's decision of 2026-12-30
  expect_true(all(setdiff(stored, "by_star_10min") %in% names(SHARD_LAYERS)))
  expect_false(any(c("cadences", "by_star") %in% stored)) # the full file and stage 1's 2-minute per-star file are still not stored
  for (s in st[2:3]) expect_identical(sector_upload_layers(s, st, SECTOR_FILL_STAGE, stored), stored, info = s)
  expect_identical(sector_upload_layers(st[1L], st, SECTOR_FILL_STAGE, stored), names(SHARD_LAYERS))
  expect_identical(sector_upload_layers(SECTOR_FILL_STAGE, st, SECTOR_FILL_STAGE, stored), character())
  expect_error(sector_upload_layers("nonsense", st, SECTOR_FILL_STAGE, stored), "stage")
  expect_error(sector_upload_layers(st[2L], st, SECTOR_FILL_STAGE, c("cadences_10min", "no_such_layer")), "layer")
  expect_identical(SECTOR_FILL_STAGE, "one_detector_results")
  expect_false(SECTOR_FILL_STAGE %in% st) # a fifth choice of the workflow, not a stage of the job list
})

test_that("the file the read back compares: the 10-minute file, the full file where it is stored, else the status file", {
  expect_identical(sector_readback_layer(5L, c("cadences_10min", "cadences_30min")), "cadences_10min")
  expect_identical(sector_readback_layer(5L, names(SHARD_LAYERS)), "cadences")
  expect_identical(sector_readback_layer(0L, c("cadences_10min", "cadences_30min")), "status") # a shard with no usable star
  expect_identical(sector_readback_layer(5L, character()), "status")
})

# ---- one unit: compute, stage the results, upload, read back ------------------------------------------------------------------
r_src <- function() list(source_tries = 2L, source_wait_s = 0, source_timeout_s = 10)
r_compute <- function(fetch_fn = fake_fetch(), frame = parent.frame(), search_rows = TRUE) {
  ids <- fake_ids()
  dirs <- shard_dirs(withr::local_tempdir(.local_envir = frame))
  job <- make_shard_jobs(ids, 10L)[[1L]]
  out <- pilot_compute(job, fetch_fn, fake_positions(ids), dirs, row_group = 1000L, star_columns = c("time", "flux", "flux_err"),
                       cfg_search = list(), source_opts = r_src(), search_fn = fake_search_fn, rss_fn = function() 4e8, search_rows = search_rows)
  list(out = out, dirs = dirs, job = job)
}
r_stage <- function(u, keep = CONFIG_SECTOR$sector_stored_layers) {
  man <- shard_read_done(u$dirs, 1L)$manifest
  sector_results_stage(u$dirs, 1L, sector_status_table(man, 1L), attr(u$out, "search_stars"), keep, row_group = 1000L)
}
r_hub <- function(frame = parent.frame()) {
  hub <- withr::local_tempdir(.local_envir = frame)
  upload_fn <- function(dir, message, append) {
    for (f in setdiff(list.files(dir, recursive = TRUE), "MANIFEST.csv")) {
      dir.create(file.path(hub, "p", dirname(f)), showWarnings = FALSE, recursive = TRUE)
      file.copy(file.path(dir, f), file.path(hub, "p", f), overwrite = TRUE)
    }
    list(status = 0L, stdout = "", stderr = "")
  }
  list_fn <- function(path) {
    f <- list.files(file.path(hub, path), full.names = TRUE)
    data.frame(path = if (length(f)) file.path(path, basename(f)) else character(), size = as.numeric(file.size(f)),
               sha256 = vapply(f, file_sha256, character(1), USE.NAMES = FALSE), stringsAsFactors = FALSE)
  }
  list(hub = hub, upload_fn = upload_fn, list_fn = list_fn)
}

test_that("the shared compute step is unchanged for the pilot: without the new argument it returns the same fields and no search rows", {
  u <- r_compute(search_rows = FALSE)
  expect_null(attr(u$out, "search_stars"))
  expect_false("unit" %in% names(u$out))
  expect_identical(u$out$phase, "compute")
  with_rows <- r_compute()
  expect_identical(names(with_rows$out), names(u$out)) # the log line has the same fields either way
  s <- attr(with_rows$out, "search_stars")
  expect_s3_class(s, "data.frame")
  expect_identical(nrow(s), with_rows$out$n_search_ok + with_rows$out$n_search_error)
})

test_that("a stage 2 or 3 unit stores the two averages, its status file and its search file; the full cadences and the per-star file are never in the upload list", {
  u <- r_compute()
  expect_gt(u$out$bytes, 0)
  files <- r_stage(u)
  expect_identical(files$layer, c("cadences_10min", "cadences_30min", "status", "search"))
  expect_false(any(c("cadences", "by_star") %in% files$layer))
  listed <- utils::read.csv(shard_marker_paths(u$dirs, 1L)$files, stringsAsFactors = FALSE)
  expect_identical(listed$file, files$file)
  expect_false(file.exists(file.path(u$dirs$stage, shard_file_path("cadences", 1L)))) # made on the runner, not kept for the upload
  expect_false(file.exists(file.path(u$dirs$stage, shard_file_path("by_star", 1L))))
  expect_true(all(file.exists(file.path(u$dirs$stage, files$file))))
  expect_true(shard_is_done(u$dirs, 1L)) # the marker still says finished, so the upload can run
  expect_identical(files$file[3L], "status/shard-00001.parquet")
  expect_identical(files$file[4L], "search/shard-00001.parquet")
})

test_that("the status file has one row per star of the shard with the columns of the plan, and the search file one row per usable star", {
  u <- r_compute()
  files <- r_stage(u)
  st <- as.data.frame(nanoparquet::read_parquet(file.path(u$dirs$stage, files$file[files$layer == "status"])))
  expect_identical(names(st), SECTOR_STATUS_COLUMNS)
  expect_setequal(st$tic_id, u$job$tic_ids)
  expect_identical(nrow(st), length(u$job$tic_ids))
  expect_true(all(st$source == "fetched"))
  man <- shard_read_done(u$dirs, 1L)$manifest
  expect_equal(st$rows_kept[match(man$tic_id, st$tic_id)], man$rows_kept)
  expect_true(all(st$status[st$tic_id %% 7 == 0] == "download_failed"))
  expect_identical(st$message[st$tic_id == 1001], "HTTP 404")
  se <- as.data.frame(nanoparquet::read_parquet(file.path(u$dirs$stage, files$file[files$layer == "search"])))
  expect_setequal(se$tic_id, st$tic_id[st$rows_kept > 0 & !is.na(st$rows_kept)])
  expect_true(all(nzchar(se$search_status)))
  # the check is satisfied by what was written: status, search and the 10-minute file agree
  lc <- as.data.frame(nanoparquet::read_parquet(file.path(u$dirs$stage, files$file[files$layer == "cadences_10min"])))
  lc <- stats::aggregate(n_points ~ tic_id, lc, sum)
  names(lc)[2L] <- "n"
  r <- sector_results_compare(u$job$tic_ids, st, se, lc, list(n_stars = u$out$n_stars, n_usable = u$out$n_usable, n_searched = u$out$n_search_ok + u$out$n_search_error))
  expect_identical(r$outcome, "PASS", info = r$reason_class)
})

test_that("an error message with a local path is withheld in the status file", {
  u <- r_compute()
  man <- shard_read_done(u$dirs, 1L)$manifest
  man$message[man$tic_id == 1001] <- "cannot read /Users/someone/data/x.fits"
  st <- sector_status_table(man, 1L)
  expect_identical(st$message[st$tic_id == 1001], "(message withheld: it holds a local path)")
  expect_identical(st$message[st$tic_id == 1008], "HTTP 404")
})

test_that("a unit with no usable star stores its status file and nothing else; with no search row there is no search file", {
  none <- function(tic) {
    list(manifest = manifest_row(tic, "download_failed", seconds = 0.1, download_seconds = 0.1, message = "HTTP 404"),
         cadences = NULL, quality_bits = NULL, quality_cadences = NULL)
  }
  u <- r_compute(fetch_fn = none)
  expect_identical(u$out$n_usable, 0L)
  files <- r_stage(u)
  expect_identical(files$layer, "status")
  expect_true(shard_is_done(u$dirs, 1L))
  st <- as.data.frame(nanoparquet::read_parquet(file.path(u$dirs$stage, files$file)))
  expect_identical(nrow(st), 10L)
  expect_true(all(st$rows_kept == 0 | is.na(st$rows_kept)))
})

test_that("the upload carries only the stored files: its bytes are the uploaded bytes, not the four layers written, and the read back compares the 10-minute file", {
  u <- r_compute()
  files <- r_stage(u)
  h <- r_hub()
  up <- pilot_upload(u$dirs, 1L, "p", h$upload_fn, h$list_fn, tries = 1L, wait_s = 0, rss_fn = function() 5e8, readback_layer = "cadences_10min")
  expect_identical(up$upload_status, "uploaded")
  expect_identical(up$n_files, 4L)
  expect_equal(up$bytes, sum(files$bytes)) # what was uploaded
  expect_lt(up$bytes, u$out$bytes) # the compute line counts the four layers written
  expect_identical(sort(list.files(file.path(h$hub, "p"))), c("cadences_10min", "cadences_30min", "search", "status"))
  row <- pilot_load_local_row(u$dirs, 1L)
  expect_identical(row$file, "cadences_10min/shard-00001.parquet")
  seen <- new.env()
  rb <- pilot_readback_phase(u$dirs, 1L, "hf://datasets/x/y/p", readback_fn = function(base, row) {
    seen$row <- row
    list(state = "PASS", detail = "", seconds = 0.5)
  }, rss_fn = function() 4e8, readback_layer = "cadences_10min")
  expect_identical(rb$readback_state, "PASS")
  expect_identical(seen$row$file, "cadences_10min/shard-00001.parquet")
})

test_that("a unit with no usable star is uploaded (its status file) and read back through the status file", {
  none <- function(tic) {
    list(manifest = manifest_row(tic, "download_failed", seconds = 0.1, download_seconds = 0.1, message = "HTTP 404"),
         cadences = NULL, quality_bits = NULL, quality_cadences = NULL)
  }
  u <- r_compute(fetch_fn = none)
  r_stage(u)
  h <- r_hub()
  up <- pilot_upload(u$dirs, 1L, "p", h$upload_fn, h$list_fn, tries = 1L, wait_s = 0, rss_fn = function() 5e8, readback_layer = "status")
  expect_identical(up$upload_status, "uploaded") # not "no_usable_star": there is a file to store
  expect_identical(up$n_files, 1L)
  expect_identical(pilot_load_local_row(u$dirs, 1L)$file, "status/shard-00001.parquet")
})

# ---- several units in one runner job -------------------------------------------------------------------------------------------
test_that("the stars of a unit come from the setup file, and two units with the same shard number on two detectors keep their own stars, folders and files", {
  tl <- data.frame(tic_id = c(11, 12, 13, 16, 21, 22, 23, 26), ra = 1:8, dec = -(1:8))
  classes <- data.frame(label = c(rep("1-1", 4L), rep("2-2", 4L)), stringsAsFactors = FALSE)
  targets <- sector_setup_targets(tl, classes, c("1-1", "2-2"))
  expect_identical(names(targets), c("tic_id", "ra", "dec", "label"))
  expect_identical(nrow(targets), 8L)
  only_one <- sector_setup_targets(tl, classes, "2-2")
  expect_identical(only_one$label, rep("2-2", 4L)) # only the detectors the units need
  f <- withr::local_tempfile(fileext = ".csv")
  sector_write_targets(targets, f)
  back <- sector_read_targets(f)
  expect_equal(back$tic_id, targets$tic_id)
  a <- sector_select_unit(back, "1-1", shard_size = 2L, shard = 1L)
  b <- sector_select_unit(back, "2-2", shard_size = 2L, shard = 1L) # the same shard number, another detector
  expect_equal(a$job$tic_ids, c(11, 12))
  expect_equal(b$job$tic_ids, c(21, 22))
  expect_identical(a$job$shard, b$job$shard)
  expect_error(sector_select_unit(back, "3-3", 2L, 1L), "detector")
  root <- withr::local_tempdir()
  da <- sector_unit_dirs(root, 12L)
  db <- sector_unit_dirs(root, 99L)
  expect_false(identical(da$stage, db$stage))
  expect_false(identical(da$state, db$state))
  # the same shard number in two folders: each stages its own file
  for (x in list(list(d = da, j = a), list(d = db, j = b))) {
    process_shard(x$j$job, fake_fetch(), fake_positions(c(11, 12, 21, 22)), x$d, row_group = 1000L, star_columns = c("time", "flux", "flux_err"))
  }
  fa <- as.data.frame(nanoparquet::read_parquet(file.path(da$stage, shard_file_path("cadences", 1L))))
  fb <- as.data.frame(nanoparquet::read_parquet(file.path(db$stage, shard_file_path("cadences", 1L))))
  expect_true(all(fa$tic_id %in% c(11, 12)))
  expect_true(all(fb$tic_id %in% c(21, 22)))
})

test_that("the log lines of a unit carry its number, so two units with one shard number are told apart", {
  line <- sector_unit_line(105L, list(phase = "compute", shard = 1L, n_stars = 3L))
  expect_match(line, "^PILOT_TIMING \\{\"unit\":105,")
  x <- jsonlite::fromJSON(sub("^PILOT_TIMING ", "", line))
  expect_identical(x$unit, 105L)
  expect_identical(x$shard, 1L)
  setup <- sector_setup_line(3L, c(21L, 22L), 80.5)
  expect_match(setup, paste0("^", SECTOR_REPORT_TAG, " "))
  y <- jsonlite::fromJSON(sub(paste0("^", SECTOR_REPORT_TAG, " "), "", setup))
  expect_identical(y$phase, "setup")
  expect_identical(y$batch, 3L)
  expect_identical(as.integer(y$units), c(21L, 22L))
  expect_equal(y$setup_seconds, 80.5)
  expect_identical(as.integer(jsonlite::fromJSON(sub(paste0("^", SECTOR_REPORT_TAG, " "), "", sector_setup_line(4L, 7L, 1)))$units), 7L) # one unit is still a list
})

test_that("one unit of ten that crashes: nine finish, the crash is recorded, and the job's exit is 1; the others are not stopped", {
  ran <- integer()
  res <- sector_run_units(1:10, function(u) {
    ran <<- c(ran, u)
    if (u == 7L) stop("the child died") else 0L
  }, started = 0, stop_seconds = 1e9, now = function() 1)
  expect_identical(ran, 1:10)
  expect_identical(res$state, ifelse(res$unit == 7L, "failed", "done"))
  expect_identical(sum(res$state == "done"), 9L)
  expect_identical(res$unit[res$state == "failed"], 7L)
  expect_identical(sector_units_exit(res), 1L)
  expect_identical(sector_units_exit(res[res$state == "done", ]), 0L)
  r2 <- sector_run_units(1:3, function(u) if (u == 2L) 3L else 0L, started = 0, stop_seconds = 1e9, now = function() 1) # a child's non-zero exit
  expect_identical(r2$state, c("done", "failed", "done"))
  expect_identical(sector_units_exit(sector_run_units(integer(), function(u) 0L, 0, 1, now = function() 1)), 1L) # nothing to run is not a pass
})

test_that("past the stop time no new unit starts: the finished ones stay, the rest are reported as not run, and the job fails", {
  clock <- new.env()
  clock$t <- 0
  ran <- integer()
  res <- sector_run_units(1:6, function(u) {
    ran <<- c(ran, u)
    clock$t <- clock$t + 100
    0L
  }, started = 0, stop_seconds = 250, now = function() clock$t)
  expect_identical(ran, 1:3) # the third starts at 200 s, the fourth would start at 300 s
  expect_identical(res$state, c("done", "done", "done", "not_run", "not_run", "not_run"))
  expect_identical(sector_units_exit(res), 1L) # a unit not run is not a pass
  expect_identical(sum(res$state == "done"), 3L) # these are still uploaded: the upload step reads the finished markers
  expect_equal(CONFIG_SECTOR$sector_unit_stop_minutes, CONFIG_SECTOR$sector_job_hours_limit * 60 * CONFIG_SECTOR$sector_job_share_max)
  expect_lt(CONFIG_SECTOR$sector_unit_stop_minutes, CONFIG_SECTOR$sector_job_timeout_minutes)
})

# ---- the fill of stage 1 -----------------------------------------------------------------------------------------------------------
r_fill_fixture <- function(frame = parent.frame()) {
  fx <- make_ccd_search_fixture(list(list(fixture_star(1001L), fixture_star(1002L), fixture_star(1003L), fixture_star(1004L))), dir = withr::local_tempdir(.local_envir = frame))
  f <- file.path(fx$base, shard_file_path("cadences", 1L))
  hosted <- list(bytes = as.numeric(file.size(f)), sha256 = file_sha256(f), n_rows = 1600, n_usable = 4L, n_search_ok = 4L, n_search_error = 0L) # the Hub's listing and the committed job table
  list(base = fx$base, hosted = hosted)
}
r_refetch <- function(rows = 0L, status = "ok") {
  function(tic) {
    man <- manifest_row(tic, status, bytes = 1000, rows_total = rows + 3L, rows_kept = if (status == "ok") rows else NA_integer_, seconds = 1,
                        message = if (status == "ok") NA_character_ else "HTTP 404",
                        stellar = list(tessmag = 12, radius = 1, teff = 5000, camera = 1, ccd = 3))
    cad <- if (rows > 0L) data.frame(tic_id = rep(tic, rows), time = 3000 + seq_len(rows) * 0.0023, flux = 100, flux_err = 0.5, quality = 0L) else NULL
    list(manifest = man, cadences = cad, quality_bits = NULL, quality_cadences = NULL)
  }
}
r_fill <- function(fx, hosted = fx$hosted, fetch_fn = r_refetch(), tic_ids = 1001:1006, search_fn = fake_search_fn, frame = parent.frame()) {
  sector_fill_unit(1L, tic_ids, hosted, fetch_fn, list(), c(list(base = fx$base), r_src()), withr::local_tempdir(.local_envir = frame),
                   search_fn = search_fn)
}

test_that("the fill rebuilds the stars of the hosted file from it and fetches the others again; what the file does not hold is empty, not guessed", {
  fx <- r_fill_fixture()
  r <- r_fill(fx)
  expect_identical(r$state, "ok")
  st <- r$status
  expect_identical(names(st), SECTOR_STATUS_COLUMNS)
  expect_identical(nrow(st), 6L)
  built <- st[st$source == "rebuilt_from_hosted", ]
  expect_setequal(built$tic_id, 1001:1004)
  expect_true(all(built$status == "ok"))
  expect_true(all(built$rows_kept == 400))
  for (col in c("message", "magnitude", "camera", "ccd")) expect_true(all(is.na(built[[col]])), info = col)
  again <- st[st$source == "fetched", ]
  expect_setequal(again$tic_id, 1005:1006)
  expect_true(all(again$rows_kept == 0))
  expect_true(all(again$camera == 1)) # from the file header of the new fetch
  expect_identical(nrow(r$search), 4L)
  expect_setequal(r$search$tic_id, 1001:1004)
  expect_identical(r$counts$n_stars, 6L)
  expect_identical(r$counts$n_usable, 4L)
  expect_identical(r$counts$n_search_ok, 4L)
  expect_identical(r$counts$n_search_error, 0L)
  expect_identical(r$counts$n_refetched, 2L)
  expect_identical(r$counts$n_refetch_usable, 0L)
  # the check on the hosted file reads PASS for it
  lc <- data.frame(tic_id = 1001:1004, n = 400)
  expect_identical(sector_results_compare(1001:1006, st, r$search, lc, list(n_stars = 6L, n_usable = 4L, n_searched = 4L))$outcome, "PASS")
})

test_that("the fill stops for a unit whose hosted file differs from the record in size, SHA-256, rows or stars, and stages nothing", {
  fx <- r_fill_fixture()
  h <- fx$hosted
  cases <- list(size = list(bytes = h$bytes + 1), sha = list(sha256 = strrep("0", 64L)), rows = list(n_rows = h$n_rows + 1), stars = list(n_usable = 5L))
  expect_match(tryCatch(r_fill(fx, utils::modifyList(h, cases$size)), error = conditionMessage), "bytes")
  expect_match(tryCatch(r_fill(fx, utils::modifyList(h, cases$sha)), error = conditionMessage), "SHA-256")
  expect_match(tryCatch(r_fill(fx, utils::modifyList(h, cases$rows)), error = conditionMessage), "rows")
  expect_match(tryCatch(r_fill(fx, utils::modifyList(h, cases$stars)), error = conditionMessage), "stars")
  expect_error(r_fill(fx, utils::modifyList(h, list(bytes = NA_real_))), "bytes") # a record that is not known is not a match
  expect_no_error(r_fill(fx)) # the same unit with the true record is fine
})

test_that("a star fetched again whose status is not ok makes the unit INDETERMINATE, and nothing is written over stage 1's record of it", {
  fx <- r_fill_fixture()
  r <- r_fill(fx, fetch_fn = r_refetch(status = "download_failed"))
  expect_identical(r$state, "indeterminate")
  expect_null(r$status)
  expect_null(r$search)
  expect_identical(r$counts$n_refetch_failed, 2L)
  one <- function(tic) if (tic == 1006) r_refetch(status = "parse_failed")(tic) else r_refetch()(tic)
  expect_identical(r_fill(fx, fetch_fn = one)$state, "indeterminate") # one bad star is enough
})

test_that("a star fetched again that now has usable rows is reported by count, and the check reads FAIL (a usable star with no stored light curve)", {
  fx <- r_fill_fixture()
  r <- r_fill(fx, fetch_fn = r_refetch(rows = 12L))
  expect_identical(r$state, "ok")
  expect_identical(r$counts$n_refetch_usable, 2L)
  lc <- data.frame(tic_id = 1001:1004, n = 400) # the hosted file, which does not hold the two new stars
  cmp <- sector_results_compare(1001:1006, r$status, r$search, lc, list(n_stars = 6L, n_usable = 4L, n_searched = 4L))
  expect_identical(cmp$outcome, "FAIL")
  expect_match(cmp$reason_class, "rows_mismatch", fixed = TRUE)
})

test_that("the hosted source of each unit is its accepted copy in the committed job table: the newest one that passed, its rows and stars from that row", {
  jl <- s1_jobs()
  d <- s1_job_table(3L, label = "one-detector-1")
  d$job <- c(1L, 2L, 3L)
  d$shard <- jl$shard[match(d$job, jl$job)]
  again <- d[3L, ]
  again$label <- "one-detector-9"
  again$finished_utc <- "2027-01-01T00:00:00Z"
  again$readback_finished_utc <- "2027-01-01T00:01:00Z"
  d$readback_state[3L] <- "FAIL" # the first copy of unit 3 failed its read back
  src <- sector_fill_sources(rbind(d, again), jl)
  expect_identical(src$job, 1:3)
  expect_identical(src$label, c("one-detector-1", "one-detector-1", "one-detector-9"))
  expect_equal(src$n_rows, rep(1e6, 3L))
  expect_equal(src$n_usable, rep(200, 3L))
  expect_equal(src$n_stars, rep(250, 3L))
  expect_equal(src$n_searched, rep(200, 3L))
  expect_equal(src$n_search_ok, rep(200, 3L)) # the two counts of the search, kept apart: their sum hides a search that broke
  expect_equal(src$n_search_error, rep(0, 3L))
  expect_identical(src$camera, jl$camera[1:3])
  none <- sector_fill_sources(d[0L, ], jl)
  expect_identical(nrow(none), 0L)
})

# ---- the read back of the results, from the Hub -----------------------------------------------------------------------------------
test_that("the unit's results are read from the hosted files by a reading function; a file that cannot be read is INDETERMINATE, a file that disagrees is FAIL", {
  ids <- r_ids()
  hosted <- list(status = r_status(ids), search = r_search(ids), cadences_10min = data.frame(tic_id = rep(ids, each = 2L), n_points = 2.5))
  reader <- function(layer, columns) {
    if (is.null(hosted[[layer]])) stop("The Hub answered HTTP 503 for the file")
    hosted[[layer]]
  }
  ok <- sector_unit_results(ids, reader, "cadences_10min", 10L, r_expect())
  expect_identical(ok$outcome, "PASS", info = ok$reason_class)
  expect_identical(ok$counts$n_usable, 10L)
  # the 10-minute file holds n_points per bin: the sum is the rows kept (2 bins of 2.5 points here)
  hosted$cadences_10min$n_points <- 3
  bad_rows <- sector_unit_results(ids, reader, "cadences_10min", 10L, r_expect())
  expect_identical(bad_rows$outcome, "FAIL")
  hosted$cadences_10min$n_points <- 2.5
  hosted$search <- NULL
  down <- sector_unit_results(ids, reader, "cadences_10min", 10L, r_expect())
  expect_identical(down$outcome, "INDETERMINATE")
  expect_true(is.na(down$counts$search_missing))
  expect_match(down$detail, "503", fixed = TRUE)
  # a unit with no usable star reads no light-curve file and no search file
  none <- sector_unit_results(ids, function(layer, columns) if (layer == "status") r_status(ids, rows = 0, status = "download_failed") else stop("must not be read: ", layer),
                              "cadences_10min", 0L, list(n_stars = 10L, n_usable = 0L, n_searched = 0L))
  expect_identical(none$outcome, "PASS", info = none$reason_class)
  # the full file of the fill counts rows, not points
  full <- list(status = r_status(ids, rows = 3), search = r_search(ids), cadences = data.frame(tic_id = rep(ids, each = 3L)))
  fr <- sector_unit_results(ids, function(layer, columns) full[[layer]], "cadences", 10L, r_expect())
  expect_identical(fr$outcome, "PASS", info = fr$reason_class)
})

test_that("the results line a unit prints carries its number and every count, with NA as null", {
  r <- sector_unit_results(r_ids(), function(layer, columns) stop("down"), "cadences_10min", 10L, r_expect())
  line <- sector_results_line(12L, r)
  expect_match(line, paste0("^", SECTOR_REPORT_TAG, " \\{\"phase\":\"results\",\"job\":12"))
  x <- jsonlite::fromJSON(sub(paste0("^", SECTOR_REPORT_TAG, " "), "", line))
  expect_true(all(paste0("results_", names(r$counts)) %in% names(x)))
  expect_null(x$results_status_missing) # NA is null: unknown, never zero
})

# ---- the workflow's setup and the single source of the settings ------------------------------------------------------------------
test_that("the settings of change 3 are in CONFIG_SECTOR with a source, and the values derived from them are derived", {
  expect_identical(CONFIG_SECTOR$sector_shards_per_job, 8L) # 10L until 2026-12-30, when the owner raised the limit to 130 hours
  expect_identical(CONFIG_SECTOR$sector_max_runner_jobs, 10L)
  expect_identical(CONFIG_SECTOR$sector_fill_units_per_job, 11L)
  expect_identical(CONFIG_SECTOR$sector_job_timeout_minutes, 300L)
  expect_equal(CONFIG_SECTOR$sector_chunk_units, 80)
  expect_equal(CONFIG_SECTOR$sector_chunk_units, CONFIG_SECTOR$sector_max_runner_jobs * CONFIG_SECTOR$sector_shards_per_job)
  expect_lt(CONFIG_SECTOR$sector_job_timeout_minutes, CONFIG_SECTOR$sector_job_hours_limit * 60) # under GitHub's own limit
  src <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  for (k in c("sector_shards_per_job", "sector_max_runner_jobs", "sector_stored_layers", "sector_fill_units_per_job", "sector_job_timeout_minutes")) {
    line <- grep(paste0("(^CONFIG_SECTOR\\$|^  )", k, " (<-|=) "), src, value = TRUE)
    expect_length(line, 1L)
    day <- if (k %in% c("sector_shards_per_job", "sector_stored_layers")) "2026-12-30" else "2026-12-27" # units per job raised on 2026-12-30; the per-star file of the averages approved on 2026-12-30
    expect_match(line, paste0("MANUAL, WAIVER \\(", day, ", #85\\): Source: .*Reason: "), info = k)
  }
  for (k in c("sector_chunk_units", "sector_unit_stop_minutes")) {
    line <- grep(paste0("^CONFIG_SECTOR\\$", k, " <- "), src, value = TRUE)
    expect_length(line, 1L)
    expect_match(line, "# derived", info = k)
  }
})

# ---- review round: a unit that dies after its files are written, and the loops over the units of a job -----------------------------------
# A unit's files are written (and its marker says finished) BEFORE its search runs. A unit is ready to upload only when its results were
# staged too. The upload and read back loops take the upload, listing and reading functions as arguments, so three units are run end to end
# here with fakes.
r_unit <- function(root, unit, staged = TRUE) {
  ids <- fake_ids()
  dirs <- sector_unit_dirs(root, unit)
  job <- make_shard_jobs(ids, 10L)[[1L]]
  out <- pilot_compute(job, fake_fetch(), fake_positions(ids), dirs, row_group = 1000L, star_columns = c("time", "flux", "flux_err"),
                       cfg_search = list(), source_opts = r_src(), search_fn = fake_search_fn, rss_fn = function() 4e8, search_rows = TRUE)
  if (staged) {
    man <- shard_read_done(dirs, 1L)$manifest
    sector_results_stage(dirs, 1L, sector_status_table(man, 1L), attr(out, "search_stars"), CONFIG_SECTOR$sector_stored_layers, row_group = 1000L)
    sector_save_expect(dirs, 1L, list(n_stars = out$n_stars, n_usable = out$n_usable, n_searched = out$n_search_ok + out$n_search_error))
  }
  list(dirs = dirs, out = out)
}
# a fake Hub with one folder per prefix, so two units of one job can be told apart
r_hub_by_prefix <- function(frame = parent.frame()) {
  hub <- withr::local_tempdir(.local_envir = frame)
  upload_fn_of <- function(prefix) {
    function(dir, message, append) {
      for (f in setdiff(list.files(dir, recursive = TRUE), "MANIFEST.csv")) {
        dir.create(file.path(hub, prefix, dirname(f)), showWarnings = FALSE, recursive = TRUE)
        file.copy(file.path(dir, f), file.path(hub, prefix, f), overwrite = TRUE)
      }
      list(status = 0L, stdout = "", stderr = "")
    }
  }
  list_fn <- function(path) {
    f <- list.files(file.path(hub, path), full.names = TRUE)
    data.frame(path = if (length(f)) file.path(path, basename(f)) else character(), size = as.numeric(file.size(f)),
               sha256 = vapply(f, file_sha256, character(1), USE.NAMES = FALSE), stringsAsFactors = FALSE)
  }
  list(hub = hub, upload_fn_of = upload_fn_of, list_fn = list_fn)
}
r_say <- function() {
  env <- new.env()
  env$lines <- character()
  list(env = env, say = function(x) env$lines <- c(env$lines, x))
}

test_that("a unit whose files are written but whose results were never staged is not ready: the marker alone says finished", {
  root <- withr::local_tempdir()
  good <- r_unit(root, 1L)
  crashed <- r_unit(root, 2L, staged = FALSE) # the process died during the search
  expect_true(shard_is_done(crashed$dirs, 1L))
  expect_true(sector_unit_ready(good$dirs, 1L))
  expect_false(sector_unit_ready(crashed$dirs, 1L))
  expect_false(sector_unit_ready(sector_unit_dirs(root, 3L), 1L)) # nothing written at all
})

test_that("three units, the middle one crashed: the other two are uploaded and read back, the third is skipped with a line, and the exit says something failed", {
  root <- withr::local_tempdir()
  r_unit(root, 1L)
  r_unit(root, 2L, staged = FALSE)
  r_unit(root, 3L)
  h <- r_hub_by_prefix()
  rows <- data.frame(job = 1:3, shard = 1L)
  dirs_of <- function(u) sector_unit_dirs(root, u)
  s <- r_say()
  exit <- sector_upload_phase(rows, dirs_of, function(r) paste0("p", r$job), h$upload_fn_of, h$list_fn, tries = 1L, wait_s = 0, say = s$say,
                              rss_fn = function() 5e8)
  expect_identical(exit, 1L)
  expect_true(any(grepl("unit 2: not finished", s$env$lines, fixed = TRUE)))
  expect_identical(sort(list.files(h$hub)), c("p1", "p3")) # nothing of unit 2 reached the Hub
  expect_identical(sort(list.files(file.path(h$hub, "p1"))), c("cadences_10min", "cadences_30min", "search", "status"))
  expect_false(any(grepl("cadences/|by_star", list.files(h$hub, recursive = TRUE)))) # the full cadences are never in the upload
  expect_true(any(grepl("^PILOT_TIMING .*\"unit\":1,", s$env$lines)))
  expect_true(any(grepl("^PILOT_TIMING .*\"unit\":3,", s$env$lines)))
  # the read back covers the uploaded units and skips the third the same way
  s2 <- r_say()
  ok <- list(counts = r_cmp()$counts, outcome = "PASS", detail = NA_character_)
  exit2 <- sector_readback_phase(rows, dirs_of, function(r) paste0("hf://datasets/x/p", r$job),
                                 readback_fn = function(base, row) list(state = "PASS", detail = "", seconds = 0.5),
                                 results_fn = function(r, layer, expect) ok, say = s2$say, rss_fn = function() 4e8)
  expect_identical(exit2, 1L)
  expect_true(any(grepl("unit 2: not uploaded", s2$env$lines, fixed = TRUE)))
  expect_identical(sum(grepl(paste0("^", SECTOR_REPORT_TAG, " .*\"phase\":\"results\""), s2$env$lines)), 2L)
  # with every unit finished the exit is 0
  root2 <- withr::local_tempdir()
  for (u in 1:3) r_unit(root2, u)
  h2 <- r_hub_by_prefix()
  d2 <- function(u) sector_unit_dirs(root2, u)
  expect_identical(sector_upload_phase(rows, d2, function(r) paste0("p", r$job), h2$upload_fn_of, h2$list_fn, tries = 1L, wait_s = 0,
                                       say = r_say()$say, rss_fn = function() 5e8), 0L)
})

test_that("an error in one unit's upload or read back never stops the units after it, and it sets the exit code", {
  root <- withr::local_tempdir()
  for (u in 1:3) r_unit(root, u)
  h <- r_hub_by_prefix()
  rows <- data.frame(job = 1:3, shard = 1L)
  dirs_of <- function(u) sector_unit_dirs(root, u)
  s <- r_say()
  exit <- sector_upload_phase(rows, dirs_of, function(r) if (r$job == 1L) stop("a made-up error") else paste0("p", r$job), h$upload_fn_of, h$list_fn,
                              tries = 1L, wait_s = 0, say = s$say, rss_fn = function() 5e8)
  expect_identical(exit, 1L)
  expect_true(any(grepl("unit 1: the upload stopped: a made-up error", s$env$lines, fixed = TRUE)))
  expect_identical(sort(list.files(h$hub)), c("p2", "p3")) # the second and third are uploaded
  s2 <- r_say()
  ok <- list(counts = r_cmp()$counts, outcome = "PASS", detail = NA_character_)
  exit2 <- sector_readback_phase(rows[2:3, ], dirs_of, function(r) paste0("hf://datasets/x/p", r$job),
                                 readback_fn = function(base, row) list(state = "PASS", detail = "", seconds = 0.5),
                                 results_fn = function(r, layer, expect) if (r$job == 2L) stop("the Hub answered HTTP 503") else ok, say = s2$say,
                                 rss_fn = function() 4e8)
  expect_identical(exit2, 1L)
  expect_true(any(grepl("unit 2: the read back stopped: the Hub answered HTTP 503", s2$env$lines, fixed = TRUE)))
  expect_true(any(grepl("\"phase\":\"results\",\"job\":3", s2$env$lines))) # unit 3 was still read back and checked
})

# ---- review round: the fill compares the search counts of the committed job table, ok and error apart -------------------------------------
r_lc4 <- function() data.frame(tic_id = 1001:1004, n = 400) # the hosted full file holds four stars
r_broken <- function(tic_bad) function(item, cfg) if (item$manifest$tic_id == tic_bad) stop("the search broke") else fake_search_fn(item, cfg)

test_that("the fill's unit result carries the committed counts it is checked against, and the committed table gives ok and error apart", {
  fx <- r_fill_fixture()
  r <- r_fill(fx)
  expect_identical(r$expect, list(n_stars = 6L, n_usable = 4L, n_searched = 4L, n_search_ok = 4L, n_search_error = 0L))
  expect_error(r_fill(fx, utils::modifyList(fx$hosted, list(n_search_ok = NULL))), "n_search_ok")
  expect_error(r_fill(fx, utils::modifyList(fx$hosted, list(n_search_error = NA_integer_))), "n_search_error")
})

test_that("a search that raises an error for a star stage 1 searched ok makes the unit FAIL, with the same total of rows; the same recorded error is PASS", {
  fx <- r_fill_fixture()
  broken <- r_fill(fx, search_fn = r_broken(1002))
  expect_identical(broken$state, "ok") # the unit itself finishes: it is the results rule that reads the counts
  expect_identical(broken$counts$n_search_error, 1L)
  cmp <- sector_results_compare(1001:1006, broken$status, broken$search, r_lc4(), broken$expect)
  expect_identical(nrow(broken$search), 4L) # the sum of ok and error is the number of usable stars: it cannot tell
  expect_identical(cmp$outcome, "FAIL")
  expect_match(cmp$reason_class, "compute_mismatch", fixed = TRUE)
  expect_gt(cmp$counts$compute_mismatch, 0L)
  # equal counts, errors included, are not a failure
  same <- r_fill(fx, hosted = utils::modifyList(fx$hosted, list(n_search_ok = 3L, n_search_error = 1L)), search_fn = r_broken(1002))
  expect_identical(sector_results_compare(1001:1006, same$status, same$search, r_lc4(), same$expect)$outcome, "PASS")
  # and the other way round: stage 1 recorded an error that the search no longer raises
  fixed <- r_fill(fx, hosted = utils::modifyList(fx$hosted, list(n_search_ok = 3L, n_search_error = 1L)))
  expect_identical(sector_results_compare(1001:1006, fixed$status, fixed$search, r_lc4(), fixed$expect)$outcome, "FAIL")
})

test_that("the fill's own line is tagged and carries the stars fetched again, how many failed, how many now have rows, and the state of the unit", {
  fx <- r_fill_fixture()
  r <- r_fill(fx, fetch_fn = r_refetch(rows = 12L))
  line <- sector_fill_line(12L, r)
  expect_match(line, paste0("^", SECTOR_REPORT_TAG, " \\{\"phase\":\"fill\",\"job\":12"))
  x <- jsonlite::fromJSON(sub(paste0("^", SECTOR_REPORT_TAG, " "), "", line))
  expect_identical(x$state, "ok")
  expect_identical(x$n_refetched, 2L)
  expect_identical(x$n_refetch_failed, 0L)
  expect_identical(x$n_refetch_usable, 2L)
  bad <- r_fill(fx, fetch_fn = r_refetch(status = "download_failed"))
  y <- jsonlite::fromJSON(sub(paste0("^", SECTOR_REPORT_TAG, " "), "", sector_fill_line(13L, bad)))
  expect_identical(y$state, "indeterminate")
  expect_identical(y$n_refetch_failed, 2L)
})

# ---- last review round: a star with too few points, the fill's line, the sources of three settings -------------------------------------
# A search that gives a star the status too_few_points is neither ok nor an error, but it is a search row: the rows of the search file
# equal the usable stars.
r_search_mix <- function(too_few = integer(), broken = integer()) {
  function(item, cfg) {
    tic <- item$manifest$tic_id
    if (tic %in% broken) stop("the search broke")
    r <- fake_search_fn(item, cfg)
    if (tic %in% too_few) {
      r$summary$search_status <- "too_few_points"
      r$summary$n_binned <- NA_integer_
      r$signals <- NULL
    }
    r
  }
}

test_that("the compute phase expects one search row for each usable star, so a star with too few points does not make a complete unit FAIL", {
  ids <- r_ids(5L)
  usable <- ids[1:4]
  out <- list(n_stars = 5L, n_usable = 4L, n_search_ok = 3L, n_search_error = 0L) # the compute line: the fifth star has no light curve, one searched star has too few points
  expect <- sector_compute_expect(out)
  expect_identical(expect, list(n_stars = 5L, n_usable = 4L, n_searched = 4L))
  st <- r_status(ids, rows = c(5, 5, 5, 5, 0))
  se <- r_search(usable, st = c("ok", "ok", "too_few_points", "ok"))
  expect_identical(sector_results_compare(ids, st, se, r_lc(usable), expect)$outcome, "PASS")
  expect_identical(sector_results_compare(ids, st, se[-1L, ], r_lc(usable), expect)$outcome, "FAIL") # one row dropped
})

test_that("the fill expects one search row for each usable star and still compares the ok and error rows with the committed table", {
  fx <- r_fill_fixture()
  committed <- utils::modifyList(fx$hosted, list(n_search_ok = 3L, n_search_error = 0L)) # stage 1: three ok, one too_few_points
  r <- r_fill(fx, committed, search_fn = r_search_mix(too_few = 1003))
  expect_identical(r$state, "ok")
  expect_identical(r$counts$n_search_ok, 3L)
  expect_identical(r$counts$n_search_error, 0L)
  expect_identical(nrow(r$search), 4L)
  expect_identical(r$expect$n_searched, 4L)
  expect_identical(sector_results_compare(1001:1006, r$status, r$search, r_lc4(), r$expect)$outcome, "PASS")
  # one search row dropped
  expect_identical(sector_results_compare(1001:1006, r$status, r$search[-1L, ], r_lc4(), r$expect)$outcome, "FAIL")
  # a search that was ok in stage 1 and now raises an error
  worse <- r_fill(fx, committed, search_fn = r_search_mix(too_few = 1003, broken = 1002))
  cmp <- sector_results_compare(1001:1006, worse$status, worse$search, r_lc4(), worse$expect)
  expect_identical(cmp$outcome, "FAIL")
  expect_match(cmp$reason_class, "compute_mismatch", fixed = TRUE)
})

test_that("the committed source of a unit expects as many search rows as it has usable stars", {
  jl <- s1_jobs()
  d <- s1_job_table(2L, label = "one-detector-1")
  d$shard <- jl$shard[match(d$job, jl$job)]
  d$n_search_ok <- 199L # one usable star had too few points: ok + error is one short of the usable stars
  src <- sector_fill_sources(d, jl)
  expect_equal(src$n_usable, c(200, 200))
  expect_equal(src$n_searched, c(200, 200))
  expect_equal(src$n_search_ok, c(199, 199))
})

test_that("the fill's line carries the search seconds and the peak memory of the unit's process, and the parser reads them into the columns of the run log", {
  fx <- r_fill_fixture()
  r <- r_fill(fx)
  expect_true(is.numeric(r$search_seconds) && length(r$search_seconds) == 1L && !is.na(r$search_seconds) && r$search_seconds >= 0)
  x <- jsonlite::fromJSON(sub(paste0("^", SECTOR_REPORT_TAG, " "), "", sector_fill_line(12L, r, rss_fn = function() 7e8)))
  expect_equal(x$search_seconds, r$search_seconds)
  expect_equal(x$peak_rss_bytes, 7e8)
  r$search_seconds <- 321.5
  line <- paste0("batch 1\tlog\t", sector_fill_line(12L, r, rss_fn = function() 7e8))
  row <- sector_unit_row(12L, "f1", line, "batch 1", 80, "unit 12")
  expect_equal(row$search_seconds, 321.5)
  expect_equal(row$peak_rss_bytes, 7e8)
  expect_identical(row$fill_state, "ok")
  # an old line without the two fields leaves the columns unknown, never zero
  old <- sector_report_line(c(list(phase = "fill", job = 12L, state = "ok"), r$counts))
  row_old <- sector_unit_row(12L, "f1", paste0("batch 1\tlog\t", old), "batch 1", 80, "unit 12")
  expect_true(is.na(row_old$search_seconds))
  expect_true(is.na(row_old$peak_rss_bytes))
})

test_that("three settings are the plan's own numbers and say so; the owner's words are quoted only where they name the thing", {
  src <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  for (k in c("sector_shards_per_job", "sector_fill_units_per_job", "sector_job_timeout_minutes")) {
    line <- grep(paste0("(^CONFIG_SECTOR\\$|^  )", k, " (<-|=) "), src, value = TRUE)
    expect_length(line, 1L)
    expect_match(line, "the number is the plan's (plans/0053)", fixed = TRUE, info = k)
    expect_false(grepl("yes to all three", line, fixed = TRUE), info = k)
    day <- if (k == "sector_shards_per_job") "2026-12-30" else "2026-12-27"
    expect_match(line, paste0("MANUAL, WAIVER \\(", day, ", #85\\): Source: .*Reason: "), info = k)
  }
  for (k in c("sector_max_runner_jobs", "sector_stored_layers")) {
    line <- grep(paste0("(^CONFIG_SECTOR\\$|^  )", k, " (<-|=) "), src, value = TRUE)
    expect_match(line, "yes to all three", fixed = TRUE, info = k)
  }
})
