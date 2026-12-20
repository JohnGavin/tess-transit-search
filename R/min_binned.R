# The evidence for `min_binned_points` (plans/0047-min-binned-points.md, GitHub #77): what the setting does to the stars a run searched.
#
# search_one() (R/search.R) skips a star whose prepared, binned light curve has fewer points than the setting, with the status
# "too_few_points". This file measures, from the per-star summary of a run, how many stars reached that check, how many it excluded, and
# the fewest points among the stars that were searched. When no star was excluded, any value from 1 up to the fewest searched count gives
# the same search, so the setting could be anywhere in that range without changing a result. It changes no setting and no function a target
# runs; scripts/record_min_binned.R writes the table, and the Models page reads it.
#
# Every function returns one row of MIN_BINNED_COLUMNS per run. The range of unchanged values has three outcomes, never two: "ok" (the range
# is known), "lower_end_indeterminate" (a star was excluded and its count is NA, so only the upper end is known) and "INDETERMINATE"
# (the run cannot show it). A run that was not looked at is "not_checked". No function reads the global CONFIG: the values come in as
# arguments.

MIN_BINNED_COLUMNS <- c("run", "stage", "source_file", "input_sha256", "min_points", "bin_seconds", "cadence_s", "time_days", "n_stars", "n_reached",
                        "n_ok", "n_stopped_before", "n_search_error", "n_excluded", "fewest", "p01", "median", "range_lo", "range_hi", "range_status",
                        "measured_cadences", "measured_binned", "cause", "note")
MIN_BINNED_REACHED <- c("ok", "too_few_points") # the statuses of a star that reached the check
MIN_BINNED_STOPPED <- c("no_data", "no_good_rows") # the statuses of a star that stopped before it

# A row with every column, filled from `...`.
min_binned_row <- function(...) {
  v <- list(...)
  base <- stats::setNames(rep(list(NA), length(MIN_BINNED_COLUMNS)), MIN_BINNED_COLUMNS)
  base[names(v)] <- v
  as.data.frame(base, stringsAsFactors = FALSE)
}

# The time the minimum covers: `min_points` binned points. bin_lightcurve() keeps one row per non-empty bin, so when the cadence is
# longer than the bin each binned point is one cadence: points x the longer of the two (F1). NA when the cadence is not known.
min_binned_time_days <- function(min_points, bin_seconds, cadence_s) {
  if (is.na(cadence_s)) NA_real_ else min_points * max(bin_seconds, cadence_s) / 86400
}

# One run: `summary` has the columns search_status and n_binned, one row per star. Returns one row of MIN_BINNED_COLUMNS.
min_binned_evidence <- function(summary, run, stage, min_points, bin_seconds, cadence_s, source_file = NA_character_, input_sha256 = NA_character_,
                                note = NA_character_) {
  if (!is.data.frame(summary)) {
    cli::cli_abort("{.arg summary} must be a data frame with the columns {.field search_status} and {.field n_binned}.")
  }
  for (col in c("search_status", "n_binned")) {
    if (!col %in% names(summary)) cli::cli_abort("{.arg summary} needs the column {.field {col}}; it has {.val {names(summary)}}.")
  }
  if (!is.numeric(min_points) || length(min_points) != 1L || !is.finite(min_points) || min_points < 1) {
    cli::cli_abort("{.arg min_points} must be one number of at least 1, not {.val {min_points}}.")
  }
  st <- as.character(summary$search_status)
  n <- summary$n_binned
  if (!is.numeric(n) && !all(is.na(n))) cli::cli_abort("{.field n_binned} must be numeric, not {.cls {class(n)}}.") # a column that is all NA may be logical
  n <- as.numeric(n)
  ok <- st == "ok" & !is.na(st)
  excluded <- sum(st == "too_few_points", na.rm = TRUE)
  stopped <- sum(st %in% MIN_BINNED_STOPPED)
  # could not decide: a search_error, a status this code does not know, a missing status, or a searched star with no count
  undecided <- sum(!(st %in% c(MIN_BINNED_REACHED, MIN_BINNED_STOPPED)) | is.na(st)) + sum(ok & !is.finite(n))
  counted <- n[ok & is.finite(n)]
  reached <- sum(ok) + excluded
  fewest <- if (length(counted) > 0L) min(counted) else NA_real_
  below <- length(counted) > 0L && fewest < min_points # a searched star with fewer points than the minimum: the run used another value
  status <- if (reached == 0L || length(counted) == 0L || undecided > 0L || below) {
    "INDETERMINATE"
  } else if (excluded > 0L) {
    "lower_end_indeterminate"
  } else {
    "ok"
  }
  why <- if (below) "a searched star has fewer points than the configured minimum, so the run used another value" else NA_character_
  note <- if (is.na(note)) why else if (is.na(why)) note else paste(note, why, sep = "; ")
  min_binned_row(run = run, stage = stage, source_file = source_file, input_sha256 = input_sha256, min_points = as.integer(min_points), bin_seconds = bin_seconds,
                 cadence_s = cadence_s, time_days = min_binned_time_days(min_points, bin_seconds, cadence_s), n_stars = nrow(summary), n_reached = as.integer(reached),
                 n_ok = as.integer(sum(ok)), n_stopped_before = as.integer(stopped), n_search_error = as.integer(undecided), n_excluded = as.integer(excluded),
                 fewest = if (is.na(fewest)) NA_real_ else fewest, p01 = if (length(counted) > 0L) unname(stats::quantile(counted, 0.01)) else NA_real_,
                 median = if (length(counted) > 0L) stats::median(counted) else NA_real_,
                 range_lo = if (identical(status, "ok")) 1 else NA_real_, range_hi = if (status %in% c("ok", "lower_end_indeterminate")) fewest else NA_real_,
                 range_status = status, note = note)
}

# A run that was not looked at, with the reason.
min_binned_not_checked_row <- function(run, stage, why, min_points = NA_integer_, bin_seconds = NA_real_) {
  min_binned_row(run = run, stage = stage, min_points = min_points, bin_seconds = bin_seconds, range_status = "not_checked", note = why)
}

# ---- the inputs -------------------------------------------------------------------------------------------------------------------------
# The per-star summary of a run held in a parquet file: search_status and n_binned.
min_binned_read_summary <- function(path) {
  if (!file.exists(path)) cli::cli_abort("INDETERMINATE: {.file {path}} is missing.")
  d <- as.data.frame(nanoparquet::read_parquet(path))
  for (col in c("search_status", "n_binned")) {
    if (!col %in% names(d)) cli::cli_abort("{.file {path}} has no column {.field {col}}.")
  }
  d[, c("search_status", "n_binned"), drop = FALSE]
}

# The fresh sectors' fetch table (plans/confirm_fresh_fetch.csv, R/confirm_fresh.R) as a per-star summary: a fetch that failed stopped before
# the check, a fetch with no cadence left stopped before it, a light curve with fewer points than `min_points` was excluded, and any other
# reached the check (the same gate as confirm_fresh_prep_one(), whose eligibility also needs a magnitude, which is a separate gate).
min_binned_fresh_summary <- function(fetch, min_points) {
  for (col in c("status", "n_binned")) {
    if (!col %in% names(fetch)) cli::cli_abort("{.arg fetch} needs the column {.field {col}}; it has {.val {names(fetch)}}.")
  }
  n <- as.integer(fetch$n_binned)
  st <- ifelse(fetch$status != "ok", "no_data", ifelse(is.na(n), "no_good_rows", ifelse(n < min_points, "too_few_points", "ok")))
  data.frame(search_status = st, n_binned = ifelse(st == "too_few_points", NA_integer_, n), stringsAsFactors = FALSE)
}

# The cadence of a fresh sector: the median exposure time of the stars that have one (NA when none does).
min_binned_fresh_cadence <- function(fetch) {
  x <- fetch$exptime_s[is.finite(fetch$exptime_s)]
  if (length(x) == 0L) NA_real_ else round(stats::median(x))
}

# The path as the table shows it: from the folder `data` or `plans` on, so no machine's folder is recorded.
min_binned_display_path <- function(p) sub("^.*/(data|plans)/", "\\1/", p)

# ---- M2: the control star's sector 6 ------------------------------------------------------------------------------------------------------
# The binned light curve a star's cadences give under `cfg` (the search settings), as prepare_binned() makes it.
min_binned_prepare <- function(cadences, cfg) {
  prepare_binned(cadences, cfg$bin_minutes, cfg$seg_gap_days, cfg$seg_min_points, cfg$seg_edge_trim_days)
}

# One variant of the control star's sector, measured by code. `stored` is the one-row summary the search stored for it (search_status, n_binned).
# The cadences are prepared with `cfg` (scaled to the sector's cadence when `scaled`, as scale_search_cfg() does), and the count after the segment
# rule, the count of binned points and the status the minimum gives are compared with the stored row: if the recompute does not reproduce it the
# row is INDETERMINATE. `cause` says what excluded the star: "segment_rule" (the segment rule left no cadence, so the minimum was not what
# decided), "minimum" (points were left, fewer than the minimum), "none" (searched) or "INDETERMINATE".
min_binned_control_row <- function(cadences, cfg, stored, scaled, exptime_s, ref_exptime_s, run, stage, source_file, input_sha256) {
  min_points <- if (is.null(cfg)) NA_integer_ else cfg$min_binned_points
  bin_seconds <- if (is.null(cfg)) NA_real_ else cfg$bin_minutes * 60
  fail <- function(why) {
    min_binned_row(run = run, stage = stage, source_file = source_file, input_sha256 = input_sha256, min_points = min_points, bin_seconds = bin_seconds,
                   cadence_s = exptime_s, time_days = if (is.null(cfg)) NA_real_ else min_binned_time_days(min_points, bin_seconds, exptime_s),
                   range_status = "INDETERMINATE", cause = "INDETERMINATE", note = why)
  }
  if (is.null(cadences) || nrow(cadences) == 0L || is.null(stored) || nrow(stored) != 1L || is.null(cfg)) {
    return(fail("not checked: the cadences of the star or its stored search row are absent, so the points left after the segment rule were not measured"))
  }
  cfg_v <- if (scaled) scale_search_cfg(cfg, exptime_s, ref_exptime_s) else cfg
  seg <- normalise_lc(cadences$time, cadences$flux, cadences$flux_err, cfg_v$seg_gap_days, cfg_v$seg_min_points)
  b <- min_binned_prepare(cadences, cfg_v)
  n_cad <- length(seg$time)
  n_bin <- nrow(b)
  status <- if (n_bin < cfg_v$min_binned_points) "too_few_points" else "ok"
  stored_n <- as.integer(stored$n_binned)
  agree <- identical(as.character(stored$search_status), status) && (is.na(stored_n) || identical(stored_n, as.integer(n_bin)))
  if (!agree) {
    return(fail(paste0("the recompute does not reproduce the stored row: it gives ", status, " with ", n_bin, " binned points, the store has ",
                       stored$search_status, " with ", if (is.na(stored_n)) "no count" else stored_n)))
  }
  row <- min_binned_evidence(stored[, c("search_status", "n_binned")], run, stage, cfg_v$min_binned_points, bin_seconds, exptime_s, source_file, input_sha256)
  row$measured_cadences <- as.integer(n_cad)
  row$measured_binned <- as.integer(n_bin)
  row$cause <- if (identical(status, "ok")) "none" else if (n_cad == 0L) "segment_rule" else "minimum"
  row$note <- paste0("measured by code from the cadences of the targets store (not committed): ", if (scaled) "the segment minimum scaled to the cadence" else "the settings unchanged")
  row
}

# ---- the table ----------------------------------------------------------------------------------------------------------------------------
# The rows of plans/min_binned_evidence.csv. `paths`: stars, ccd, fresh (files). `control`: NULL, or list(cadences, cfg, exptime_s, ref_exptime_s,
# label, unscaled = list(stored, path), scaled = list(stored, path)). `s110`: the reason Sector 110 was not checked, or NULL.
min_binned_table <- function(paths, min_points, bin_seconds, ref_cadence_s, control, s110_why, sectors = c(6L, 32L)) {
  rows <- list()
  from_parquet <- function(path, run, stage, note) {
    min_binned_evidence(min_binned_read_summary(path), run, stage, min_points, bin_seconds, ref_cadence_s, min_binned_display_path(path), unname(file_sha256(path)), note)
  }
  rows$stars <- from_parquet(paths$stars, "Stage 1c, the main run", "1c", "cadence taken from the reference cadence the settings were written for")
  rows$ccd <- from_parquet(paths$ccd, "CCD search", "ccd_search", "cadence taken from the reference cadence the settings were written for")
  fetch <- utils::read.csv(paths$fresh, stringsAsFactors = FALSE)
  for (s in sectors) {
    f <- fetch[fetch$sector == s, , drop = FALSE]
    if (nrow(f) == 0L) {
      rows[[paste0("fresh", s)]] <- min_binned_not_checked_row(sprintf("Fresh sector %d", s), "confirm_fresh", "no row of this sector in the fetch table", min_points, bin_seconds)
      next
    }
    rows[[paste0("fresh", s)]] <- min_binned_evidence(min_binned_fresh_summary(f, min_points), sprintf("Fresh sector %d", s), "confirm_fresh", min_points, bin_seconds,
                                                      min_binned_fresh_cadence(f), min_binned_display_path(paths$fresh), unname(file_sha256(paths$fresh)),
                                                      "the segment minimum is scaled to the cadence here; the minimum of binned points is not")
  }
  if (is.null(control)) {
    for (v in c("settings unchanged", "segment minimum scaled")) {
      rows[[v]] <- min_binned_control_row(NULL, NULL, NULL, FALSE, NA_real_, NA_real_, paste("Control star,", v), "other_years", NA_character_, NA_character_)
    }
  } else {
    for (v in list(list(name = "settings unchanged", scaled = FALSE, x = control$unscaled), list(name = "segment minimum scaled", scaled = TRUE, x = control$scaled))) {
      rows[[v$name]] <- min_binned_control_row(control$cadences, control$cfg, v$x$stored, v$scaled, control$exptime_s, control$ref_exptime_s,
                                               sprintf("Control star, %s, %s", control$label, v$name), "other_years", min_binned_display_path(v$x$path), unname(file_sha256(v$x$path)))
    }
  }
  rows$s110 <- min_binned_not_checked_row("Sector 110", "b110", if (is.null(s110_why)) "not checked" else s110_why, min_points, bin_seconds)
  out <- do.call(rbind, unname(rows))
  rownames(out) <- NULL
  out[, MIN_BINNED_COLUMNS]
}

# ---- what the Models page reads ------------------------------------------------------------------------------------------------------------
# The table's rows by kind: the runs of the per-star summaries (M1), the control star's two variants (M2) and the runs not checked.
min_binned_kinds <- function(d) {
  checked <- !is.na(d$range_status) & d$range_status != "not_checked"
  ctl <- !is.na(d$cause)
  list(m1 = d[checked & !ctl, , drop = FALSE], m2 = d[ctl, , drop = FALSE], none = d[!checked, , drop = FALSE])
}

# The values the page reads from the committed table and the configured value (F1, F3, F6): the check of the claim "any value from 1 up to the
# fewest searched count gives the same search", the fewest count across the runs, the time the minimum stands for, and why the control star's
# sector was excluded. Three outcomes: check "PASS" (the configured value is inside the range), "FAIL" (it is above the fewest searched count,
# so it would exclude a searched star) and "INDETERMINATE" (a run cannot show the range, or the table is unusable). `choices` names the sentence
# of each alternative of the page. No number is typed here: every one is read from `d`, `min_points` or `bin_seconds`.
min_binned_page <- function(d, min_points, bin_seconds) {
  none <- list(check = "INDETERMINATE", same = "indeterminate", control = "indeterminate", fewest_all = NA_real_, n_runs = NA_integer_, days_bin = NA_real_,
               days_long = NA_real_, cadence_long = NA_real_, ctl_label = NA_character_, ctl_cadences = NA_real_, ctl_binned = NA_real_, ctl_scaled = NA_real_)
  if (!is.data.frame(d) || !all(MIN_BINNED_COLUMNS %in% names(d)) || nrow(d) == 0L) {
    return(none)
  }
  k <- min_binned_kinds(d)
  out <- none
  out$days_bin <- min_binned_time_days(min_points, bin_seconds, 0)
  cad <- suppressWarnings(max(d$cadence_s, na.rm = TRUE))
  if (is.finite(cad)) {
    out$cadence_long <- cad
    out$days_long <- min_binned_time_days(min_points, bin_seconds, cad)
  }
  if (nrow(k$m1) > 0L) {
    out$n_runs <- nrow(k$m1)
    if (all(k$m1$range_status == "ok") && all(is.finite(k$m1$range_hi))) {
      out$fewest_all <- min(k$m1$range_hi)
      out$check <- if (min_points <= out$fewest_all) "PASS" else "FAIL"
      out$same <- if (identical(out$check, "PASS")) "same" else "exclude"
    }
  }
  # M2: the unscaled variant is the row whose search stopped at the minimum
  ex <- k$m2[k$m2$n_excluded %in% 1L, , drop = FALSE]
  sc <- k$m2[k$m2$cause %in% "none", , drop = FALSE]
  if (nrow(ex) == 1L && ex$cause %in% c("segment_rule", "minimum")) {
    out$control <- if (identical(ex$cause, "segment_rule")) "segment" else "minimum" # the id of an alternative has no underscore
    out$ctl_cadences <- ex$measured_cadences
    out$ctl_binned <- ex$measured_binned
    out$ctl_label <- sub("^Control star, sector ", "", sub(", [a-z ]+$", "", ex$run)) # "6 (2018)": the page writes the word sector itself, as a glossary link
    if (nrow(sc) == 1L) out$ctl_scaled <- sc$measured_binned
  }
  out
}

# One line per run of the table for the page, with the stage read from the row (F8).
min_binned_run_items <- function(d, fmt = function(x) formatC(x, format = "f", digits = 0L, big.mark = ",")) {
  vapply(seq_len(nrow(d)), function(i) {
    r <- d[i, , drop = FALSE]
    head <- paste0(r$run, " (stage ", r$stage, "): ")
    if (identical(r$range_status, "not_checked")) {
      return(paste0(head, "not checked: ", r$note, "."))
    }
    if (!is.na(r$cause)) {
      what <- if (identical(r$cause, "INDETERMINATE")) "could not be decided" else paste0("the segment rule left ", fmt(r$measured_cadences), " cadences and the preparation ", fmt(r$measured_binned), " binned points; the star was ", if (r$n_excluded > 0L) "excluded" else "searched")
      return(paste0(head, what, "."))
    }
    range <- switch(r$range_status,
      ok = paste0("any value from ", fmt(r$range_lo), " to ", fmt(r$range_hi), " gives the same search"),
      lower_end_indeterminate = paste0("the lower end of the unchanged range could not be decided, because an excluded star has no count; its upper end is ", fmt(r$range_hi)),
      "the range could not be decided")
    paste0(head, fmt(r$n_reached), " of ", fmt(r$n_stars), " stars reached the check, ", fmt(r$n_stopped_before), " stopped before it and ", fmt(r$n_excluded),
           " were excluded by it; the fewest searched has ", if (is.na(r$fewest)) "no count" else fmt(r$fewest), " points, so ", range, ".")
  }, character(1))
}
