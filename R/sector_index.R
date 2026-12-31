# Plan 0054 (GitHub #85), part A: the star index of the whole-sector run. One table, one row per star of the sector, says which hosted
# light-curve file holds the star, so one star is read with two downloads: the index, then the 10-minute file of the star's unit.
#   tic_id           the star (a whole number above 0; a made-up star has a negative one, which no real star can have)
#   detector         the folder's detector label, "<camera>-<ccd>" (the detector the job list PLANS the star in)
#   shard            the unit's shard number inside the detector
#   label            the run label of the accepted light-curve copy of the unit (a re-run unit names the newer label)
#   n_rows           the star's rows of the 10-minute file (0 for a star with no usable data: it is in the index, never chosen for timing)
#   header_detector  the detector the star's own file header names ("<camera>-<ccd>"), empty where stage 1's fill could not read it
# n_rows is the status file's rows_kept, and rows_kept equals the sum of `n_points` over the star's rows of the 10-minute file: the binning
# (bin_lightcurve() in R/storage.R) puts every cadence that was kept into exactly one bin and counts it in that bin's n_points, and the
# cadences table holds exactly the kept rows (fetch.R: rows_kept is nrow(kept)). R/sector_results.R already counts any star where the two
# differ (`rows_mismatch`); the reader below checks the same sum on every star it reads.
# The functions are pure: the Hub reads, the listing, the clock and the child process are arguments, so the tests use fakes. Nothing here
# reads CONFIG, the environment or a token; the Hub answers are anonymous. The run of the upload is in R/sector_index_upload.R.

SECTOR_INDEX_COLUMNS <- c("tic_id", "detector", "shard", "label", "n_rows", "header_detector")
# Present only when a unit's status file has them (the unit stored the per-star file of the 10-minute averages): where the star's part begins in its
# unit's per-star file (bytes from 0) and how long it is; empty for a star with no rows or of a unit that has no such file.
SECTOR_INDEX_RANGE_COLUMNS <- c("part_start", "part_bytes")
SECTOR_INDEX_SYNTHETIC_FILE <- "synthetic_star_index.parquet" # the made-up index: its name says so
SECTOR_INDEX_FILE <- "star_index.parquet"
# The states of one reading (SECTOR_READING_STATES), the columns of the table of readings (SECTOR_READING_COLUMNS), the structure checks
# (SECTOR_STRUCTURE_CHECKS) and the readings (SECTOR_READINGS) are defined once, in R/sector_verdict.R, which judges the table this file writes.
# The states: the Hub answered and the star was read (read); it answered and the read failed (read_error); the index file is not there
# (not_built); the Hub did not answer or answered 5xx (hub_unreachable); the Hub asked to slow down (hub_429).

# An error whose text is built first, so a brace in it is never read as markup.
sector_index_abort <- function(...) {
  msg <- paste0(...)
  cli::cli_abort("{msg}", call = NULL)
}

# ---- the units in scope ---------------------------------------------------------------------------------------------------------------------

# The job numbers in scope of the stage key `scope`: every unit of that stage and of the stages before it.
sector_index_required <- function(job_list, stages, scope) {
  if (!is.character(scope) || length(scope) != 1L || is.na(scope) || !scope %in% stages) {
    sector_index_abort("The scope must be one of the stage keys: ", paste(stages, collapse = ", "), ".")
  }
  upto <- stages[seq_len(match(scope, stages))]
  sort(as.integer(job_list$job[job_list$stage %in% upto]))
}

# The accepted copy of each job in `required` from committed job tables `tabs` (a list of data frames): the newest copy that was uploaded
# and read back. Stops when a unit has none, or when two copies under different labels passed at the very same second (which is newer is
# not known). Returns the accepted rows of sector_copy_table().
sector_index_accept_one <- function(tabs, job_list, required, what) {
  tabs <- Filter(is.data.frame, tabs)
  acc <- NULL
  if (length(tabs) > 0L) {
    copies <- do.call(rbind, lapply(tabs, sector_copy_table, job_list = job_list))
    copies <- copies[copies$job %in% required, , drop = FALSE]
    good <- copies[copies$ok, , drop = FALSE]
    key <- paste(good$camera, good$ccd, good$shard)
    for (k in unique(key)) {
      g <- good[key == k, , drop = FALSE]
      newest <- g[g$finished_utc == max(g$finished_utc), , drop = FALSE]
      if (length(unique(newest$label)) > 1L) {
        sector_index_abort("two accepted copies of unit ", g$job[1L], " (", what, ") finished at the same time: ", paste(sort(unique(newest$label)), collapse = " and "), ".")
      }
    }
    acc <- sector_accepted_copies(copies, "")$accepted
  }
  gone <- setdiff(required, acc$job)
  if (length(gone) > 0L) {
    sector_index_abort("no accepted copy of unit", if (length(gone) > 1L) "s", " ", paste(utils::head(gone, 10L), collapse = ", "),
                       if (length(gone) > 10L) paste0(" and ", length(gone) - 10L, " more"), " (", what, ").")
  }
  acc
}

# The accepted copies of the units in scope. `lc_tabs` are the committed job tables of the light-curve runs (stage 1 and the later stages),
# `fill_tabs` those of the fill that wrote stage 1's status files. A unit of stage 1 takes its status label from the fill; a unit of a later
# stage has its status in the same copy. Returns list(units, lc, status): `units` has one row per unit (job, detector, camera, ccd, shard,
# lc_label, status_label, n_stars), n_stars being the assigned star count the committed job table holds.
sector_index_accepted <- function(lc_tabs, fill_tabs, job_list, stages, required) {
  required <- sort(unique(as.integer(required)))
  if (length(required) == 0L) {
    sector_index_abort("no unit is in scope.")
  }
  lc <- sector_index_accept_one(lc_tabs, job_list, required, "light-curve")
  first <- required[job_list$stage[match(required, job_list$job)] %in% stages[1L]]
  status <- lc
  if (length(first) > 0L) {
    fill <- sector_index_accept_one(fill_tabs, job_list, first, "status")
    status$label[match(fill$job, status$job)] <- fill$label
  }
  if (anyNA(lc$n_stars)) {
    sector_index_abort("the star count of unit ", lc$job[is.na(lc$n_stars)][1L], " is missing in its committed job table.")
  }
  at <- match(lc$job, job_list$job)
  units <- data.frame(job = lc$job, detector = as.character(job_list$detector[at]), camera = as.integer(lc$camera), ccd = as.integer(lc$ccd),
                      shard = as.integer(lc$shard), lc_label = lc$label, status_label = status$label, n_stars = lc$n_stars, stringsAsFactors = FALSE)
  units <- units[order(units$job), , drop = FALSE]
  rownames(units) <- NULL
  list(units = units, lc = lc, status = status)
}

# ---- the index ------------------------------------------------------------------------------------------------------------------------------

# The index rows of one unit, from its status file. Stops on anything that would make the index wrong.
sector_index_unit_rows <- function(u, st) {
  who <- paste0("unit ", u$job, " (detector ", u$detector, ", shard ", u$shard, ")")
  need <- c("tic_id", "shard", "status", "rows_kept", "camera", "ccd")
  absent <- setdiff(need, names(st))
  if (!is.data.frame(st) || length(absent) > 0L) {
    sector_index_abort(who, ": its status file lacks the column(s) ", paste(absent, collapse = ", "), ".")
  }
  id <- st$tic_id
  if (!is.numeric(id) || anyNA(id) || any(id != round(id)) || any(id <= 0)) {
    sector_index_abort(who, ": a tic_id is missing, not a whole number or not above 0.")
  }
  if (!isTRUE(all(st$shard == u$shard))) {
    sector_index_abort(who, ": its status file names another shard.")
  }
  if (nrow(st) != u$n_stars) {
    sector_index_abort(who, " has ", nrow(st), " stars in its status file, and the job table assigns ", u$n_stars, ".")
  }
  if (anyDuplicated(id) > 0L) {
    sector_index_abort(who, ": a star is in its status file twice.")
  }
  kept <- as.numeric(st$rows_kept)
  if (any(!is.na(kept) & kept < 0)) {
    sector_index_abort(who, ": rows_kept is negative.")
  }
  if (any(is.na(kept) & st$status %in% "ok")) {
    sector_index_abort(who, ": a star with status ok has no rows_kept.")
  }
  kept[is.na(kept)] <- 0 # a star with no usable data has no rows
  header <- ifelse(!is.na(st$camera) & !is.na(st$ccd), sprintf("%d-%d", as.integer(st$camera), as.integer(st$ccd)), NA_character_)
  out <- data.frame(tic_id = as.integer(id), detector = rep(u$detector, nrow(st)), shard = rep(as.integer(u$shard), nrow(st)), label = rep(u$lc_label, nrow(st)),
                    n_rows = kept, header_detector = header, stringsAsFactors = FALSE)
  # a unit that stored the per-star file of the 10-minute averages (plan 0054, last fold) has each star's byte range in its status file
  if (all(SECTOR_INDEX_RANGE_COLUMNS %in% names(st))) {
    start <- as.numeric(st$part_start)
    len <- as.numeric(st$part_bytes)
    usable <- kept > 0
    if (any(usable & (is.na(start) | is.na(len)))) {
      sector_index_abort(who, ": a star with rows has no byte range (part_start, part_bytes).")
    }
    if (any(!usable & (!is.na(start) | !is.na(len)))) {
      sector_index_abort(who, ": a star with no rows has a byte range (part_start, part_bytes).")
    }
    if (any(start[usable] < 0 | len[usable] <= 0)) {
      sector_index_abort(who, ": a byte range starts below 0 or has no length.")
    }
    o <- order(start[usable])
    if (!isTRUE(all(start[usable][o] == c(0, cumsum(len[usable][o]))[seq_len(sum(usable))]))) {
      sector_index_abort(who, ": the parts of its per-star file do not lie end to end from byte 0.")
    }
    out$part_start <- start
    out$part_bytes <- len
  }
  out
}

# The index: one row per star of every unit in `units`, sorted by tic_id. `read_status_fn(unit)` returns the unit's status file as a data
# frame (a one-row data frame of `units`). Stops when a unit is listed twice, a status file does not agree with the job table (a star
# missing, a star count that differs, a star twice in a unit or across units), or a status file cannot be read.
sector_index_build <- function(units, read_status_fn) {
  if (!is.data.frame(units) || nrow(units) == 0L) {
    sector_index_abort("no unit to build the index from.")
  }
  if (anyDuplicated(units$job) > 0L) {
    sector_index_abort("two accepted copies of unit ", units$job[duplicated(units$job)][1L], ": the index would hold its stars twice.")
  }
  parts <- lapply(seq_len(nrow(units)), function(i) {
    u <- units[i, , drop = FALSE]
    st <- tryCatch(read_status_fn(u), error = function(e) sector_index_abort("unit ", u$job, ": its status file could not be read: ", gsub("\\s+", " ", conditionMessage(e))))
    sector_index_unit_rows(u, st)
  })
  # the range columns are in the index when any unit has them; a unit without them has them empty
  ranged <- any(vapply(parts, function(p) all(SECTOR_INDEX_RANGE_COLUMNS %in% names(p)), logical(1)))
  if (ranged) {
    parts <- lapply(parts, function(p) {
      for (k in setdiff(SECTOR_INDEX_RANGE_COLUMNS, names(p))) p[[k]] <- rep(NA_real_, nrow(p))
      p
    })
  }
  idx <- do.call(rbind, parts)
  if (anyDuplicated(idx$tic_id) > 0L) {
    sector_index_abort("star ", idx$tic_id[duplicated(idx$tic_id)][1L], " is in two units: the index would hold it twice.")
  }
  idx <- idx[order(idx$tic_id), c(SECTOR_INDEX_COLUMNS, if (ranged) SECTOR_INDEX_RANGE_COLUMNS), drop = FALSE]
  rownames(idx) <- NULL
  idx
}

# ---- writing --------------------------------------------------------------------------------------------------------------------------------

# One parquet file of the index with the repo's writer (ordered by tic_id, the types of the shard tables), and its manifest row.
sector_index_write_file <- function(df, path, types = SHARD_TYPES) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  write_parquet_ordered(df, path, "tic_id", nrow(df), types = types)
  data.frame(file = NA_character_, bytes = as.numeric(file.size(path)), rows = nrow(df), sha256 = sector_card_file_sha256(path), stringsAsFactors = FALSE)
}

# The manifest of a staged folder (the columns file and sha256 are the ones scripts/upload_hf.sh checks).
sector_index_manifest_write <- function(man, dir) {
  write_hf_manifest(man, file.path(dir, "MANIFEST.csv"))
  invisible(man)
}

# Writes the index as parquet under `dir`, laid out as it is hosted below the stage prefix: star_index.parquet for the whole sector and
# <cam>-<ccd>/star_index.parquet for each detector (the paths of sector_index_paths()). Returns the manifest (file, bytes, rows, sha256)
# and writes it as MANIFEST.csv.
sector_index_write <- function(index, root, sector, label, dir) {
  if (!is.data.frame(index) || nrow(index) == 0L) {
    sector_index_abort("there is no star to write to the index.")
  }
  detectors <- sort(unique(index$detector))
  paths <- sector_index_paths(root, sector, label, detectors) # stops on a label the run-label rule does not allow
  base <- sector_stage_prefix(root, sector, label)
  rel <- substring(c(paths$sector, unname(paths$detector)), nchar(base) + 2L)
  parts <- c(list(index), lapply(detectors, function(d) index[index$detector == d, , drop = FALSE]))
  rows <- lapply(seq_along(rel), function(i) {
    m <- sector_index_write_file(parts[[i]], file.path(dir, rel[i]))
    m$file <- rel[i]
    m
  })
  man <- do.call(rbind, rows)
  sector_index_manifest_write(man, dir)
  man
}

# The hosted path of the whole-sector index of `label`, and of the made-up one.
sector_index_whole_path <- function(root, sector, label) sector_index_paths(root, sector, label, "1-1")$sector
sector_index_synthetic_path <- function(root, sector, label) paste0(sector_stage_prefix(root, sector, label), "/", SECTOR_INDEX_SYNTHETIC_FILE)

# Writes the made-up index under `dir` as synthetic_star_index.parquet (its own label's folder, its name says it is made up). Returns the manifest.
sector_index_write_synthetic <- function(index, root, sector, label, dir) {
  if (!is.data.frame(index) || nrow(index) == 0L) {
    sector_index_abort("there is no row to write to the made-up index.")
  }
  sector_stage_prefix(root, sector, label) # stops on a label the rule does not allow
  m <- sector_index_write_file(index, file.path(dir, SECTOR_INDEX_SYNTHETIC_FILE))
  m$file <- SECTOR_INDEX_SYNTHETIC_FILE
  sector_index_manifest_write(m, dir)
  m
}

# ---- the made-up index ----------------------------------------------------------------------------------------------------------------------

# The made-up index of the size test: one row per star of the selection (its n_stars per detector, so the whole selection's row count), the
# same columns as the real index, ids below 0 (a real star never has one), shards cut as the job list cuts them, n_rows drawn from
# `row_counts` (the real index's counts). Seeded; the caller's random numbers are left as they were.
sector_index_synthetic <- function(selection, shard_size, row_counts, seed, label) {
  if (!pilot_label_ok(label)) {
    sector_index_abort("the run label of the made-up index is not allowed.")
  }
  if (!is.numeric(row_counts) || length(row_counts) == 0L || anyNA(row_counts)) {
    sector_index_abort("the row_counts to draw the made-up rows from are missing.")
  }
  n <- as.integer(selection$n_stars)
  total <- sum(n)
  withr::with_seed(seed, {
    ids <- -sample.int(total)
    rows <- row_counts[sample.int(length(row_counts), total, replace = TRUE)]
  })
  det <- rep(as.character(selection$label), n)
  pos <- unlist(lapply(n, seq_len))
  idx <- data.frame(tic_id = as.integer(ids), detector = det, shard = as.integer(ceiling(pos / shard_size)), label = rep(label, total),
                    n_rows = as.numeric(rows), header_detector = det, stringsAsFactors = FALSE)
  idx <- idx[order(idx$tic_id), , drop = FALSE]
  rownames(idx) <- NULL
  idx
}

# The `rounds` made-up ids a size test looks up: distinct rows of the made-up index (whose ids are -1 down to -total), drawn by the seed.
sector_index_synthetic_ids <- function(total, rounds, seed) {
  withr::with_seed(seed, -sample.int(as.integer(total), as.integer(rounds)))
}

# ---- the Hub ------------------------------------------------------------------------------------------------------------------------------------

# The address of a file of the sector dataset (public, read without a token).
sector_hub_url <- function(repo, path) {
  if (!is.character(repo) || length(repo) != 1L || is.na(repo) || !nzchar(repo)) {
    sector_index_abort("the sector dataset is not set.")
  }
  paste0("https://huggingface.co/datasets/", repo, "/resolve/main/", path)
}

# The hosted path of the 10-minute file of one unit.
sector_index_cadence_path <- function(root, sector, label, detector, shard) {
  if (!is.character(detector) || length(detector) != 1L || !grepl("^[0-9]+-[0-9]+$", detector)) {
    sector_index_abort("the detector must be <camera>-<ccd>.")
  }
  cc <- as.integer(strsplit(detector, "-", fixed = TRUE)[[1L]])
  unname(sector_shard_paths(root, sector, label, cc[1L], cc[2L], shard, layers = "cadences_10min")[["cadences_10min"]])
}

# One anonymous GET as list(status, content). Unlike hf_object_bytes() it does not turn an HTTP status into an error, so a 429 and a 5xx can be
# told apart from a failed read. A failed request (no answer) is an error.
sector_index_http_get <- function(url) {
  r <- hf_http(url)
  list(status = as.integer(r$status), content = r$body)
}

# What one GET says, as list(state, content): state is NA when the Hub gave the file (HTTP 200 with bytes). No answer, HTTP 5xx or an answer
# with no status is hub_unreachable; HTTP 429 is hub_429; HTTP 404 is `missing_state`; any other answer is read_error.
sector_index_fetch <- function(get_fn, url, missing_state) {
  ans <- tryCatch(get_fn(url), error = function(e) NULL)
  code <- if (is.list(ans) && is.numeric(ans$status) && length(ans$status) == 1L && !is.na(ans$status)) as.integer(ans$status) else NA_integer_
  if (is.na(code) || code == 0L || code >= 500L) {
    return(list(state = "hub_unreachable", content = NULL, detail = if (is.na(code)) "no answer" else paste0("HTTP ", code)))
  }
  if (code == 429L) {
    return(list(state = "hub_429", content = NULL, detail = "HTTP 429"))
  }
  if (code == 404L) {
    return(list(state = missing_state, content = NULL, detail = "HTTP 404"))
  }
  if (code != 200L || !is.raw(ans$content)) {
    return(list(state = "read_error", content = NULL, detail = paste0("HTTP ", code)))
  }
  list(state = NA_character_, content = ans$content, detail = "HTTP 200")
}

# The default clock: seconds, from a monotonic source.
sector_index_clock <- function() unname(proc.time()[["elapsed"]])

# A parquet file given as bytes, or NULL when it is not one.
sector_index_parse <- function(bytes) {
  f <- withr::local_tempfile(fileext = ".parquet") # removed when this function returns
  writeBin(bytes, f)
  tryCatch(as.data.frame(nanoparquet::read_parquet(f)), error = function(e) NULL)
}

# ONE reading: the seconds from the start of the index download to the star's rows in memory. The index (bytes) is parsed and the row of
# `lookup_id` found; then ONE whole-file GET of the 10-minute file and the star's rows are kept. In reading 1 (`target` NULL) the file, the
# star and the count come from the looked-up row. In reading 2 `target` is a real star (one row of the real index): the made-up index is
# looked up but the file read and the count checked are the real star's. The sum of n_points must equal the count, else the read failed.
# Returns list(seconds (NA unless state is "read"), state, n_points, n_expected, detail, rows).
sector_index_read <- function(index_url, lookup_id, file_url_fn, get_fn, target = NULL, now_fn = sector_index_clock) {
  out <- function(state, detail, n_points = NA_real_, n_expected = NA_real_, seconds = NA_real_, rows = NULL) {
    list(seconds = seconds, state = state, n_points = n_points, n_expected = n_expected, detail = detail, rows = rows)
  }
  t0 <- now_fn()
  got <- sector_index_fetch(get_fn, index_url, "not_built")
  if (!is.na(got$state)) {
    return(out(got$state, paste0("the index: ", got$detail)))
  }
  idx <- sector_index_parse(got$content)
  if (is.null(idx) || !all(SECTOR_INDEX_COLUMNS %in% names(idx))) {
    return(out("read_error", "the index file is not a readable index"))
  }
  row <- idx[idx$tic_id == lookup_id, , drop = FALSE]
  if (nrow(row) != 1L) {
    return(out("read_error", paste0("the index holds ", nrow(row), " rows for star ", lookup_id, ", not one")))
  }
  star <- if (is.null(target)) row else target[1L, , drop = FALSE]
  expected <- as.numeric(star$n_rows)
  fil <- sector_index_fetch(get_fn, file_url_fn(star$label, star$detector, star$shard), "read_error")
  if (!is.na(fil$state)) {
    return(out(fil$state, paste0("the 10-minute file: ", fil$detail), n_expected = expected))
  }
  cad <- sector_index_parse(fil$content)
  if (is.null(cad) || !all(c("tic_id", "n_points") %in% names(cad))) {
    return(out("read_error", "the 10-minute file is not a readable light-curve file", n_expected = expected))
  }
  rows <- cad[cad$tic_id == star$tic_id, , drop = FALSE]
  t1 <- now_fn()
  n_points <- sum(as.numeric(rows$n_points))
  if (nrow(rows) == 0L || n_points != expected) {
    return(out("read_error", paste0("the star's rows hold ", n_points, " points, the index says ", expected), n_points = n_points, n_expected = expected))
  }
  out("read", "read", n_points = n_points, n_expected = expected, seconds = as.numeric(t1 - t0), rows = rows)
}

# One reading from a spec (what the timing script starts in a child process): list(reading, round, repo, root, sector, index_path,
# lookup_id, target, unit). Returns the fields of a row of the table of readings.
sector_index_child_run <- function(spec, get_fn = sector_index_http_get, now_fn = sector_index_clock, utc_fn = function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")) {
  file_url <- function(label, detector, shard) sector_hub_url(spec$repo, sector_index_cadence_path(spec$root, spec$sector, label, detector, shard))
  r <- sector_index_read(sector_hub_url(spec$repo, spec$index_path), spec$lookup_id, file_url, get_fn, target = spec$target, now_fn = now_fn)
  star <- if (is.null(spec$target)) spec$lookup_id else spec$target$tic_id
  list(reading = spec$reading, round = spec$round, tic_id = star, unit = spec$unit, seconds = r$seconds, state = r$state, n_points = r$n_points,
       n_expected = r$n_expected, read_utc = utc_fn())
}

SECTOR_INDEX_CHILD_PREFIX <- "STAR_INDEX_READING "

# The one line a child prints, and the parse of it from the child's output (NULL when there is no such line).
sector_index_child_line <- function(res) paste0(SECTOR_INDEX_CHILD_PREFIX, as.character(jsonlite::toJSON(res, auto_unbox = TRUE, na = "null", digits = NA)))
sector_index_child_parse <- function(lines) {
  hit <- grep(paste0("^", SECTOR_INDEX_CHILD_PREFIX), lines, value = TRUE)
  if (length(hit) == 0L) {
    return(NULL)
  }
  x <- tryCatch(jsonlite::fromJSON(sub(paste0("^", SECTOR_INDEX_CHILD_PREFIX), "", utils::tail(hit, 1L)), simplifyVector = TRUE), error = function(e) NULL)
  if (!is.list(x)) {
    return(NULL)
  }
  num <- function(f) if (is.null(x[[f]])) NA_real_ else as.numeric(x[[f]])
  int <- function(f) if (is.null(x[[f]])) NA_integer_ else as.integer(x[[f]])
  chr <- function(f) if (is.null(x[[f]])) NA_character_ else as.character(x[[f]])
  list(reading = chr("reading"), round = int("round"), tic_id = num("tic_id"), unit = int("unit"), seconds = num("seconds"), state = chr("state"),
       n_points = num("n_points"), n_expected = num("n_expected"), read_utc = chr("read_utc"))
}

# ---- the stars to time ----------------------------------------------------------------------------------------------------------------------

# `n_picks` stars in `n_picks` different units, drawn by `seed` among the stars with usable rows (n_rows above 0) that are not in `exclude`.
# Returns the index rows plus `unit` (the job number of the star's unit), in draw order. Stops when too few units have a usable star, or
# a row of the index names a unit that is not in the job list.
sector_index_pick <- function(index, job_list, n_picks, seed, exclude = integer()) {
  unit <- job_list$job[match(paste(index$detector, index$shard), paste(job_list$detector, job_list$shard))]
  if (anyNA(unit)) {
    sector_index_abort("a row of the index names a unit that is not in the job list.")
  }
  ok <- index$n_rows > 0 & !index$tic_id %in% exclude
  have <- sort(unique(unit[ok]))
  if (length(have) < n_picks) {
    sector_index_abort("only ", length(have), " units have a star with usable rows, and ", n_picks, " are needed.")
  }
  pick <- withr::with_seed(seed, {
    chosen <- have[sample.int(length(have), n_picks)]
    vapply(chosen, function(u) {
      cand <- which(ok & unit == u)
      cand[sample.int(length(cand), 1L)]
    }, integer(1))
  })
  out <- index[pick, , drop = FALSE]
  out$unit <- unit[pick]
  rownames(out) <- NULL
  out
}

# The rounds of one dispatch. `real` is list(state, data): the real index, downloaded once (not timed) in the parent, as state "read" with
# the data frame, or the state it could not be read in. Reading 1 looks up `rounds` real stars; reading 2 (when `size_label` is not empty)
# looks up `rounds` made-up ids in the made-up index and reads a real star not used in reading 1. All `2 * rounds` stars are in different
# units. Each round is `spawn_fn(spec)`, a new R process in the script. Returns list(index, size_test): the lists of rounds. An index
# that could not be read gives every round that state; a missing size label gives reading 2 `not_built`.
sector_index_time_rounds <- function(real, job_list, rounds, seed, total_rows, size_label, repo, root, sector, index_label, spawn_fn) {
  blank <- function(reading, state) lapply(seq_len(rounds), function(k) {
    list(reading = reading, round = k, tic_id = NA_real_, unit = NA_integer_, seconds = NA_real_, state = state, n_points = NA_real_,
         n_expected = NA_real_, read_utc = NA_character_)
  })
  if (!identical(real$state, "read")) {
    return(list(index = blank("index", real$state), size_test = blank("size_test", real$state)))
  }
  with_size <- is.character(size_label) && length(size_label) == 1L && !is.na(size_label) && nzchar(size_label)
  picks <- sector_index_pick(real$data, job_list, if (with_size) 2L * rounds else rounds, seed)
  run <- function(spec) {
    r <- spawn_fn(spec)
    if (!is.list(r) || !is.character(r$state)) {
      sector_index_abort("the child process of the ", spec$reading, " round ", spec$round, " gave no reading.")
    }
    r
  }
  index <- lapply(seq_len(rounds), function(k) {
    run(list(reading = "index", round = k, repo = repo, root = root, sector = sector, index_path = sector_index_whole_path(root, sector, index_label),
             lookup_id = picks$tic_id[k], target = NULL, unit = picks$unit[k]))
  })
  if (!with_size) {
    return(list(index = index, size_test = blank("size_test", "not_built")))
  }
  ids <- sector_index_synthetic_ids(total_rows, rounds, seed)
  size_test <- lapply(seq_len(rounds), function(k) {
    t <- picks[rounds + k, , drop = FALSE]
    run(list(reading = "size_test", round = k, repo = repo, root = root, sector = sector, index_path = sector_index_synthetic_path(root, sector, size_label),
             lookup_id = ids[k], target = t, unit = t$unit))
  })
  list(index = index, size_test = size_test)
}

# ---- the listing of the sector's folder ------------------------------------------------------------------------------------------------------

# The files under `prefix` of the dataset, from the Hub's public tree API, every page (`get_fn(url)` returns list(status, headers, body) like
# hf_http()). Returns a data frame (path, size), or NULL when the listing is not complete: a page that does not answer 200 or is not JSON,
# a page link that goes back to a page already read, a folder that is absent or empty. An incomplete listing is never a shorter list.
sector_hub_listing <- function(repo, prefix, get_fn = hf_http, api = "https://huggingface.co/api/datasets") {
  url <- sprintf("%s/%s/tree/main/%s?recursive=true", api, repo, prefix)
  seen <- character()
  out <- list()
  repeat {
    if (url %in% seen) {
      return(NULL)
    }
    seen <- c(seen, url)
    ans <- tryCatch(get_fn(url), error = function(e) NULL)
    if (!is.list(ans) || !is.numeric(ans$status) || length(ans$status) != 1L || is.na(ans$status) || ans$status != 200L || !is.raw(ans$body)) {
      return(NULL)
    }
    items <- tryCatch(jsonlite::fromJSON(rawToChar(ans$body), simplifyVector = FALSE), error = function(e) NULL)
    if (!is.list(items)) {
      return(NULL)
    }
    for (it in items) {
      if (identical(it$type, "file") && is.character(it$path)) {
        out[[length(out) + 1L]] <- data.frame(path = it$path, size = if (is.null(it$size)) NA_real_ else as.numeric(it$size), stringsAsFactors = FALSE)
      }
    }
    link <- if (length(ans$headers) > 0L) unname(ans$headers["link"]) else NA_character_
    nxt <- if (length(link) == 1L && !is.na(link)) regmatches(link, regexec("<([^>]+)>; *rel=\"next\"", link))[[1L]] else character()
    if (length(nxt) < 2L) {
      break
    }
    url <- nxt[2L]
  }
  if (length(out) == 0L) NULL else do.call(rbind, out)
}

# ---- the structural checks ----------------------------------------------------------------------------------------------------------------

# The hosted paths the run plans, one per file: for each unit the layers of its accepted light-curve copy (the four of SHARD_LAYERS when the
# copy lists none) under its light-curve label, stage 1's status and search files under the fill's label, and the index files under the index
# label (the whole sector's and one per detector) and the made-up index under the size-test label.
sector_index_planned_paths <- function(accepted, job_list, root, sector, labels, detectors = NULL) {
  u <- accepted$units
  lc <- accepted$lc
  if (!all(u$job %in% job_list$job)) {
    sector_index_abort("a unit of the accepted copies is not in the job list.")
  }
  per_unit <- lapply(seq_len(nrow(u)), function(i) {
    layers <- lc$layers[match(u$job[i], lc$job)]
    layers <- if (is.na(layers) || !nzchar(layers)) names(SHARD_LAYERS) else strsplit(layers, ",", fixed = TRUE)[[1L]]
    p <- unname(sector_shard_paths(root, sector, u$lc_label[i], u$camera[i], u$ccd[i], u$shard[i], layers = layers))
    if (!identical(u$status_label[i], u$lc_label[i])) {
      p <- c(p, unname(sector_shard_paths(root, sector, u$status_label[i], u$camera[i], u$ccd[i], u$shard[i], layers = SECTOR_RESULT_LAYERS)))
    }
    p
  })
  detectors <- detectors %||% sort(unique(u$detector))
  idx <- character()
  if (length(labels) >= 1L && nzchar(labels[1L])) {
    p <- sector_index_paths(root, sector, labels[1L], detectors)
    idx <- c(p$sector, unname(p$detector))
  }
  if (length(labels) >= 2L && nzchar(labels[2L])) {
    idx <- c(idx, sector_index_synthetic_path(root, sector, labels[2L]))
  }
  c(unlist(per_unit), idx)
}

# The four structural checks of item 3 on the paths this run plans and the hosted listing. A listing that is NULL, or that lacks the status
# file of a unit (so cannot be the whole folder), leaves the folder-entries check INDETERMINATE: never a pass. Returns the result of
# sector_structural_checks() (outcome, reason_class, checks).
sector_index_structure <- function(accepted, job_list, root, sector, labels, listing, cfg, detectors = NULL) {
  planned <- sector_index_planned_paths(accepted, job_list, root, sector, labels, detectors)
  u <- accepted$units
  status_paths <- unlist(lapply(seq_len(nrow(u)), function(i) {
    unname(sector_shard_paths(root, sector, u$status_label[i], u$camera[i], u$ccd[i], u$shard[i], layers = "status"))
  }))
  if (!is.data.frame(listing) || !"path" %in% names(listing) || !all(status_paths %in% listing$path)) {
    listing <- NULL
  }
  sector_structural_checks(planned, sector_prefix(root, sector), accepted$lc, u$job, listing, cfg)
}

# ---- the table of readings ----------------------------------------------------------------------------------------------------------------

# The shared table plans/sector_<stage key>_readings.csv, as a data frame: 5 index rows, 5 size-test rows, one row per structural check.
# `index` and `size_test` are lists of rounds (list(reading, round, tic_id, unit, seconds, state, n_points, n_expected, read_utc)); `checks`
# is the named vector of the four checks. The star, the unit and the counts stay only for a round whose Hub answered about a real star
# (read, read_error); the time only for a read; empty cells are NA.
sector_index_readings_table <- function(stage, index_label, size_label, index, size_test, checks) {
  one <- function(r, label) {
    keep <- r$state %in% c("read", "read_error")
    num <- function(x) if (is.null(x) || length(x) == 0L) NA_real_ else as.numeric(x)
    data.frame(stage = stage, reading = r$reading, round = as.integer(r$round), tic_id = if (keep) as.integer(num(r$tic_id)) else NA_integer_,
               unit = if (keep) as.integer(num(r$unit)) else NA_integer_, seconds = if (identical(r$state, "read")) num(r$seconds) else NA_real_,
               state = r$state, n_points = if (keep) num(r$n_points) else NA_real_, n_expected = if (keep) num(r$n_expected) else NA_real_,
               index_label = label, value = NA_character_, read_utc = if (is.null(r$read_utc)) NA_character_ else as.character(r$read_utc), stringsAsFactors = FALSE)
  }
  rows <- c(lapply(index, one, label = index_label), lapply(size_test, one, label = size_label))
  tab <- do.call(rbind, rows)
  st <- data.frame(stage = stage, reading = "structure", round = NA_integer_, tic_id = NA_integer_, unit = NA_integer_, seconds = NA_real_,
                   state = SECTOR_STRUCTURE_CHECKS, n_points = NA_real_, n_expected = NA_real_, index_label = index_label,
                   value = unname(checks[SECTOR_STRUCTURE_CHECKS]), read_utc = NA_character_, stringsAsFactors = FALSE)
  out <- rbind(tab, st)
  rownames(out) <- NULL
  out[, SECTOR_READING_COLUMNS, drop = FALSE]
}

# Whether a table of readings is complete and well formed: the columns in order, one stage, `rounds` rounds of each of the two readings
# (rounds 1 to `rounds`, a state of SECTOR_READING_STATES, a time when and only when the state is read, a star, a unit and the two counts when
# the state is read; a failed read (read_error) may have any of them empty, as the reader knows only what it got before it failed) and one row
# for each structural check with a value of PASS, FAIL or INDETERMINATE. Returns list(outcome (PASS or FAIL), reasons).
sector_index_readings_check <- function(tab, rounds) {
  bad <- character()
  if (!is.data.frame(tab) || !identical(names(tab), SECTOR_READING_COLUMNS)) {
    return(list(outcome = "FAIL", reasons = "the columns are not the columns of the table of readings, in order"))
  }
  if (nrow(tab) == 0L) {
    return(list(outcome = "FAIL", reasons = "the table has no row"))
  }
  if (anyNA(tab$stage) || length(unique(tab$stage)) != 1L) {
    bad <- c(bad, "the stage is not one value")
  }
  for (rd in c("index", "size_test")) {
    r <- tab[tab$reading %in% rd, , drop = FALSE]
    if (nrow(r) != rounds || !identical(sort(as.integer(r$round)), seq_len(rounds))) {
      bad <- c(bad, paste0(rd, ": the rounds are not 1 to ", rounds, ", once each"))
      next
    }
    if (any(!r$state %in% SECTOR_READING_STATES)) {
      bad <- c(bad, paste0(rd, ": a state is not one of ", paste(SECTOR_READING_STATES, collapse = ", ")))
      next
    }
    is_read <- r$state == "read"
    if (any(is.na(r$seconds[is_read]) | r$seconds[is_read] < 0)) {
      bad <- c(bad, paste0(rd, ": a read round has no time, or a negative one"))
    }
    if (any(!is.na(r$seconds[!is_read]))) {
      bad <- c(bad, paste0(rd, ": a round that was not read has a time"))
    }
    if (any(is.na(r$tic_id[is_read]) | is.na(r$unit[is_read]) | is.na(r$n_points[is_read]) | is.na(r$n_expected[is_read]))) {
      bad <- c(bad, paste0(rd, ": a read round lacks its star, unit or counts"))
    }
  }
  s <- tab[tab$reading %in% "structure", , drop = FALSE]
  if (nrow(s) != length(SECTOR_STRUCTURE_CHECKS) || !setequal(s$state, SECTOR_STRUCTURE_CHECKS) || anyDuplicated(s$state) > 0L) {
    bad <- c(bad, "structure: not one row for each of the four checks")
  } else if (any(!s$value %in% SECTOR_OUTCOMES)) {
    bad <- c(bad, "structure: a value is not PASS, FAIL or INDETERMINATE")
  }
  if (nrow(tab) != 2L * rounds + length(SECTOR_STRUCTURE_CHECKS) || any(!tab$reading %in% SECTOR_READINGS)) {
    bad <- c(bad, "the table does not hold exactly the rows of the two readings and the checks")
  }
  list(outcome = if (length(bad) == 0L) "PASS" else "FAIL", reasons = bad)
}

# The path of the table of one stage: <dir>/sector_<stage key>_readings.csv.
sector_index_readings_path <- function(stage, dir) {
  if (!is.character(stage) || length(stage) != 1L || is.na(stage) || !grepl("^[a-z][a-z_]*$", stage)) {
    sector_index_abort("the stage must be a stage key (lower case letters and underscores).")
  }
  file.path(dir, sprintf("sector_%s_readings.csv", stage))
}

# Writes the table (no row names, empty cells for unknown values). Never overwrites a table that is there.
sector_index_readings_write <- function(tab, path) {
  if (file.exists(path)) {
    sector_index_abort("the table of readings already exists and is not overwritten: ", basename(path))
  }
  utils::write.csv(tab, path, row.names = FALSE, quote = FALSE, na = "")
  invisible(path)
}

# Reads a table of readings back with the types the check expects.
sector_index_readings_read <- function(path) {
  if (!file.exists(path)) {
    sector_index_abort("the table of readings is not there: ", basename(path))
  }
  utils::read.csv(path, stringsAsFactors = FALSE, na.strings = "",
                  colClasses = c(stage = "character", reading = "character", round = "integer", tic_id = "integer", unit = "integer", seconds = "numeric",
                                 state = "character", n_points = "numeric", n_expected = "numeric", index_label = "character", value = "character",
                                 read_utc = "character"))
}
