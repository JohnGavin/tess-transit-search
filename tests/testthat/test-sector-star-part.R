# Plan 0054 (GitHub #85), last fold ("The per-star file for stages 2 and 3", written before its code): stages 2 and 3 write a per-star file of the
# 10-minute averages (layer `by_star_10min`), put each star's byte range in the unit's status file, upload the file with the others, and the star
# index carries the ranges so the check reads the real file. Offline: every unit below is computed from a fake fetch in a temporary folder; nothing
# is fetched or uploaded. Each rule is planted with the input that must turn it red, next to the input that keeps it green.
testthat::local_edition(3)

sp_src <- function() list(source_tries = 2L, source_wait_s = 0, source_timeout_s = 10)
sp_compute <- function(frame = parent.frame()) {
  ids <- fake_ids()
  dirs <- shard_dirs(withr::local_tempdir(.local_envir = frame))
  job <- make_shard_jobs(ids, 10L)[[1L]]
  out <- pilot_compute(job, fake_fetch(), fake_positions(ids), dirs, row_group = 1000L, star_columns = c("time", "flux", "flux_err"),
                       cfg_search = list(), source_opts = sp_src(), search_fn = fake_search_fn, rss_fn = function() 4e8, search_rows = TRUE)
  list(out = out, dirs = dirs, job = job)
}
sp_stored <- function() CONFIG_SECTOR$sector_stored_layers
sp_read <- function(path) as.data.frame(nanoparquet::read_parquet(path))

# ---- the layer is a stored layer of stages 2 and 3 only ---------------------------------------------------------------------------------------
test_that("stages 2 and 3 store the per-star file of the 10-minute averages; stage 1 and the fill do not change", {
  st <- CONFIG_SECTOR$sector_stage_keys
  expect_identical(SECTOR_PERSTAR_LAYER, "by_star_10min")
  expect_true(SECTOR_PERSTAR_LAYER %in% sp_stored())
  expect_true(all(c("cadences_10min", "cadences_30min") %in% sp_stored()))
  for (s in st[2:3]) expect_true(SECTOR_PERSTAR_LAYER %in% sector_upload_layers(s, st, SECTOR_FILL_STAGE, sp_stored()), info = s)
  expect_identical(sector_upload_layers(st[1L], st, SECTOR_FILL_STAGE, sp_stored()), names(SHARD_LAYERS)) # stage 1: its four layers, as before
  expect_false(SECTOR_PERSTAR_LAYER %in% names(SHARD_LAYERS)) # stage 1's own `by_star` (2-minute rows) is another layer
  expect_identical(sector_upload_layers(SECTOR_FILL_STAGE, st, SECTOR_FILL_STAGE, sp_stored()), character())
  expect_error(sector_upload_layers(st[2L], st, SECTOR_FILL_STAGE, c("cadences_10min", "no_such_layer")), "layer")
  # the hosted name: <folder>/shard-NNNNN.bin, under the unit's folder
  expect_identical(sector_layer_file(SECTOR_PERSTAR_LAYER, 7L), "by_star_10min/shard-00007.bin")
  p <- sector_shard_paths("sector", 98L, "rest-of-sector-1", 1L, 2L, 7L, layers = c(sp_stored(), SECTOR_RESULT_LAYERS))
  expect_true(SECTOR_PERSTAR_LAYER %in% names(p))
  expect_match(p[[SECTOR_PERSTAR_LAYER]], "cam1-ccd2/by_star_10min/shard-00007\\.bin$")
  expect_false(any(grepl("/cadences/|/by_star/", p))) # the full cadences and stage 1's 2-minute per-star file are still not stored
})

# ---- the shard writes the file and its byte ranges ---------------------------------------------------------------------------------------------
test_that("a unit of stage 2 writes the per-star file next to its 10-minute file, lists it in its table of files, and returns each star's range", {
  u <- sp_compute()
  rng <- sector_perstar_unit_write(u$dirs, 1L, sp_stored(), u$out$n_usable)
  stage_file <- file.path(u$dirs$stage, "by_star_10min", "shard-00001.bin")
  expect_true(file.exists(stage_file))
  expect_identical(names(rng), c("tic_id", "part_start", "part_bytes"))
  lc <- sp_read(file.path(u$dirs$stage, shard_file_path("cadences_10min", 1L)))
  expect_setequal(rng$tic_id, unique(lc$tic_id)) # exactly the stars with rows in the 10-minute file, once each
  expect_identical(nrow(rng), u$out$n_usable)
  expect_false(anyDuplicated(rng$tic_id) > 0L)
  # the parts lie end to end from byte 0, and the file ends where the last one ends
  o <- rng[order(rng$part_start), ]
  expect_identical(o$part_start[1L], 0)
  expect_equal(o$part_start[-1L], (o$part_start + o$part_bytes)[-nrow(o)])
  expect_equal(file.size(stage_file), max(o$part_start + o$part_bytes))
  # the table of files lists it with its size and checksum, so the upload and the listing check carry it
  listed <- utils::read.csv(shard_marker_paths(u$dirs, 1L)$files, stringsAsFactors = FALSE)
  row <- listed[listed$layer == SECTOR_PERSTAR_LAYER, , drop = FALSE]
  expect_identical(nrow(row), 1L)
  expect_identical(row$file, "by_star_10min/shard-00001.bin")
  expect_equal(row$bytes, file.size(stage_file))
  expect_identical(row$sha256, file_sha256(stage_file))
  expect_true(shard_is_done(u$dirs, 1L)) # the marker still says finished, so the upload can run
})

test_that("each byte range reads back exactly that star's 10-minute rows, value for value (round trip)", {
  u <- sp_compute()
  rng <- sector_perstar_unit_write(u$dirs, 1L, sp_stored(), u$out$n_usable)
  stage_file <- file.path(u$dirs$stage, "by_star_10min", "shard-00001.bin")
  lc <- sp_read(file.path(u$dirs$stage, shard_file_path("cadences_10min", 1L)))
  expect_gt(nrow(rng), 5L)
  for (i in seq_len(nrow(rng))) {
    got <- decode_star_bytes(read_star_bytes(stage_file, rng$part_start[i], rng$part_bytes[i]))
    want <- lc[lc$tic_id == rng$tic_id[i], c("time", "flux", "flux_err", "n_points")]
    rownames(want) <- NULL
    expect_identical(names(got), c("time", "flux", "flux_err", "n_points"))
    expect_identical(as.list(got), as.list(want), info = rng$tic_id[i])
  }
})

test_that("the files table the upload reads holds the per-star file after the results are staged, with the others", {
  u <- sp_compute()
  rng <- sector_perstar_unit_write(u$dirs, 1L, sp_stored(), u$out$n_usable)
  man <- shard_read_done(u$dirs, 1L)$manifest
  status <- sector_status_add_ranges(sector_status_table(man, 1L), rng)
  files <- sector_results_stage(u$dirs, 1L, status, attr(u$out, "search_stars"), sp_stored(), row_group = 1000L)
  expect_identical(files$layer, c("cadences_10min", "cadences_30min", SECTOR_PERSTAR_LAYER, "status", "search"))
  expect_false(any(c("cadences", "by_star") %in% files$layer))
  expect_true(all(file.exists(file.path(u$dirs$stage, files$file))))
  expect_false(file.exists(file.path(u$dirs$stage, shard_file_path("by_star", 1L))))
  expect_true(shard_is_done(u$dirs, 1L))
})

test_that("the status file carries part_start and part_bytes for each usable star, empty for the others", {
  u <- sp_compute()
  rng <- sector_perstar_unit_write(u$dirs, 1L, sp_stored(), u$out$n_usable)
  man <- shard_read_done(u$dirs, 1L)$manifest
  base <- sector_status_table(man, 1L)
  expect_identical(names(base), SECTOR_STATUS_COLUMNS) # the plain table is unchanged
  status <- sector_status_add_ranges(base, rng)
  expect_identical(names(status), c(SECTOR_STATUS_COLUMNS, "part_start", "part_bytes"))
  usable <- !is.na(status$rows_kept) & status$rows_kept > 0
  expect_false(anyNA(status$part_start[usable]))
  expect_true(all(is.na(status$part_start[!usable])) && all(is.na(status$part_bytes[!usable])))
  expect_equal(status$part_start[match(rng$tic_id, status$tic_id)], rng$part_start)
  # written as the hosted status file: the types of the two columns are the whole-number types
  files <- sector_results_stage(u$dirs, 1L, status, attr(u$out, "search_stars"), sp_stored(), row_group = 1000L)
  hosted <- sp_read(file.path(u$dirs$stage, files$file[files$layer == "status"]))
  expect_identical(names(hosted), names(status))
  expect_equal(hosted$part_start, status$part_start)
  expect_identical(SHARD_TYPES[["part_start"]], "BIGINT")
  expect_identical(SHARD_TYPES[["part_bytes"]], "INTEGER")
})

# ---- nothing is written when the layer is not stored ---------------------------------------------------------------------------------------------
test_that("stage 1 (its four layers), a dispatch without the layer and a unit with no usable star write no per-star file", {
  u <- sp_compute()
  for (stored in list(names(SHARD_LAYERS), c("cadences_10min", "cadences_30min"), character())) {
    expect_null(sector_perstar_unit_write(u$dirs, 1L, stored, u$out$n_usable))
  }
  expect_false(dir.exists(file.path(u$dirs$stage, "by_star_10min")))
  listed <- utils::read.csv(shard_marker_paths(u$dirs, 1L)$files, stringsAsFactors = FALSE)
  expect_false(SECTOR_PERSTAR_LAYER %in% listed$layer)
  # a unit with no usable star has no 10-minute file: nothing to write, and that is not an error
  expect_null(sector_perstar_unit_write(u$dirs, 1L, sp_stored(), 0L))
  expect_false(dir.exists(file.path(u$dirs$stage, "by_star_10min")))
  # and the status table of a unit that wrote none stays as it was
  base <- sector_status_table(shard_read_done(u$dirs, 1L)$manifest, 1L)
  expect_identical(sector_status_add_ranges(base, NULL), base)
})

# ---- bad inputs fail loudly --------------------------------------------------------------------------------------------------------------------
test_that("an empty 10-minute file, a missing one and a bad count each stop the unit with a clear message", {
  u <- sp_compute()
  src <- file.path(u$dirs$stage, shard_file_path("cadences_10min", 1L))
  keep <- sp_read(src)
  write_parquet_ordered(keep[0L, ], src, "", 1000L) # empty: no star at all (nanoparquet cannot write a file of no rows)
  expect_error(sector_perstar_unit_write(u$dirs, 1L, sp_stored(), u$out$n_usable), "no star")
  expect_false(file.exists(file.path(u$dirs$stage, "by_star_10min", "shard-00001.bin")) && SECTOR_PERSTAR_LAYER %in% utils::read.csv(shard_marker_paths(u$dirs, 1L)$files)$layer)
  unlink(src)
  expect_error(sector_perstar_unit_write(u$dirs, 1L, sp_stored(), u$out$n_usable), "10-minute file")
  expect_error(sector_perstar_unit_write(u$dirs, 1L, sp_stored(), NA_integer_), "usable")
})

test_that("a star missing from the per-star file, or a part that does not read back, stops the unit and says which", {
  u <- sp_compute()
  drop_first <- function(cadences, out, columns) build_star_blob(cadences, out, columns = columns)[-1L, ]
  expect_error(sector_perstar_unit_write(u$dirs, 1L, sp_stored(), u$out$n_usable, build_fn = drop_first), "does not read back")
  expect_false(SECTOR_PERSTAR_LAYER %in% utils::read.csv(shard_marker_paths(u$dirs, 1L)$files)$layer) # nothing is listed for the upload
  shifted <- function(cadences, out, columns) {
    idx <- build_star_blob(cadences, out, columns = columns)
    idx$cad_offset[2L] <- idx$cad_offset[2L] + 1 # an off-by-one start
    idx
  }
  expect_error(sector_perstar_unit_write(u$dirs, 1L, sp_stored(), u$out$n_usable, build_fn = shifted), "does not read back")
  # a status table with a usable star that has no part, and a part of a star the status does not hold
  rng <- sector_perstar_unit_write(u$dirs, 1L, sp_stored(), u$out$n_usable)
  base <- sector_status_table(shard_read_done(u$dirs, 1L)$manifest, 1L)
  expect_error(sector_status_add_ranges(base, rng[-1L, ]), "no part")
  extra <- rbind(rng, data.frame(tic_id = 999999, part_start = 0, part_bytes = 10))
  expect_error(sector_status_add_ranges(base, extra), "not in the status")
})

# ---- the index carries the ranges, and the real reader reads them ---------------------------------------------------------------------------------
sp_status_with_ranges <- function(job, n, lens, camera = 1L, ccd = 1L, shard = NULL, na_for = integer()) {
  st <- si_status(job, n, camera = camera, ccd = ccd, shard = shard)
  st$part_start <- c(0, cumsum(lens))[seq_len(n)]
  st$part_bytes <- lens
  st$part_start[na_for] <- NA_real_
  st$part_bytes[na_for] <- NA_real_
  st$rows_kept[na_for] <- 0
  st
}

test_that("the index holds part_start and part_bytes exactly when the status files of the units have them", {
  jobs <- si_jobs()
  acc <- si_accept(scope = "one_camera", lc = list(si_stage1(), si_stage2()), fill = list(si_fill()))
  plain <- si_world_status()
  later <- list(
    "3" = sp_status_with_ranges(3L, 4L, c(100, 200, 300, 400), camera = 2L, ccd = 1L, shard = jobs$shard[3]),
    "4" = sp_status_with_ranges(4L, 4L, c(50, 60, 70, 80), camera = 2L, ccd = 1L, shard = jobs$shard[4]),
    "5" = sp_status_with_ranges(5L, 1L, 25, camera = 2L, ccd = 1L, shard = jobs$shard[5])
  )
  # no unit has ranges: the index is the one of before, column for column
  old <- sector_index_build(si_accept()$units, si_status_fn(plain))
  expect_identical(names(old), SECTOR_INDEX_COLUMNS)
  # units with ranges: the two columns are added; a unit without them (stage 1) has them empty
  idx <- sector_index_build(acc$units, si_status_fn(c(plain, later)))
  expect_identical(names(idx), c(SECTOR_INDEX_COLUMNS, "part_start", "part_bytes"))
  s3 <- idx[idx$tic_id %in% later[["3"]]$tic_id, ]
  expect_equal(s3$part_start[order(s3$tic_id)], c(0, 100, 300, 600))
  expect_equal(s3$part_bytes[order(s3$tic_id)], c(100, 200, 300, 400))
  expect_true(all(is.na(idx$part_start[idx$tic_id %in% plain[["1"]]$tic_id])))
  expect_identical(nrow(idx), 4L + 1L + 4L + 4L + 1L)
})

test_that("a byte range that does not line up, or a usable star with no range, stops the build", {
  jobs <- si_jobs()
  acc <- si_accept(scope = "one_camera", lc = list(si_stage1(), si_stage2()), fill = list(si_fill()))
  plain <- si_world_status()
  mk <- function(three) {
    list("3" = three, "4" = sp_status_with_ranges(4L, 4L, c(50, 60, 70, 80), camera = 2L, ccd = 1L, shard = jobs$shard[4]),
         "5" = sp_status_with_ranges(5L, 1L, 25, camera = 2L, ccd = 1L, shard = jobs$shard[5]))
  }
  good <- sp_status_with_ranges(3L, 4L, c(100, 200, 300, 400), camera = 2L, ccd = 1L, shard = jobs$shard[3])
  expect_no_error(sector_index_build(acc$units, si_status_fn(c(plain, mk(good)))))
  gap <- good
  gap$part_start[3L] <- gap$part_start[3L] + 1 # a part that does not start where the one before ends
  expect_error(sector_index_build(acc$units, si_status_fn(c(plain, mk(gap)))), "end to end")
  lost <- good
  lost$part_start[2L] <- NA_real_ # a star with rows and no range
  lost$part_bytes[2L] <- NA_real_
  expect_error(sector_index_build(acc$units, si_status_fn(c(plain, mk(lost)))), "range")
  stray <- sp_status_with_ranges(3L, 4L, c(100, 200, 300, 400), camera = 2L, ccd = 1L, shard = jobs$shard[3], na_for = 4L)
  stray$part_start[4L] <- 600 # a star with no rows that has a range
  stray$part_bytes[4L] <- 400
  expect_error(sector_index_build(acc$units, si_status_fn(c(plain, mk(stray)))), "range")
})

test_that("the real index and the real per-star file, read as the check reads them, return the star's exact rows (round trip, local files)", {
  u <- sp_compute()
  rng <- sector_perstar_unit_write(u$dirs, 1L, sp_stored(), u$out$n_usable)
  lc <- sp_read(file.path(u$dirs$stage, shard_file_path("cadences_10min", 1L)))
  n_by_star <- tapply(lc$n_points, lc$tic_id, sum)
  # the index as the build writes it: the real columns plus the two
  idx <- data.frame(tic_id = as.integer(rng$tic_id), detector = "1-3", shard = 1L, label = "rest-of-sector-1",
                    n_rows = as.numeric(n_by_star[as.character(rng$tic_id)]), header_detector = "1-3",
                    part_start = rng$part_start, part_bytes = rng$part_bytes, stringsAsFactors = FALSE)
  lab <- withr::local_tempdir()
  sector_index_write_file(idx, file.path(lab, SECTOR_INDEX_FILE))
  dir.create(file.path(lab, "cam1-ccd3", "by_star_10min"), recursive = TRUE)
  file.copy(file.path(u$dirs$stage, "by_star_10min", "shard-00001.bin"), file.path(lab, sector_perstar_real_file_rel("1-3", 1L)))
  expect_identical(sector_perstar_real_file_rel("1-3", 1L), "cam1-ccd3/by_star_10min/shard-00001.bin")
  clock <- si_clock(0.4)
  for (i in c(1L, nrow(rng), 4L)) { # the first, the last and a star in the middle
    r <- sector_perstar_child_run(list(mode = "local", kind = "real", local_dir = lab, round = 1L, lookup_id = rng$tic_id[i]), now_fn = clock)
    expect_identical(r$state, "read", info = rng$tic_id[i])
    expect_identical(r$n_points, r$n_expected)
    expect_identical(r$n_expected, as.numeric(n_by_star[as.character(rng$tic_id[i])]))
  }
  # a star with no part (a stage 1 star, or one with no rows) is a failed read, never a read of another file
  idx2 <- idx
  idx2$part_start[2L] <- NA_real_
  idx2$part_bytes[2L] <- NA_real_
  lab2 <- withr::local_tempdir()
  sector_index_write_file(idx2, file.path(lab2, SECTOR_INDEX_FILE))
  bad <- sector_perstar_child_run(list(mode = "local", kind = "real", local_dir = lab2, round = 1L, lookup_id = idx2$tic_id[2L]), now_fn = clock)
  expect_identical(bad$state, "read_error")
})
