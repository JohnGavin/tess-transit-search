# The eclipsing-binary vetting stage (plans/0023-eb-vetting.md): the checks of
# R/inspect.R (plan 0014: S1 to S4 systematic, E1 to E4 eclipsing binary, P1 to
# P5 planet requirements) run on the stars above the vetted cutoff and on the
# positive control, one row per star and one outcome per check. No check and no
# threshold is new: the thresholds come in as `cfg_inspect` (config.R), the
# light curve is prepared as the search prepared it (`cfg_search`). Pure
# functions: the settings are arguments, never CONFIG.

# The 13 checks: group, the quantity that decides it, the threshold's name (the
# inspect_ prefix removed) and a plain description of the quantity.
EB_CHECKS <- tibble::tibble(
  check = c("S1_edge", "S2_gap", "S3_other_stars", "S4_flipped",
            "E1_odd_even", "E2_secondary", "E3_v_shape", "E4_too_large",
            "P1_repeats", "P2_depths_agree", "P3_not_v", "P4_duration", "P5_size"),
  group = c(rep("S", 4L), rep("E", 4L), rep("P", 5L)),
  value_col = c("near_edge_p", "near_gap_p", "shared_same_camera", "flipped_match_snr",
                "odd_even_abs", "secondary_sigma", "shape_ratio", "implied_radius_rjup",
                "n_events_data", "events_chisq_p", "shape_ratio", "duration_over_expected",
                "implied_radius_rjup"),
  threshold_key = c("binom_alpha", "binom_alpha", "same_camera_min", "flipped_snr_frac",
                    "odd_even_sigma", "secondary_sigma", "v_ratio", "rjup_max",
                    "min_events_planet", "chisq_alpha", "v_ratio", "duration_factor",
                    "rjup_max"),
  what = c("binomial p of the events near a segment edge",
           "binomial p of the events near a gap",
           "other stars on the same camera sharing the signal",
           "strongest flipped peak at this period (SNR)",
           "odd/even depth difference (sigma)",
           "secondary depth in units of its error (sigma)",
           "inner over outer half depth of the box",
           "implied companion radius (Jupiter radii)",
           "events with data",
           "chi-squared p of the event depths",
           "inner over outer half depth of the box",
           "box duration over the central-transit duration",
           "implied companion radius (Jupiter radii)"),
  # when the check is FLAG (S, E) or PASS (P), in words
  rule = c("below", "below", "at least", "at least", "at least", "at least", "at least",
           "above", "at least", "above", "below", "at most", "at most")
)

EB_E_CHECKS <- c("E1_odd_even", "E2_secondary", "E3_v_shape", "E4_too_large")

# TRUE / FALSE / NA of a check -> FLAG / PASS / INDETERMINATE. The S and E
# checks are TRUE when they fire (FLAG); the P checks are TRUE when the
# requirement holds (PASS), so FALSE is the concern. NA (cannot be computed) is
# never a PASS.
eb_check_outcome <- function(value, group) {
  if (length(group) != 1L || !group %in% c("S", "E", "P")) {
    cli::cli_abort("{.arg group} must be one of S, E, P.")
  }
  yes <- if (group == "P") "PASS" else "FLAG"
  no <- if (group == "P") "FLAG" else "PASS"
  ifelse(is.na(value), "INDETERMINATE", ifelse(value, yes, no))
}

# Outcome of E1 to E4 together: FLAG if any is FLAG, else INDETERMINATE if any
# is INDETERMINATE (or none given), else PASS.
eb_stage_outcome <- function(e_outcomes) {
  if (any(e_outcomes == "FLAG")) {
    "FLAG"
  } else if (length(e_outcomes) == 0L || any(e_outcomes == "INDETERMINATE")) {
    "INDETERMINATE"
  } else {
    "PASS"
  }
}

# ---- the secondary-eclipse scan at all phases ----------------------------------
# E2 looks at phase 0.5 only, so an eccentric binary passes it. This scan
# (plans/0023-eb-vetting.md, notes 2027-01-01, issue #121) looks at every phase
# outside the primary's window and is reported beside E2; it does not change E2,
# `EB_CHECKS` or `eb_outcome`. Windows have E2's width (`duration`); their
# centres are stepped by `secondary_scan_step` durations from `secondary_scan_exclude`
# durations after the primary centre, and the last allowed centre (the same distance
# before the next primary) is always added, so the grid reaches both ends. Per window,
# the depth is computed as in window_depth(), but the error adds the reference median's
# variance, spread * sqrt(1/n + (pi/2)/n_ref), so it differs from E2's error. The
# reference and spread come from points outside both windows, as fold_depths() does,
# so a secondary does not enter its own reference. A window with fewer than
# `secondary_min_bins` points, or too few reference points, or no scatter, is not valid.
#   time, flux    the binned light curve (as E2 uses it)
#   primary_depth the primary depth (fraction of flux), from the stage's E2 columns
#   th            inspect_thresholds(): the scan settings, secondary_sigma
#                 (the limit's multiplier), secondary_frac, secondary_min_bins
# Returns verdict (FLAG / PASS / INDETERMINATE, never NA), flag, phase (cycles
# from the primary centre), depth, err, sigma, n_bins of the reported window, the
# depth limit (largest depth + secondary_sigma x err over the valid windows), it
# over the primary depth, the number of valid windows (n_valid), the number of
# windows (n_total) and a reason. A FLAG stands whatever the coverage; without one,
# coverage (n_valid / n_total) below `secondary_scan_min_coverage` is INDETERMINATE,
# because the phases that were not tested might hold the secondary.
EB_SCAN_THRESHOLDS <- c("secondary_sigma", "secondary_frac", "secondary_min_bins",
                        "secondary_scan_sigma", "secondary_scan_step", "secondary_scan_exclude",
                        "secondary_scan_min_coverage")

eb_scan_result <- function(verdict, reason, n_valid = 0L, n_total = 0L, phase = NA_real_,
                           depth = NA_real_, err = NA_real_, sigma = NA_real_,
                           n_bins = NA_integer_, limit = NA_real_, primary = NA_real_) {
  list(verdict = verdict, flag = if (verdict == "INDETERMINATE") NA else verdict == "FLAG",
       phase = phase, depth = depth, err = err, sigma = sigma, n_bins = n_bins,
       limit_depth = limit, limit_over_primary = limit / primary,
       n_valid = as.integer(n_valid), n_total = as.integer(n_total), reason = reason)
}

eb_secondary_scan <- function(time, flux, period, t0, duration, primary_depth, th) {
  absent <- setdiff(EB_SCAN_THRESHOLDS, names(th))
  if (length(absent) > 0L) {
    cli::cli_abort(c(
      "x" = "Missing scan threshold{?s}: {absent}.",
      "i" = "They live in config.R as inspect_* (stage group `inspect`)."
    ))
  }
  if (!all(is.finite(c(period, t0, duration))) || period <= 0 || duration <= 0) {
    return(eb_scan_result("INDETERMINATE", "the period, epoch or duration is not a finite positive number"))
  }
  if (!is.finite(primary_depth) || primary_depth <= 0) {
    return(eb_scan_result("INDETERMINATE",
                          "the primary depth is not positive, so a secondary cannot be compared with it"))
  }
  half <- duration / 2
  first <- th$secondary_scan_exclude * duration
  last <- period - first
  if (last < first) {
    return(eb_scan_result("INDETERMINATE", "the period leaves no room outside the primary window"))
  }
  centres <- unique(c(seq(first, last, by = th$secondary_scan_step * duration), last))
  use <- is.finite(time) & is.finite(flux)
  time <- time[use]
  flux <- flux[use]
  in_primary <- abs(fold_phase(time, period, t0)) < half
  n <- integer(length(centres))
  n_ref <- integer(length(centres))
  depth <- rep(NA_real_, length(centres))
  err <- rep(NA_real_, length(centres))
  for (k in seq_along(centres)) {
    inw <- !in_primary & abs(fold_phase(time, period, t0 + centres[k])) < half
    excl <- in_primary | inw
    n[k] <- sum(inw)
    n_ref[k] <- sum(!excl)
    if (n[k] > 0L && n_ref[k] >= th$secondary_min_bins) {
      ref <- stats::median(flux[!excl])
      spread <- robust_sd(flux[!excl])
      if (is.finite(ref) && is.finite(spread) && spread > 0) {
        depth[k] <- ref - mean(flux[inw])
        # the window mean's variance is spread^2 / n; the reference median adds
        # (pi / 2) spread^2 / n_ref (the large-sample variance of a median of
        # normal data). The window is left out of the reference, so for a short
        # period n_ref can be smaller than n and the second term matters.
        err[k] <- spread * sqrt(1 / n[k] + (pi / 2) / n_ref[k])
      }
    }
  }
  valid <- n >= th$secondary_min_bins & is.finite(depth) & is.finite(err)
  n_valid <- sum(valid)
  n_total <- length(centres)
  if (n_valid == 0L) {
    enough <- n >= th$secondary_min_bins
    why <- if (!any(enough)) {
      sprintf("fewer than %s bins in every window outside the primary window", eb_num(th$secondary_min_bins))
    } else if (!any(enough & n_ref >= th$secondary_min_bins)) {
      sprintf("fewer than %s reference points outside both windows in every window with enough bins",
              eb_num(th$secondary_min_bins))
    } else {
      "no scatter estimate in any window with enough bins and reference points"
    }
    return(eb_scan_result("INDETERMINATE", sprintf("%s (0 of %d windows valid)", why, n_total),
                          n_total = n_total))
  }
  sigma <- depth / err
  hit <- valid & sigma >= th$secondary_scan_sigma & depth >= th$secondary_frac * primary_depth
  pool <- if (any(hit)) hit else valid
  pick <- which(pool)[which.max(depth[pool])]
  limit <- max(depth[valid] + th$secondary_sigma * err[valid])
  coverage <- n_valid / n_total
  verdict <- if (any(hit)) "FLAG" else if (coverage < th$secondary_scan_min_coverage) "INDETERMINATE" else "PASS"
  reason <- if (any(hit)) {
    sprintf("a secondary at least as deep and significant as the thresholds (%d of %d windows valid)",
            n_valid, n_total)
  } else if (verdict == "INDETERMINATE") {
    sprintf("coverage too low to call it clear: %d of %d windows valid, below the share %s",
            n_valid, n_total, eb_num(th$secondary_scan_min_coverage))
  } else {
    sprintf("no window outside the primary meets both thresholds (%d of %d windows valid)",
            n_valid, n_total)
  }
  eb_scan_result(
    verdict, reason, n_valid = n_valid, n_total = n_total,
    phase = (centres[pick] / period) %% 1, depth = depth[pick],
    err = err[pick], sigma = sigma[pick], n_bins = n[pick], limit = limit, primary = primary_depth
  )
}

# The scan as columns of the stage's wide star table (appended; the columns
# before them are unchanged).
eb_scan_columns <- function(scan) {
  tibble::tibble(
    secondary_scan_verdict = scan$verdict,
    secondary_scan_phase = scan$phase,
    secondary_scan_depth_ppm = scan$depth * 1e6,
    secondary_scan_sigma = scan$sigma,
    secondary_scan_n_bins = as.integer(scan$n_bins),
    secondary_scan_limit_ppm = scan$limit_depth * 1e6,
    secondary_scan_limit_over_primary = scan$limit_over_primary,
    secondary_scan_n_valid = scan$n_valid,
    secondary_scan_n_windows = scan$n_total,
    secondary_scan_reason = scan$reason
  )
}

# ---- which stars ------------------------------------------------------------

# The signal to check for every star whose best passing signal is above the
# vetted cutoff. `vet_signals`: tic_id, rank, period, t0, duration, snr,
# n_events_data; `vet`: vetting_star_table(); `summary`: vetting_summary_table().
# Returns the passing signals (inspect_passing_signal()) of those stars, by
# falling SNR. The cutoff must be one finite number.
eb_vet_list <- function(vet_signals, vet, summary, min_events) {
  cut <- summary$value[summary$metric == "cutoff_vetted"]
  if (length(cut) != 1L || !is.finite(cut)) {
    cli::cli_abort(c(
      "x" = "The vetting summary has no single finite {.val cutoff_vetted}.",
      "i" = "The list of stars above the vetted cutoff cannot be made without it."
    ))
  }
  above <- vet$tic_id[!is.na(vet$best_snr_vetted) & vet$best_snr_vetted > cut]
  best <- inspect_passing_signal(vet_signals, min_events)
  best <- best[best$tic_id %in% above, , drop = FALSE]
  best[order(-best$snr), , drop = FALSE]
}

# What the S3 check needs about the other stars: tic_id, camera, ccd of the
# sample; the signals (tic_id, rank, period) and the events with data
# (tic_id, rank, time) of every searched star.
eb_vet_context <- function(stars, vet_signals, events) {
  list(
    stars = stars[, c("tic_id", "camera", "ccd"), drop = FALSE],
    signals = vet_signals[, c("tic_id", "rank", "period"), drop = FALSE],
    events_all = events[!is.na(events$n_in) & events$n_in > 0,
                        c("tic_id", "rank", "time"), drop = FALSE]
  )
}

# ---- one star ---------------------------------------------------------------

EB_FLAG_COLUMNS <- EB_CHECKS$check

# A row for a star whose checks could not run: every check is NA (so every
# outcome is INDETERMINATE) and `status` says why.
eb_vet_unknown_row <- function(star, sig, ev, status) {
  chk <- stats::setNames(rep(list(NA), length(EB_FLAG_COLUMNS)), EB_FLAG_COLUMNS)
  out <- tibble::tibble(
    tic_id = star$tic_id, rank = as.integer(sig$rank),
    period_d = sig$period, epoch_t0 = sig$t0, duration_d = sig$duration, snr = sig$snr,
    camera = star$camera, ccd = star$ccd, tessmag = star$tessmag,
    radius_rsun = star$radius, teff = star$teff, depth_ppm = sig$depth * 1e6,
    n_events = nrow(ev), n_events_data = sum(!is.na(ev$n_in) & ev$n_in > 0)
  )
  out <- dplyr::bind_cols(out, tibble::as_tibble(chk))
  out$rule_verdict <- inspect_rule_verdict(out)
  out$prep_status <- status
  dplyr::bind_cols(out, eb_scan_columns(eb_scan_result("INDETERMINATE", status)))
}

# One star's checks. `sel` row picks (tic_id, rank); `stars`, `signals`,
# `events`, `flipped`, `cadences` hold the tables of the pipeline for all stars
# (the star's rows are picked here); `ctx` is eb_vet_context(); `th` the
# thresholds (inspect_thresholds()); `cfg_search` the search settings.
eb_vet_one <- function(tic, rk, stars, signals, events, flipped, cadences, ctx, th,
                       cfg_search) {
  star <- stars[stars$tic_id == tic, c("tic_id", "camera", "ccd", "tessmag", "radius", "teff"),
                drop = FALSE]
  if (nrow(star) != 1L) {
    cli::cli_abort("TIC {tic} has {nrow(star)} rows in the stars table, not one.")
  }
  sig <- signals[signals$tic_id == tic & !is.na(rk) & signals$rank == rk,
                 c("tic_id", "rank", "period", "t0", "duration", "snr", "depth",
                   "odd_even_sigma"), drop = FALSE]
  ev <- events[events$tic_id == tic & !is.na(rk) & events$rank == rk,
               c("time", "depth", "n_in", "snr"), drop = FALSE]
  if (nrow(sig) != 1L) {
    na_sig <- tibble::tibble(tic_id = tic, rank = rk, period = NA_real_, t0 = NA_real_,
                             duration = NA_real_, snr = NA_real_, depth = NA_real_,
                             odd_even_sigma = NA_real_)
    return(eb_vet_unknown_row(star, na_sig, ev, "no signal to check for this star"))
  }
  cad <- cadences[cadences$tic_id == tic, c("time", "flux", "flux_err"), drop = FALSE]
  if (nrow(cad) == 0L) {
    return(eb_vet_unknown_row(star, sig, ev, "no cadences for this star"))
  }
  prep <- inspect_prepare(cad, cfg_search)
  if (nrow(prep$binned) == 0L) {
    return(eb_vet_unknown_row(star, sig, ev, "the preparation leaves no binned points"))
  }
  re <- transit_events(prep$binned$time, prep$binned$flux, sig$period, sig$t0, sig$duration)
  if (nrow(re) != nrow(ev) || !isTRUE(all.equal(re$n_in, ev$n_in))) {
    return(eb_vet_unknown_row(
      star, sig, ev,
      "the rebuilt light curve does not reproduce the stored events (the preparation differs from the search's)"
    ))
  }
  sig$n_events_data <- sum(!is.na(ev$n_in) & ev$n_in > 0)
  inp <- list(
    star = star, signal = sig, events = ev, binned = prep$binned,
    cad_time = prep$cad_time, bounds = prep$bounds,
    flipped = flipped[flipped$tic_id == tic, , drop = FALSE],
    stars = ctx$stars, signals = ctx$signals, events_all = ctx$events_all
  )
  out <- inspect_star_checks(inp, th)
  out$prep_status <- "ok"
  scan <- eb_secondary_scan(prep$binned$time, prep$binned$flux, sig$period, sig$t0,
                            sig$duration, out$primary_depth_ppm / 1e6, th)
  dplyr::bind_cols(out, eb_scan_columns(scan))
}

# The checks of every (tic_id, rank) in `sel`, with the stage outcome of E1 to
# E4 (`eb_outcome`) and `kind` ("sample" or "control").
eb_vet_rows <- function(sel, stars, signals, events, flipped, cadences, ctx,
                        cfg_inspect, cfg_search, kind = "sample") {
  th <- inspect_thresholds(cfg_inspect)
  rows <- lapply(seq_len(nrow(sel)), function(i) {
    eb_vet_one(sel$tic_id[i], sel$rank[i], stars, signals, events, flipped, cadences,
               ctx, th, cfg_search)
  })
  out <- dplyr::bind_rows(rows)
  if (nrow(out) == 0L) {
    return(out)
  }
  out$eb_outcome <- vapply(seq_len(nrow(out)), function(i) {
    eb_stage_outcome(eb_check_outcome(unlist(out[i, EB_E_CHECKS], use.names = FALSE), "E"))
  }, character(1))
  out$kind <- kind
  dplyr::relocate(out, "kind", "tic_id", "rank")
}

# The sample stars of the list: the signal tables are the pipeline's `signals`
# (depth, odd/even), `events`, `flipped_signals`, `cadences`.
eb_vet_sample <- function(list, stars, signals, events, flipped, vet_signals, cadences,
                          cfg_inspect, cfg_search) {
  ctx <- eb_vet_context(stars, vet_signals, events)
  eb_vet_rows(list[, c("tic_id", "rank"), drop = FALSE], stars, signals, events, flipped,
              cadences, ctx, cfg_inspect, cfg_search, kind = "sample")
}

# The positive control(s), through the same checks: the signal the search
# reported (controls$reported_rank), the control's own cadences, events and
# flipped peaks, the header values of its manifest for the star, and the
# SAMPLE for the other-stars check (the control is not in the sample).
eb_vet_control <- function(controls, control_signals, control_events, control_fetched,
                           control_flipped, stars, vet_signals, events, cfg_inspect,
                           cfg_search) {
  info <- dplyr::bind_rows(lapply(control_fetched, function(x) {
    x$manifest[, c("tic_id", "camera", "ccd", "tessmag", "radius", "teff")]
  }))
  cad <- dplyr::bind_rows(lapply(control_fetched, function(x) {
    if (is.null(x$cadences)) NULL else x$cadences[, c("tic_id", "time", "flux", "flux_err")]
  }))
  if (nrow(cad) == 0L) {
    cad <- tibble::tibble(tic_id = numeric(), time = numeric(), flux = numeric(),
                          flux_err = numeric())
  }
  ctx <- eb_vet_context(stars, vet_signals, events)
  sel <- tibble::tibble(tic_id = controls$tic_id, rank = as.integer(controls$reported_rank))
  eb_vet_rows(sel, info, control_signals, control_events, control_flipped, cad, ctx,
              cfg_inspect, cfg_search, kind = "control")
}

# ---- per-check outcomes -------------------------------------------------------

# The quantity and the threshold of one check on one row of the wide table.
eb_value_threshold <- function(row, check, th) {
  spec <- EB_CHECKS[EB_CHECKS$check == check, ]
  value <- if (spec$value_col == "odd_even_abs") {
    abs(if (is.finite(row$odd_even_sigma)) row$odd_even_sigma else row$odd_even_sigma_events)
  } else {
    as.numeric(row[[spec$value_col]])
  }
  threshold <- as.numeric(th[[spec$threshold_key]])
  if (check == "S4_flipped") {
    threshold <- threshold * row$snr
  }
  c(value = if (length(value) == 0L) NA_real_ else value, threshold = threshold)
}

eb_num <- function(x) {
  if (length(x) != 1L || is.na(x)) "not computed" else format(signif(x, 4L), trim = TRUE)
}

# Why a check could not be computed, from the conditions of R/inspect.R.
eb_unknown_reason <- function(row, check, th) {
  radius_missing <- !is.finite(row$radius_rsun) || row$radius_rsun <= 0
  switch(check,
    S1_edge = , S2_gap = {
      near <- if (check == "S1_edge") row$near_edge_n else row$near_gap_n
      if (row$n_events_data == 0L) {
        "no event with data in the light curve"
      } else if (isTRUE(near == 0L)) {
        "no event is near the feature, and the binomial p is not computed for zero events (R/inspect.R binom_tail)"
      } else {
        "no expected share of events near the feature could be computed"
      }
    },
    E1_odd_even = "the search gave no odd/even value, and the events table has no event with data in both odd and even events",
    E2_secondary = {
      if (is.na(row$secondary_n_bins) || row$secondary_n_bins < th$secondary_min_bins) {
        sprintf("only %s bins at phase 0.5 (at least %s are needed)",
                eb_num(row$secondary_n_bins), eb_num(th$secondary_min_bins))
      } else if (!is.finite(row$primary_depth_ppm) || row$primary_depth_ppm <= 0) {
        "the primary depth is not positive, so the secondary cannot be compared with it"
      } else {
        "no scatter estimate at phase 0.5"
      }
    },
    E3_v_shape = {
      if (!is.finite(row$duration_d) || row$duration_d < th$shape_min_duration_d) {
        sprintf("the box (%s d) is narrower than %s d: too few bins across it to judge its shape",
                eb_num(row$duration_d), eb_num(th$shape_min_duration_d))
      } else {
        "the inner or the outer half of the box has no bin, or neither half shows a dip"
      }
    },
    E4_too_large = {
      if (radius_missing) {
        "no stellar radius (the catalogue row has none), so the implied companion radius cannot be computed"
      } else {
        "the depth is not positive, so there is no implied radius"
      }
    },
    P2_depths_agree = "fewer than two events with data and a usable SNR",
    P3_not_v = paste("follows E3:", eb_unknown_reason(row, "E3_v_shape", th)),
    P4_duration = "no stellar radius (the catalogue row has none), so there is no expected duration",
    P5_size = paste("follows E4:", eb_unknown_reason(row, "E4_too_large", th)),
    "the check could not be computed"
  )
}

# The reason of one outcome: the value against the threshold, or why unknown.
eb_reason <- function(row, check, outcome, value, threshold, th) {
  if (outcome == "INDETERMINATE") {
    if (!identical(row$prep_status, "ok")) {
      return(row$prep_status)
    }
    return(eb_unknown_reason(row, check, th))
  }
  spec <- EB_CHECKS[EB_CHECKS$check == check, ]
  when <- if (spec$group == "P") "PASS" else "FLAG"
  if (check == "S4_flipped" && is.na(value)) {
    return(sprintf("no flipped peak at this period, or at half or double it; FLAG when one has SNR at least %s",
                   eb_num(threshold)))
  }
  # A check with more than one condition names every condition, so the value
  # shown first cannot contradict the outcome (S1, S2, E2, S3 and P2 need two).
  extra <- switch(check,
    S1_edge = sprintf("; %s of %s events with data near a segment edge; also needs at least %s near",
                      eb_num(row$near_edge_n), eb_num(row$n_events_data), eb_num(th$min_near)),
    S2_gap = sprintf("; %s of %s events with data near a gap; also needs at least %s near",
                     eb_num(row$near_gap_n), eb_num(row$n_events_data), eb_num(th$min_near)),
    S3_other_stars = sprintf("; also needs an excess over the shifted-epoch null of at least %s (here %s)",
                             eb_num(th$null_excess_min),
                             eb_num(row$shared_same_camera - row$shared_null_same_camera)),
    E2_secondary = sprintf("; also needs a secondary at least %s of the primary depth (here %s)",
                           eb_num(th$secondary_frac), eb_num(row$secondary_over_primary)),
    P2_depths_agree = sprintf("; also needs the largest event's share of the SNR at most %s (here %s)",
                              eb_num(th$top_share_max), eb_num(row$top_event_snr_share)),
    ""
  )
  sprintf("%s = %s; %s when %s %s%s", spec$what, eb_num(value), when, spec$rule,
          eb_num(threshold), extra)
}

# Long table: one row per star and check. outcome FLAG / PASS / INDETERMINATE,
# the deciding value and threshold, and a reason in words. `wide`: the output
# of eb_vet_rows(); `cfg_inspect` the same settings that made it.
eb_vet_long <- function(wide, cfg_inspect) {
  th <- inspect_thresholds(cfg_inspect)
  rows <- lapply(seq_len(nrow(wide)), function(i) {
    row <- wide[i, , drop = FALSE]
    dplyr::bind_rows(lapply(seq_len(nrow(EB_CHECKS)), function(j) {
      ck <- EB_CHECKS$check[j]
      outcome <- eb_check_outcome(row[[ck]], EB_CHECKS$group[j])
      vt <- if (identical(row$prep_status, "ok")) {
        eb_value_threshold(row, ck, th)
      } else {
        c(value = NA_real_, threshold = NA_real_)
      }
      tibble::tibble(
        kind = if ("kind" %in% names(row)) row$kind else NA_character_,
        tic_id = row$tic_id, rank = row$rank, check = ck, group = EB_CHECKS$group[j],
        outcome = outcome, value = unname(vt["value"]), threshold = unname(vt["threshold"]),
        reason = eb_reason(row, ck, outcome, vt["value"], vt["threshold"], th)
      )
    }))
  })
  dplyr::bind_rows(rows)
}

# Counts of each outcome per check (and kind).
eb_vet_summary <- function(long) {
  keys <- unique(long[, c("kind", "check", "group")])
  keys <- keys[order(match(keys$check, EB_CHECKS$check), keys$kind), , drop = FALSE]
  dplyr::bind_rows(lapply(seq_len(nrow(keys)), function(i) {
    sub <- long[long$check == keys$check[i] &
                  (long$kind == keys$kind[i] | (is.na(long$kind) & is.na(keys$kind[i]))), ]
    tibble::tibble(
      kind = keys$kind[i], check = keys$check[i], group = keys$group[i],
      n_stars = nrow(sub), n_pass = sum(sub$outcome == "PASS"),
      n_flag = sum(sub$outcome == "FLAG"),
      n_indeterminate = sum(sub$outcome == "INDETERMINATE")
    )
  }))
}

# ---- reproduction of plan 0014 -----------------------------------------------------

# `new` against `old` (plans/inspect_six_flags.csv): for every star and column
# of `old`, whether the value is the same. An NA is a value: NA against FALSE
# differs. A star missing from `new` differs on every column.
eb_vet_compare_flags <- function(new, old) {
  cols <- setdiff(names(old), "tic_id")
  dplyr::bind_rows(lapply(seq_len(nrow(old)), function(i) {
    k <- match(old$tic_id[i], new$tic_id)
    dplyr::bind_rows(lapply(cols, function(cn) {
      o <- as.character(old[[cn]][i])
      have <- !is.na(k) && cn %in% names(new)
      n <- if (have) as.character(new[[cn]][k]) else NA_character_
      same <- have && identical(is.na(n), is.na(o)) && (is.na(n) || n == o)
      tibble::tibble(tic_id = old$tic_id[i], column = cn, new = n, old = o, same = same)
    }))
  }))
}
