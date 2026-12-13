# Plan 0032 step 2 as separate jobs (plans/0042-b110-step2-actions.md; GitHub #11). The null stars are fetched and their
# statistics made in shards, then combined into the files the step-2 targets of _targets.R write. No setting, rule or statistic
# is made here: every step calls the functions those targets call, with the same arguments (a test compares the two). Nothing of
# step 3 is called: TIC 4206066's own light curve is never asked for, and its statistic is never computed.
# `cfgs`: list(cfg_b110, cfg_fetch, cfg_search, cfg_calibrate, cfg_confirm, cfg_confirm_fresh, cfg_signal_b), one stage each.
# Every refusal is an error; scripts/b110_step2.R turns any error into exit 3 (INDETERMINATE).

# 0 when `expr` ran, 3 (with the reason printed) when it stopped for any reason.
b110_step2_status <- function(expr) {
  tryCatch({
    force(expr)
    0L
  }, error = function(e) {
    message("INDETERMINATE: ", conditionMessage(e))
    3L
  })
}

# The stars of step 2: the target list, without the claims file's stars and the ExoFOP star, sampled as the targets do.
b110_step2_stars <- function(list_path, claims_tic, ex, cfg_b110, cfg_fresh) {
  b110_stars(b110_fetch_list(read_target_list(list_path), claims_tic, ex, cfg_b110, cfg_fresh), cfg_b110)
}

# Shard `k` of `n_shards`: a contiguous run of the sample, so the shards in order are the sample in its order.
b110_step2_slice <- function(stars, k, n_shards) {
  k <- as.integer(k)
  if (length(k) != 1L || is.na(k) || k < 1L || k > n_shards) {
    cli::cli_abort(c("x" = "The shard must be a number from 1 to {n_shards}."))
  }
  stars[ceiling(seq_len(nrow(stars)) * n_shards / nrow(stars)) == k, , drop = FALSE]
}

# Refuses a table of stars that holds the ExoFOP star (TIC 4206066) or a claims-file star. Called before any fetch.
b110_step2_guard <- function(stars, ex, claims_tic) {
  bad <- intersect(stars$tic_id, c(ex$tic_id, claims_tic))
  if (length(bad) > 0L) {
    cli::cli_abort(c("x" = "Step 2 must not fetch TIC {sprintf('%.0f', bad)}.", "i" = "Nothing was fetched."))
  }
  invisible(TRUE)
}

# The free disk, in GiB, a runner needs for one shard of the `n` sampled stars: CONFIG_B110_STEP2 `job`, and the recorded
# size of one star's file in `plans_dir`.
b110_step2_min_free_gib <- function(job, n, plans_dir) {
  path <- file.path(plans_dir, job$b110_step2_size_record)
  rec <- utils::read.csv(path)
  bytes <- rec$value[rec$quantity == job$b110_step2_size_quantity]
  if (length(bytes) != 1L || !is.finite(bytes) || bytes <= 0) {
    cli::cli_abort(c("x" = "No single positive {job$b110_step2_size_quantity} row in {.file {path}}."))
  }
  ceiling(n / job$b110_step2_shards) * bytes * job$b110_step2_disk_copies / 1024^3
}

# Stops when less than `min_free_gib` is free, or when the free space is unknown.
b110_step2_disk <- function(free_bytes, min_free_gib) {
  if (length(free_bytes) != 1L || !is.finite(free_bytes) || free_bytes < min_free_gib * 1024^3) {
    cli::cli_abort(c("x" = "Not enough free disk: {round(free_bytes / 1024^3, 1)} GiB free, {round(min_free_gib, 2)} GiB needed."))
  }
  invisible(TRUE)
}

# The checks made before any light curve is fetched: the switch, no step-2 file already committed, free disk, and the target
# list (downloaded here, once). Returns list(list_path, sha256, n_list, n_sample).
b110_step2_preflight <- function(dir, claims_tic, ex, cfgs, download_fn = download_target_list, free_bytes, min_free_gib,
                                 plans_dir) {
  cfg_b110 <- cfgs$cfg_b110
  if (isTRUE(cfg_b110$b110_step3)) {
    cli::cli_abort(c("x" = "{.field b110_step3} is TRUE: step 2 is over and is not run again."))
  }
  there <- b110_step2_paths(cfg_b110, plans_dir)
  there <- there[file.exists(there)]
  if (length(there) > 0L) {
    cli::cli_abort(c("x" = "Step 2 files already exist and are write-once: {basename(there)}."))
  }
  b110_step2_disk(free_bytes, min_free_gib)
  url <-sprintf(cfgs$cfg_confirm_fresh$confirm_target_list_pattern, cfg_b110$b110_sector)
  path <- download_fn(url, dir)
  stars <- b110_step2_stars(path, claims_tic, ex, cfg_b110, cfgs$cfg_confirm_fresh)
  list(list_path = path, sha256 = file_sha256(path), n_list = nrow(read_target_list(path)), n_sample = nrow(stars))
}

# Stops when an element of a parallel map is not what the step returns (a killed worker gives NULL or an error object).
b110_step2_all <- function(x, ok, what) {
  bad <- which(!vapply(x, ok, logical(1)))
  if (length(bad) > 0L) {
    cli::cli_abort(c("x" = "{length(bad)} {what} gave no result (a worker stopped); nothing is kept."))
  }
  x
}

# The fetches of one shard, one item per star (confirm_fresh_fetch_one()). The first `probe_n` are timed and projected over
# the whole sample of `n_total` stars on `workers` workers against b110_fetch_max_hours; over it, the shard stops.
b110_step2_fetch <- function(stars, n_total, ex, claims_tic, cfg_fetch, cfgs, workers, probe_n, map_fn = lapply,
                             fetch_fn = fetch_reduce_sector) {
  b110_step2_guard(stars, ex, claims_tic)
  one <- function(i) confirm_fresh_fetch_one(stars[i, ], cfg_fetch, fetch_fn = fetch_fn)
  get <- function(i) {
    b110_step2_all(map_fn(i, one), function(it) is.list(it) && !is.null(it$manifest), "fetches")
  }
  first <- seq_len(min(probe_n, nrow(stars)))
  items <- get(first)
  seconds <- vapply(items, function(it) as.numeric(it$manifest$seconds)[1L], numeric(1))
  proj <- confirm_fetch_projection(seconds, n_total, workers, b110_cfg_fresh(cfgs$cfg_confirm_fresh, cfgs$cfg_b110))
  if (proj$over) {
    cli::cli_abort(c("x" = "The first {length(first)} fetches project {round(proj$hours, 2)} hours for the sample, over the limit of {cfgs$cfg_b110$b110_fetch_max_hours}."))
  }
  c(items, get(setdiff(seq_len(nrow(stars)), first)))
}

# The preparation rows of the items (target b110_prep).
b110_step2_prep <- function(items, cfgs) {
  dplyr::bind_rows(lapply(items, confirm_fresh_prep_one, cfg_search = cfgs$cfg_search, cfg_fresh = cfgs$cfg_confirm_fresh))
}

# `prep` in the order of the sample, refused unless it holds every sampled star once and no other.
b110_step2_complete <- function(prep, stars) {
  if (anyDuplicated(prep$tic_id) > 0L) {
    cli::cli_abort(c("x" = "A star is repeated in the fetch results."))
  }
  missing <- setdiff(stars$tic_id, prep$tic_id)
  extra <- setdiff(prep$tic_id, stars$tic_id)
  if (length(missing) > 0L || length(extra) > 0L) {
    cli::cli_abort(c("x" = "The fetch results are not the sample: {length(missing)} star{?s} missing, {length(extra)} not sampled."))
  }
  prep[match(stars$tic_id, prep$tic_id), , drop = FALSE]
}

# The draws over all candidate stars (targets b110_status, b110_cand, b110_draws). A fetch stop rule that fired is a stop
# here: no statistic, no cutoff and no pre-registration come from a fetch that failed.
b110_step2_draws <- function(prep, cfgs) {
  status <- confirm_fresh_sector_status(prep, b110_cfg_fresh(cfgs$cfg_confirm_fresh, cfgs$cfg_b110))
  if (nrow(status) != 1L || !isTRUE(status$scored)) {
    cli::cli_abort(c("x" = "A stop rule fired: {paste(status$reason, collapse = '; ')}."))
  }
  draws <- b110_ids(confirm_fresh_eligible(prep, status, cfgs$cfg_confirm), cfgs$cfg_b110)
  if (nrow(draws) == 0L) {
    cli::cli_abort(c("x" = "No candidate star: there is nothing to make a cutoff from."))
  }
  list(status = status, draws = draws)
}

# The statistics of the candidate stars among `items` (target b110_stats), one worker task per star.
b110_step2_stats <- function(items, draws, ex, cfgs, map_fn = lapply) {
  have <- vapply(items, function(it) as.numeric(it$manifest$tic_id), numeric(1))
  mine <- draws[draws$tic_id %in% have, , drop = FALSE]
  if (nrow(mine) == 0L) {
    return(tibble::tibble())
  }
  lcs <- confirm_fresh_lc_list(items, mine)
  out <- map_fn(seq_len(nrow(mine)), function(i) {
    b110_stats_one(mine[i, ], lcs[[i]], ex, cfgs$cfg_search, cfgs$cfg_calibrate, cfgs$cfg_confirm, cfgs$cfg_confirm_fresh,
                   cfgs$cfg_b110, cfgs$cfg_signal_b)
  })
  dplyr::bind_rows(b110_step2_all(out, is.data.frame, "statistics"))
}

# The step-2 tables (target b110_tables) from every shard's rows. Refused unless every sampled star has one preparation row
# and every candidate star has its statistics.
b110_step2_combine <- function(prep, stats, stars, ex, cfgs) {
  prep <- b110_step2_complete(prep, stars)
  d <- b110_step2_draws(prep, cfgs)
  real <- if (nrow(stats) > 0L) stats$tic_id[stats$kind %in% CONFIRM_REAL] else numeric()
  if (anyDuplicated(real) > 0L || !setequal(real, d$draws$tic_id)) {
    cli::cli_abort(c("x" = "Not every candidate star has exactly one statistic: {length(real)} row{?s} for {nrow(d$draws)} star{?s}."))
  }
  # the order of the targets: branches in the order of the draws (order() is stable within a star)
  stats <- stats[order(match(stats$tic_id, d$draws$tic_id)), , drop = FALSE]
  res <- b110_cutoff_tables(stats, prep, d$status, b110_gate_cfg(cfgs$cfg_confirm, cfgs$cfg_b110), cfgs$cfg_confirm_fresh,
                            cfgs$cfg_search, cfgs$cfg_b110$b110_sector)
  list(stats = stats, cutoffs = res$cutoffs, by_camera = res$by_camera, power = res$power, report = res$report, fetch = prep)
}

B110_STEP2_PARTS <- c("stats", "cutoffs", "by_camera", "power", "report", "fetch")

# The files step 2 leaves for a person to commit: the evidence tables, the cutoff table's hash, the pre-registration and its
# hash.
b110_step2_paths <- function(cfg_b110, dir) {
  c(rec_path(dir, paste0("b110_", B110_STEP2_PARTS)), file.path(dir, "b110_cutoffs.sha256"),
    file.path(dir, paste0(cfg_b110$b110_prereg_stem, c(".csv", ".sha256"))))
}

# Write them once (refused when any exists), then read the pre-registration back with confirm_prereg_read(), the reader step 3
# uses. The pre-registration is written last, so a stopped write leaves none. Returns the paths.
b110_step2_write <- function(tables, ex, cfg_b110, owner_decision, dir) {
  paths <- b110_step2_paths(cfg_b110, dir)
  if (any(file.exists(paths))) {
    cli::cli_abort(c("x" = "Step 2 files already exist in {.path {dir}}; they are write-once.", "i" = "Nothing was written."))
  }
  for (part in B110_STEP2_PARTS) {
    ev_csv(tables[[part]], rec_path(dir, paste0("b110_", part)), na = "NA")
  }
  cut <- rec_path(dir, "b110_cutoffs")
  writeLines(paste(file_sha256(cut), basename(cut), sep = "  "), file.path(dir, "b110_cutoffs.sha256"))
  pre <- file.path(dir, paste0(cfg_b110$b110_prereg_stem, ".csv"))
  ev_csv(data.frame(tic_id = sprintf("%.0f", ex$tic_id), signal = "B",
                    named_period_d = format(b110_named_period(ex), digits = 17), sectors = as.character(cfg_b110$b110_sector),
                    cutoff_file = basename(cut), cutoff_sha256 = file_sha256(cut), owner_decision = owner_decision), pre)
  sha <- file.path(dir, paste0(cfg_b110$b110_prereg_stem, ".sha256"))
  writeLines(paste(file_sha256(pre), basename(pre), sep = "  "), sha)
  confirm_prereg_read(pre, sha, file.path(dir, "b110_result.csv"))
  paths
}
