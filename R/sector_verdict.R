# Step 1 of plan 0049 (GitHub #85): the verdict functions of the plan's item rules and its gates, as code, so a gate is read from a
# job table and never from memory. Every rule has three outcomes, PASS, FAIL and INDETERMINATE (the rule could not be decided: a job
# did not report, a value is not recorded), and FAIL outranks INDETERMINATE, so a measured failure is never hidden by a missing
# input. An error path and a negative result never share an outcome: the exit codes are 0, 1 and 3 (2 is usage).
# No function here reads CONFIG: the thresholds arrive in `cfg`, the combination of CONFIG_PILOT (plan 0038: the 429, non-ok,
# search-error and memory bounds, the fetch ratios, the upload tries) and CONFIG_SECTOR (plan 0049: the start-up share, the job
# seconds ratios, the storage budget and what it counts, the wall time W). A value the plan marks TO BE MEASURED is an input: without
# it the rule answers INDETERMINATE.
# Items 5 (compaction) and 9 (a filter) are not built in step 1: the plan decides them at a later gate.

SECTOR_READING_STATES <- c("read", "read_error", "not_built", "hub_unreachable", "hub_429")
# The shared format of plans/sector_<stage key>_readings.csv: one row per round of the index read and the size test, one per structure check.
SECTOR_READING_COLUMNS <- c("stage", "reading", "round", "tic_id", "unit", "seconds", "state", "n_points", "n_expected", "index_label", "value", "read_utc")
SECTOR_STRUCTURE_CHECKS <- c("inside_prefix", "unique_paths", "one_accepted_copy", "folder_entries")
# The readings of that table: the index read (reading 1), the size test (reading 2) and the structure checks. The number of rounds of each of the
# first two is the setting CONFIG_SECTOR$sector_index_rounds (passed in `cfg`), not a constant.
SECTOR_READINGS <- c("index", "size_test", "structure")

# ---- outcomes -------------------------------------------------------------------------------------------------------------------

# The exit code of an outcome: 0 PASS, 1 FAIL, 3 INDETERMINATE (2 is usage). Stops on any other word.
sector_exit_code <- function(outcome) {
  code <- c(PASS = 0L, FAIL = 1L, INDETERMINATE = 3L)[outcome]
  if (length(outcome) != 1L || is.na(code)) {
    cli::cli_abort("The outcome {.val {outcome}} is not PASS, FAIL or INDETERMINATE.")
  }
  unname(code)
}

# Parts (a named list, each with `outcome` and `reason_class`) into one verdict: FAIL if any part FAILs, else INDETERMINATE if any is,
# else PASS. `reason_class` names the parts that decided it ("part:reason", joined with "+"). An outcome in `allow` (a reading that
# is neither a pass nor a block, such as PARTIAL) is left out of the decision. Stops on no part or an unknown outcome.
sector_combine <- function(parts, allow = NULL) {
  if (length(parts) == 0L) {
    cli::cli_abort("There is no part to combine.")
  }
  outs <- vapply(parts, function(p) as.character(p$outcome)[1L], character(1))
  bad <- setdiff(outs, c(SECTOR_OUTCOMES, allow))
  if (length(bad) > 0L) {
    cli::cli_abort("A part has an unknown outcome: {.val {bad}}.")
  }
  names_ <- if (is.null(names(parts))) paste0("part", seq_along(parts)) else names(parts)
  why <- vapply(parts, function(p) paste(p$reason_class, collapse = "+"), character(1))
  judged <- !outs %in% allow
  named <- paste0(names_, ":", why)
  outcome <- if (any(judged & outs == "FAIL")) "FAIL" else if (any(judged & outs == "INDETERMINATE")) "INDETERMINATE" else "PASS"
  reason <- if (outcome == "PASS") "ok" else paste(named[judged & outs == outcome], collapse = "+")
  list(outcome = outcome, reason_class = reason,
       parts = data.frame(part = names_, outcome = unname(outs), reason_class = unname(why), stringsAsFactors = FALSE))
}

# ---- small readers of a job table ------------------------------------------------------------------------------------------------

sector_comp <- function(tab) tab[!is.na(tab$n_stars), , drop = FALSE]

# The median of known values; NA when there is none or any is unknown (a partial set would read low).
sector_median <- function(x) if (length(x) == 0L || anyNA(x)) NA_real_ else stats::median(x)

# TRUE when fewer distinct jobs reported a compute line than were expected.
sector_jobs_missing <- function(tab, n_expected) {
  length(unique(tab$job[!is.na(tab$n_stars)])) < n_expected
}

# A recorded text: one non-empty string that does not say "not recorded".
sector_recorded <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) && nzchar(trimws(x)) && !tolower(trimws(x)) %in% c("not recorded", "unknown")
}

# ---- item 6: MAST under many clients ---------------------------------------------------------------------------------------------

# The share of the stars of the jobs run (every attempt counts, a re-run does not wipe out the failures of the first try) that failed
# with HTTP 429 and that were not ok, and the median fetch seconds against the laptop's (`baseline_fetch_seconds`).
sector_item6 <- function(tab, n_expected, baseline_fetch_seconds, cfg) {
  comp <- sector_comp(tab)
  fail <- character()
  unsure <- character()
  reported <- list(failed_429_share = NA_real_, nonok_share = NA_real_, fetch_ratio = NA_real_)
  if (nrow(comp) == 0L) {
    unsure <- c(unsure, "no_compute_line")
  } else {
    stars <- sum(pilot_num(comp$n_stars))
    f429 <- sum(pilot_num(comp$n_failed_429)) / stars
    nonok <- (stars - sum(pilot_num(comp$n_ok))) / stars
    reported$failed_429_share <- f429
    reported$nonok_share <- nonok
    if (is.na(f429)) unsure <- c(unsure, "failed_429_missing") else if (!f429 < cfg$pilot_429_max_share) fail <- c(fail, "failed_429_share")
    if (is.na(nonok)) unsure <- c(unsure, "nonok_missing") else if (!nonok < cfg$pilot_nonok_max_share) fail <- c(fail, "nonok_share")
    secs <- pilot_num(comp$fetch_seconds) + pilot_num(comp$write_seconds)
    if (all(is.na(secs))) {
      unsure <- c(unsure, "fetch_time_missing")
    } else if (!is.numeric(baseline_fetch_seconds) || length(baseline_fetch_seconds) != 1L || is.na(baseline_fetch_seconds) ||
                 baseline_fetch_seconds <= 0) {
      unsure <- c(unsure, "baseline_missing")
    } else {
      ratio <- stats::median(secs, na.rm = TRUE) / baseline_fetch_seconds
      reported$fetch_ratio <- ratio
      if (ratio > cfg$pilot_fetch_ratio_nogo) {
        fail <- c(fail, "fetch_ratio")
      } else if (ratio > cfg$pilot_fetch_ratio_go) {
        unsure <- c(unsure, "fetch_ratio")
      }
    }
  }
  if (sector_jobs_missing(tab, n_expected)) unsure <- c(unsure, "jobs_missing")
  sector_result(fail, unsure, reported = reported)
}

# The non-ok share alone (the rest-of-sector gate), with the same bound as item 6.
sector_nonok_share <- function(tab, n_expected, cfg) {
  comp <- sector_comp(tab)
  fail <- character()
  unsure <- character()
  share <- NA_real_
  if (nrow(comp) == 0L) {
    unsure <- "no_compute_line"
  } else {
    stars <- sum(pilot_num(comp$n_stars))
    share <- (stars - sum(pilot_num(comp$n_ok))) / stars
    if (is.na(share)) unsure <- c(unsure, "nonok_missing") else if (!share < cfg$pilot_nonok_max_share) fail <- c(fail, "nonok_share")
  }
  if (sector_jobs_missing(tab, n_expected)) unsure <- c(unsure, "jobs_missing")
  sector_result(fail, unsure, share = share)
}

# ---- item 4: commits and size ----------------------------------------------------------------------------------------------------

# Every job uploaded within the pilot's tries and its listing confirmed. A job counts as uploaded when any of its attempts was (a
# re-run that was accepted cures the first attempt's failure, which stays in the table); FAIL when an upload failed or its listing
# did not match, or an attempt needed more tries than allowed; INDETERMINATE when a job did not report, the Hub could not be read or
# a shard had nothing to upload.
sector_item4_commits <- function(tab, n_expected, cfg) {
  fail <- character()
  unsure <- character()
  jobs <- unique(tab$job)
  if (length(jobs) == 0L) {
    return(sector_result(unsure = "no_jobs"))
  }
  class_of <- function(st) {
    ifelse(st %in% c("uploaded", "already_on_hub"), "ok", ifelse(st %in% c("upload_failed", "listing_mismatch"), "fail", "unsure"))
  }
  per_job <- vapply(jobs, function(j) {
    cls <- class_of(tab$upload_status[tab$job == j])
    if (any(cls == "ok")) "ok" else if (any(cls == "fail")) "fail" else "unsure"
  }, character(1))
  if (any(per_job == "fail")) fail <- c(fail, "upload_failed")
  if (any(per_job == "unsure")) unsure <- c(unsure, "upload_not_decided")
  tries <- pilot_num(tab$upload_attempts)
  if (any(tries > cfg$pilot_upload_tries, na.rm = TRUE)) fail <- c(fail, "too_many_tries")
  if (length(jobs) < n_expected) unsure <- c(unsure, "jobs_missing")
  sector_result(fail, unsure)
}

# The running projection of the storage after a chunk, against the budget B (item 4; plan 0049). In bytes:
#   total = accepted bytes + (bytes per accepted star x stars left) + repeat share x (bytes per accepted shard x shards left)
#           + orphan bytes (copies that stay hosted, never deleted) + the bytes already hosted by the account (when B counts the
#           whole account; cfg$sector_storage_counts says which).
# B comes from the one recorded figure (sector_budget_bytes()). PASS when the total is at most B. FAIL when the part of the total that
# is known is already over B, even if another term is not known. INDETERMINATE when a term, B, what B counts or the plan is not
# recorded and no known part is over B. At the rest-of-sector gate nothing is left, so the per-star rate and the repeat share play no part.
# `rate` (plan 0053; NULL keeps the rule above) is list(bytes, stars, shards) of the copies stored with the layers the stages still to run
# store: the per-star and repeat terms then use that rate, not the one of the accepted copies of stage 1, which stored four layers.
# `extra_unsure` (plan 0053) names parts of the stored bytes the caller could not read (an earlier chunk with no recorded table): the
# result is then INDETERMINATE, unless the known part is already over B.
sector_item4_size <- function(accepted_bytes, accepted_stars, accepted_shards, stars_left, shards_left, orphan_bytes, repeat_share,
                              hosted_before, cfg, rate = NULL, extra_unsure = character()) {
  unsure <- as.character(extra_unsure)
  known <- function(x) is.numeric(x) && length(x) == 1L && !is.na(x)
  gb <- cfg$sector_hf_free_private_gb
  budget <- if (known(gb) && gb > 0) gb * PILOT_BYTES_PER_GB else NA_real_
  if (is.na(budget)) unsure <- c(unsure, "budget_not_recorded")
  counts <- cfg$sector_storage_counts
  if (!(is.character(counts) && length(counts) == 1L && counts %in% c("whole_account", "sector_only"))) {
    unsure <- c(unsure, "storage_counts_not_recorded")
    counts <- NA_character_
  }
  if (!sector_recorded(cfg$sector_hf_plan)) unsure <- c(unsure, "plan_not_recorded")
  if (!known(accepted_bytes)) {
    return(sector_result(unsure = c(unsure, "bytes_not_measured"), total_bytes = NA_real_, lower_bound_bytes = NA_real_, budget_bytes = budget))
  }
  terms <- c(accepted = accepted_bytes)
  rb <- if (is.null(rate)) accepted_bytes else rate$bytes
  rs <- if (is.null(rate)) accepted_stars else rate$stars
  rh <- if (is.null(rate)) accepted_shards else rate$shards
  if (!known(stars_left) || !known(shards_left)) {
    unsure <- c(unsure, "work_left_unknown")
  } else {
    if (stars_left > 0) {
      if (known(rs) && rs > 0 && known(rb)) {
        terms <- c(terms, per_star = rb / rs * stars_left)
      } else {
        unsure <- c(unsure, "bytes_per_star_unknown")
      }
    }
    if (shards_left > 0) {
      if (known(repeat_share) && known(rh) && rh > 0 && known(rb)) {
        terms <- c(terms, repeats = repeat_share * (rb / rh) * shards_left)
      } else {
        unsure <- c(unsure, "repeat_share_unknown")
      }
    }
  }
  if (known(orphan_bytes)) terms <- c(terms, orphans = orphan_bytes) else unsure <- c(unsure, "orphan_bytes_unknown")
  if (identical(counts, "whole_account")) {
    if (known(hosted_before)) terms <- c(terms, hosted = hosted_before) else unsure <- c(unsure, "hosted_bytes_unknown")
  }
  lower <- sum(terms)
  fail <- if (!is.na(budget) && lower > budget) "over_budget" else character()
  complete <- length(unsure) == 0L
  sector_result(fail, unsure, total_bytes = if (complete) lower else NA_real_, lower_bound_bytes = lower, budget_bytes = budget)
}

# ---- item 7: the Nix start -------------------------------------------------------------------------------------------------------

# The preflight's reading of `gh cache list --json key,...` (`text`) for the key the shard jobs restore: a hit is PASS, a miss is FAIL
# (the jobs would build the shell: up to 68 minutes each), a list that could not be read is INDETERMINATE.
sector_item7_preflight <- function(text, key) {
  if (!is.character(text) || length(text) != 1L || is.na(text)) {
    return(sector_result(unsure = "cache_list_missing"))
  }
  x <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(x) || !is.null(names(x))) {
    return(sector_result(unsure = "cache_list_unreadable"))
  }
  if (sector_cache_has_key(text, key)) sector_result() else sector_result(fail = "cache_miss")
}

# The judged rows of a table of batches (plan 0053): for each unit the newest accepted attempt (uploaded and read back PASS), else all
# its attempts. A unit that crashed in a first run and was run again alone is judged by the re-run; the first attempt stays in the table.
# A table of old one-unit jobs is returned as it is.
sector_judged_rows <- function(tab) {
  if (nrow(tab) == 0L || !all(c("runner_job", "upload_status", "readback_state") %in% names(tab))) {
    return(tab)
  }
  ok <- tab$upload_status %in% c("uploaded", "already_on_hub") & tab$readback_state %in% "PASS"
  when <- if ("readback_finished_utc" %in% names(tab)) as.character(tab$readback_finished_utc) else rep(NA_character_, nrow(tab))
  keep <- rep(TRUE, nrow(tab))
  for (u in unique(tab$job)) {
    at <- which(tab$job == u)
    good <- at[ok[at]]
    if (length(good) == 0L) next
    best <- good[order(when[good], good, na.last = FALSE)]
    keep[at] <- FALSE
    keep[best[length(best)]] <- TRUE
  }
  tab[keep, , drop = FALSE]
}

# The runner jobs of a job table (plan 0053): one row per label and runner job with its units, its start-up seconds (queue + restore +
# build, paid once; also without the queue) and its seconds (the job's own setup once, plus every unit's seconds), over the judged rows.
# With `judged = FALSE` every row counts, so a unit that was run again still counts in the job that first ran it (item 1 reads first runs).
# A table without the `runner_job` column is of old jobs of one unit each: every row is its own runner job and its seconds are the row's,
# as before. A unit whose seconds are unknown makes the seconds of its job unknown, never smaller; a row with no runner job is its own
# job of unknown seconds.
sector_runner_jobs <- function(tab, judged = TRUE) {
  if (judged) tab <- sector_judged_rows(tab)
  unit_s <- pilot_job_seconds(tab)
  restore_build <- pilot_num(tab$restore_seconds) + pilot_num(tab$build_seconds)
  startup <- pilot_num(tab$queue_seconds) + restore_build
  if (!"runner_job" %in% names(tab)) {
    return(data.frame(runner_job = paste("shard", tab$job), n_units = rep(1L, nrow(tab)), startup_seconds = startup,
                      startup_no_wait_seconds = restore_build, job_seconds = unit_s, stringsAsFactors = FALSE))
  }
  lab <- if ("label" %in% names(tab)) as.character(tab$label) else rep("", nrow(tab))
  key <- ifelse(is.na(tab$runner_job), paste0("\r", seq_len(nrow(tab))), paste(lab, tab$runner_job, sep = "\r"))
  setup <- if ("batch_setup_seconds" %in% names(tab)) pilot_num(tab$batch_setup_seconds) else rep(0, nrow(tab))
  rows <- lapply(unique(key), function(k) {
    at <- which(key == k)
    data.frame(runner_job = tab$runner_job[at[1L]], label = lab[at[1L]], n_units = length(at), startup_seconds = startup[at[1L]],
               startup_no_wait_seconds = restore_build[at[1L]],
               job_seconds = if (is.na(tab$runner_job[at[1L]]) || anyNA(unit_s[at]) || is.na(setup[at[1L]])) NA_real_ else setup[at[1L]] + sum(unit_s[at]),
               stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

# The gate's reading: the median over the runner jobs of (wait for a runner + cache restore + shell build) against the share of the
# median job seconds of the same stage.
sector_item7_gate <- function(tab, cfg) {
  if (nrow(tab) == 0L) {
    return(sector_result(unsure = "no_jobs"))
  }
  r <- sector_runner_jobs(tab)
  startup <- sector_median(r$startup_seconds)
  job <- sector_median(r$job_seconds)
  fail <- character()
  unsure <- character()
  if (is.na(startup)) unsure <- c(unsure, "startup_not_recorded")
  if (is.na(job)) unsure <- c(unsure, "job_seconds_missing")
  if (length(unsure) == 0L && startup > cfg$sector_nix_start_max_share * job) fail <- "nix_start_over_share"
  sector_result(fail, unsure, startup_seconds = startup, job_seconds = job)
}

# ---- item 8: job seconds -------------------------------------------------------------------------------------------------------------

# The median seconds of a unit (a runner job's seconds over its units) against the pilot's (`baseline_job_seconds`): PASS up to the go
# ratio, INDETERMINATE up to the no-go ratio, FAIL over it. The counts of stars searched per job and the search seconds per star are
# reported, not judged; like the ratio they are read over the accepted attempt of each unit (sector_judged_rows()), so the unknowns of
# an attempt that a re-run cured do not make them unknown. A table of old one-unit jobs is read as it is.
sector_item8 <- function(tab, baseline_job_seconds, cfg) {
  accepted <- sector_judged_rows(tab)
  searched <- pilot_num(accepted$n_search_ok) + pilot_num(accepted$n_search_error)
  per_job <- sector_median(searched)
  reported <- list(stars_searched_per_job = per_job,
                   search_seconds_per_star = if (is.na(per_job) || per_job == 0) NA_real_ else sector_median(pilot_num(accepted$search_seconds)) / per_job,
                   ratio = NA_real_)
  if (nrow(tab) == 0L) {
    return(sector_result(unsure = "no_jobs", reported = reported))
  }
  r <- sector_runner_jobs(tab)
  job <- sector_median(r$job_seconds / r$n_units) # the seconds of a unit: a runner job's seconds over its units
  if (!is.numeric(baseline_job_seconds) || length(baseline_job_seconds) != 1L || is.na(baseline_job_seconds) || baseline_job_seconds <= 0) {
    return(sector_result(unsure = "baseline_missing", reported = reported))
  }
  if (is.na(job)) {
    return(sector_result(unsure = "job_seconds_missing", reported = reported))
  }
  ratio <- job / baseline_job_seconds
  reported$ratio <- ratio
  if (ratio > cfg$sector_job_seconds_nogo_ratio) {
    sector_result(fail = "job_seconds_ratio", reported = reported)
  } else if (ratio > cfg$sector_job_seconds_go_ratio) {
    sector_result(unsure = "job_seconds_ratio", reported = reported)
  } else {
    sector_result(reported = reported)
  }
}

# ---- memory, completeness, search --------------------------------------------------------------------------------------------------

# The bound on the peak memory of the whole process, in every phase that reported (plan 0038 Amendment 1, A2).
sector_memory <- function(tab, n_expected, cfg) {
  peaks <- c(pilot_num(tab$peak_rss_bytes)[!is.na(tab$n_stars)],
             pilot_num(tab$upload_peak_rss_bytes)[!is.na(tab$upload_status)],
             pilot_num(tab$readback_peak_rss_bytes)[!is.na(tab$readback_state)])
  limit <- cfg$pilot_rss_max_gb * PILOT_BYTES_PER_GB
  known <- peaks[!is.na(peaks)]
  fail <- if (any(known > limit)) "peak_memory_over" else character()
  unsure <- character()
  if (length(peaks) == 0L) unsure <- c(unsure, "no_phase_reported") else if (length(known) < length(peaks)) unsure <- c(unsure, "peak_not_recorded")
  if (sector_jobs_missing(tab, n_expected)) unsure <- c(unsure, "jobs_missing")
  sector_result(fail, unsure, max_peak_bytes = pilot_max_or_na(peaks), limit_bytes = limit)
}

# Every expected job reported, uploaded, listed and read back. Computed over the accepted attempts: a job counts when any of its
# attempts passed everything (a re-run that was accepted cures the first attempt, which stays on record in `cured_by_rerun`).
sector_completeness <- function(tab, jobs) {
  jobs <- as.integer(jobs)
  ok_up <- c("uploaded", "already_on_hub")
  bad_up <- c("upload_failed", "listing_mismatch")
  per_job <- vapply(jobs, function(j) {
    r <- tab[tab$job == j, , drop = FALSE]
    if (nrow(r) == 0L) {
      return("missing")
    }
    ok <- r$upload_status %in% ok_up & r$readback_state %in% "PASS"
    bad <- r$upload_status %in% bad_up | r$readback_state %in% "FAIL"
    if (any(ok) && any(bad)) "cured" else if (any(ok)) "ok" else if (any(bad)) "fail" else "unsure"
  }, character(1))
  fail <- if (any(per_job == "fail")) "upload_or_readback_failed" else character()
  unsure <- c(if (any(per_job == "missing")) "job_not_reported", if (any(per_job == "unsure")) "not_decided")
  sector_result(fail, unsure, cured_by_rerun = jobs[per_job == "cured"])
}

# The stars whose search raised an error, of the stars the search handled: FAIL at the bound or over it, also with a job missing.
sector_search_errors <- function(tab, n_expected, cfg) {
  comp <- sector_comp(tab)
  fail <- character()
  unsure <- character()
  share <- NA_real_
  if (nrow(comp) == 0L) {
    unsure <- "no_compute_line"
  } else {
    ok_n <- pilot_num(comp$n_search_ok)
    err_n <- pilot_num(comp$n_search_error)
    handled <- sum(ok_n, na.rm = TRUE) + sum(err_n, na.rm = TRUE)
    if (anyNA(ok_n) || anyNA(err_n)) unsure <- c(unsure, "search_counts_missing")
    if (handled == 0) {
      unsure <- c(unsure, "nothing_searched")
    } else {
      share <- sum(err_n, na.rm = TRUE) / handled
      if (!share < cfg$pilot_search_error_max_share) fail <- "search_error_share"
    }
  }
  if (sector_jobs_missing(tab, n_expected)) unsure <- c(unsure, "jobs_missing")
  sector_result(fail, unsure, share = share)
}

# The rest-of-sector gate: every usable star was either searched or counted as a search error, in every job (usable = search rows + search errors).
sector_search_accounting <- function(tab, n_expected) {
  comp <- sector_comp(tab)
  fail <- character()
  unsure <- character()
  if (nrow(comp) == 0L) {
    unsure <- "no_compute_line"
  } else {
    # a table with the results counts: the usable stars against the search rows (a too_few_points star has a row but is in neither count),
    # each unit judged by its accepted attempt (a first attempt that never uploaded has no results line and is cured by its re-run)
    has_results <- "results_n_searched" %in% names(comp)
    if (has_results) comp <- sector_comp(sector_judged_rows(tab))
    usable <- pilot_num(comp$n_usable)
    handled <- if (has_results) pilot_num(comp$results_n_searched) else pilot_num(comp$n_search_ok) + pilot_num(comp$n_search_error)
    if (anyNA(usable) || anyNA(handled)) unsure <- c(unsure, "search_counts_missing")
    if (any(usable != handled, na.rm = TRUE)) fail <- "search_accounting_mismatch"
  }
  if (sector_jobs_missing(tab, n_expected)) unsure <- c(unsure, "jobs_missing")
  sector_result(fail, unsure)
}

# ---- the reading of one chunk and the gates -----------------------------------------------------------------------------------------

# The rules every chunk is read by (item 6, item 4 commits, item 7, item 8, memory, completeness, search errors) over the chunk's jobs,
# one part each. `baseline` is list(fetch_seconds, job_seconds) from sector_baseline().
sector_chunk_reading <- function(tab, jobs, baseline, cfg) {
  sector_combine(sector_chunk_results(tab, jobs, baseline, cfg))
}

# The seven parts of that reading, one result each (outcome, reason class and the figures the part reports), before they are combined:
# the recorder (scripts/record_sector_gate.R) writes the figures next to the outcomes.
sector_chunk_results <- function(tab, jobs, baseline, cfg) {
  t <- tab[tab$job %in% jobs, , drop = FALSE]
  n <- length(jobs)
  parts <- list(
    item6_mast = sector_item6(t, n, baseline$fetch_seconds, cfg),
    item4_commits = sector_item4_commits(t, n, cfg),
    item7_nix_start = sector_item7_gate(t, cfg),
    item8_job_seconds = sector_item8(t, baseline$job_seconds, cfg),
    memory = sector_memory(t, n, cfg),
    completeness = sector_completeness(t, jobs),
    search_errors = sector_search_errors(t, n, cfg)
  )
  # plan 0053: the results rule only for a table that carries the counts of the results check (stages run from now on); the stage 1
  # tables recorded before keep their seven parts, so --check reproduces them
  if (all(paste0("results_", SECTOR_RESULT_COUNTS) %in% names(t))) {
    parts$results <- sector_results_check(t, n)
  }
  parts
}

# The results rule (plan 0053): every unit stored a status row for each assigned star and a search row for each usable star. FAIL when
# any count of the check is above 0 in any unit (the counts named); INDETERMINATE when a unit did not report or a count is unknown, or
# a unit is missing, or a star the fill fetched again was not ok; PASS otherwise. The counts n_assigned, n_usable and n_searched are
# information and decide nothing. Each unit is judged by its accepted attempt (sector_judged_rows()): a re-run cures the first attempt,
# which stays on record in the table.
sector_results_check <- function(tab, n_expected) {
  cols <- paste0("results_", SECTOR_RESULT_FAIL_COUNTS)
  if (nrow(tab) == 0L) {
    return(sector_result(unsure = "no_jobs"))
  }
  tab <- sector_judged_rows(tab)
  v <- as.matrix(tab[, cols, drop = FALSE])
  storage.mode(v) <- "numeric"
  fail <- SECTOR_RESULT_FAIL_COUNTS[colSums(!is.na(v) & v > 0) > 0L]
  unsure <- character()
  if (anyNA(v)) unsure <- c(unsure, "counts_unknown")
  if ("unit_state" %in% names(tab) && any(tab$unit_state != "reported", na.rm = TRUE)) unsure <- c(unsure, "unit_not_reported")
  if ("fill_state" %in% names(tab) && any(tab$fill_state %in% "indeterminate")) unsure <- c(unsure, "refetch_not_ok")
  if (length(unique(tab$job)) < n_expected) unsure <- c(unsure, "jobs_missing")
  sector_result(fail, unsure)
}

# The reading between two chunks: the chunk's reading and the running size projection. PASS lets the next chunk be dispatched; any
# other outcome waits for the owner's written GO that names the INDETERMINATE reason or the failure.
sector_between_chunks <- function(chunk, size) {
  r <- sector_combine(list(chunk = chunk, size = size))
  r$next_step <- switch(r$outcome, PASS = "dispatch_next", FAIL = "owner_go_naming_failure", INDETERMINATE = "owner_go_naming_indeterminate")
  r
}

# The one-detector gate: the chunk reading and the size projection.
sector_gate_one_detector <- function(chunk, size) sector_combine(list(chunk = chunk, size = size))

# The one-camera gate: the same, item 1 recomputed (the wall time against W) and item 3 (a partial reading is neither a pass nor a block).
sector_gate_one_camera <- function(chunk, size, item1, item3) {
  sector_combine(list(chunk = chunk, size = size, item1 = item1, item3 = item3), allow = "PARTIAL")
}

# The rest-of-sector gate: every chunk's reading, item 3 in full, the size over measured bytes, the manifest, the non-ok share, the search errors and
# the search accounting.
sector_gate_rest_of_sector <- function(chunks, item3, size, manifest, nonok, search_errors, accounting) {
  if (length(chunks) == 0L) {
    cli::cli_abort("The rest-of-sector gate needs the reading of at least one chunk.")
  }
  names(chunks) <- paste0("chunk", seq_along(chunks))
  sector_combine(c(chunks, list(item3 = item3, size = size, manifest = manifest, nonok = nonok, search_errors = search_errors,
                                search_accounting = accounting)))
}

# ---- item 1 and the held number --------------------------------------------------------------------------------------------------

# The number of jobs that run at once, from the held inputs (the account's limit and what is kept back; neither is written in this
# repository). `p` is list(state, limit, reserve, limit_incomplete). NA slots with a reason that carries no number.
sector_parallel_slots <- function(p) {
  num <- function(x) is.numeric(x) && length(x) == 1L && !is.na(x)
  if (!identical(p$state, "ok")) {
    return(list(slots = NA_real_, reason_class = if (identical(p$state, "absent")) "held_input_absent" else "held_input_unreadable"))
  }
  if (isTRUE(p$limit_incomplete)) {
    return(list(slots = NA_real_, reason_class = "held_input_incomplete"))
  }
  if (!num(p$limit)) {
    return(list(slots = NA_real_, reason_class = "held_limit_not_recorded"))
  }
  if (!num(p$reserve)) {
    return(list(slots = NA_real_, reason_class = "held_reserve_not_recorded"))
  }
  if (p$reserve >= p$limit) {
    return(list(slots = NA_real_, reason_class = "held_reserve_not_below_limit"))
  }
  list(slots = p$limit - p$reserve, reason_class = "ok")
}

# Item 1 at the one-camera gate (plan 0054): the wall time of every start of the sector against W. `held` is what sector_parallel_slots() returns;
# `starts` the runner jobs of each start (sector_item1_starts()); `round_s` the seconds of one round, the median first-run full runner job plus its
# start-up (sector_item1_round_seconds(), `round_why` its reason when it is NA). The jobs at once are the smaller of the dispatch cap
# (sector_max_runner_jobs) and the held number; a start of n runner jobs takes ceiling(n / jobs at once) rounds. `private` holds the figures that
# depend on the held number (not for the public record); the public fields say only AT_MOST_W, ABOVE_W or NOT_DECIDED.
sector_item1_one_camera_gate <- function(held, cfg, starts, round_s, round_why = "job_seconds_missing") {
  num <- function(x) is.numeric(x) && length(x) == 1L && !is.na(x)
  w <- cfg$sector_wall_budget_hours
  cap <- cfg$sector_max_runner_jobs
  slots_ok <- is.list(held) && num(held$slots) && held$slots >= 1
  held_why <- if (is.list(held) && is.character(held$reason_class) && !identical(held$reason_class, "ok")) held$reason_class else "parallel_not_recorded"
  unsure <- c(if (!slots_ok) held_why, if (!num(cap) || cap < 1) "cap_not_recorded", if (!num(w)) "wall_budget_not_recorded",
              if (length(starts) == 0L || anyNA(starts) || any(starts < 1)) "starts_not_known", if (!num(round_s)) round_why)
  if (length(unsure) > 0L) {
    r <- sector_result(unsure = unsure)
    return(c(r, list(time_vs_W = "NOT_DECIDED", private = list(hours = NA_real_, jobs_at_once = NA_real_, rounds = NA_real_))))
  }
  at_once <- min(cap, held$slots)
  rounds <- sum(ceiling(starts / at_once))
  hours <- rounds * round_s / 3600
  r <- if (hours <= w) sector_result() else sector_result(fail = "wall_over_W")
  c(r, list(time_vs_W = if (hours <= w) "AT_MOST_W" else "ABOVE_W", private = list(hours = hours, jobs_at_once = at_once, rounds = rounds)))
}

# The record that goes into the public repository: everything except the `private` fields.
sector_public_view <- function(x) x[setdiff(names(x), "private")]

# ---- item 3: the index and the structure ---------------------------------------------------------------------------------------------

# One reading of the index file: `seconds` to read one star through it, `state` one of read, read_error (the Hub answered and the read
# raised an error: a failed read), not_built, hub_unreachable or hub_429 (it could not be made, or the Hub refused: not decided). PASS under the
# target, FAIL at it or over it.
sector_index_reading <- function(seconds, state, cfg) {
  if (!is.character(state) || length(state) != 1L || !state %in% SECTOR_READING_STATES) {
    cli::cli_abort("The reading {.arg state} must be one of {.val {SECTOR_READING_STATES}}.")
  }
  if (state == "read_error") {
    return(sector_result(fail = "index_read_error"))
  }
  if (state != "read" || !is.numeric(seconds) || length(seconds) != 1L || is.na(seconds)) {
    return(sector_result(unsure = if (state == "read") "index_time_not_recorded" else paste0("index_", state)))
  }
  if (seconds < cfg$sector_index_read_target_s) sector_result() else sector_result(fail = "index_read_over_target")
}

# A column of a readings table as numbers: text that is not a number is NA (an unreadable value is never a number, and never an error here:
# the reading is then INDETERMINATE).
sector_reading_num <- function(x) {
  if (is.numeric(x)) {
    return(as.numeric(x))
  }
  txt <- trimws(as.character(x))
  ok <- !is.na(txt) & grepl("^[-+]?[0-9]+([.][0-9]+)?([eE][-+]?[0-9]+)?$", txt)
  out <- rep(NA_real_, length(txt))
  out[ok] <- as.numeric(txt[ok])
  out
}

# The rounds of one reading (plan 0054; five, the setting cfg$sector_index_rounds): PASS only if every round was read under the target with the
# star's own number of rows; FAIL if any round took the target or more, was a failed read (read_error) or returned a number of rows that is not
# the star's; otherwise INDETERMINATE (a round the Hub did not answer, a missing time or count, or fewer or more rounds than the setting). A
# measured failure outranks what is missing. `extra_unsure` adds reason classes that leave a reading undecided (not a failure).
sector_index_five_rounds <- function(rounds, cfg, extra_unsure = character()) {
  if (!is.data.frame(rounds) || !all(c("round", "seconds", "state", "n_points", "n_expected") %in% names(rounds))) {
    return(sector_result(unsure = "readings_unreadable"))
  }
  st <- as.character(rounds$state)
  secs <- sector_reading_num(rounds$seconds)
  got <- sector_reading_num(rounds$n_points)
  want <- sector_reading_num(rounds$n_expected)
  read <- st %in% "read"
  fail <- c(if (any(st %in% "read_error")) "index_read_error", if (any(read & !is.na(secs) & secs >= cfg$sector_index_read_target_s)) "index_read_over_target",
            if (any(read & !is.na(got) & !is.na(want) & got != want)) "index_points_mismatch")
  hub <- setdiff(unique(st[!is.na(st) & st %in% setdiff(SECTOR_READING_STATES, c("read", "read_error"))]), character())
  unsure <- c(if (any(read & is.na(secs))) "index_time_not_recorded", if (any(read & (is.na(got) | is.na(want)))) "index_points_not_recorded",
              if (length(hub) > 0L) paste0("index_", hub), if (any(is.na(st) | !st %in% SECTOR_READING_STATES)) "index_state_unknown",
              if (!identical(sort(sector_reading_num(rounds$round)), as.numeric(seq_len(cfg$sector_index_rounds)))) "rounds_not_five", extra_unsure)
  sector_result(fail, unsure)
}

# The readings table of one stage (plan 0054; the shared format of SECTOR_READING_COLUMNS) as the three readings item 3 needs: the structure
# rows (one row per check, state = the check, value = its outcome), the index read and the size test (the rounds of cfg$sector_index_rounds
# each). A table that is absent or not in the format is INDETERMINATE for every reading, with a reason class of its own; a row of another stage
# is not this stage's; a reading with no rows was not made. When every round of both readings was read, the rounds must be of different units
# (plan 0054: no light-curve file is read twice); a unit twice, or a unit not recorded, leaves both readings INDETERMINATE (reason class
# readings_units_not_distinct) unless a measured FAIL outranks it. Returns list(structural, index, size_test), each with `outcome` and `reason_class`.
sector_judge_readings <- function(readings, stage, cfg) {
  all_unsure <- function(why) {
    r <- sector_result(unsure = why)
    list(structural = r, index = r, size_test = r)
  }
  if (is.null(readings)) {
    return(all_unsure("readings_not_recorded"))
  }
  if (!is.data.frame(readings) || !all(SECTOR_READING_COLUMNS %in% names(readings))) {
    return(all_unsure("readings_unreadable"))
  }
  rows <- readings[as.character(readings$stage) %in% stage, , drop = FALSE]
  timed <- rows[as.character(rows$reading) %in% c("index", "size_test"), , drop = FALSE]
  units <- sector_reading_num(timed$unit)
  all_read <- nrow(timed) == 2L * cfg$sector_index_rounds && all(as.character(timed$state) %in% "read")
  not_distinct <- if (all_read && (anyNA(units) || anyDuplicated(units) > 0L)) "readings_units_not_distinct" else character()
  rounds_of <- function(kind) {
    at <- rows[as.character(rows$reading) %in% kind, , drop = FALSE]
    if (nrow(at) == 0L) sector_result(unsure = "reading_not_made") else sector_index_five_rounds(at, cfg, not_distinct)
  }
  struct <- rows[as.character(rows$reading) %in% "structure", , drop = FALSE]
  value <- vapply(SECTOR_STRUCTURE_CHECKS, function(chk) {
    at <- which(as.character(struct$state) == chk)
    v <- if (length(at) == 1L) as.character(struct$value[at]) else NA_character_
    if (!is.na(v) && v %in% SECTOR_OUTCOMES) v else "NOT_RECORDED"
  }, character(1))
  structural <- sector_result(names(value)[value == "FAIL"], c(names(value)[value == "INDETERMINATE"], if (any(value == "NOT_RECORDED")) paste0(names(value)[value == "NOT_RECORDED"], "_not_recorded")))
  structural$checks <- value
  list(structural = structural, index = rounds_of("index"), size_test = rounds_of("size_test"))
}

# The most entries any folder of `paths` holds directly (files and sub-folders).
sector_max_folder_entries <- function(paths) {
  if (length(paths) == 0L) {
    return(0L)
  }
  comps <- strsplit(paths, "/", fixed = TRUE)
  depth <- lengths(comps)
  pairs <- lapply(seq_len(max(depth) - 1L), function(d) {
    keep <- depth > d
    if (!any(keep)) {
      return(NULL)
    }
    data.frame(folder = vapply(comps[keep], function(x) paste(x[seq_len(d)], collapse = "/"), character(1)),
               child = vapply(comps[keep], function(x) x[d + 1L], character(1)), stringsAsFactors = FALSE)
  })
  pairs <- unique(do.call(rbind, pairs))
  if (is.null(pairs) || nrow(pairs) == 0L) 0L else max(table(pairs$folder))
}

# The structural checks of item 3: every planned path inside the sector prefix, no path planned twice, exactly one accepted copy of
# each job, and no folder with as many entries as the host's limit (a listing that could not be read leaves that check
# INDETERMINATE).
sector_structural_checks <- function(planned, prefix, accepted, jobs, listing, cfg) {
  inside <- all(startsWith(planned, paste0(prefix, "/")))
  unique_paths <- anyDuplicated(planned) == 0L
  once <- !anyDuplicated(accepted$job) && setequal(accepted$job, jobs)
  folder <- if (is.data.frame(listing) && "path" %in% names(listing)) {
    if (sector_max_folder_entries(listing$path) < cfg$sector_hf_folder_max_entries) "PASS" else "FAIL"
  } else {
    "INDETERMINATE"
  }
  checks <- c(inside_prefix = if (inside) "PASS" else "FAIL", unique_paths = if (unique_paths) "PASS" else "FAIL",
              one_accepted_copy = if (once) "PASS" else "FAIL", folder_entries = folder)
  r <- sector_result(names(checks)[checks == "FAIL"], names(checks)[checks == "INDETERMINATE"])
  r$checks <- checks
  r
}

# Item 3 at a gate, named by its stage key (`stages` holds the three keys in order). The one-camera gate: the structural checks and two partial readings (the
# index read and the size test); never a PASS, at best PARTIAL. The rest-of-sector gate: the structural checks and the full-size reading; PASS or not. A reading that was not made is INDETERMINATE.
sector_item3 <- function(gate, structural, partial = NULL, partial_size = NULL, full = NULL, stages) {
  if (!is.character(gate) || length(gate) != 1L || !gate %in% stages[2:3]) {
    cli::cli_abort("The {.arg gate} must be {.val {stages[2L]}} or {.val {stages[3L]}} (the stage keys, CONFIG_SECTOR$sector_stage_keys, passed as {.arg stages}).")
  }
  not_made <- list(outcome = "INDETERMINATE", reason_class = "reading_not_made")
  parts <- if (gate == stages[2L]) {
    list(structural = structural, partial_reading = partial %||% not_made, partial_size = partial_size %||% not_made)
  } else {
    list(structural = structural, full_reading = full %||% not_made)
  }
  r <- sector_combine(parts)
  if (gate == stages[2L] && r$outcome == "PASS") {
    r$outcome <- "PARTIAL"
    r$reason_class <- "partial"
  }
  r
}

# The manifest rows (`ids`, the tic_id of every accepted copy) against the stars expected (tic_id, job_done: whether the star's shard
# job reported). A star twice or a row for a star not expected is FAIL; a star with no row whose job reported is FAIL, and with its job
# not reported INDETERMINATE.
sector_manifest_check <- function(ids, expected) {
  if (nrow(expected) == 0L) {
    return(sector_result(unsure = "nothing_to_check"))
  }
  fail <- c(if (anyDuplicated(ids) > 0L) "star_twice", if (length(setdiff(ids, expected$tic_id)) > 0L) "star_not_expected")
  absent <- setdiff(expected$tic_id, ids)
  done <- expected$job_done[match(absent, expected$tic_id)]
  fail <- c(fail, if (any(done %in% TRUE)) "star_missing")
  unsure <- if (any(!done %in% TRUE)) "star_missing_job_not_reported" else character()
  sector_result(fail, unsure)
}

# ---- the baseline and gate 1 ---------------------------------------------------------------------------------------------------------

# The two figures the sector compares with, derived from committed tables: the laptop's median fetch seconds per shard branch, and the
# pilot's median job seconds (its verdict table, the row job_seconds_median).
sector_baseline <- function(branches, verdict) {
  if (!"seconds" %in% names(branches)) {
    cli::cli_abort("The baseline table lacks the column {.field seconds}.")
  }
  if (!all(c("check", "value") %in% names(verdict)) || sum(verdict$check == "job_seconds_median") != 1L) {
    cli::cli_abort("The pilot verdict table needs exactly one {.val job_seconds_median} row with a {.field value}.")
  }
  list(fetch_seconds = stats::median(branches$seconds), job_seconds = as.numeric(verdict$value[verdict$check == "job_seconds_median"]))
}

# Gate 1 (the tests): per test file the counts of the red run (before any code) and of the green run. FAIL when a green file has a
# failure or error, or a file was never seen failing; INDETERMINATE when a record is missing, unreadable, or a green file ran no test.
sector_gate1 <- function(red, green) {
  cols <- c("file", "passed", "failed", "skipped", "error")
  readable <- function(d) is.data.frame(d) && all(cols %in% names(d)) && nrow(d) > 0L
  if (!readable(red) || !readable(green)) {
    return(sector_result(unsure = "record_missing_or_unreadable"))
  }
  fail <- character()
  unsure <- character()
  for (f in green$file) {
    g <- green[green$file == f, , drop = FALSE][1L, ]
    r <- red[red$file == f, , drop = FALSE]
    if (g$failed + g$error > 0) fail <- c(fail, "green_has_failure")
    if (nrow(r) == 0L) unsure <- c(unsure, "no_red_record") else if (r$failed[1L] + r$error[1L] == 0) fail <- c(fail, "never_seen_red")
    if (g$passed == 0 && g$failed + g$error == 0) unsure <- c(unsure, "green_ran_no_test")
  }
  sector_result(fail, unsure)
}
