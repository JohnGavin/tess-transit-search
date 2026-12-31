# Plan 0053 (GitHub #85), step 1: what a unit of the whole-sector run keeps and checks. Each unit (a shard of a detector) stores a status
# file (one row per assigned star) and a search file (one row per usable star); stages 2 and 3 store the two averaged light-curve layers
# and not the full cadences or the per-star file; a check compares the stars assigned, the stars with a usable light curve and the stars
# searched. This file also holds the helpers of a runner job that runs several units, and the fill of stage 1's results.
# Nothing here reads CONFIG: every setting is an argument, and every network call is an argument, so tests use fakes. The functions of
# the shard stream (process_shard, search_shard, write_parquet_ordered, shard_verify_listing, hf_tree_listing) are reused, not copied.

SECTOR_FILL_STAGE <- "one_detector_results"
SECTOR_RESULT_LAYERS <- c("status", "search")
# The layers a stage may store that are not a layer of the production shard (SHARD_LAYERS): name -> extension. `by_star_10min` is the per-star
# file of the 10-minute averages (plan 0054, last fold; owner's decision of 2026-12-30): each star's rows as its own small parquet file, laid end
# to end, built from the unit's 10-minute file. It is not stage 1's `by_star`, which is made of the 2-minute rows.
SECTOR_EXTRA_LAYERS <- c(by_star_10min = "bin")
SECTOR_PERSTAR_LAYER <- "by_star_10min"
SECTOR_PERSTAR_SOURCE_LAYER <- "cadences_10min" # the layer the per-star file is built from
SECTOR_STATUS_COLUMNS <- c("tic_id", "shard", "status", "message", "rows_kept", "magnitude", "camera", "ccd", "source")
SECTOR_RESULT_INFO_COUNTS <- c("n_assigned", "n_usable", "n_searched")
SECTOR_RESULT_FAIL_COUNTS <- c("status_missing", "status_duplicate", "status_unexpected", "search_missing", "search_duplicate",
                               "search_unexpected", "search_empty_status", "rows_mismatch", "usable_unassigned", "compute_mismatch")
SECTOR_RESULT_COUNTS <- c(SECTOR_RESULT_INFO_COUNTS, SECTOR_RESULT_FAIL_COUNTS)

# ---- what is stored ------------------------------------------------------------------------------------------------------------------

# The layers of a unit that are uploaded: stage 1 all four of SHARD_LAYERS (never SECTOR_EXTRA_LAYERS), stages 2 and 3 `stored`, the fill none (it uploads only the
# status and search files, which every unit adds). Stops on a stage it does not know and on a stored layer that is not a layer.
sector_upload_layers <- function(stage, stages, fill_stage, stored) {
  if (!is.character(stage) || length(stage) != 1L || !stage %in% c(stages, fill_stage)) {
    cli::cli_abort("The stage {.val {stage}} is not one of the stages {.val {c(stages, fill_stage)}}.")
  }
  known <- c(names(SHARD_LAYERS), names(SECTOR_EXTRA_LAYERS))
  if (!all(stored %in% known)) {
    cli::cli_abort("The stored layer{?s} {.val {setdiff(stored, known)}} {?is/are} not a layer of a shard.")
  }
  if (identical(stage, fill_stage)) {
    return(character())
  }
  if (identical(stage, stages[1L])) names(SHARD_LAYERS) else stored
}

# The layer the read back compares: the full file where it is stored, else the 10-minute file, and the status file for a unit with no
# usable star (it has no light-curve file) or one that stores no light-curve layer.
sector_readback_layer <- function(n_usable, layers) {
  if (is.na(n_usable) || n_usable == 0L) {
    return("status")
  }
  if ("cadences" %in% layers) {
    return("cadences")
  }
  if ("cadences_10min" %in% layers) {
    return("cadences_10min")
  }
  "status"
}

# ---- the status and search files ----------------------------------------------------------------------------------------------------

# The status table of a shard from its manifest: one row per assigned star. The message goes through ccd_search_safe_message().
sector_status_table <- function(manifest, shard, source = "fetched") {
  msg <- vapply(as.character(manifest$message), function(m) if (is.na(m)) NA_character_ else ccd_search_safe_message(m), character(1),
                USE.NAMES = FALSE)
  data.frame(tic_id = manifest$tic_id, shard = as.integer(shard), status = as.character(manifest$status), message = msg,
             rows_kept = as.numeric(manifest$rows_kept), magnitude = as.numeric(manifest$tessmag), camera = as.integer(manifest$camera),
             ccd = as.integer(manifest$ccd), source = rep(source, nrow(manifest)), stringsAsFactors = FALSE)
}

# Keep the layers of `keep_layers` of a finished shard and add its status file (always) and its search file (when it has a row). The
# files table of the marker is rewritten so the upload carries exactly these files; the layers that are not kept are deleted from the
# stage folder. A shard with no usable star keeps only its status file. Returns the new files table.
sector_results_stage <- function(dirs, id, status, search, keep_layers, row_group) {
  m <- shard_marker_paths(dirs, id)
  # the fill has no shard of its own: it starts from an empty files table and a minimal tables marker
  files <- if (file.exists(m$files)) utils::read.csv(m$files, stringsAsFactors = FALSE) else shard_files_table()
  if (!file.exists(m$tables)) saveRDS(list(summary = NULL), m$tables)
  drop <- files[!files$layer %in% keep_layers, , drop = FALSE]
  unlink(file.path(dirs$stage, drop$file))
  files <- files[files$layer %in% keep_layers, , drop = FALSE]
  add <- function(layer, df) {
    rel <- sector_layer_file(layer, id)
    to <- file.path(dirs$stage, rel)
    dir.create(dirname(to), showWarnings = FALSE, recursive = TRUE)
    bytes <- write_parquet_ordered(df, to, "tic_id", row_group, types = SHARD_TYPES)
    shard_files_table(layer = layer, file = rel, bytes = bytes, rows = nrow(df), sha256 = file_sha256(to))
  }
  files <- rbind(files, add("status", status))
  if (!is.null(search) && nrow(search) > 0L) {
    files <- rbind(files, add("search", as.data.frame(search)))
  }
  rownames(files) <- NULL
  tmp <- paste0(m$files, ".tmp")
  utils::write.csv(files, tmp, row.names = FALSE)
  file.rename(tmp, m$files)
  files
}

# ---- the check ----------------------------------------------------------------------------------------------------------------------

# The outcome of a set of counts: FAIL if any count of a rule is above 0 (each named), else INDETERMINATE if any is unknown (NA), else
# PASS. An unknown is never read as 0.
sector_results_outcome <- function(counts) {
  if (!all(SECTOR_RESULT_COUNTS %in% names(counts))) {
    cli::cli_abort("The counts lack {.field {setdiff(SECTOR_RESULT_COUNTS, names(counts))}}: every count of the check is needed.")
  }
  v <- vapply(SECTOR_RESULT_FAIL_COUNTS, function(k) as.numeric(counts[[k]]), numeric(1))
  bad <- names(v)[!is.na(v) & v > 0]
  unknown <- names(v)[is.na(v)]
  if (length(bad) > 0L) {
    return(list(outcome = "FAIL", reason_class = paste(bad, collapse = ",")))
  }
  if (length(unknown) > 0L) {
    return(list(outcome = "INDETERMINATE", reason_class = paste(unknown, collapse = ",")))
  }
  list(outcome = "PASS", reason_class = "ok")
}

# Compare what a unit was assigned with what it stored. `assigned` is the star ids of the unit; `status`, `search` are the two tables;
# `lc` is a data frame (tic_id, n) with the rows each star holds in the light-curve file (stars with rows only); `expect` is
# list(n_stars, n_usable, n_searched) (see sector_compute_expect(): `n_searched` is the number of usable stars, one search row each, also
# a star whose status is too_few_points), and for the fill also n_search_ok and n_search_error of the committed job table: the ok and the
# error rows of the search file are each compared with their own count, since their sum can agree while a search that was ok now fails.
# An input that is NULL could not be read: the counts that need it are NA (unknown), never 0. A search row whose status is
# "search_error" counts as recorded: how many are allowed is the 2 percent rule.
sector_results_compare <- function(assigned, status, search, lc, expect) {
  na <- NA_integer_
  assigned <- unique(assigned)
  usable <- if (is.null(lc)) NULL else lc$tic_id[!is.na(lc$n) & lc$n > 0]
  cnt <- function(x) as.integer(x)
  c_ <- list(n_assigned = cnt(length(assigned)), n_usable = if (is.null(lc)) na else cnt(length(usable)),
             n_searched = if (is.null(search)) na else cnt(nrow(search)))
  c_$status_missing <- if (is.null(status)) na else cnt(sum(!assigned %in% status$tic_id))
  c_$status_duplicate <- if (is.null(status)) na else cnt(sum(duplicated(status$tic_id)))
  c_$status_unexpected <- if (is.null(status)) na else cnt(sum(!status$tic_id %in% assigned))
  c_$search_missing <- if (is.null(search) || is.null(lc)) na else cnt(sum(!usable %in% search$tic_id))
  c_$search_duplicate <- if (is.null(search)) na else cnt(sum(duplicated(search$tic_id)))
  c_$search_unexpected <- if (is.null(search) || is.null(lc)) na else cnt(sum(!search$tic_id %in% usable))
  c_$search_empty_status <- if (is.null(search)) na else cnt(sum(is.na(search$search_status) | !nzchar(trimws(search$search_status))))
  c_$rows_mismatch <- if (is.null(status) || is.null(lc)) {
    na
  } else {
    ids <- union(status$tic_id, lc$tic_id)
    s_rows <- status$rows_kept[match(ids, status$tic_id)]
    s_rows[is.na(s_rows)] <- 0
    l_rows <- lc$n[match(ids, lc$tic_id)]
    l_rows[is.na(l_rows)] <- 0
    cnt(sum(abs(s_rows - l_rows) > 1e-6))
  }
  c_$usable_unassigned <- if (is.null(lc)) na else cnt(sum(!usable %in% assigned))
  c_$compute_mismatch <- if (is.null(expect)) {
    na
  } else {
    flags <- c(c_$n_assigned != expect$n_stars, c_$n_usable != expect$n_usable, c_$n_searched != expect$n_searched)
    for (k in c("n_search_ok", "n_search_error")) {
      if (is.null(expect[[k]])) next
      have <- if (is.null(search)) na else cnt(sum(search$search_status == if (identical(k, "n_search_ok")) "ok" else "search_error", na.rm = TRUE))
      flags <- c(flags, have != expect[[k]])
    }
    if (any(flags, na.rm = TRUE)) cnt(sum(flags, na.rm = TRUE)) else if (anyNA(flags)) na else 0L
  }
  counts <- c_[SECTOR_RESULT_COUNTS]
  o <- sector_results_outcome(counts)
  list(counts = counts, outcome = o$outcome, reason_class = o$reason_class)
}

# What a unit's check compares its stored files with, from its compute line `out`: the stars assigned, the stars with a usable light curve
# and the search rows expected, one for each usable star. The count of ok and error searches is not the number of rows: a star whose
# search gave too_few_points is a row that is neither.
sector_compute_expect <- function(out) {
  list(n_stars = as.integer(out$n_stars), n_usable = as.integer(out$n_usable), n_searched = as.integer(out$n_usable))
}

# The check on the hosted files of one unit, read through `read_fn(layer, columns)` (which returns a data frame or stops). A file that
# cannot be read leaves its counts NA and its reason in `detail`. `lc_layer` is the light-curve file compared: the averaged files hold
# n_points per bin (summed per star), the full file one row per cadence; "status" means the unit has no light curve.
sector_unit_results <- function(assigned, read_fn, lc_layer, n_usable, expect) {
  errors <- character()
  read <- function(layer, columns = NULL) {
    tryCatch(as.data.frame(read_fn(layer, columns)), error = function(e) {
      errors <<- c(errors, paste0(layer, ": ", ccd_search_safe_message(gsub("\n", " ", conditionMessage(e)))))
      NULL
    })
  }
  status <- read("status")
  has_light <- !is.na(n_usable) && n_usable > 0L && !identical(lc_layer, "status")
  if (has_light) {
    search <- read("search", c("tic_id", "search_status"))
    raw <- read(lc_layer, if (identical(lc_layer, "cadences")) "tic_id" else c("tic_id", "n_points"))
    lc <- if (is.null(raw)) {
      NULL
    } else if (identical(lc_layer, "cadences")) {
      t <- table(raw$tic_id)
      data.frame(tic_id = as.numeric(names(t)), n = as.numeric(t))
    } else {
      s <- tapply(raw$n_points, raw$tic_id, sum)
      data.frame(tic_id = as.numeric(names(s)), n = as.numeric(s))
    }
  } else {
    search <- data.frame(tic_id = numeric(), search_status = character())
    lc <- data.frame(tic_id = numeric(), n = numeric())
  }
  r <- sector_results_compare(assigned, status, search, lc, expect)
  r$detail <- if (length(errors) > 0L) paste(errors, collapse = "; ") else NA_character_
  r
}

# The log line of a unit's check: the tag, phase "results", the unit number and every count (NA is null).
sector_results_line <- function(unit, res) {
  counts <- stats::setNames(res$counts[SECTOR_RESULT_COUNTS], paste0("results_", SECTOR_RESULT_COUNTS))
  sector_report_line(c(list(phase = "results", job = as.integer(unit)), counts))
}

# ---- several units in one runner job ------------------------------------------------------------------------------------------------

# The folders of one unit: its own set under root/unit-<n>, so two units of the same shard number on two detectors never share a file.
sector_unit_dirs <- function(root, unit) shard_dirs(file.path(root, paste0("unit-", as.integer(unit))))

# A PILOT_TIMING line that names its unit.
sector_unit_line <- function(unit, fields) pilot_json_line(c(list(unit = as.integer(unit)), fields))

# The setup line of a runner job: the units it was given and the seconds of its setup (list, download, classify). `units` is always a
# JSON array, also for one unit.
sector_setup_line <- function(batch, units, setup_seconds) {
  sector_report_line(list(phase = "setup", batch = as.integer(batch), units = I(as.integer(units)), setup_seconds = as.numeric(setup_seconds)))
}

# The units run one after another, each by `run_fn(unit)` (the exit status 0 means done). A unit whose run raises an error or gives a
# status other than 0 is "failed"; the others still run. No new unit starts once `stop_seconds` have passed since `started`: the
# rest are "not_run". Returns a data frame (unit, state, detail).
sector_run_units <- function(units, run_fn, started, stop_seconds, now = function() as.numeric(proc.time()[["elapsed"]])) {
  state <- rep("not_run", length(units))
  detail <- rep(NA_character_, length(units))
  for (i in seq_along(units)) {
    if (now() - started >= stop_seconds) next
    r <- tryCatch(run_fn(units[i]), error = function(e) e)
    if (inherits(r, "error")) {
      state[i] <- "failed"
      detail[i] <- ccd_search_safe_message(gsub("\n", " ", conditionMessage(r)))
    } else {
      state[i] <- if (identical(as.integer(r), 0L)) "done" else "failed"
      if (state[i] == "failed") detail[i] <- paste("exit status", r)
    }
  }
  data.frame(unit = as.integer(units), state = state, detail = detail, stringsAsFactors = FALSE)
}

# The exit status of a job: 1 if any unit failed or was not run, or there was no unit; else 0.
sector_units_exit <- function(res) if (nrow(res) == 0L || any(res$state != "done")) 1L else 0L

# ---- the target list of a job -------------------------------------------------------------------------------------------------------

# The target list with the detector label of each star, only for the detectors in `labels`: a data frame (tic_id, ra, dec, label).
sector_setup_targets <- function(target_list, classes, labels) {
  lab <- if (is.data.frame(classes)) classes$label else as.character(classes)
  keep <- lab %in% labels
  data.frame(tic_id = target_list$tic_id[keep], ra = target_list$ra[keep], dec = target_list$dec[keep], label = lab[keep],
             stringsAsFactors = FALSE)
}

sector_write_targets <- function(targets, path) {
  utils::write.csv(targets, path, row.names = FALSE)
  invisible(path)
}

sector_read_targets <- function(path) utils::read.csv(path, stringsAsFactors = FALSE)

# One unit's job and positions from the setup file: its detector's stars, cut into shards of `shard_size` as pilot_select_job() cuts.
sector_select_unit <- function(targets, label, shard_size, shard) {
  if (!label %in% targets$label) {
    cli::cli_abort("The setup file has no star of the detector {.val {label}}.")
  }
  pilot_select_job(targets[, c("tic_id", "ra", "dec"), drop = FALSE], data.frame(label = targets$label), list(label = label), shard_size, shard)
}

# ---- the fill of stage 1 -------------------------------------------------------------------------------------------------------------

# The hosted source of each unit of the fill, from the committed job table: for each unit the accepted copy (the newest that passed its
# read back), with the label it was uploaded under and its recorded sizes and the counts of its search, ok and error apart. `n_searched`
# is the number of usable stars, as sector_compute_expect() has it: ok plus error is one short for each star with too few points. `jobs`
# is the job list. Units with no accepted copy are left out.
sector_fill_sources <- function(committed, jobs) {
  empty <- data.frame(job = integer(), label = character(), camera = integer(), ccd = integer(), shard = integer(), n_stars = numeric(),
                      n_usable = numeric(), n_rows = numeric(), n_searched = numeric(), n_search_ok = numeric(), n_search_error = numeric(),
                      stringsAsFactors = FALSE)
  if (nrow(committed) == 0L) {
    return(empty)
  }
  copies <- data.frame(job = committed$job, label = committed$label, camera = jobs$camera[match(committed$job, jobs$job)],
                       ccd = jobs$ccd[match(committed$job, jobs$job)], shard = committed$shard,
                       ok = committed$upload_status %in% c("uploaded", "already_on_hub") & committed$readback_state %in% "PASS",
                       finished_utc = as.character(committed$readback_finished_utc), bytes = committed$bytes, stringsAsFactors = FALSE)
  acc <- sector_accepted_copies(copies, "")$accepted
  if (nrow(acc) == 0L) {
    return(empty)
  }
  at <- match(paste(acc$label, acc$job), paste(committed$label, committed$job))
  data.frame(job = acc$job, label = acc$label, camera = acc$camera, ccd = acc$ccd, shard = acc$shard, n_stars = committed$n_stars[at],
             n_usable = committed$n_usable[at], n_rows = committed$rows_kept[at], n_searched = committed$n_usable[at],
             n_search_ok = committed$n_search_ok[at], n_search_error = committed$n_search_error[at], stringsAsFactors = FALSE)
}

# One unit of the fill: the stars of the unit's hosted cadences file get their status rows rebuilt from the file (source
# "rebuilt_from_hosted"; the message, magnitude, camera and CCD are empty, since the file does not hold them) and the search rows are
# read again from it; the other stars of the unit are fetched again (source "fetched"). `hosted` is list(bytes, sha256, n_rows, n_usable,
# n_search_ok, n_search_error) from the Hub's listing and the committed table; the result carries `expect`, the committed counts the
# unit's check compares with. A size, SHA-256, row or star count that differs from it stops the unit before anything
# is staged. A star fetched again whose status is not "ok" makes the unit INDETERMINATE (nothing staged, run it again). A star fetched
# again that now has rows is counted (n_refetch_usable): the check then reads FAIL, since its light curve is not stored.
sector_fill_unit <- function(shard, tic_ids, hosted, fetch_fn, cfg_search, cfg_source, work_dir, search_fn = search_one,
                             get_fn = ccd_search_get, sha_fn = file_sha256) {
  for (k in c("bytes", "sha256", "n_rows", "n_usable", "n_search_ok", "n_search_error")) {
    if (length(hosted[[k]]) != 1L || is.na(hosted[[k]])) {
      cli::cli_abort("The hosted record of shard {shard} has no {k} ({.field {k}} is not known), so the file cannot be matched to it.")
    }
  }
  job <- list(shard = as.integer(shard), n_rows = as.numeric(hosted$n_rows), n_usable = as.integer(hosted$n_usable),
              bytes = as.numeric(hosted$bytes), sha256 = hosted$sha256)
  got <- search_shard(job, cfg_search, cfg_source, work_dir, search_fn = search_fn, get_fn = get_fn, sha_fn = sha_fn, keep_counts = TRUE)
  in_file <- got$counts$tic_id
  built <- data.frame(tic_id = in_file, shard = as.integer(shard), status = "ok", message = NA_character_, rows_kept = as.numeric(got$counts$n),
                      magnitude = NA_real_, camera = NA_integer_, ccd = NA_integer_, source = "rebuilt_from_hosted", stringsAsFactors = FALSE)
  again_ids <- setdiff(tic_ids, in_file)
  fetched <- lapply(again_ids, function(t) fetch_fn(t)$manifest)
  man <- if (length(fetched) == 0L) NULL else dplyr::bind_rows(fetched)
  counts <- list(n_stars = as.integer(length(union(tic_ids, in_file))), n_usable = as.integer(job$n_usable),
                 n_search_ok = as.integer(got$summary$n_ok), n_search_error = as.integer(got$summary$n_error),
                 n_refetched = length(again_ids), n_refetch_usable = 0L, n_refetch_failed = 0L)
  counts$n_refetched <- as.integer(counts$n_refetched)
  if (!is.null(man)) {
    counts$n_refetch_failed <- as.integer(sum(man$status != "ok"))
    counts$n_refetch_usable <- as.integer(sum(man$status == "ok" & !is.na(man$rows_kept) & man$rows_kept > 0))
  }
  expect <- list(n_stars = counts$n_stars, n_usable = counts$n_usable, n_searched = counts$n_usable, n_search_ok = as.integer(hosted$n_search_ok),
                 n_search_error = as.integer(hosted$n_search_error))
  secs <- as.numeric(got$summary$search_seconds)
  if (counts$n_refetch_failed > 0L) {
    return(list(state = "indeterminate", status = NULL, search = NULL, counts = counts, expect = expect, search_seconds = secs))
  }
  status <- if (is.null(man)) built else rbind(built, sector_status_table(man, shard, source = "fetched"))
  status <- status[order(status$tic_id), , drop = FALSE]
  rownames(status) <- NULL
  list(state = "ok", status = status, search = got$stars, counts = counts, expect = expect, search_seconds = secs)
}

# The tagged line of a unit of the fill: its state and the counts of the stars fetched again (how many, how many failed, how many now
# have rows) and of the search, so the recorder reads them from the log and not from a print. It also carries the seconds of the search
# and the peak memory of the unit's process (`rss_fn()`), which the parser reads into the columns of the same names: nothing else of a
# fill unit's compute is printed, and what is not printed cannot be recovered afterwards.
sector_fill_line <- function(unit, res, rss_fn = pilot_peak_rss_bytes) {
  sector_report_line(c(list(phase = "fill", job = as.integer(unit), state = res$state), res$counts,
                       list(search_seconds = res$search_seconds %||% NA_real_, peak_rss_bytes = rss_fn())))
}

# What a unit's check compares its stored files with, kept between the phases of a job (the compute phase writes it, the read back
# reads it): list(n_stars, n_usable, n_searched).
sector_expect_path <- function(dirs, id) file.path(dirs$state, paste0(shard_name(id), "-expect.rds"))
sector_save_expect <- function(dirs, id, expect) {
  saveRDS(expect, sector_expect_path(dirs, id))
  invisible(expect)
}
sector_load_expect <- function(dirs, id) {
  p <- sector_expect_path(dirs, id)
  if (!file.exists(p)) NULL else readRDS(p)
}

# A unit is ready to upload when its results were staged: the marker of a finished shard is written before the search runs, so a unit
# that died during its search is "done" but has no status file and no expected counts.
sector_unit_ready <- function(dirs, id) {
  if (!shard_is_done(dirs, id) || !file.exists(sector_expect_path(dirs, id))) {
    return(FALSE)
  }
  "status" %in% utils::read.csv(shard_marker_paths(dirs, id)$files, stringsAsFactors = FALSE)$layer
}

# The worse of two exit codes of a phase: 1 (failed) outranks 3 (could not decide), which outranks 0.
sector_worse_exit <- function(a, b) if (a == 1L || b == 1L) 1L else max(a, b)

# The upload of each unit of a runner job. A unit that is not ready is skipped with a line and counts as failed; an error in one unit's
# upload is printed and counted, and the units after it still run. `prefix_of(row)` is the Hub folder of a unit, `upload_fn_of(prefix)`
# its upload function, `say` prints a line. Returns the exit code of the phase.
sector_upload_phase <- function(rows, dirs_of, prefix_of, upload_fn_of, list_fn, tries, wait_s, apply = TRUE,
                                say = function(x) cat(x, "\n", sep = ""), rss_fn = pilot_peak_rss_bytes) {
  worst <- 0L
  for (i in seq_len(nrow(rows))) {
    r <- rows[i, , drop = FALSE]
    code <- tryCatch({
      dirs <- dirs_of(r$job)
      if (!sector_unit_ready(dirs, r$shard)) {
        say(paste0("unit ", r$job, ": not finished, nothing to upload"))
        1L
      } else {
        prefix <- prefix_of(r)
        files <- utils::read.csv(shard_marker_paths(dirs, r$shard)$files, stringsAsFactors = FALSE)
        out <- pilot_upload(dirs, r$shard, prefix, upload_fn_of(prefix), list_fn, tries = tries, wait_s = wait_s, apply = apply, rss_fn = rss_fn,
                            readback_layer = sector_readback_layer(sector_load_expect(dirs, r$shard)$n_usable, files$layer))
        say(sector_unit_line(r$job, c(out, list(layers = paste(files$layer, collapse = ",")))))
        if (out$upload_status %in% "indeterminate") 3L else if (out$upload_status %in% c("uploaded", "already_on_hub", "dry_run")) 0L else 1L
      }
    }, error = function(e) {
      say(paste0("unit ", r$job, ": the upload stopped: ", ccd_search_safe_message(gsub("\n", " ", conditionMessage(e)))))
      1L
    })
    worst <- sector_worse_exit(worst, code)
  }
  worst
}

# The read back and the results check of each unit of a runner job, one after another; a unit that was not uploaded is skipped with a
# line and counts as failed, and an error in one unit is printed and counted without stopping the others. `base_of(row)` is the Hub
# folder of a unit, `readback_fn(base, row)` reads its hosted file back, `results_fn(row, layer, expect)` returns the check
# (sector_unit_results()). Returns the exit code of the phase.
sector_readback_phase <- function(rows, dirs_of, base_of, readback_fn, results_fn, say = function(x) cat(x, "\n", sep = ""),
                                  rss_fn = pilot_peak_rss_bytes) {
  worst <- 0L
  for (i in seq_len(nrow(rows))) {
    r <- rows[i, , drop = FALSE]
    code <- tryCatch({
      dirs <- dirs_of(r$job)
      if (!shard_is_done(dirs, r$shard) || !shard_is_uploaded(dirs, r$shard)) {
        say(paste0("unit ", r$job, ": not uploaded, nothing to read back"))
        1L
      } else {
        files <- utils::read.csv(shard_marker_paths(dirs, r$shard)$files, stringsAsFactors = FALSE)
        expect <- sector_load_expect(dirs, r$shard)
        if (is.null(expect)) {
          cli::cli_abort("Unit {r$job} has no saved expected counts: run the compute phase first.")
        }
        layer <- sector_readback_layer(expect$n_usable, files$layer)
        out <- pilot_readback_phase(dirs, r$shard, readback_base = base_of(r), readback_fn = readback_fn, rss_fn = rss_fn, readback_layer = layer)
        say(sector_unit_line(r$job, out))
        first <- if (identical(out$readback_state, "PASS")) 0L else if (identical(out$readback_state, "INDETERMINATE")) 3L else 1L
        res <- results_fn(r, layer, expect)
        if (!is.na(res$detail)) say(paste0("results note: ", res$detail))
        say(sector_results_line(r$job, res))
        sector_worse_exit(first, sector_exit_code(res$outcome))
      }
    }, error = function(e) {
      say(paste0("unit ", r$job, ": the read back stopped: ", ccd_search_safe_message(gsub("\n", " ", conditionMessage(e)))))
      1L
    })
    worst <- sector_worse_exit(worst, code)
  }
  worst
}

# A reader of the hosted files of one unit for sector_unit_results(): downloads the file of `layer` under `base` (hf://datasets/...),
# reads `columns`, and removes the download. `source_opts` is list(source_tries, source_wait_s, source_timeout_s).
# The light-curve layers are read under `light_base` (the fill reads them from the copy stage 1 hosted, not from its own folder).
sector_hub_reader <- function(base, shard, source_opts, get_fn = ccd_search_get, light_base = base) {
  function(layer, columns = NULL) {
    f <- tempfile(fileext = ".parquet")
    on.exit(unlink(f), add = TRUE)
    where <- if (layer %in% SECTOR_RESULT_LAYERS) base else light_base
    get_fn(hf_object_url(where, sector_layer_file(layer, shard)), f, source_opts$source_tries, source_opts$source_wait_s, source_opts$source_timeout_s)
    as.data.frame(nanoparquet::read_parquet(f, col_select = columns))
  }
}
