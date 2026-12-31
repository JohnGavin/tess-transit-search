# Plan 0054 (GitHub #85), the small test of a per-star file (last fold of plans/0054-stage-2-check.md, owner's answer of 2026-12-30). The whole-file
# read of one star misses 2 seconds, so a per-star file of the 10-minute averages is proposed: a reader downloads the index, finds the star's
# row, and makes ONE range request for that star's part of its unit's file. This file holds the test, and only the test: a made-up index of full
# size with two more columns, five made-up per-star files, the reader, the rounds, the table of readings and its verdict. Nothing here stores
# anything for the sector.
#   part_start  where the star's part begins inside its unit's per-star file (bytes from 0)
#   part_bytes  the length of the part in bytes
# The index file and the files are named `synthetic_...` and every star number is below 0, so nothing made up can be taken for real data. The
# parts are written by the real writer of the per-star file (build_star_blob() in R/star_blob.R), so a part is what a real part would be.
# The functions are pure: the Hub reads, the clock and the child process are arguments, so the tests use fakes. Nothing here reads CONFIG, the
# environment or a token; the reads are anonymous. The upload is the star_index choice of the workflow (R/sector_index_upload.R); the timing
# is scripts/time_per_star_read.R.

SECTOR_PERSTAR_COLUMNS <- c(SECTOR_INDEX_COLUMNS, SECTOR_INDEX_RANGE_COLUMNS)
SECTOR_PERSTAR_PART_COLUMNS <- c("time", "flux", "flux_err", "n_points") # what a part holds (the 10-minute file's columns, without tic_id)
SECTOR_PERSTAR_INDEX_FILE <- "synthetic_star_index_ranges.parquet"
SECTOR_PERSTAR_DIR <- "synthetic_per_star"
SECTOR_PERSTAR_BIN_DAYS <- 10 / 1440 # the width of a made-up bin; the time of a made-up bin is never judged
SECTOR_PERSTAR_TABLE_COLUMNS <- c("reading", "round", "tic_id", "detector", "shard", "part_bytes", "seconds", "state", "n_points", "n_expected",
                                  "index_label", "mode", "read_utc")
SECTOR_PERSTAR_MODES <- c("hub", "local_dry_run")

# ---- the made-up files ------------------------------------------------------------------------------------------------------------------------

# The path of the per-star file of one unit, below the folder of its label: synthetic_per_star/cam<c>-ccd<d>/shard-NNNNN.bin.
sector_perstar_file_rel <- function(detector, shard) {
  if (!is.character(detector) || length(detector) != 1L || !grepl("^[0-9]+-[0-9]+$", detector)) {
    sector_index_abort("the detector must be <camera>-<ccd>.")
  }
  cc <- as.integer(strsplit(detector, "-", fixed = TRUE)[[1L]])
  sprintf("%s/cam%d-ccd%d/%s.bin", SECTOR_PERSTAR_DIR, cc[1L], cc[2L], shard_name(shard))
}

# The units whose files are in `rel` (paths below the folder of a label): a data frame (rel, detector, shard). A path that is not such a file
# is left out.
sector_perstar_file_parse <- function(rel) {
  rel <- as.character(rel)
  m <- regmatches(rel, regexec(sprintf("^%s/cam([0-9]+)-ccd([0-9]+)/shard-([0-9]+)[.]bin$", SECTOR_PERSTAR_DIR), rel))
  ok <- lengths(m) == 4L
  data.frame(rel = rel[ok], detector = vapply(m[ok], function(x) paste0(x[2L], "-", x[3L]), character(1)),
             shard = vapply(m[ok], function(x) as.integer(x[4L]), integer(1)), stringsAsFactors = FALSE)
}

# Made-up 10-minute rows: `bins[i]` bins for star `ids[i]`, `points` cadences in each. Values are random, from the seed in force.
sector_perstar_cadences <- function(ids, bins, points) {
  n <- sum(bins)
  data.frame(tic_id = rep(as.integer(ids), bins),
             time = unlist(lapply(bins, function(b) 2459000 + (seq_len(b) - 1L) * SECTOR_PERSTAR_BIN_DAYS), use.names = FALSE),
             flux = 1 + stats::rnorm(n, sd = 0.002), flux_err = stats::runif(n, 0.0008, 0.0012), n_points = rep(as.integer(points), n))
}

# The per-star file of one made-up unit, written to `path` by the real writer: the stars `ids` with `bins[i]` bins each, parts end to end in
# the order of `ids` (ascending). Returns one row per star: tic_id, part_start, part_bytes, n_bins.
sector_perstar_unit_file <- function(ids, bins, points, path) {
  cad <- withr::local_tempfile(fileext = ".parquet")
  nanoparquet::write_parquet(sector_perstar_cadences(ids, bins, points), cad)
  idx <- build_star_blob(cad, path, columns = SECTOR_PERSTAR_PART_COLUMNS)
  data.frame(tic_id = as.integer(idx$tic_id), part_start = idx$cad_offset, part_bytes = idx$cad_bytes, n_bins = idx$cad_rows)
}

# Bytes a part takes for each bin, measured by writing one part of `n_bins` bins with the same writer (the made-up values compress as
# they do in the files, so the size of the files is cut to the plan's by this, not guessed).
sector_perstar_bytes_per_bin <- function(points, seed, n_bins = 2000L) {
  p <- withr::local_tempfile(fileext = ".bin")
  one <- withr::with_seed(seed, sector_perstar_unit_file(-1L, n_bins, points, p))
  one$part_bytes[1L] / n_bins
}

# The made-up folder: the index of full size (the made-up index of the size test, so the same star numbers, detectors and shards, with the
# two columns part_start and part_bytes) and `n_files` per-star files, each of a unit that holds a full shard. Writes it under `dir` with a
# MANIFEST.csv (file, bytes, rows, sha256) and returns list(man, index). `unit_bytes` is the size of one file; a part is cut to
# unit_bytes / shard_size on average (between half and one and a half times that). The units of the files are drawn by `seed`; for them the
# columns of the index are those of the real file. For every other unit the lengths of the parts are drawn from those of the built parts, and
# the parts lie end to end from byte 0 in the order of the star numbers, as in a file.
sector_perstar_stage <- function(selection, shard_size, seed, label, unit_bytes, points, n_files, dir) {
  if (!is.numeric(unit_bytes) || length(unit_bytes) != 1L || is.na(unit_bytes) || unit_bytes <= 0 || !is.numeric(n_files) || length(n_files) != 1L ||
        is.na(n_files) || n_files < 1L) {
    sector_index_abort("the size of a made-up file and the number of files must be positive numbers.")
  }
  base <- sector_index_synthetic(selection, shard_size, 1, seed, label) # n_rows is replaced below
  key <- paste(base$detector, base$shard)
  size <- table(key)
  full <- sort(names(size)[size == shard_size])
  if (length(full) < n_files) {
    sector_index_abort("only ", length(full), " units hold a full shard of ", shard_size, " stars, and ", n_files, " made-up files are needed.")
  }
  per_bin <- sector_perstar_bytes_per_bin(points, seed)
  mean_bins <- unit_bytes / shard_size / per_bin
  chosen <- withr::with_seed(seed, full[sample.int(length(full), as.integer(n_files))])
  built <- withr::with_seed(seed, lapply(chosen, function(u) {
    at <- which(key == u)
    ids <- sort(base$tic_id[at])
    bins <- pmax(1L, as.integer(round(mean_bins * stats::runif(length(ids), 0.5, 1.5))))
    sector_perstar_unit_file(ids, bins, points, file.path(dir, sector_perstar_file_rel(base$detector[at[1L]], base$shard[at[1L]])))
  }))
  pool <- do.call(rbind, built)
  pick <- withr::with_seed(seed + 1L, sample.int(nrow(pool), nrow(base), replace = TRUE))
  part_bytes <- pool$part_bytes[pick]
  n_bins <- pool$n_bins[pick]
  m <- match(base$tic_id, pool$tic_id)
  part_bytes[!is.na(m)] <- pool$part_bytes[m[!is.na(m)]]
  n_bins[!is.na(m)] <- pool$n_bins[m[!is.na(m)]]
  start <- as.numeric(stats::ave(as.numeric(part_bytes), key, FUN = function(x) cumsum(x) - x)) # base is in ascending star order
  if (!isTRUE(all.equal(start[!is.na(m)], pool$part_start[m[!is.na(m)]]))) {
    sector_index_abort("a built file does not start its parts where the index says (an error of the builder).")
  }
  idx <- base
  idx$n_rows <- as.numeric(n_bins) * points
  idx$part_start <- start
  idx$part_bytes <- as.numeric(part_bytes)
  idx <- idx[, SECTOR_PERSTAR_COLUMNS, drop = FALSE]
  types <- SHARD_TYPES # part_start and part_bytes have their types there
  rows <- list(sector_index_write_file(idx, file.path(dir, SECTOR_PERSTAR_INDEX_FILE), types))
  rows[[1L]]$file <- SECTOR_PERSTAR_INDEX_FILE
  for (u in chosen) {
    at <- which(key == u)
    rel <- sector_perstar_file_rel(base$detector[at[1L]], base$shard[at[1L]])
    p <- file.path(dir, rel)
    rows[[length(rows) + 1L]] <- data.frame(file = rel, bytes = as.numeric(file.size(p)), rows = length(at), sha256 = sector_card_file_sha256(p), stringsAsFactors = FALSE)
  }
  man <- do.call(rbind, rows)
  sector_index_manifest_write(man, dir)
  list(man = man, index = idx)
}

# ---- the reads --------------------------------------------------------------------------------------------------------------------------------

# One anonymous GET of `bytes` bytes from `start` as list(status, content). Redirects are followed; a 206 is the answer to a range request.
sector_perstar_http_range <- function(url, start, bytes) {
  r <- hf_http(url, range = sprintf("bytes=%.0f-%.0f", start, start + bytes - 1))
  list(status = as.integer(r$status), content = r$body)
}

# The same two reads on local files (the dry run): a file that is not there is a 404.
sector_perstar_local_get <- function(path) {
  if (file.exists(path)) list(status = 200L, content = readBin(path, "raw", file.size(path))) else list(status = 404L, content = raw())
}
sector_perstar_local_range <- function(path, start, bytes) {
  if (!file.exists(path)) {
    return(list(status = 404L, content = raw()))
  }
  r <- hf_object_range(path, start, bytes)
  list(status = r$status, content = r$bytes)
}

# ONE reading: the seconds from the start of the index download to the star's rows in memory. The index is downloaded and parsed and the row of
# `lookup_id` found; then ONE request (`range_fn(url, start, bytes)`) for the star's part of the file the row names; the bytes are opened as a
# parquet file. The request must return exactly part_bytes bytes (a server that ignored the range would send the whole file: a failed read), and
# the sum of n_points of the part must equal n_rows of the row. With `target` (the size test, plan 0054 fold of 2026-12-31) the index looked up
# is the made-up one, which has no range columns: the file, the range and the count are those of `target`, one row of the REAL index. A star
# whose row has no usable range is a failed read and no other file is read. State as in sector_index_fetch(), plus "read". Returns
# list(seconds (NA unless state is "read"), state, n_points, n_expected, detail, rows).
sector_perstar_read <- function(index_url, lookup_id, file_url_fn, get_fn, range_fn, now_fn = sector_index_clock, target = NULL) {
  out <- function(state, detail, n_points = NA_real_, n_expected = NA_real_, seconds = NA_real_, rows = NULL) {
    list(seconds = seconds, state = state, n_points = n_points, n_expected = n_expected, detail = detail, rows = rows)
  }
  t0 <- now_fn()
  got <- sector_index_fetch(get_fn, index_url, "not_built")
  if (!is.na(got$state)) {
    return(out(got$state, paste0("the index: ", got$detail)))
  }
  idx <- sector_index_parse(got$content)
  if (is.null(idx) || !all((if (is.null(target)) SECTOR_PERSTAR_COLUMNS else SECTOR_INDEX_COLUMNS) %in% names(idx))) {
    return(out("read_error", if (is.null(target)) "the index file is not a readable index with part_start and part_bytes" else "the index file is not a readable index"))
  }
  row <- idx[idx$tic_id == lookup_id, , drop = FALSE]
  if (nrow(row) != 1L) {
    return(out("read_error", paste0("the index holds ", nrow(row), " rows for star ", lookup_id, ", not one")))
  }
  star <- if (is.null(target)) row else target[1L, , drop = FALSE]
  if (!all(SECTOR_PERSTAR_COLUMNS %in% names(star))) {
    return(out("read_error", "the index row has no usable range", n_expected = as.numeric(star$n_rows)))
  }
  start <- as.numeric(star$part_start)
  len <- as.numeric(star$part_bytes)
  expected <- as.numeric(star$n_rows)
  if (anyNA(c(start, len, expected)) || start < 0 || len <= 0) {
    return(out("read_error", "the index row has no usable range", n_expected = expected))
  }
  ranged <- function(url) {
    a <- range_fn(url, start, len)
    if (is.list(a) && is.numeric(a$status) && length(a$status) == 1L && !is.na(a$status) && a$status == 206L) {
      a$status <- 200L
    }
    a
  }
  fil <- sector_index_fetch(ranged, file_url_fn(star$label, star$detector, star$shard), "read_error")
  if (!is.na(fil$state)) {
    return(out(fil$state, paste0("the part: ", fil$detail), n_expected = expected))
  }
  if (length(fil$content) != len) {
    return(out("read_error", paste0("the request for ", len, " bytes returned ", length(fil$content)), n_expected = expected))
  }
  part <- sector_index_parse(fil$content)
  if (is.null(part) || !"n_points" %in% names(part)) {
    return(out("read_error", "the part is not a readable parquet file with n_points", n_expected = expected))
  }
  t1 <- now_fn()
  n_points <- sum(as.numeric(part$n_points))
  if (nrow(part) == 0L || n_points != expected) {
    return(out("read_error", paste0("the part holds ", n_points, " points, the index says ", expected), n_points = n_points, n_expected = expected))
  }
  out("read", "read", n_points = n_points, n_expected = expected, seconds = as.numeric(t1 - t0), rows = part)
}

# The path of the REAL per-star file of one unit (plan 0054, last fold: stages 2 and 3 store it), below the folder of its label:
# cam<c>-ccd<d>/by_star_10min/shard-NNNNN.bin.
sector_perstar_real_file_rel <- function(detector, shard) {
  if (!is.character(detector) || length(detector) != 1L || !grepl("^[0-9]+-[0-9]+$", detector)) {
    sector_index_abort("the detector must be <camera>-<ccd>.")
  }
  cc <- as.integer(strsplit(detector, "-", fixed = TRUE)[[1L]])
  sprintf("cam%d-ccd%d/%s", cc[1L], cc[2L], sector_layer_file(SECTOR_PERSTAR_LAYER, shard))
}

# One reading from a spec (what the timing script starts in a child process): list(mode ("hub" or "local"), kind ("synthetic", the default, or
# "real": the real index, star_index.parquet, and the real per-star files of the units), repo, root, sector, index_label, local_dir, round,
# lookup_id). Returns the fields of a round, as sector_index_child_run() does (sector_index_child_line() prints them).
sector_perstar_child_run <- function(spec, get_fn = NULL, range_fn = NULL, now_fn = sector_index_clock, utc_fn = function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")) {
  local <- identical(spec$mode, "local")
  get_fn <- get_fn %||% (if (local) sector_perstar_local_get else sector_index_http_get)
  range_fn <- range_fn %||% (if (local) sector_perstar_local_range else sector_perstar_http_range)
  where <- function(label, rel) {
    if (local) file.path(spec$local_dir, rel) else sector_hub_url(spec$repo, paste0(sector_stage_prefix(spec$root, spec$sector, label), "/", rel))
  }
  real <- identical(spec$kind, "real")
  r <- sector_perstar_read(where(spec$index_label, if (real) SECTOR_INDEX_FILE else SECTOR_PERSTAR_INDEX_FILE), spec$lookup_id,
                           function(label, detector, shard) where(label, if (real) sector_perstar_real_file_rel(detector, shard) else sector_perstar_file_rel(detector, shard)),
                           get_fn, range_fn, now_fn)
  list(reading = "per_star", round = spec$round, tic_id = spec$lookup_id, unit = NA_integer_, seconds = r$seconds, state = r$state, n_points = r$n_points,
       n_expected = r$n_expected, read_utc = utc_fn())
}

# ---- the rounds -------------------------------------------------------------------------------------------------------------------------------

# The rounds of one test. `real` is list(state, data): the made-up index, downloaded once (not timed) in the parent, as state "read" with the
# data frame, or the state it could not be read in. `files` are the paths of the made-up files below the folder of the label (the listing, not
# timed), NULL when the listing could not be made. `base_spec` is what every child shares (see sector_perstar_child_run()). One star is drawn,
# by `seed`, in each of `rounds` different files; each round is `spawn_fn(spec)`, a new R process in the script. An index or a listing that
# could not be read gives every round that state. Stops when fewer files than rounds are there, or the index holds no star of a file. Returns
# list(rounds, picks): the rounds of the children and, for each, the detector, shard and part_bytes of its star.
sector_perstar_time_rounds <- function(real, files, rounds, seed, base_spec, spawn_fn) {
  blank <- function(state) {
    list(rounds = lapply(seq_len(rounds), function(k) {
      list(reading = "per_star", round = k, tic_id = NA_real_, unit = NA_integer_, seconds = NA_real_, state = state, n_points = NA_real_,
           n_expected = NA_real_, read_utc = NA_character_)
    }), picks = data.frame(detector = rep(NA_character_, rounds), shard = rep(NA_integer_, rounds), part_bytes = rep(NA_real_, rounds), stringsAsFactors = FALSE))
  }
  if (!identical(real$state, "read")) {
    return(blank(real$state))
  }
  if (is.null(files)) {
    return(blank("hub_unreachable"))
  }
  units <- sector_perstar_file_parse(files)
  if (nrow(units) < rounds) {
    sector_index_abort("only ", nrow(units), " made-up per-star files are there, and ", rounds, " are needed.")
  }
  idx <- real$data
  drawn <- withr::with_seed(seed, {
    u <- sample.int(nrow(units), rounds)
    row <- vapply(u, function(i) {
      cand <- which(idx$detector == units$detector[i] & idx$shard == units$shard[i])
      if (length(cand) == 0L) NA_integer_ else cand[sample.int(length(cand), 1L)]
    }, integer(1))
    list(unit = u, row = row)
  })
  if (anyNA(drawn$row)) {
    sector_index_abort("the index holds no star of the made-up file ", units$rel[drawn$unit[which(is.na(drawn$row))[1L]]], ".")
  }
  res <- lapply(seq_len(rounds), function(k) {
    r <- spawn_fn(c(base_spec, list(reading = "per_star", round = k, lookup_id = idx$tic_id[drawn$row[k]])))
    if (!is.list(r) || !is.character(r$state)) {
      sector_index_abort("the child process of round ", k, " gave no reading.")
    }
    r
  })
  list(rounds = res, picks = data.frame(detector = idx$detector[drawn$row], shard = as.integer(idx$shard[drawn$row]), part_bytes = as.numeric(idx$part_bytes[drawn$row]),
                                        stringsAsFactors = FALSE))
}

# ---- the table of readings and its verdict ----------------------------------------------------------------------------------------------------

# The table of one test, a data frame of SECTOR_PERSTAR_TABLE_COLUMNS, one row per round. `mode` is "hub" for a reading and "local_dry_run" for
# the dry run, whose times are not a reading. The star, its file and the counts stay only for a round whose answer was about a star (read,
# read_error); the time only for a read; empty cells are NA.
sector_perstar_table <- function(res, index_label, mode) {
  if (!is.character(mode) || length(mode) != 1L || !mode %in% SECTOR_PERSTAR_MODES) {
    sector_index_abort("the mode must be one of ", paste(SECTOR_PERSTAR_MODES, collapse = ", "), ".")
  }
  num <- function(x) if (is.null(x) || length(x) == 0L) NA_real_ else as.numeric(x)
  rows <- lapply(seq_along(res$rounds), function(i) {
    r <- res$rounds[[i]]
    p <- res$picks[i, , drop = FALSE]
    keep <- r$state %in% c("read", "read_error")
    data.frame(reading = "per_star", round = as.integer(r$round), tic_id = if (keep) as.integer(num(r$tic_id)) else NA_integer_,
               detector = if (keep) p$detector else NA_character_, shard = if (keep) as.integer(p$shard) else NA_integer_,
               part_bytes = if (keep) p$part_bytes else NA_real_, seconds = if (identical(r$state, "read")) num(r$seconds) else NA_real_, state = r$state,
               n_points = if (keep) num(r$n_points) else NA_real_, n_expected = if (keep) num(r$n_expected) else NA_real_, index_label = index_label,
               mode = mode, read_utc = if (is.null(r$read_utc)) NA_character_ else as.character(r$read_utc), stringsAsFactors = FALSE)
  })
  out <- do.call(rbind, rows)
  rownames(out) <- NULL
  out[, SECTOR_PERSTAR_TABLE_COLUMNS, drop = FALSE]
}

# The verdict on a table of readings by the rule fixed in the plan: PASS only if every one of the five rounds was read from the Hub, under the
# target (cfg$sector_index_read_target_s) with the star's own number of points, in five different files; FAIL if any round took the target or
# more or was a failed read; otherwise INDETERMINATE. A dry run (any row not read from the Hub) is never a reading: INDETERMINATE whatever its
# times. Returns the result of sector_result() (outcome, reason_class).
sector_perstar_verdict <- function(tab, cfg) {
  if (!is.data.frame(tab) || !all(SECTOR_PERSTAR_TABLE_COLUMNS %in% names(tab)) || nrow(tab) == 0L) {
    return(sector_result(unsure = "per_star_table_unreadable"))
  }
  if (!all(as.character(tab$mode) %in% "hub")) {
    return(sector_result(unsure = "per_star_not_a_reading_dry_run"))
  }
  file <- paste(tab$detector, tab$shard)
  same <- all(as.character(tab$state) %in% "read") && (anyNA(tab$detector) || anyNA(tab$shard) || anyDuplicated(file) > 0L)
  sector_index_five_rounds(tab, cfg, extra_unsure = if (same) "per_star_files_not_distinct" else character())
}

# Writes the table (no row names, empty cells for unknown values). Never overwrites a table that is there.
sector_perstar_readings_write <- function(tab, path) {
  if (file.exists(path)) {
    sector_index_abort("the table of readings already exists and is not overwritten: ", basename(path))
  }
  utils::write.csv(tab, path, row.names = FALSE, quote = FALSE, na = "")
  invisible(path)
}

# Reads a table back with the types the verdict expects.
sector_perstar_readings_read <- function(path) {
  if (!file.exists(path)) {
    sector_index_abort("the table of readings is not there: ", basename(path))
  }
  utils::read.csv(path, stringsAsFactors = FALSE, na.strings = "",
                  colClasses = c(reading = "character", round = "integer", tic_id = "integer", detector = "character", shard = "integer", part_bytes = "numeric",
                                 seconds = "numeric", state = "character", n_points = "numeric", n_expected = "numeric", index_label = "character",
                                 mode = "character", read_utc = "character"))
}
