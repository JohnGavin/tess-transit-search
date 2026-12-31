# Plan 0054 (GitHub #85), part A: the star index of the whole-sector run, the reader that times one star through it, the choice of the
# stars to time, the listing of the sector's folder and the table of readings. Every network call is an argument, so every test is offline:
# a fake GET serves made-up files, a fake clock stands in for the time, and nothing sleeps. All sizes, counts and ids here are made up for
# the test; the plan's own figures (628,730 rows, five rounds) are read back from the plan or the settings.
testthat::local_edition(3)

# ---- the accepted copies -----------------------------------------------------------------------------------------------------------------------
test_that("the scope is a stage key: the units of that stage and of the stages before it", {
  jobs <- si_jobs()
  expect_identical(sector_index_required(jobs, si_stages(), "one_detector"), 1:2)
  expect_identical(sector_index_required(jobs, si_stages(), "one_camera"), 1:5)
  expect_identical(sector_index_required(jobs, si_stages(), "rest_of_sector"), 1:7)
  expect_error(sector_index_required(jobs, si_stages(), "dataset_card"), "scope")
  expect_error(sector_index_required(jobs, si_stages(), c("one_detector", "one_camera")), "scope")
})

test_that("each unit gets the label of its light-curve copy and the label of its status copy: the fill's for stage 1, the same copy for a later stage", {
  a <- si_accept("one_camera", lc = list(si_stage1(), si_stage2()))$units
  expect_identical(a$job, 1:5)
  expect_identical(a$lc_label, c("one-detector-1", "one-detector-1", rep("one-camera-1", 3L)))
  expect_identical(a$status_label, c("one-detector-fill-1", "one-detector-fill-1", rep("one-camera-1", 3L)))
  expect_identical(a$detector, c("1-1", "1-1", "2-1", "2-1", "2-1"))
  expect_equal(a$n_stars, c(4, 1, 4, 4, 1)) # the star count of each unit comes from the committed job table
  expect_identical(a$shard, c(1L, 2L, 1L, 2L, 3L))
})

test_that("a re-run unit: the index names the newer label, and a newer copy that failed does not count", {
  newer <- si_table(1L, "one-detector-1-r1", 4, finished = "2026-12-31T10:00:00Z")
  a <- si_accept(lc = list(si_stage1(), newer))$units
  expect_identical(a$lc_label, c("one-detector-1-r1", "one-detector-1"))
  failed <- si_table(2L, "one-detector-1-r1", 1, finished = "2026-12-31T10:00:00Z", ok = FALSE)
  b <- si_accept(lc = list(si_stage1(), failed))$units
  expect_identical(b$lc_label, c("one-detector-1", "one-detector-1")) # the older copy that passed stays the accepted one
  # the same holds for the status copy of stage 1
  fill_newer <- si_table(1L, "one-detector-fill-2", NA_real_, finished = "2026-12-31T10:00:00Z", layers = "status,search")
  d <- si_accept(fill = list(si_fill(), fill_newer))$units
  expect_identical(d$status_label, c("one-detector-fill-2", "one-detector-fill-1"))
  expect_identical(d$lc_label, c("one-detector-1", "one-detector-1")) # a unit's two labels are independent
})

test_that("a unit with no accepted copy, a stage 1 with no fill, or two accepted copies that cannot be told apart: the build of the units stops", {
  expect_error(si_accept(lc = list(si_stage1()[1L, ])), "2") # unit 2 has no copy
  expect_error(si_accept(lc = list(si_table(1:2, "one-detector-1", c(4, 1), ok = FALSE))), "no accepted copy")
  expect_error(si_accept("one_camera", lc = list(si_stage1())), "no accepted copy") # stage 2's units are not recorded
  expect_error(si_accept(fill = list(si_fill()[1L, ])), "status")
  expect_error(si_accept(fill = list()), "status")
  # two copies of one unit that passed at the same second under two labels: which is newer is not known
  tie <- si_table(1L, "one-detector-1-r1", 4)
  expect_error(si_accept(lc = list(si_stage1(), tie)), "two accepted copies")
  tie_fill <- si_table(1L, "one-detector-fill-2", NA_real_, layers = "status,search")
  expect_error(si_accept(fill = list(si_fill(), tie_fill)), "two accepted copies")
  # a unit whose accepted copy has no star count cannot be checked
  nas <- si_stage1()
  nas$n_stars[2L] <- NA_real_
  expect_error(si_accept(lc = list(nas)), "star count")
})

# ---- the build ---------------------------------------------------------------------------------------------------------------------------------
test_that("the index has one row per star, the columns of the plan, the light-curve label and the star's own header detector", {
  idx <- si_index()
  expect_identical(names(idx), SECTOR_INDEX_COLUMNS)
  expect_identical(SECTOR_INDEX_COLUMNS, c("tic_id", "detector", "shard", "label", "n_rows", "header_detector"))
  expect_equal(nrow(idx), 5L)
  expect_false(anyDuplicated(idx$tic_id) > 0L)
  expect_identical(idx$label, rep("one-detector-1", 5L)) # not the status copy's label
  expect_identical(idx$detector, rep("1-1", 5L))
  expect_identical(idx$shard, c(1L, 1L, 1L, 1L, 2L))
  expect_equal(idx$n_rows, c(101, 102, 103, 104, 201))
  expect_identical(idx$header_detector, rep("1-1", 5L))
  expect_identical(idx$tic_id, sort(idx$tic_id)) # sorted by tic_id, the order the reader looks it up in
})

test_that("a star the fill could not read the header of has an empty header detector; a star with no usable rows is in the index with 0 rows", {
  s <- si_world_status()
  s[["1"]]$camera[2L] <- NA_integer_
  s[["1"]]$status[3L] <- "no_data"
  s[["1"]]$rows_kept[3L] <- NA_real_
  s[["1"]]$status[4L] <- "ok"
  s[["1"]]$rows_kept[4L] <- 0
  idx <- sector_index_build(si_accept()$units, si_status_fn(s))
  expect_equal(nrow(idx), 5L)
  expect_true(is.na(idx$header_detector[2L]))
  expect_equal(idx$n_rows[3L], 0) # an unknown count of a star that has no data is 0, never missing
  expect_equal(idx$n_rows[4L], 0)
  expect_false(anyNA(idx$n_rows))
})

test_that("the build stops on a star twice, a star missing, a star count that differs from the job table, a unit with two accepted copies", {
  units <- si_accept()$units
  ok <- si_world_status()
  expect_no_error(sector_index_build(units, si_status_fn(ok)))
  # a star twice: inside a unit, and in two units
  twice <- ok
  twice[["1"]]$tic_id[2L] <- twice[["1"]]$tic_id[1L]
  expect_error(sector_index_build(units, si_status_fn(twice)), "twice")
  across <- ok
  across[["2"]]$tic_id <- ok[["1"]]$tic_id[1L]
  expect_error(sector_index_build(units, si_status_fn(across)), "twice")
  # a star missing: the unit holds one row fewer than the job table says
  missing <- ok
  missing[["1"]] <- ok[["1"]][-4L, ]
  expect_error(sector_index_build(units, si_status_fn(missing)), "3 stars.*4")
  # a star count that differs from the job table, the other way
  more <- ok
  more[["2"]] <- si_status(2L, 2L, shard = 2L)
  expect_error(sector_index_build(units, si_status_fn(more)), "2 stars.*1")
  # a unit with two accepted copies
  dup <- rbind(units, units[1L, ])
  expect_error(sector_index_build(dup, si_status_fn(ok)), "two accepted copies")
  # a status file that cannot be read stops the build and names the unit
  expect_error(sector_index_build(units, function(u) stop("HTTP 503")), "unit 1.*HTTP 503")
  # a status file of another shard, a missing column, a made-up (negative) id, an ok star with no count
  other <- ok
  other[["1"]]$shard <- 9L
  expect_error(sector_index_build(units, si_status_fn(other)), "shard")
  nocol <- ok
  nocol[["1"]]$rows_kept <- NULL
  expect_error(sector_index_build(units, si_status_fn(nocol)), "rows_kept")
  neg <- ok
  neg[["1"]]$tic_id[1L] <- -5L
  expect_error(sector_index_build(units, si_status_fn(neg)), "tic_id")
  nac <- ok
  nac[["1"]]$rows_kept[1L] <- NA_real_
  expect_error(sector_index_build(units, si_status_fn(nac)), "rows_kept")
  expect_error(sector_index_build(units[0L, ], si_status_fn(ok)), "no unit")
})

test_that("a re-run unit: the index built from the newer copy names the newer label in every row of the unit", {
  newer <- si_table(1L, "one-detector-1-r1", 4, finished = "2026-12-31T10:00:00Z")
  idx <- sector_index_build(si_accept(lc = list(si_stage1(), newer))$units, si_status_fn(si_world_status()))
  expect_identical(idx$label, c(rep("one-detector-1-r1", 4L), "one-detector-1"))
})

# ---- writing the index -------------------------------------------------------------------------------------------------------------------------
test_that("the index is written as parquet, one file for all detectors and one per detector, at the paths of sector_index_paths()", {
  s <- si_world_status()
  jobs <- si_jobs()
  units <- si_accept("one_camera", lc = list(si_stage1(), si_stage2()))$units
  for (j in 3:5) s[[as.character(j)]] <- si_status(j, c(4L, 4L, 1L)[j - 2L], camera = 2L, ccd = 1L, shard = jobs$shard[j])
  idx <- sector_index_build(units, si_status_fn(s))
  d <- withr::local_tempdir()
  man <- sector_index_write(idx, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, "index-a", d)
  paths <- sector_index_paths(CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, "index-a", c("1-1", "2-1"))
  base <- sector_stage_prefix(CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, "index-a")
  expect_identical(sort(paste0(base, "/", man$file)), sort(c(paths$sector, unname(paths$detector))))
  expect_setequal(names(man), c("file", "bytes", "rows", "sha256"))
  expect_true(all(file.exists(file.path(d, man$file))))
  expect_equal(man$bytes, as.numeric(file.size(file.path(d, man$file))))
  expect_identical(man$sha256, unname(vapply(file.path(d, man$file), function(p) digest::digest(readBin(p, "raw", file.size(p)), algo = "sha256", serialize = FALSE), character(1))))
  whole <- as.data.frame(nanoparquet::read_parquet(file.path(d, "star_index.parquet")))
  expect_equal(nrow(whole), nrow(idx))
  expect_equal(whole$tic_id, idx$tic_id)
  expect_equal(whole$n_rows, idx$n_rows)
  expect_identical(names(whole), SECTOR_INDEX_COLUMNS)
  for (det in c("1-1", "2-1")) {
    part <- as.data.frame(nanoparquet::read_parquet(file.path(d, sprintf("cam%s-ccd%s", sub("-.*", "", det), sub(".*-", "", det)), "star_index.parquet")))
    expect_equal(part$tic_id, idx$tic_id[idx$detector == det])
  }
  expect_equal(man$rows[man$file == "star_index.parquet"], nrow(idx))
  # a label the run-label rule does not allow stops the write
  expect_error(sector_index_write(idx, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, "Bad_Label", d), "label")
  expect_error(sector_index_write(idx[0L, ], CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, "index-b", d), "no star")
})

# ---- the made-up index -------------------------------------------------------------------------------------------------------------------------
si_plan_text <- function() paste(gsub("[[:space:]]+", " ", readLines(file.path(project_root, "plans", "0054-stage-2-check.md"), warn = FALSE, encoding = "UTF-8")), collapse = " ")

test_that("the made-up index has the plan's row count, the right count per detector, the columns of the real one and ids no real star has", {
  sel <- s1_selection()
  want <- as.numeric(sub(",", "", regmatches(si_plan_text(), regexec("an index of ([0-9,]+) made-up rows", si_plan_text()))[[1L]][2L]))
  expect_equal(want, 628730)
  syn <- sector_index_synthetic(sel, CONFIG_CCD_FULL$shard_size, c(12000, 13000, 14000), CONFIG_SECTOR$sector_index_seed, "size-test-a")
  expect_equal(nrow(syn), want)
  expect_equal(nrow(syn), sum(sel$n_stars))
  expect_identical(names(syn), SECTOR_INDEX_COLUMNS)
  per <- table(syn$detector)
  expect_equal(as.numeric(per[sel$label]), sel$n_stars)
  expect_true(all(syn$tic_id < 0L)) # a real TIC id is a positive whole number, so a negative one is never a real star
  expect_false(anyDuplicated(syn$tic_id) > 0L)
  expect_identical(syn$tic_id, sort(syn$tic_id))
  expect_true(all(syn$label == "size-test-a"))
  expect_true(all(syn$n_rows %in% c(12000, 13000, 14000)))
  expect_true(all(syn$shard >= 1L & syn$shard <= ceiling(max(sel$n_stars) / CONFIG_CCD_FULL$shard_size)))
  expect_equal(max(syn$shard[syn$detector == sel$label[1L]]), ceiling(sel$n_stars[1L] / CONFIG_CCD_FULL$shard_size))
  # its file name says it is made up
  expect_match(SECTOR_INDEX_SYNTHETIC_FILE, "synthetic")
  expect_identical(SECTOR_INDEX_SYNTHETIC_FILE, "synthetic_star_index.parquet")
})

test_that("the made-up index is seeded and leaves the caller's random numbers alone; the build refuses a made-up id", {
  sel <- si_selection()
  a <- sector_index_synthetic(sel, 4, c(10, 20, 30), 7L, "size-test-a")
  b <- sector_index_synthetic(sel, 4, c(10, 20, 30), 7L, "size-test-a")
  d <- sector_index_synthetic(sel, 4, c(10, 20, 30), 8L, "size-test-a")
  expect_identical(a, b)
  expect_false(identical(a$detector, d$detector) && identical(a$n_rows, d$n_rows))
  set.seed(99)
  before <- .Random.seed
  sector_index_synthetic(sel, 4, c(10, 20, 30), 7L, "size-test-a")
  expect_identical(.Random.seed, before)
  expect_error(sector_index_synthetic(sel, 4, numeric(), 7L, "size-test-a"), "row_counts")
  expect_error(sector_index_synthetic(sel, 4, c(10, 20), 7L, "Bad Label"), "label")
  # the real build never takes a negative id
  neg <- si_world_status()
  neg[["1"]]$tic_id[1L] <- a$tic_id[1L]
  expect_error(sector_index_build(si_accept()$units, si_status_fn(neg)), "tic_id")
})

test_that("the made-up index is written under a label of its own, with its own file name, and the ids to look up are drawn by the seed", {
  sel <- si_selection()
  syn <- sector_index_synthetic(sel, 4, c(10, 20, 30), 7L, "size-test-a")
  d <- withr::local_tempdir()
  man <- sector_index_write_synthetic(syn, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, "size-test-a", d)
  expect_identical(man$file, SECTOR_INDEX_SYNTHETIC_FILE)
  expect_true(file.exists(file.path(d, SECTOR_INDEX_SYNTHETIC_FILE)))
  expect_equal(nrow(as.data.frame(nanoparquet::read_parquet(file.path(d, SECTOR_INDEX_SYNTHETIC_FILE)))), sum(sel$n_stars))
  expect_identical(sector_index_synthetic_path(CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, "size-test-a"),
                   paste0(sector_stage_prefix(CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, "size-test-a"), "/", SECTOR_INDEX_SYNTHETIC_FILE))
  ids <- sector_index_synthetic_ids(sum(sel$n_stars), 5L, 7L)
  expect_length(ids, 5L)
  expect_true(all(ids %in% syn$tic_id)) # each drawn id is a row of the made-up index
  expect_false(anyDuplicated(ids) > 0L)
  expect_identical(ids, sector_index_synthetic_ids(sum(sel$n_stars), 5L, 7L))
  expect_false(identical(ids, sector_index_synthetic_ids(sum(sel$n_stars), 5L, 8L)))
})

# ---- the reader of one star ----------------------------------------------------------------------------------------------------------------------
# ---- the reader: ONE range request for the star's part of the real per-star file (plan 0054, fold of 2026-12-31) ----------------------------------
# A made-up world of two units whose stars have byte ranges: the parts of each unit lie end to end in its per-star file (`by_star_10min`).
sr_world <- function() {
  s <- si_world_status()
  parts <- list()
  for (j in 1:2) {
    st <- s[[as.character(j)]]
    bytes <- lapply(seq_len(nrow(st)), function(i) si_cad_bytes(st[i, , drop = FALSE]))
    len <- vapply(bytes, length, numeric(1))
    st$part_start <- c(0, cumsum(len))[seq_len(nrow(st))]
    st$part_bytes <- len
    s[[as.character(j)]] <- st
    parts[[j]] <- do.call(c, bytes)
  }
  list(status = s, parts = parts)
}
sr_index_url <- sector_hub_url("owner/name", "sector/s0098/index-a/star_index.parquet")
sr_part_url <- function(shard) sector_hub_url("owner/name", sprintf("sector/s0098/one-detector-1/cam1-ccd1/by_star_10min/shard-%05d.bin", shard))
sr_cadence_url <- function(shard) sector_hub_url("owner/name", sprintf("sector/s0098/one-detector-1/cam1-ccd1/cadences_10min/shard-%05d.parquet", shard))
sr_files <- function(w = sr_world()) {
  idx <- sector_index_build(si_accept()$units, si_status_fn(w$status))
  files <- list()
  files[[sr_index_url]] <- si_index_bytes(idx)
  files[[sr_part_url(1L)]] <- w$parts[[1L]]
  files[[sr_part_url(2L)]] <- w$parts[[2L]]
  files[[sr_cadence_url(1L)]] <- si_cad_bytes(w$status[["1"]]) # the whole 10-minute file is there, and must never be asked for
  files[[sr_cadence_url(2L)]] <- si_cad_bytes(w$status[["2"]])
  files
}
# a fake range request over the same files: answers 206 with exactly the bytes asked for, and logs every request
sr_range <- function(files, log = NULL, status = 206L) {
  function(url, start, bytes) {
    if (!is.null(log)) log$ranges[[length(log$ranges) + 1L]] <- list(url = url, start = start, bytes = bytes)
    hit <- files[[url]]
    if (is.null(hit)) list(status = 404L, content = raw()) else list(status = status, content = hit[(start + 1):(start + bytes)])
  }
}
sr_read <- function(lookup, files = sr_files(), get_fn = si_get(files), range_fn = sr_range(files), target = NULL, now_fn = si_clock(0.5)) {
  sector_perstar_read(sr_index_url, lookup, function(label, detector, shard) {
    sector_hub_url("owner/name", paste0(sector_stage_prefix("sector", 98L, label), "/", sector_perstar_real_file_rel(detector, shard)))
  }, get_fn, range_fn, now_fn, target = target)
}

test_that("a round downloads the index and ONE byte range of the star's per-star file, and never the unit's whole 10-minute file", {
  w <- sr_world()
  files <- sr_files(w)
  log <- new.env()
  r <- sr_read(1003L, files, get_fn = si_get(files, log), range_fn = sr_range(files, log))
  expect_identical(r$state, "read")
  expect_equal(r$seconds, 0.5)
  expect_equal(r$n_points, 103) # the star's own rows, not its neighbours'
  expect_equal(r$n_expected, 103)
  expect_identical(log$urls, sr_index_url) # the only whole download is the index
  expect_length(log$ranges, 1L) # ONE request for the part
  row <- w$status[["1"]][w$status[["1"]]$tic_id == 1003L, ]
  expect_identical(log$ranges[[1L]]$url, sr_part_url(1L))
  expect_equal(log$ranges[[1L]]$start, row$part_start)
  expect_equal(log$ranges[[1L]]$bytes, row$part_bytes)
  expect_false(sr_cadence_url(1L) %in% c(log$urls, vapply(log$ranges, function(x) x$url, character(1))))
  # a star of the other unit reads the other file
  log2 <- new.env()
  r2 <- sr_read(2001L, files, get_fn = si_get(files, log2), range_fn = sr_range(files, log2))
  expect_identical(r2$state, "read")
  expect_identical(log2$ranges[[1L]]$url, sr_part_url(2L))
})

test_that("a part of the wrong length, a missing part, a count that differs, a star with no range or not in the index are a failed read", {
  w <- sr_world()
  files <- sr_files(w)
  # a server that ignores the range and sends the whole file: not the part_bytes asked for
  whole <- function(url, start, bytes) list(status = 206L, content = files[[url]])
  r <- sr_read(1001L, files, range_fn = whole)
  expect_identical(r$state, "read_error")
  expect_true(is.na(r$seconds))
  expect_match(r$detail, "returned")
  # the part is not there
  expect_identical(sr_read(1001L, files, range_fn = function(url, start, bytes) list(status = 404L, content = raw()))$state, "read_error")
  # the index says the star has one point more than its part holds: the count differs
  w3 <- w
  w3$status[["1"]]$rows_kept[1L] <- w3$status[["1"]]$rows_kept[1L] + 1
  files3 <- sr_files(w3)
  r3 <- sr_read(1001L, files3)
  expect_identical(r3$state, "read_error")
  expect_match(r3$detail, "points")
  # bytes that are not a parquet file
  expect_identical(sr_read(1001L, files, range_fn = function(url, start, bytes) list(status = 206L, content = raw(bytes)))$state, "read_error") # bytes that are not parquet
  # a star that is not in the index
  expect_identical(sr_read(99999L, files)$state, "read_error")
  # a star whose row has no range (a star of stage 1, or one with no rows): never read from another file
  gone <- w$status[["1"]]$part_bytes[2L]
  w$status[["1"]]$part_start[3:4] <- w$status[["1"]]$part_start[3:4] - gone # the parts after it close the gap, as in a file
  w$status[["1"]]$part_start[2L] <- NA_real_
  w$status[["1"]]$part_bytes[2L] <- NA_real_
  w$status[["1"]]$rows_kept[2L] <- 0
  files2 <- sr_files(w)
  log <- new.env()
  r2 <- sr_read(1002L, files2, get_fn = si_get(files2, log), range_fn = sr_range(files2, log))
  expect_identical(r2$state, "read_error")
  expect_null(log$ranges)
  expect_identical(log$urls, sr_index_url) # nothing else was downloaded, in particular not the 10-minute file
  # an index with no range columns at all (the index of stage 1) is not readable by this reader
  plain <- list()
  plain[[sr_index_url]] <- si_index_bytes(si_index())
  expect_identical(sr_read(1001L, plain)$state, "read_error")
})

test_that("a Hub that does not answer, 429 and 5xx on the part are told apart; the time is empty for each", {
  files <- sr_files()
  at_part <- function(code) function(url, start, bytes) list(status = code, content = raw())
  expect_identical(sr_read(1001L, files, range_fn = at_part(429L))$state, "hub_429")
  expect_identical(sr_read(1001L, files, range_fn = at_part(503L))$state, "hub_unreachable")
  expect_identical(sr_read(1001L, files, range_fn = function(url, start, bytes) stop("connection reset"))$state, "hub_unreachable")
  expect_true(is.na(sr_read(1001L, files, range_fn = at_part(429L))$seconds))
  expect_identical(sr_read(1001L, files, get_fn = function(url) list(status = 404L, content = raw()))$state, "not_built")
})

test_that("the size test: the made-up index is looked up, the part read is a real star's by the range of its row in the real index", {
  w <- sr_world()
  files <- sr_files(w)
  syn <- sector_index_synthetic(si_selection(), 4, c(10, 20, 30), 7L, "size-test-a")
  d <- withr::local_tempdir()
  sector_index_write_synthetic(syn, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, "size-test-a", d)
  syn_url <- "https://hub.example/synthetic.parquet"
  files[[syn_url]] <- readBin(file.path(d, SECTOR_INDEX_SYNTHETIC_FILE), "raw", file.size(file.path(d, SECTOR_INDEX_SYNTHETIC_FILE)))
  real <- sector_index_build(si_accept()$units, si_status_fn(w$status))
  target <- real[real$tic_id == 2001L, ]
  log <- new.env()
  r <- sector_perstar_read(syn_url, syn$tic_id[3L], function(label, detector, shard) {
    sector_hub_url("owner/name", paste0(sector_stage_prefix("sector", 98L, label), "/", sector_perstar_real_file_rel(detector, shard)))
  }, si_get(files, log), sr_range(files, log), si_clock(0.75), target = target)
  expect_identical(r$state, "read")
  expect_equal(r$seconds, 0.75)
  expect_equal(r$n_points, 201)
  expect_identical(log$urls, syn_url) # the made-up index, then only a range
  expect_length(log$ranges, 1L)
  expect_identical(log$ranges[[1L]]$url, sr_part_url(2L))
  expect_equal(log$ranges[[1L]]$start, target$part_start)
  # a made-up id that is not in the made-up index, a target with no range and a count that differs are failed reads
  fil <- function(label, detector, shard) sector_hub_url("owner/name", paste0(sector_stage_prefix("sector", 98L, label), "/", sector_perstar_real_file_rel(detector, shard)))
  go <- function(id, tg) sector_perstar_read(syn_url, id, fil, si_get(files), sr_range(files), si_clock(), target = tg)$state
  expect_identical(go(5L, target), "read_error")
  none <- target
  none$part_start <- NA_real_
  expect_identical(go(syn$tic_id[3L], none), "read_error")
  wrong <- target
  wrong$n_rows <- 202
  expect_identical(go(syn$tic_id[3L], wrong), "read_error")
})

test_that("the default GET reports the status of the Hub's answer and does not turn an HTTP error into an error", {
  # hf_http() is replaced by a fake: no network
  local_override("hf_http", function(url, range = NULL, head = FALSE) list(status = 429L, headers = c(), body = as.raw(1:3)))
  a <- sector_index_http_get("https://hub.example/x")
  expect_identical(a$status, 429L)
  expect_identical(a$content, as.raw(1:3))
  local_override("hf_http", function(url, range = NULL, head = FALSE) stop("Could not resolve host"))
  expect_error(sector_index_http_get("https://hub.example/x"), "resolve")
})

test_that("the Hub address of a file in the sector dataset, and the cadence file of a star's unit", {
  expect_identical(sector_hub_url("owner/name", "sector/s0001/a/b.parquet"), "https://huggingface.co/datasets/owner/name/resolve/main/sector/s0001/a/b.parquet")
  expect_identical(sector_index_cadence_path("sector", 98L, "one-detector-1", "1-3", 7L),
                   "sector/s0098/one-detector-1/cam1-ccd3/cadences_10min/shard-00007.parquet")
  expect_error(sector_index_cadence_path("sector", 98L, "one-detector-1", "x", 7L), "detector")
  expect_error(sector_hub_url("", "a"), "dataset")
})

# ---- the stars to time -------------------------------------------------------------------------------------------------------------------------
si_big_index <- function(n_units = 14L, per_unit = 6L, zero_units = integer()) {
  det <- rep(c("1-1", "1-2"), length.out = n_units)
  rows <- lapply(seq_len(n_units), function(u) {
    data.frame(tic_id = 100000L * u + seq_len(per_unit), detector = det[u], shard = as.integer((u + 1L) %/% 2L), label = "one-detector-1",
               n_rows = if (u %in% zero_units) 0 else 50 + seq_len(per_unit), header_detector = det[u], stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}
si_big_jobs <- function(n_units = 14L) {
  data.frame(job = seq_len(n_units), stage = "one_detector", chunk = 1L, chunk_label = "one-detector-1", camera = 1L,
             ccd = rep(c(1L, 2L), length.out = n_units), detector = rep(c("1-1", "1-2"), length.out = n_units),
             shard = as.integer((seq_len(n_units) + 1L) %/% 2L), stringsAsFactors = FALSE)
}

test_that("ten stars in ten different units are chosen by the seed, each with usable rows, and the choice is the same every time", {
  idx <- si_big_index()
  jobs <- si_big_jobs()
  # the index's own rows name their unit by detector and shard; the job list maps that to the unit number
  idx$shard <- jobs$shard[match(seq_len(14L)[rep(seq_len(14L), each = 6L)], jobs$job)]
  idx$detector <- jobs$detector[match(rep(seq_len(14L), each = 6L), jobs$job)]
  p <- sector_index_pick(idx, jobs, 10L, 54L)
  expect_equal(nrow(p), 10L)
  expect_false(anyDuplicated(p$unit) > 0L)
  expect_true(all(p$n_rows > 0))
  expect_true(all(p$tic_id %in% idx$tic_id))
  expect_true(all(c(SECTOR_INDEX_COLUMNS, "unit") %in% names(p)))
  expect_identical(p$unit, jobs$job[match(paste(p$detector, p$shard), paste(jobs$detector, jobs$shard))])
  expect_identical(p, sector_index_pick(idx, jobs, 10L, 54L))
  expect_false(identical(p$tic_id, sector_index_pick(idx, jobs, 10L, 55L)$tic_id))
  set.seed(5)
  before <- .Random.seed
  sector_index_pick(idx, jobs, 10L, 54L)
  expect_identical(.Random.seed, before)
  # a star already used is not chosen again
  q <- sector_index_pick(idx, jobs, 10L, 54L, exclude = p$tic_id)
  expect_length(intersect(q$tic_id, p$tic_id), 0L)
})

test_that("a star with no usable rows is in the index with 0 rows and is never chosen, for any seed; a unit with no usable star is never drawn", {
  idx <- si_big_index()
  jobs <- si_big_jobs()
  idx$shard <- jobs$shard[rep(seq_len(14L), each = 6L)]
  idx$detector <- jobs$detector[rep(seq_len(14L), each = 6L)]
  idx$n_rows[idx$tic_id %% 100000L %in% c(1L, 2L, 3L)] <- 0
  idx$n_rows[idx$tic_id %/% 100000L == 4L] <- 0 # every star of unit 4 has no data
  expect_true(any(idx$n_rows == 0))
  for (seed in 1:40) {
    p <- sector_index_pick(idx, jobs, 10L, seed)
    expect_true(all(p$n_rows > 0), info = seed)
    expect_false(4L %in% p$unit, info = seed)
    expect_false(anyDuplicated(p$unit) > 0L, info = seed)
  }
  # too few units with usable rows: the choice stops, naming the numbers
  expect_error(sector_index_pick(idx, jobs, 14L, 1L), "13")
  # an index row whose unit is not in the job list
  stray <- idx
  stray$shard[1L] <- 99L
  expect_error(sector_index_pick(stray, jobs, 3L, 1L), "job list")
})

# ---- the draw for the speed reading takes only stars with a byte range (plan 0054, fold of 2026-12-31) -----------------------------------------------
si_ranged_index <- function(no_range_units = integer()) {
  idx <- si_big_index()
  jobs <- si_big_jobs()
  idx$shard <- jobs$shard[rep(seq_len(14L), each = 6L)]
  idx$detector <- jobs$detector[rep(seq_len(14L), each = 6L)]
  idx$part_start <- 1000 * seq_len(nrow(idx))
  idx$part_bytes <- 500
  idx[idx$tic_id %/% 100000L %in% no_range_units, c("part_start", "part_bytes")] <- NA_real_
  idx
}

test_that("with ranged = TRUE a star with no byte range is never drawn, whatever the seed: the stars of stage 1 are left out by rule", {
  idx <- si_ranged_index(no_range_units = 1:4) # units 1 to 4 have no per-star file (stage 1)
  jobs <- si_big_jobs()
  idx$part_start[idx$tic_id %% 100000L == 2L] <- NA_real_ # and one star of every other unit has none
  idx$part_bytes[idx$tic_id %% 100000L == 2L] <- NA_real_
  for (seed in 1:40) {
    p <- sector_index_pick(idx, jobs, 10L, seed, ranged = TRUE)
    expect_false(anyNA(p$part_start), info = seed)
    expect_false(anyNA(p$part_bytes), info = seed)
    expect_true(all(p$part_bytes > 0), info = seed)
    expect_false(any(p$unit %in% 1:4), info = seed)
    expect_false(anyDuplicated(p$unit) > 0L, info = seed)
  }
  # without the flag the draw is the old one (a star with no range may be drawn)
  expect_true(any(vapply(1:40, function(seed) any(sector_index_pick(idx, jobs, 10L, seed)$unit %in% 1:4), logical(1))))
})

test_that("the draw stops loudly, and never samples a star with no range, when the index has no range columns or too few units have a star with one", {
  jobs <- si_big_jobs()
  plain <- si_ranged_index()
  plain$part_start <- NULL
  plain$part_bytes <- NULL
  expect_error(sector_index_pick(plain, jobs, 10L, 54L, ranged = TRUE), "byte range")
  few <- si_ranged_index(no_range_units = 1:5) # 9 units left, 10 are needed
  expect_error(sector_index_pick(few, jobs, 10L, 54L, ranged = TRUE), "only 9 units")
  empty <- si_ranged_index()
  empty$part_bytes[empty$tic_id %/% 100000L == 7L] <- 0 # a part of 0 bytes is no range
  expect_false(7L %in% sector_index_pick(empty, jobs, 10L, 54L, ranged = TRUE)$unit)
})

# ---- the listing of the sector's folder -----------------------------------------------------------------------------------------------------------
si_page <- function(paths, next_url = NULL, status = 200L) {
  items <- lapply(paths, function(p) list(type = "file", path = p, size = 10))
  items <- c(items, list(list(type = "directory", path = "ignored/dir", size = 0)))
  hdr <- if (is.null(next_url)) character() else c(link = sprintf("<%s>; rel=\"next\"", next_url))
  list(status = status, headers = hdr, body = charToRaw(jsonlite::toJSON(items, auto_unbox = TRUE)))
}
si_pager <- function(pages) {
  function(url) {
    hit <- pages[[url]]
    if (is.null(hit)) list(status = 404L, headers = character(), body = raw()) else hit
  }
}
SI_LIST_URL <- "https://huggingface.co/api/datasets/owner/name/tree/main/sector/s0098?recursive=true"

test_that("the listing follows every page of the Hub's answer and keeps the files only", {
  pages <- list()
  pages[[SI_LIST_URL]] <- si_page(c("sector/s0098/a", "sector/s0098/b"), "https://x.example/p2")
  pages[["https://x.example/p2"]] <- si_page("sector/s0098/c", "https://x.example/p3")
  pages[["https://x.example/p3"]] <- si_page(c("sector/s0098/d", "sector/s0098/e"))
  l <- sector_hub_listing("owner/name", "sector/s0098", si_pager(pages))
  expect_s3_class(l, "data.frame")
  expect_identical(l$path, paste0("sector/s0098/", letters[1:5]))
  expect_true(all(c("path", "size") %in% names(l)))
})

test_that("an incomplete listing is NULL, never a shorter list: a page that fails, answers 429 or 5xx, is not JSON, links back, or a folder that is absent or empty", {
  pages <- list()
  pages[[SI_LIST_URL]] <- si_page("sector/s0098/a", "https://x.example/p2")
  pages[["https://x.example/p2"]] <- si_page("sector/s0098/b", "https://x.example/p3")
  expect_null(sector_hub_listing("owner/name", "sector/s0098", si_pager(pages))) # the third page is a 404
  pages[["https://x.example/p3"]] <- si_page("sector/s0098/c", status = 503L)
  expect_null(sector_hub_listing("owner/name", "sector/s0098", si_pager(pages)))
  pages[["https://x.example/p3"]] <- si_page("sector/s0098/c", status = 429L)
  expect_null(sector_hub_listing("owner/name", "sector/s0098", si_pager(pages)))
  pages[["https://x.example/p3"]] <- list(status = 200L, headers = character(), body = charToRaw("<html>"))
  expect_null(sector_hub_listing("owner/name", "sector/s0098", si_pager(pages)))
  loop <- list()
  loop[[SI_LIST_URL]] <- si_page("sector/s0098/a", "https://x.example/p2")
  loop[["https://x.example/p2"]] <- si_page("sector/s0098/b", SI_LIST_URL)
  expect_null(sector_hub_listing("owner/name", "sector/s0098", si_pager(loop)))
  expect_null(sector_hub_listing("owner/name", "sector/s0098", function(url) stop("Could not resolve host")))
  expect_null(sector_hub_listing("owner/name", "sector/s0098", si_pager(list()))) # the folder is absent
  empty <- list()
  empty[[SI_LIST_URL]] <- si_page(character())
  expect_null(sector_hub_listing("owner/name", "sector/s0098", si_pager(empty)))
})

test_that("an incomplete listing leaves the folder check INDETERMINATE, and the structural checks never pass on it", {
  jobs <- si_jobs()
  a <- si_accept("one_camera", lc = list(si_stage1(), si_stage2()))
  st <- sector_index_structure(a, jobs, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, character(), NULL, CONFIG_SECTOR)
  expect_identical(st$checks[["folder_entries"]], "INDETERMINATE")
  expect_identical(st$outcome, "INDETERMINATE")
  expect_identical(unname(st$checks[c("inside_prefix", "unique_paths", "one_accepted_copy")]), rep("PASS", 3L))
  expect_identical(names(st$checks), SECTOR_STRUCTURE_CHECKS)
})

test_that("with a complete listing the four checks PASS; a path outside the folder, twice, a folder of 10,000 entries or an unlisted unit is caught", {
  jobs <- si_jobs()
  a <- si_accept("one_camera", lc = list(si_stage1(), si_stage2()))
  planned <- sector_index_planned_paths(a, jobs, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, c("index-a", "size-test-a"), c("1-1", "2-1"))
  expect_false(anyDuplicated(planned) > 0L)
  prefix <- sector_prefix(CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector)
  expect_true(all(startsWith(planned, paste0(prefix, "/"))))
  expect_true(any(grepl("/index-a/star_index.parquet$", planned)))
  expect_true(any(grepl("/size-test-a/synthetic_star_index.parquet$", planned)))
  expect_true(any(grepl("/one-detector-fill-1/cam1-ccd1/status/shard-00001.parquet$", planned))) # stage 1's status file lives under the fill's label
  expect_true(any(grepl("/one-camera-1/cam2-ccd1/status/shard-00001.parquet$", planned)))
  expect_false(any(grepl("/one-camera-1/cam2-ccd1/cadences/", planned, fixed = TRUE))) # a later stage stores the layers its copy lists
  full <- data.frame(path = planned, size = 1, stringsAsFactors = FALSE)
  ok <- sector_index_structure(a, jobs, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, c("index-a", "size-test-a"), full, CONFIG_SECTOR, detectors = c("1-1", "2-1"))
  expect_identical(ok$outcome, "PASS")
  expect_identical(unname(ok$checks), rep("PASS", 4L))
  # a listing with a folder of 10,000 entries or more
  many <- rbind(full, data.frame(path = sprintf("%s/many/f%05d", prefix, seq_len(CONFIG_SECTOR$sector_hf_folder_max_entries)), size = 1))
  big <- sector_index_structure(a, jobs, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, c("index-a", "size-test-a"), many, CONFIG_SECTOR, detectors = c("1-1", "2-1"))
  expect_identical(big$outcome, "FAIL")
  expect_identical(big$checks[["folder_entries"]], "FAIL")
  # a listing that lacks a unit's status file cannot be the whole folder: INDETERMINATE, never a pass
  short <- full[!grepl("one-camera-1/cam2-ccd1/status/shard-00002", full$path, fixed = TRUE), ]
  cut <- sector_index_structure(a, jobs, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, c("index-a", "size-test-a"), short, CONFIG_SECTOR, detectors = c("1-1", "2-1"))
  expect_identical(cut$checks[["folder_entries"]], "INDETERMINATE")
  expect_false(identical(cut$outcome, "PASS"))
  # two accepted copies of a unit
  twice <- a
  twice$lc <- rbind(a$lc, a$lc[1L, ])
  dup <- sector_index_structure(twice, jobs, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, c("index-a", "size-test-a"), full, CONFIG_SECTOR, detectors = c("1-1", "2-1"))
  expect_identical(dup$checks[["one_accepted_copy"]], "FAIL")
  expect_identical(dup$outcome, "FAIL")
  # a path planned twice: a second unit that names the same detector, shard and label as unit 1 plans the same files again
  same <- a
  same$units <- rbind(a$units, transform(a$units[1L, ], job = 6L))
  same$lc <- rbind(a$lc, transform(a$lc[1L, ], job = 6L)) # the extra unit has its one accepted copy, so that only the paths are at fault
  twice_planned <- sector_index_structure(same, jobs, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, c("index-a", "size-test-a"), full, CONFIG_SECTOR, detectors = c("1-1", "2-1"))
  expect_identical(twice_planned$checks[["unique_paths"]], "FAIL")
  expect_identical(unname(twice_planned$checks[c("inside_prefix", "one_accepted_copy", "folder_entries")]), rep("PASS", 3L)) # the other three are not what failed
  expect_identical(twice_planned$outcome, "FAIL")
  # a path outside the sector's folder: the planner is replaced by one that also plans a file under another folder
  local_override("sector_index_planned_paths", function(...) c(planned, "other-folder/s0098/index-a/star_index.parquet"))
  outside <- sector_index_structure(a, jobs, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, c("index-a", "size-test-a"), full, CONFIG_SECTOR, detectors = c("1-1", "2-1"))
  expect_identical(outside$checks[["inside_prefix"]], "FAIL")
  expect_identical(outside$checks[["unique_paths"]], "PASS")
  expect_identical(outside$outcome, "FAIL")
})

# ---- the table of readings -----------------------------------------------------------------------------------------------------------------------
test_that("the table of readings has the columns of the shared interface in order, 5 + 5 + 4 rows, and passes its own check", {
  tab <- si_table_ok()
  expect_identical(names(tab), c("stage", "reading", "round", "tic_id", "unit", "seconds", "state", "n_points", "n_expected", "index_label", "value", "read_utc"))
  expect_identical(names(tab), SECTOR_READING_COLUMNS)
  expect_equal(nrow(tab), 14L)
  expect_identical(as.character(table(tab$reading)[c("index", "size_test", "structure")]), c("5", "5", "4"))
  expect_identical(tab$round[tab$reading == "index"], 1:5)
  expect_true(all(is.na(tab$round[tab$reading == "structure"])))
  expect_identical(tab$state[tab$reading == "structure"], SECTOR_STRUCTURE_CHECKS)
  expect_identical(tab$value[tab$reading == "structure"], rep("PASS", 4L))
  expect_true(all(is.na(tab$value[tab$reading != "structure"]) | !nzchar(tab$value[tab$reading != "structure"])))
  expect_true(all(tab$stage == "one_detector"))
  expect_identical(unique(tab$index_label[tab$reading == "index"]), "index-a")
  expect_identical(unique(tab$index_label[tab$reading == "size_test"]), "size-test-a")
  chk <- sector_index_readings_check(tab, 5L)
  expect_identical(chk$outcome, "PASS")
  expect_length(chk$reasons, 0L)
})

test_that("the table is written without row names, empty where unknown, and read back to the same check", {
  tab <- si_table_ok(index = lapply(1:5, function(k) si_result("index", k, state = if (k == 2L) "hub_429" else "read")))
  d <- withr::local_tempdir()
  p <- file.path(d, "readings.csv")
  sector_index_readings_write(tab, p)
  txt <- readLines(p)
  expect_identical(txt[1L], paste(SECTOR_READING_COLUMNS, collapse = ","))
  expect_equal(length(txt), 15L)
  expect_true(grepl("^one_detector,index,2,,,,hub_429,,,", txt[3L])) # the second index round: no star, no unit, no time, no count
  back <- sector_index_readings_read(p)
  expect_identical(sector_index_readings_check(back, 5L)$outcome, "PASS")
  expect_identical(back$state[back$reading == "index"], c("read", "hub_429", "read", "read", "read"))
  expect_true(is.na(back$seconds[2L]))
  # a table is never overwritten
  expect_error(sector_index_readings_write(tab, p), "already")
  expect_identical(readLines(p), txt)
  expect_error(sector_index_readings_read(file.path(d, "none.csv")), "readings")
})

test_that("the states of a round keep the star and the count only when the Hub answered about a real star, and the time only when read", {
  tab <- si_table_ok(index = list(si_result("index", 1L, "read_error"), si_result("index", 2L, "hub_unreachable"), si_result("index", 3L, "hub_429"),
                                  si_result("index", 4L, "not_built"), si_result("index", 5L)))
  i <- tab[tab$reading == "index", ]
  expect_identical(i$state, c("read_error", "hub_unreachable", "hub_429", "not_built", "read"))
  expect_identical(is.na(i$seconds), c(TRUE, TRUE, TRUE, TRUE, FALSE))
  expect_identical(is.na(i$tic_id), c(FALSE, TRUE, TRUE, TRUE, FALSE))
  expect_identical(is.na(i$unit), c(FALSE, TRUE, TRUE, TRUE, FALSE))
  expect_identical(is.na(i$n_points), c(FALSE, TRUE, TRUE, TRUE, FALSE))
  expect_identical(sector_index_readings_check(tab, 5L)$outcome, "PASS")
})


test_that("the star, the unit and the counts are required of a read round only; a time is still refused on a round that was not read", {
  tab <- si_table_ok(index = list(si_result("index", 1L, "read_error"), si_result("index", 2L), si_result("index", 3L), si_result("index", 4L), si_result("index", 5L)))
  chk <- function(x) sector_index_readings_check(x, 5L)
  bad <- tab
  bad[1L, c("tic_id", "unit", "n_points", "n_expected")] <- NA # a failed read with nothing known about it
  expect_identical(chk(bad)$outcome, "PASS")
  for (col in c("tic_id", "unit", "n_points", "n_expected")) {
    read_row <- tab
    read_row[2L, col] <- NA # a read round without one of the four
    expect_identical(chk(read_row)$outcome, "FAIL", info = col)
  }
  timed <- bad
  timed$seconds[1L] <- 0.4 # a time on a round that was not read
  expect_identical(chk(timed)$outcome, "FAIL")
  expect_match(paste(chk(timed)$reasons, collapse = " "), "time", fixed = TRUE)
})

test_that("the check of the table finds an incomplete or malformed one: a missing round, an unknown state, a time on a failed read, a missing check", {
  tab <- si_table_ok()
  fail <- function(x) sector_index_readings_check(x, 5L)
  expect_identical(fail(tab[-2L, ])$outcome, "FAIL") # a round missing
  expect_identical(fail(rbind(tab, tab[1L, ]))$outcome, "FAIL") # a round twice
  bad <- tab
  bad$state[1L] <- "slow"
  expect_identical(fail(bad)$outcome, "FAIL")
  bad <- tab
  bad$state[1L] <- "hub_429" # a time left on a round that has none
  expect_identical(fail(bad)$outcome, "FAIL")
  bad <- tab
  bad$seconds[1L] <- NA_real_ # a read round with no time
  expect_identical(fail(bad)$outcome, "FAIL")
  bad <- tab
  bad$seconds[1L] <- -1
  expect_identical(fail(bad)$outcome, "FAIL")
  bad <- tab
  bad$tic_id[3L] <- NA_integer_
  expect_identical(fail(bad)$outcome, "FAIL")
  expect_identical(fail(tab[tab$state != "folder_entries", ])$outcome, "FAIL")
  bad <- tab
  bad$value[bad$state == "unique_paths"] <- "MAYBE"
  expect_identical(fail(bad)$outcome, "FAIL")
  bad <- tab
  bad$stage[2L] <- "one_camera"
  expect_identical(fail(bad)$outcome, "FAIL")
  expect_identical(fail(tab[, rev(names(tab))])$outcome, "FAIL")
  expect_identical(fail(tab[0L, ])$outcome, "FAIL")
  expect_identical(sector_index_readings_check(tab, 4L)$outcome, "FAIL") # the number of rounds is an argument: 5 rows are not 4 rounds
  expect_match(paste(fail(tab[-2L, ])$reasons, collapse = " "), "index")
})

test_that("the path of the table is named by the stage key, in plans/", {
  expect_identical(sector_index_readings_path("one_detector", "plans"), file.path("plans", "sector_one_detector_readings.csv"))
  expect_identical(sector_index_readings_path("one_camera", "x"), file.path("x", "sector_one_camera_readings.csv"))
  expect_error(sector_index_readings_path("bad stage", "plans"), "stage")
})

# ---- the rounds of one dispatch -------------------------------------------------------------------------------------------------------------------
si_time_setup <- function(real_state = "read", size = "size-test-a", no_range_units = integer()) {
  idx <- si_ranged_index(no_range_units) # the real index of a stage 2 or 3 run: every star has a byte range, but those of the units in no_range_units
  jobs <- si_big_jobs()
  list(real = list(state = real_state, data = if (real_state == "read") idx else NULL), jobs = jobs, size = size)
}
si_spawn_ok <- function(rec) {
  function(spec) {
    rec$specs[[length(rec$specs) + 1L]] <- spec
    list(reading = spec$reading, round = spec$round, tic_id = spec$target$tic_id %||% spec$lookup_id, unit = spec$unit, seconds = 0.5, state = "read",
         n_points = spec$target$n_rows %||% 70, n_expected = spec$target$n_rows %||% 70, read_utc = "2026-12-29T09:00:00Z")
  }
}

test_that("each round is one child, ten different stars in ten different units, and the size test looks up a made-up id but reads a real star not used in reading 1", {
  s <- si_time_setup()
  rec <- new.env()
  rec$specs <- list()
  out <- sector_index_time_rounds(s$real, s$jobs, 5L, 54L, 628730L, s$size, "owner/name", "sector", 98L, "index-a", si_spawn_ok(rec))
  expect_length(rec$specs, 10L)
  expect_identical(vapply(rec$specs, function(x) x$reading, character(1)), rep(c("index", "size_test"), each = 5L))
  expect_identical(vapply(rec$specs, function(x) x$round, integer(1)), rep(1:5, 2L))
  units <- vapply(rec$specs, function(x) x$unit, integer(1))
  expect_false(anyDuplicated(units) > 0L) # ten different units, so no light-curve file is read twice
  real_ids <- vapply(rec$specs[1:5], function(x) x$lookup_id, numeric(1))
  tgt_ids <- vapply(rec$specs[6:10], function(x) x$target$tic_id, numeric(1))
  expect_length(intersect(real_ids, tgt_ids), 0L) # a star not used in reading 1
  expect_true(all(vapply(rec$specs[1:5], function(x) is.null(x$target), logical(1)))) # reading 1: the index row itself names the file
  expect_true(all(vapply(rec$specs[6:10], function(x) x$lookup_id < 0, logical(1)))) # reading 2 looks up a made-up id
  expect_true(all(vapply(rec$specs[6:10], function(x) grepl(SECTOR_INDEX_SYNTHETIC_FILE, x$index_path, fixed = TRUE) && grepl("size-test-a", x$index_path, fixed = TRUE), logical(1))))
  expect_true(all(vapply(rec$specs[1:5], function(x) grepl("index-a/star_index.parquet$", x$index_path), logical(1))))
  expect_true(all(vapply(rec$specs, function(x) identical(x$repo, "owner/name"), logical(1))))
  expect_length(out$index, 5L)
  expect_length(out$size_test, 5L)
  expect_true(all(vapply(c(out$index, out$size_test), function(r) identical(r$state, "read"), logical(1))))
  # the plan's rule: the same seed gives the same ten stars
  rec2 <- new.env()
  rec2$specs <- list()
  sector_index_time_rounds(s$real, s$jobs, 5L, 54L, 628730L, s$size, "owner/name", "sector", 98L, "index-a", si_spawn_ok(rec2))
  expect_identical(rec$specs, rec2$specs)
})

test_that("an index that is not there, or a Hub that cannot be reached, gives ten rounds of that state and starts no child; no size-test label leaves reading 2 not built", {
  for (st in c("not_built", "hub_429", "hub_unreachable", "read_error")) {
    s <- si_time_setup(st)
    rec <- new.env()
    rec$specs <- list()
    out <- sector_index_time_rounds(s$real, s$jobs, 5L, 54L, 628730L, s$size, "owner/name", "sector", 98L, "index-a", si_spawn_ok(rec))
    expect_length(rec$specs, 0L)
    expect_identical(vapply(c(out$index, out$size_test), function(r) r$state, character(1)), rep(st, 10L), info = st)
    expect_true(all(is.na(vapply(c(out$index, out$size_test), function(r) r$seconds, numeric(1)))))
  }
  s <- si_time_setup(size = "")
  rec <- new.env()
  rec$specs <- list()
  out <- sector_index_time_rounds(s$real, s$jobs, 5L, 54L, 628730L, s$size, "owner/name", "sector", 98L, "index-a", si_spawn_ok(rec))
  expect_length(rec$specs, 5L) # reading 1 only
  expect_identical(vapply(out$index, function(r) r$state, character(1)), rep("read", 5L))
  expect_identical(vapply(out$size_test, function(r) r$state, character(1)), rep("not_built", 5L))
  # a child that returned nothing is not a state: the run stops (INDETERMINATE), it is not recorded as a failed read
  expect_error(sector_index_time_rounds(si_time_setup()$real, s$jobs, 5L, 54L, 628730L, "size-test-a", "owner/name", "sector", 98L, "index-a", function(spec) NULL), "child")
})

test_that("the rounds draw ten stars with a byte range in ten different units; reading 2 carries the range of the real star it reads", {
  s <- si_time_setup(no_range_units = 1:4)
  rec <- new.env()
  rec$specs <- list()
  out <- sector_index_time_rounds(s$real, s$jobs, 5L, 54L, 628730L, s$size, "owner/name", "sector", 98L, "index-a", si_spawn_ok(rec))
  expect_length(rec$specs, 10L)
  units <- vapply(rec$specs, function(x) x$unit, integer(1))
  expect_false(any(units %in% 1:4)) # no star of a unit without a per-star file
  expect_false(anyDuplicated(units) > 0L)
  tg <- rec$specs[6:10]
  expect_true(all(vapply(tg, function(x) !is.na(x$target$part_start) && x$target$part_bytes > 0, logical(1))))
  expect_true(all(vapply(rec$specs[1:5], function(x) !is.na(s$real$data$part_start[match(x$lookup_id, s$real$data$tic_id)]), logical(1))))
  expect_length(out$index, 5L)
})

test_that("an index with no ranges, or too few units with a range, stops the rounds: no child is started and no star without a range is timed", {
  never <- function(spec) stop("no child is started")
  s <- si_time_setup(no_range_units = 1:5) # 9 units with a range are not enough for 10 stars
  expect_error(sector_index_time_rounds(s$real, s$jobs, 5L, 54L, 628730L, s$size, "owner/name", "sector", 98L, "index-a", never), "only 9 units")
  p <- si_time_setup()
  p$real$data$part_start <- NULL
  p$real$data$part_bytes <- NULL
  expect_error(sector_index_time_rounds(p$real, p$jobs, 5L, 54L, 628730L, p$size, "owner/name", "sector", 98L, "index-a", never), "byte range")
  # without a size-test label only five stars are drawn: 5 units with a range are enough
  s5 <- si_time_setup(size = "", no_range_units = 1:9)
  rec <- new.env()
  rec$specs <- list()
  sector_index_time_rounds(s5$real, s5$jobs, 5L, 54L, 628730L, "", "owner/name", "sector", 98L, "index-a", si_spawn_ok(rec))
  expect_length(rec$specs, 5L)
})

# Real results, not hand-made lists: a child's reading through sector_index_child_run(), as the child prints it and the parent parses it.
si_child_spec <- function(reading, round, lookup, unit) {
  list(reading = reading, round = round, repo = "owner/name", root = "sector", sector = 98L, index_path = "sector/s0098/index-a/star_index.parquet",
       lookup_id = lookup, target = NULL, unit = unit)
}
si_child_round <- function(reading, round, lookup, unit, files, range_fn = sr_range(files)) {
  res <- sector_index_child_run(si_child_spec(reading, round, lookup, unit), si_get(files), range_fn, now_fn = si_clock(0.5), utc_fn = function() "2026-12-29T09:00:00Z")
  sector_index_child_parse(sector_index_child_line(res)) # through the line the child prints
}
# Five rounds of each reading, all read except round 3 of reading 1, which met `files3`/`range3` instead of the good Hub; the star of that round is `lookup`.
si_table_with_failed_round <- function(files3, range3, lookup = 1001L) {
  good <- sr_files()
  ids <- c(1002L, 1003L, 1001L, 1004L, 2001L) # round 3 is star 1001, the first star of the first unit
  units <- c(1L, 1L, 1L, 1L, 2L)
  index <- lapply(1:5, function(k) if (k == 3L) si_child_round("index", k, lookup, units[k], files3, range3) else si_child_round("index", k, ids[k], units[k], good))
  size <- lapply(1:5, function(k) si_child_round("size_test", k, ids[k], units[k], good))
  sector_index_readings_table("one_detector", "index-a", "size-test-a", index, size, si_checks())
}

test_that("a read_error round from a real reader result goes through the table and the check: a failed read is a row, never a table that is refused", {
  files <- sr_files()
  on_part <- function(code) sr_range(files, status = code)
  junk <- files
  junk[[sr_index_url]] <- as.raw(1:30)
  whole <- function(url, start, bytes) list(status = 206L, content = files[[url]])
  cases <- list(
    "404 on the part" = list(files = files, range = function(url, start, bytes) list(status = 404L, content = raw())),
    "403 on the part" = list(files = files, range = function(url, start, bytes) list(status = 403L, content = raw())),
    "an index that is not a parquet file" = list(files = junk, range = sr_range(junk)),
    "a star that is not in the index" = list(files = files, range = sr_range(files), lookup = 99999L),
    "a server that sends the whole file" = list(files = files, range = whole))
  for (nm in names(cases)) {
    tab <- si_table_with_failed_round(cases[[nm]]$files, cases[[nm]]$range, cases[[nm]]$lookup %||% 1001L)
    row <- tab[tab$reading == "index" & tab$round == 3L, ]
    expect_identical(row$state, "read_error", info = nm) # the Hub answered and the read failed
    expect_true(is.na(row$seconds), info = nm)
    chk <- sector_index_readings_check(tab, 5L)
    expect_identical(chk$outcome, "PASS", info = paste(nm, paste(chk$reasons, collapse = "; ")))
    # written and read back: the same table, and the closing reads the failed read as a FAIL of item 3's reading
    d <- withr::local_tempdir()
    p <- file.path(d, "readings.csv")
    sector_index_readings_write(tab, p)
    back <- sector_index_readings_read(p)
    expect_identical(sector_index_readings_check(back, 5L)$outcome, "PASS", info = nm)
    judged <- sector_judge_readings(back, "one_detector", utils::modifyList(CONFIG_PILOT, CONFIG_SECTOR))
    expect_identical(judged$index$outcome, "FAIL", info = nm)
    expect_identical(judged$index$reason_class, "index_read_error", info = nm)
    expect_identical(judged$size_test$outcome, "PASS", info = nm)
  }
})

test_that("a child run reads through the Hub address of the dataset, by ONE byte range, and reports the star it read", {
  files <- sr_files()
  log <- new.env()
  spec <- si_child_spec("index", 3L, 1002L, 1L)
  r <- sector_index_child_run(spec, si_get(files, log), sr_range(files, log), now_fn = si_clock(0.5), utc_fn = function() "2026-12-29T09:00:00Z")
  expect_identical(r$state, "read")
  expect_identical(r$reading, "index")
  expect_identical(r$round, 3L)
  expect_equal(r$tic_id, 1002)
  expect_identical(r$unit, 1L)
  expect_equal(r$n_points, 102)
  expect_equal(r$seconds, 0.5)
  expect_identical(r$read_utc, "2026-12-29T09:00:00Z")
  expect_identical(log$urls, sr_index_url)
  expect_length(log$ranges, 1L)
  expect_identical(log$ranges[[1L]]$url, sr_part_url(1L))
  # a line of the child's output round-trips, missing numbers included
  line <- sector_index_child_line(list(reading = "size_test", round = 2L, tic_id = NA_real_, unit = NA_integer_, seconds = NA_real_, state = "hub_429",
                                       n_points = NA_real_, n_expected = NA_real_, read_utc = "2026-12-29T09:00:00Z"))
  back <- sector_index_child_parse(c("noise", line, "more noise"))
  expect_identical(back$state, "hub_429")
  expect_identical(back$round, 2L)
  expect_true(is.na(back$seconds))
  expect_null(sector_index_child_parse(c("noise", "no result line")))
  expect_null(sector_index_child_parse(character()))
})


test_that("a parent that could not read the index gives ten rounds of that state, and the table of them passes its check and is recorded", {
  for (st in c("read_error", "not_built", "hub_429", "hub_unreachable")) {
    s <- si_time_setup(st)
    out <- sector_index_time_rounds(s$real, s$jobs, 5L, 54L, 628730L, s$size, "owner/name", "sector", 98L, "index-a", function(spec) stop("no child is started"))
    tab <- sector_index_readings_table("one_detector", "index-a", "size-test-a", out$index, out$size_test, si_checks())
    expect_identical(unique(tab$state[tab$reading != "structure"]), st, info = st)
    chk <- sector_index_readings_check(tab, 5L)
    expect_identical(chk$outcome, "PASS", info = paste(st, paste(chk$reasons, collapse = "; ")))
    d <- withr::local_tempdir()
    sector_index_readings_write(tab, file.path(d, "readings.csv"))
    expect_identical(sector_index_readings_check(sector_index_readings_read(file.path(d, "readings.csv")), 5L)$outcome, "PASS", info = st)
  }
})

# ---- one home for each constant and helper of the two parts -------------------------------------------------------------------------------------
test_that("no constant or function of the sector files is defined in two files, so part A and part B share one home for each", {
  files <- list.files(file.path(project_root, "R"), pattern = "^sector_.*[.]R$", full.names = TRUE)
  expect_gt(length(files), 5L)
  defs <- lapply(files, function(f) {
    ex <- parse(f, keep.source = FALSE)
    nm <- vapply(ex, function(e) if (is.call(e) && as.character(e[[1L]])[1L] %in% c("<-", "=") && is.name(e[[2L]])) as.character(e[[2L]]) else NA_character_, character(1))
    unique(nm[!is.na(nm)])
  })
  all_names <- unlist(defs)
  twice <- unique(all_names[duplicated(all_names)])
  expect_identical(twice, character(), info = paste(twice, collapse = ", "))
  # the names the two parts had each in their own copy
  expect_true(exists("SECTOR_READING_COLUMNS"))
  expect_false(exists("SECTOR_READINGS_COLUMNS"))
  expect_false(exists("SECTOR_INDEX_ROUNDS"))
  # the check of the table takes its values from the same home as the judge: the outcome words of the structure rows
  # shown by what it does: the check follows the one home, SECTOR_OUTCOMES
  maybe <- si_table_ok(checks = c(inside_prefix = "PASS", unique_paths = "PASS", one_accepted_copy = "PASS", folder_entries = "INDETERMINATE"))
  expect_identical(sector_index_readings_check(maybe, 5L)$outcome, "PASS")
  local_override("SECTOR_OUTCOMES", c("PASS", "FAIL"))
  narrowed <- sector_index_readings_check(maybe, 5L)
  expect_identical(narrowed$outcome, "FAIL")
  expect_true(any(grepl("structure: a value", narrowed$reasons, fixed = TRUE)))
  local_override("SECTOR_OUTCOMES", c("PASS", "FAIL", "INDETERMINATE", "MAYBE"))
  widened <- si_table_ok(checks = c(inside_prefix = "PASS", unique_paths = "PASS", one_accepted_copy = "PASS", folder_entries = "MAYBE"))
  expect_identical(sector_index_readings_check(widened, 5L)$outcome, "PASS")
})
