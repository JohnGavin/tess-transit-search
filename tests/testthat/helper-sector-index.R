# Shared fixtures of the tests of plan 0054, part A (GitHub #85): the star index of the whole-sector run and its upload. A test helper, not
# package code. Every size, count and id here is made up for the test.

# ---- fixtures: a small made-up sector ------------------------------------------------------------------------------------------------------
# Three detectors of 5, 7 and 9 stars cut into units of 4 stars: stage one_detector holds units 1 and 2 (4 and 1 stars), stage one_camera
# units 3 to 5 (4, 4 and 1 stars), the last stage units 6 and 7.
si_selection <- function() {
  data.frame(label = c("1-1", "1-2", "2-1"), camera = c(1L, 1L, 2L), ccd = c(1L, 2L, 1L), n_stars = c(5, 7, 9), stringsAsFactors = FALSE)
}
si_stages <- function() CONFIG_SECTOR$sector_stage_keys
si_jobs <- function() sector_job_list(si_selection(), 4, 100, si_stages())
SI_LAYERS_LATER <- "cadences_10min,cadences_30min,status,search"

# One committed job table, the columns sector_copy_table() reads: `ok` says whether the copy was uploaded and read back.
si_table <- function(jobs, label, n_stars, finished = "2026-12-30T10:00:00Z", ok = TRUE, layers = NA_character_) {
  data.frame(job = jobs, label = label, shard = NA_integer_, n_stars = n_stars, n_usable = n_stars,
             upload_status = if (ok) "uploaded" else "upload_failed", readback_state = if (ok) "PASS" else "FAIL",
             readback_finished_utc = finished, upload_finished_utc = finished, finished_utc = finished, upload_bytes = 1000,
             layers = layers, stringsAsFactors = FALSE)
}
si_stage1 <- function(...) si_table(1:2, "one-detector-1", c(4, 1), ...)
si_fill <- function(...) si_table(1:2, "one-detector-fill-1", NA_real_, layers = "status,search", ...)
si_stage2 <- function(...) si_table(3:5, "one-camera-1", c(4, 4, 1), layers = SI_LAYERS_LATER, ...)

si_accept <- function(scope = "one_detector", lc = list(si_stage1()), fill = list(si_fill()), jobs = si_jobs()) {
  required <- sector_index_required(jobs, si_stages(), scope)
  sector_index_accepted(lc, fill, jobs, si_stages(), required)
}

# The status file of one unit: one row per assigned star, tic ids that depend on the unit, rows kept 100 * unit + position.
si_status <- function(job, n, camera = 1L, ccd = 1L, shard = NULL) {
  ids <- 1000L * job + seq_len(n)
  data.frame(tic_id = ids, shard = shard %||% as.integer(job), status = "ok", message = NA_character_, rows_kept = 100 * job + seq_len(n),
             magnitude = 10, camera = camera, ccd = ccd, source = "fetched", stringsAsFactors = FALSE)
}
si_status_fn <- function(by_job) function(u) by_job[[as.character(u$job)]]

si_world_status <- function() {
  jobs <- si_jobs()
  stats <- list()
  for (j in 1:2) stats[[as.character(j)]] <- si_status(j, c(4L, 1L)[j], shard = jobs$shard[j])
  stats
}
si_index <- function() {
  acc <- si_accept()
  sector_index_build(acc$units, si_status_fn(si_world_status()))
}


# ---- a table of readings, as the timing script writes it -------------------------------------------------------------------------------
si_result <- function(reading, round, state = "read", seconds = 0.4, tic = 1000L + round, unit = round) {
  list(reading = reading, round = round, tic_id = tic, unit = unit, seconds = if (state == "read") seconds else NA_real_, state = state,
       n_points = if (state %in% c("read", "read_error")) 100 + round else NA_real_, n_expected = if (state %in% c("read", "read_error")) 100 + round else NA_real_,
       read_utc = "2026-12-29T09:00:00Z")
}
si_checks <- function() c(inside_prefix = "PASS", unique_paths = "PASS", one_accepted_copy = "PASS", folder_entries = "PASS")
si_table_ok <- function(index = lapply(1:5, function(k) si_result("index", k)), size = lapply(1:5, function(k) si_result("size_test", k)), checks = si_checks()) {
  sector_index_readings_table("one_detector", "index-a", "size-test-a", index, size, checks)
}

