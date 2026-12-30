# Plan 0054 (GitHub #85), the small test of a per-star file (last fold of plans/0054-stage-2-check.md): the made-up folder (an index of full size
# with part_start and part_bytes, and made-up per-star files), the reader that makes ONE range request, the rounds, the table of readings and its
# verdict. Offline: no network, no token, no sleep. A fake Hub serves the made-up folder from memory, and the child process is a fake, except in the
# test of the script (test-sector-workflow.R) which runs the dry run on local files. Every number here is made up.
testthat::local_edition(3)

ps_sel <- function() data.frame(label = c("1-1", "1-2", "2-1"), camera = c(1L, 1L, 2L), ccd = c(1L, 2L, 1L), n_stars = c(12, 14, 9), stringsAsFactors = FALSE)
ps_base <- "https://hub.example/lab/"
ps_file_url <- function(label, detector, shard) paste0(ps_base, sector_perstar_file_rel(detector, shard))
ps_index_url <- paste0(ps_base, SECTOR_PERSTAR_INDEX_FILE)
ps_bytes <- function(p) readBin(p, "raw", file.size(p))
ps_hosted <- function(dir) {
  man <- utils::read.csv(file.path(dir, "MANIFEST.csv"), stringsAsFactors = FALSE)
  out <- lapply(man$file, function(f) ps_bytes(file.path(dir, f)))
  stats::setNames(out, paste0(ps_base, man$file))
}
# shard size 4: three detectors of 12, 14 and 9 stars hold 8 full units of 4 stars, so five made-up files can be built
ps_world <- local({
  d <- tempfile("per-star-")
  dir.create(d)
  withr::defer(unlink(d, recursive = TRUE), envir = testthat::teardown_env())
  b <- sector_perstar_stage(ps_sel(), 4, 54L, "per-star-a", 20000, 5L, 5L, d)
  list(dir = d, man = b$man, index = b$index, files = ps_hosted(d))
})
# a fake range request: the bytes `start` to `start + bytes - 1` of the hosted file, status 206 unless told otherwise
ps_range <- function(files, log = NULL, status = 206L, mutate = identity) {
  function(url, start, bytes) {
    if (!is.null(log)) log$ranges[[length(log$ranges) + 1L]] <- list(url = url, start = start, bytes = bytes)
    hit <- files[[url]]
    if (is.null(hit)) {
      return(list(status = 404L, content = raw()))
    }
    list(status = status, content = mutate(hit[(start + 1):(start + bytes)]))
  }
}
ps_index_bytes <- function(df) {
  p <- withr::local_tempfile(fileext = ".parquet")
  nanoparquet::write_parquet(df, p)
  ps_bytes(p)
}
# the first star of the first made-up file
ps_star <- function(world = ps_world) {
  u <- sector_perstar_file_parse(world$man$file)[1L, ]
  world$index[world$index$detector == u$detector & world$index$shard == u$shard, , drop = FALSE][1L, ]
}
ps_read <- function(id = ps_star()$tic_id, files = ps_world$files, get_fn = si_get(files), range_fn = ps_range(files), now_fn = si_clock(0.5)) {
  sector_perstar_read(ps_index_url, id, ps_file_url, get_fn, range_fn, now_fn)
}

# ---- the made-up folder -----------------------------------------------------------------------------------------------------------------------
test_that("the made-up folder: an index of one row per star with the two new columns, star numbers below 0, five made-up files, and a manifest that matches the files", {
  idx <- as.data.frame(nanoparquet::read_parquet(file.path(ps_world$dir, SECTOR_PERSTAR_INDEX_FILE)))
  expect_identical(names(idx), SECTOR_PERSTAR_COLUMNS)
  expect_identical(SECTOR_PERSTAR_COLUMNS, c(SECTOR_INDEX_COLUMNS, "part_start", "part_bytes"))
  expect_equal(nrow(idx), sum(ps_sel()$n_stars))
  expect_true(all(idx$tic_id < 0L))
  expect_true(all(idx$label == "per-star-a"))
  expect_equal(idx$part_start, ps_world$index$part_start)
  expect_equal(idx$part_bytes, ps_world$index$part_bytes)
  expect_true(all(idx$part_bytes > 0 & idx$part_start >= 0))
  expect_equal(as.integer(table(idx$detector)[ps_sel()$label]), as.integer(ps_sel()$n_stars))
  man <- utils::read.csv(file.path(ps_world$dir, "MANIFEST.csv"), stringsAsFactors = FALSE)
  expect_length(man$file, 6L)
  expect_true(all(startsWith(man$file, "synthetic"))) # the names say they are made up
  expect_identical(man$file[1L], SECTOR_PERSTAR_INDEX_FILE)
  expect_length(unique(man$file), 6L)
  expect_equal(man$bytes, as.numeric(file.size(file.path(ps_world$dir, man$file))))
  expect_equal(man$sha256, unname(vapply(file.path(ps_world$dir, man$file), sector_card_file_sha256, character(1))))
  expect_setequal(list.files(ps_world$dir, recursive = TRUE), c("MANIFEST.csv", man$file)) # nothing else is staged
})

test_that("in the index the parts of each unit lie end to end from byte 0, in the order of the star numbers", {
  idx <- ps_world$index
  key <- paste(idx$detector, idx$shard)
  for (k in unique(key)) {
    u <- idx[key == k, , drop = FALSE]
    u <- u[order(u$tic_id), , drop = FALSE]
    expect_equal(u$part_start[1L], 0, info = k)
    expect_equal(u$part_start[-1L], cumsum(u$part_bytes)[-nrow(u)], info = k)
  }
})

test_that("a made-up file is what the index says: its size is the sum of the parts' lengths, and every part, read by its own range, is a parquet file whose n_points add up to n_rows", {
  units <- sector_perstar_file_parse(ps_world$man$file)
  expect_equal(nrow(units), 5L)
  for (i in seq_len(nrow(units))) {
    u <- ps_world$index[ps_world$index$detector == units$detector[i] & ps_world$index$shard == units$shard[i], , drop = FALSE]
    path <- file.path(ps_world$dir, units$rel[i])
    expect_equal(as.numeric(file.size(path)), sum(u$part_bytes), info = units$rel[i])
    expect_equal(nrow(u), 4L)
    for (j in seq_len(nrow(u))) {
      part <- decode_star_bytes(read_star_bytes(path, u$part_start[j], u$part_bytes[j]))
      expect_identical(names(part), SECTOR_PERSTAR_PART_COLUMNS)
      expect_equal(sum(part$n_points), u$n_rows[j])
      expect_equal(nrow(part) * 5, u$n_rows[j]) # five cadences in each made-up bin
    }
  }
})

test_that("the made-up files are cut to the plan's size: a file is within 15 % of unit_bytes, whatever the shard size", {
  sel <- data.frame(label = c("1-1", "1-2"), camera = c(1L, 1L), ccd = c(1L, 2L), n_stars = c(80, 40), stringsAsFactors = FALSE)
  d <- withr::local_tempdir()
  b <- sector_perstar_stage(sel, 40, 7L, "per-star-b", 400000, 5L, 3L, d)
  sizes <- b$man$bytes[-1L]
  expect_length(sizes, 3L)
  expect_true(all(abs(sizes / 400000 - 1) < 0.15), info = paste(sizes, collapse = ", "))
})

test_that("the folder is the same for the same seed, differs for another, and leaves the caller's random numbers as they were", {
  set.seed(9)
  before <- .Random.seed
  d1 <- withr::local_tempdir()
  d2 <- withr::local_tempdir()
  a <- sector_perstar_stage(ps_sel(), 4, 54L, "per-star-a", 20000, 5L, 2L, d1)
  expect_identical(.Random.seed, before)
  b <- sector_perstar_stage(ps_sel(), 4, 54L, "per-star-a", 20000, 5L, 2L, d2)
  expect_identical(a$index, b$index)
  expect_identical(a$man$file, b$man$file)
  expect_identical(a$man$sha256, b$man$sha256)
  d3 <- withr::local_tempdir()
  c3 <- sector_perstar_stage(ps_sel(), 4, 55L, "per-star-a", 20000, 5L, 2L, d3)
  expect_false(identical(a$index$part_bytes, c3$index$part_bytes))
})

test_that("the builder stops on too few full units, a size or a count that is not positive, and a label the rule does not allow", {
  d <- withr::local_tempdir()
  expect_error(sector_perstar_stage(ps_sel(), 4, 54L, "per-star-a", 20000, 5L, 9L, d), "only 8 units hold a full shard")
  expect_error(sector_perstar_stage(ps_sel(), 4, 54L, "per-star-a", 0, 5L, 2L, d), "positive")
  expect_error(sector_perstar_stage(ps_sel(), 4, 54L, "per-star-a", NA_real_, 5L, 2L, d), "positive")
  expect_error(sector_perstar_stage(ps_sel(), 4, 54L, "per-star-a", 20000, 5L, 0L, d), "positive")
  expect_error(sector_perstar_stage(ps_sel(), 4, 54L, "Bad_Label", 20000, 5L, 2L, d), "label")
  expect_identical(list.files(d), character()) # nothing was written
})

test_that("the file paths: one per unit under synthetic_per_star, read back to the unit they name, and a path that is not one is left out", {
  p <- sector_perstar_file_rel("1-3", 7L)
  expect_identical(p, "synthetic_per_star/cam1-ccd3/shard-00007.bin")
  u <- sector_perstar_file_parse(c(p, "synthetic_star_index_ranges.parquet", "synthetic_per_star/cam1-ccd3/shard-7.parquet", "MANIFEST.csv"))
  expect_identical(u$rel, p)
  expect_identical(u$detector, "1-3")
  expect_identical(u$shard, 7L)
  expect_equal(nrow(sector_perstar_file_parse(character())), 0L)
  expect_error(sector_perstar_file_rel("13", 1L), "detector")
})

test_that("the made-up index has 628,730 rows, the rows per detector of the selection, and the real shard size cuts its units (the size test at full size)", {
  sel <- utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv), stringsAsFactors = FALSE)
  d <- withr::local_tempdir()
  b <- sector_perstar_stage(sel, CONFIG_CCD_FULL$shard_size, CONFIG_SECTOR$sector_index_seed, "per-star-a", CONFIG_SECTOR$sector_perstar_unit_bytes,
                            CONFIG_SECTOR$sector_perstar_points_per_bin, 1L, d)
  expect_equal(nrow(b$index), 628730)
  expect_identical(nrow(b$index), as.integer(sum(sel$n_stars)))
  expect_equal(as.integer(table(b$index$detector)[sel$label]), as.integer(sel$n_stars))
  expect_equal(length(unique(paste(b$index$detector, b$index$shard))), sum(ceiling(sel$n_stars / CONFIG_CCD_FULL$shard_size)))
  expect_true(all(b$index$tic_id < 0L))
  expect_false(anyDuplicated(b$index$tic_id) > 0L)
  # one made-up file is the plan's 10.1 MB, within 10 %
  expect_lt(abs(b$man$bytes[2L] / CONFIG_SECTOR$sector_perstar_unit_bytes - 1), 0.10)
  # a part starts inside its unit's file, so no start is past the size of a file (with room for the spread of the drawn lengths)
  expect_lt(max(b$index$part_start), 1.5 * CONFIG_SECTOR$sector_perstar_unit_bytes)
})

# ---- the reader -------------------------------------------------------------------------------------------------------------------------------
test_that("one read: the index once, then ONE range request for the star's part, and the seconds are from the start of the index download to the rows in memory", {
  log <- new.env()
  star <- ps_star()
  r <- ps_read(get_fn = si_get(ps_world$files, log), range_fn = ps_range(ps_world$files, log), now_fn = si_clock(0.5))
  expect_identical(r$state, "read")
  expect_equal(r$seconds, 0.5) # the clock moved on once between the two readings
  expect_equal(r$n_points, star$n_rows)
  expect_equal(r$n_expected, star$n_rows)
  expect_identical(log$urls, ps_index_url) # the index is downloaded once, and no other file is downloaded whole
  expect_length(log$ranges, 1L) # ONE request for the part
  expect_identical(log$ranges[[1L]]$url, ps_file_url(star$label, star$detector, star$shard))
  expect_equal(log$ranges[[1L]]$start, star$part_start)
  expect_equal(log$ranges[[1L]]$bytes, star$part_bytes)
  expect_equal(nrow(r$rows) * 5, star$n_rows)
})

test_that("a failed read is read_error and has no time: a part one byte short, a server that ignores the range and sends the whole file, a part from the wrong place, a count that differs, a file that is not there", {
  short <- ps_read(range_fn = ps_range(ps_world$files, mutate = function(b) b[-length(b)]))
  expect_identical(short$state, "read_error")
  expect_match(short$detail, "returned")
  expect_true(is.na(short$seconds))
  star <- ps_star()
  whole <- function(url, start, bytes) list(status = 200L, content = ps_world$files[[url]])
  ign <- ps_read(range_fn = whole)
  expect_identical(ign$state, "read_error")
  expect_match(ign$detail, "returned")
  wrong <- function(url, start, bytes) list(status = 206L, content = ps_world$files[[url]][(start + 2):(start + bytes + 1)])
  w <- ps_read(range_fn = wrong)
  expect_identical(w$state, "read_error")
  expect_true(is.na(w$seconds))
  idx <- ps_world$index
  idx$n_rows[idx$tic_id == star$tic_id] <- star$n_rows + 1 # the index claims one point more than the part holds
  files <- ps_world$files
  files[[ps_index_url]] <- ps_index_bytes(idx)
  off <- ps_read(files = files)
  expect_identical(off$state, "read_error")
  expect_match(off$detail, "points")
  expect_equal(off$n_points, star$n_rows)
  expect_equal(off$n_expected, star$n_rows + 1)
  gone <- ps_read(files = ps_world$files[ps_index_url])
  expect_identical(gone$state, "read_error") # the Hub answered 404 for the file
  expect_match(gone$detail, "404")
})

test_that("a bad index is read_error, a missing one not_built, and the Hub's answers are told apart: 429, a 5xx and no answer are not a failed read", {
  expect_identical(ps_read(id = 123456L)$state, "read_error") # a star that is not in the index
  idx <- ps_world$index
  files <- ps_world$files
  files[[ps_index_url]] <- ps_index_bytes(idx[, SECTOR_INDEX_COLUMNS]) # no part_start, no part_bytes
  expect_identical(ps_read(files = files)$state, "read_error")
  files[[ps_index_url]] <- as.raw(1:20) # not a parquet file
  expect_identical(ps_read(files = files)$state, "read_error")
  twice <- rbind(idx, idx[idx$tic_id == ps_star()$tic_id, ])
  files[[ps_index_url]] <- ps_index_bytes(twice)
  expect_identical(ps_read(files = files)$state, "read_error") # the star twice
  na <- idx
  na$part_start[na$tic_id == ps_star()$tic_id] <- NA
  files[[ps_index_url]] <- ps_index_bytes(na)
  expect_identical(ps_read(files = files)$state, "read_error")
  expect_identical(ps_read(files = list())$state, "not_built")
  status <- function(code) function(url) list(status = code, content = raw())
  expect_identical(ps_read(get_fn = status(429L))$state, "hub_429")
  expect_identical(ps_read(get_fn = status(503L))$state, "hub_unreachable")
  expect_identical(ps_read(get_fn = function(url) stop("no network"))$state, "hub_unreachable")
  expect_identical(ps_read(range_fn = function(url, start, bytes) list(status = 429L, content = raw()))$state, "hub_429")
  expect_identical(ps_read(range_fn = function(url, start, bytes) list(status = 502L, content = raw()))$state, "hub_unreachable")
  expect_identical(ps_read(range_fn = function(url, start, bytes) stop("reset"))$state, "hub_unreachable")
  for (st in c("hub_429", "hub_unreachable", "not_built", "read_error")) {
    expect_true(is.na(switch(st, hub_429 = ps_read(get_fn = status(429L)), hub_unreachable = ps_read(get_fn = status(500L)), not_built = ps_read(files = list()),
                             read_error = ps_read(id = 123456L))$seconds), info = st)
  }
})

test_that("the child run builds its addresses from the label (the Hub) or from the folder (the dry run), and its line reads back", {
  star <- ps_star()
  log <- new.env()
  spec <- list(mode = "hub", repo = "someone/new-sector-dataset", root = CONFIG_SECTOR$sector_prefix_root, sector = CONFIG_PILOT$sector, index_label = "per-star-a",
               round = 3L, lookup_id = star$tic_id)
  hub <- stats::setNames(ps_world$files, sub(ps_base, "https://huggingface.co/datasets/someone/new-sector-dataset/resolve/main/sector/s0098/per-star-a/", names(ps_world$files), fixed = TRUE))
  res <- sector_perstar_child_run(spec, get_fn = si_get(hub, log), range_fn = ps_range(hub, log), now_fn = si_clock(0.25), utc_fn = function() "2026-12-30T10:00:00Z")
  expect_identical(res$state, "read")
  expect_identical(res$reading, "per_star")
  expect_identical(res$round, 3L)
  expect_equal(res$tic_id, star$tic_id)
  expect_equal(res$seconds, 0.25)
  expect_identical(log$urls, "https://huggingface.co/datasets/someone/new-sector-dataset/resolve/main/sector/s0098/per-star-a/synthetic_star_index_ranges.parquet")
  expect_match(log$ranges[[1L]]$url, "/sector/s0098/per-star-a/synthetic_per_star/cam", fixed = TRUE)
  back <- sector_index_child_parse(sector_index_child_line(res))
  expect_identical(back$state, "read")
  expect_equal(back$seconds, 0.25)
  expect_equal(back$n_points, res$n_points)
  expect_identical(back$round, 3L)
  # the dry run reads the staged folder from disk, by the same code
  loc <- sector_perstar_child_run(list(mode = "local", local_dir = ps_world$dir, index_label = "dry-run", round = 1L, lookup_id = star$tic_id))
  expect_identical(loc$state, "read")
  expect_equal(loc$n_points, star$n_rows)
  expect_identical(sector_perstar_child_run(list(mode = "local", local_dir = file.path(ps_world$dir, "none"), index_label = "x", round = 1L, lookup_id = 1L))$state, "not_built")
})

# ---- the rounds -------------------------------------------------------------------------------------------------------------------------------
ps_files <- function() ps_world$man$file[-1L]
ps_real <- function() list(state = "read", data = ps_world$index)
ps_base_spec <- list(mode = "hub", repo = "someone/new-sector-dataset", root = "sector", sector = 98L, index_label = "per-star-a")
ps_spawn <- function(rec) {
  function(spec) {
    rec$specs[[length(rec$specs) + 1L]] <- spec
    list(reading = "per_star", round = spec$round, tic_id = spec$lookup_id, unit = NA_integer_, seconds = 0.5, state = "read", n_points = 10, n_expected = 10,
         read_utc = "2026-12-30T10:00:00Z")
  }
}

test_that("five rounds: one star in each of five different made-up files, drawn by the seed, each round a call of the child, the same draw on a second go and another with another seed", {
  rec <- new.env()
  res <- sector_perstar_time_rounds(ps_real(), ps_files(), 5L, 54L, ps_base_spec, ps_spawn(rec))
  expect_length(res$rounds, 5L)
  expect_length(rec$specs, 5L)
  expect_identical(vapply(rec$specs, function(s) s$round, integer(1)), 1:5)
  expect_true(all(vapply(rec$specs, function(s) identical(s$reading, "per_star") && identical(s$mode, "hub") && identical(s$index_label, "per-star-a"), logical(1))))
  id <- vapply(rec$specs, function(s) s$lookup_id, numeric(1))
  row <- match(id, ps_world$index$tic_id)
  expect_false(anyNA(row))
  files <- paste(res$picks$detector, res$picks$shard)
  expect_length(unique(files), 5L) # five different files
  expect_identical(files, paste(ps_world$index$detector[row], ps_world$index$shard[row]))
  expect_equal(res$picks$part_bytes, ps_world$index$part_bytes[row])
  expect_setequal(files, paste(sector_perstar_file_parse(ps_files())$detector, sector_perstar_file_parse(ps_files())$shard))
  rec2 <- new.env()
  sector_perstar_time_rounds(ps_real(), ps_files(), 5L, 54L, ps_base_spec, ps_spawn(rec2))
  expect_identical(vapply(rec2$specs, function(s) s$lookup_id, numeric(1)), id)
  rec3 <- new.env()
  sector_perstar_time_rounds(ps_real(), ps_files(), 5L, 55L, ps_base_spec, ps_spawn(rec3))
  expect_false(identical(vapply(rec3$specs, function(s) s$lookup_id, numeric(1)), id))
})

test_that("an index or a listing that could not be read gives every round that state and starts no child; too few files, a file with no star in the index and a child with no reading stop the run", {
  rec <- new.env()
  for (st in c("hub_429", "hub_unreachable", "not_built", "read_error")) {
    res <- sector_perstar_time_rounds(list(state = st, data = NULL), ps_files(), 5L, 54L, ps_base_spec, ps_spawn(rec))
    expect_identical(vapply(res$rounds, function(r) r$state, character(1)), rep(st, 5L), info = st)
    expect_true(all(is.na(vapply(res$rounds, function(r) r$seconds, numeric(1)))))
  }
  none <- sector_perstar_time_rounds(ps_real(), NULL, 5L, 54L, ps_base_spec, ps_spawn(rec))
  expect_identical(vapply(none$rounds, function(r) r$state, character(1)), rep("hub_unreachable", 5L))
  expect_null(rec$specs) # no child was started
  expect_error(sector_perstar_time_rounds(ps_real(), ps_files()[1:4], 5L, 54L, ps_base_spec, ps_spawn(rec)), "only 4 made-up per-star files")
  expect_error(sector_perstar_time_rounds(ps_real(), c(ps_files()[1:4], sector_perstar_file_rel("9-9", 1L)), 5L, 54L, ps_base_spec, ps_spawn(rec)), "no star of the made-up file")
  expect_error(sector_perstar_time_rounds(ps_real(), ps_files(), 5L, 54L, ps_base_spec, function(spec) NULL), "gave no reading")
})

# ---- the table and the verdict -----------------------------------------------------------------------------------------------------------------
ps_round <- function(k, state = "read", seconds = 0.5) {
  list(reading = "per_star", round = k, tic_id = -100L - k, unit = NA_integer_, seconds = if (state == "read") seconds else NA_real_, state = state,
       n_points = if (state %in% c("read", "read_error")) 50 else NA_real_, n_expected = if (state %in% c("read", "read_error")) 50 else NA_real_,
       read_utc = "2026-12-30T10:00:00Z")
}
ps_res <- function(secs = rep(0.5, 5), states = rep("read", 5), shards = 1:5) {
  list(rounds = lapply(1:5, function(k) ps_round(k, states[k], secs[k])),
       picks = data.frame(detector = rep("1-1", 5), shard = as.integer(shards), part_bytes = rep(40000, 5), stringsAsFactors = FALSE))
}
ps_tab <- function(..., mode = "hub") sector_perstar_table(ps_res(...), "per-star-a", mode)
ps_outcome <- function(tab) sector_perstar_verdict(tab, CONFIG_SECTOR)$outcome

test_that("the table has one row per round in the columns of the plan, with the star kept only for a round the Hub answered about and the time only for a read", {
  tab <- ps_tab(states = c("read", "read_error", "hub_429", "hub_unreachable", "not_built"))
  expect_identical(names(tab), SECTOR_PERSTAR_TABLE_COLUMNS)
  expect_equal(tab$round, 1:5)
  expect_identical(tab$mode, rep("hub", 5L))
  expect_false(is.na(tab$seconds[1L]))
  expect_true(all(is.na(tab$seconds[-1L])))
  expect_true(all(!is.na(tab$tic_id[1:2])) && all(is.na(tab$tic_id[3:5])))
  expect_true(all(!is.na(tab$detector[1:2])) && all(is.na(tab$detector[3:5])))
  expect_true(all(is.na(tab$n_points[3:5])))
  expect_error(sector_perstar_table(ps_res(), "per-star-a", "laptop"), "mode")
})

test_that("verdict PASS: all five rounds read from the Hub under 2 s, with the right counts, in five different files", {
  expect_identical(ps_outcome(ps_tab()), "PASS")
  expect_identical(ps_outcome(ps_tab(secs = c(0.2, 0.4, 1.99, 0.3, 1.5))), "PASS")
})

test_that("verdict FAIL: any round at 2 s or more (exactly 2 s too, even beside a round that was not made), a failed read, or a count that differs", {
  expect_identical(ps_outcome(ps_tab(secs = c(0.5, 0.5, 2, 0.5, 0.5))), "FAIL")
  expect_identical(ps_outcome(ps_tab(secs = c(0.5, 0.5, 2, 0.5, 0.5), states = c("read", "read", "read", "hub_unreachable", "read"))), "FAIL")
  expect_identical(ps_outcome(ps_tab(secs = c(0.5, 3.1, 0.5, 0.5, 0.5))), "FAIL")
  expect_identical(ps_outcome(ps_tab(states = c("read", "read", "read_error", "read", "read"))), "FAIL")
  mism <- ps_tab()
  mism$n_points[2L] <- mism$n_expected[2L] + 1
  expect_identical(ps_outcome(mism), "FAIL")
})

test_that("verdict INDETERMINATE (no FAIL): a Hub that could not be reached, HTTP 429, a missing index, fewer than five rounds, the same file twice, an unreadable table", {
  expect_identical(ps_outcome(ps_tab(states = c("read", "read", "hub_429", "read", "read"))), "INDETERMINATE")
  expect_identical(ps_outcome(ps_tab(states = c("read", "hub_unreachable", "read", "read", "read"))), "INDETERMINATE")
  expect_identical(ps_outcome(ps_tab(states = rep("not_built", 5L))), "INDETERMINATE")
  expect_identical(ps_outcome(ps_tab()[1:4, ]), "INDETERMINATE")
  expect_identical(ps_outcome(ps_tab(shards = c(1L, 2L, 3L, 3L, 5L))), "INDETERMINATE")
  expect_identical(sector_perstar_verdict(ps_tab(shards = c(1L, 2L, 3L, 3L, 5L)), CONFIG_SECTOR)$reason_class, "per_star_files_not_distinct")
  expect_identical(ps_outcome("not a table"), "INDETERMINATE")
  expect_identical(ps_outcome(ps_tab()[, 1:5]), "INDETERMINATE")
  expect_identical(ps_outcome(ps_tab()[0L, ]), "INDETERMINATE")
})

test_that("a dry run is never a reading: INDETERMINATE whatever its times, fast or slow, and even beside a failed read", {
  expect_identical(ps_outcome(ps_tab(mode = "local_dry_run")), "INDETERMINATE")
  expect_identical(ps_outcome(ps_tab(secs = rep(9, 5L), mode = "local_dry_run")), "INDETERMINATE")
  expect_identical(ps_outcome(ps_tab(states = c("read_error", rep("read", 4L)), mode = "local_dry_run")), "INDETERMINATE")
  expect_identical(sector_perstar_verdict(ps_tab(mode = "local_dry_run"), CONFIG_SECTOR)$reason_class, "per_star_not_a_reading_dry_run")
  tab <- ps_tab()
  tab$mode[3L] <- "local_dry_run" # one local row among Hub rows
  expect_identical(ps_outcome(tab), "INDETERMINATE")
})

test_that("the table is written once and never overwritten, and reads back with the types the verdict needs", {
  d <- withr::local_tempdir()
  p <- file.path(d, "t.csv")
  tab <- ps_tab(states = c("read", "read", "read", "hub_429", "read"))
  sector_perstar_readings_write(tab, p)
  expect_error(sector_perstar_readings_write(tab, p), "not overwritten")
  back <- sector_perstar_readings_read(p)
  expect_equal(back$seconds, tab$seconds)
  expect_identical(back$state, tab$state)
  expect_identical(sector_perstar_verdict(back, CONFIG_SECTOR)$outcome, sector_perstar_verdict(tab, CONFIG_SECTOR)$outcome)
  expect_error(sector_perstar_readings_read(file.path(d, "none.csv")), "not there")
})
