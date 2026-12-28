# Plan 0054 (GitHub #85): the closing of the one-camera stage. The stage is recorded one chunk at a time (R/sector_record.R); closing reads the
# committed tables of every chunk and judges the stage as a whole: every chunk's own reading, every unit accepted, the size rule over
# everything stored in the account, item 3 from the readings table (plans/sector_<stage key>_readings.csv, the shared format of
# SECTOR_READING_COLUMNS, written by scripts/time_star_index.R) and item 1, the wall time of every start of the sector against W. Nothing is
# typed: the readings are a committed table and item 1 is computed from the committed job tables and the job list. The table is judged only if
# it is well formed by the check of the script that writes it (sector_index_readings_check()); one that is not is `readings_unreadable`, and
# counts as an absent input.
# Item 1 starts over all three stages: every chunk of the job list is one start, a start of n runner jobs takes ceiling(n / jobs at once)
# rounds, and one round takes the median first-run full runner job plus its start-up, the wait in the queue included (sector_item1_round_seconds(); plan 0053
# item 7 and the owner's decision of 2026-12-26). The jobs at once come from
# the held number (the account's allowance, kept in one untracked file and never written to a tracked file, a message or a test snapshot): the
# smaller of the dispatch cap and what the held number leaves. The closing reports the hours the stage-2 starts really took, and that scaled to
# all units, as figures that are not judged.
# No function here reads CONFIG or the untracked file: the settings arrive in `ctx` (`ctx$held` is what sector_read_inputs() returned, read by the
# script) and in `cfg`.

SECTOR_ITEM1_FIELDS <- c("stage", "outcome", "reason_class", "time_vs_W", "read_date")
SECTOR_TIME_COLUMNS <- c("started_utc", "finished_utc", "upload_finished_utc", "readback_finished_utc")

# The three committed tables of a closed stage: plans/sector_<stage key>_close_gate.csv (each part's outcome and the figures it reports),
# plans/sector_<stage key>_item1.csv (one row: item 1's outcome, its reason class, its time against W and the date it was read) and the
# readings table the closing reads, plans/sector_<stage key>_readings.csv. Stops on a stage that is not one of the stage keys.
sector_close_paths <- function(stage, dir, stages) {
  if (!is.character(stage) || length(stage) != 1L || is.na(stage) || !stage %in% stages) {
    cli::cli_abort("The {.arg stage} must be one of the stage keys {.val {stages}}.")
  }
  stats::setNames(file.path(dir, sprintf("sector_%s_%s.csv", stage, c("close_gate", "item1", "readings"))), c("gate", "item1", "readings"))
}

# ---- item 1: starts, first runs, the median round, the hours the starts took ------------------------------------------------------------

# The starts of the whole job list: one row for every chunk of every stage (columns stage, chunk) with its units and the runner jobs it needs,
# ceiling(units / per_job). `per_job` is the units of one runner job (sector_shards_per_job).
sector_item1_starts <- function(job_list, per_job) {
  if (!is.data.frame(job_list) || !all(c("stage", "chunk") %in% names(job_list))) {
    cli::cli_abort("The job list needs the columns {.field stage} and {.field chunk}.")
  }
  key <- paste(job_list$stage, job_list$chunk, sep = "\r")
  first <- !duplicated(key)
  units <- as.integer(table(factor(key, levels = unique(key))))
  data.frame(stage = as.character(job_list$stage[first]), chunk = job_list$chunk[first], units = units,
             runner_jobs = as.integer(ceiling(units / per_job)), stringsAsFactors = FALSE)
}

# The runner jobs of a job table with the first runs marked. Every attempt counts (a re-run unit's seconds stay in the job that first ran it).
# How a first run is known: a unit's first label is the label whose rows hold the earliest time (the earliest of the times the table records for
# the label's rows); a unit with one label has that label whatever the times are, and a unit whose labels have no known order (a label with no
# time, or two with the same earliest time) has no known first label. A runner job is a first run (`first`) when every unit in it has the job's
# label as its first label, not a first run when one has another, and not known (NA) otherwise. `full` is a job of `per_job` units.
# Columns: label, runner_job, n_units, job_seconds, startup_seconds (wait, restore and build), startup_no_wait_seconds, first, full.
sector_first_run_jobs <- function(tab, per_job) {
  jobs <- sector_runner_jobs(tab, judged = FALSE)
  stamp <- do.call(cbind, lapply(intersect(SECTOR_TIME_COLUMNS, names(tab)), function(k) as.numeric(sector_time(as.character(tab[[k]])))))
  row_time <- if (is.null(stamp)) rep(NA_real_, nrow(tab)) else apply(stamp, 1L, function(r) if (all(is.na(r))) NA_real_ else min(r, na.rm = TRUE))
  label <- as.character(tab$label)
  label_time <- vapply(split(row_time, label), function(x) if (all(is.na(x))) NA_real_ else min(x, na.rm = TRUE), numeric(1))
  first_label <- vapply(unique(tab$job), function(u) {
    labs <- unique(label[tab$job == u])
    if (length(labs) == 1L) {
      return(labs)
    }
    when <- label_time[labs]
    ord <- order(when)
    if (anyNA(when) || when[ord[1L]] == when[ord[2L]]) NA_character_ else labs[ord[1L]]
  }, character(1))
  names(first_label) <- unique(tab$job)
  jobs$first <- vapply(seq_len(nrow(jobs)), function(i) {
    if (is.na(jobs$runner_job[i])) {
      return(NA)
    }
    units <- unique(tab$job[label == jobs$label[i] & tab$runner_job %in% jobs$runner_job[i]])
    fl <- first_label[as.character(units)]
    if (any(!is.na(fl) & fl != jobs$label[i])) FALSE else if (anyNA(fl)) NA else TRUE
  }, logical(1))
  jobs$full <- !is.na(jobs$runner_job) & jobs$n_units == per_job
  jobs
}

# One round of item 1: the median over the first runs of full runner jobs of the job's seconds plus its start-up (the wait for a runner, the
# cache restore and the shell build: plan 0053 item 7 counts the wait in the queue as part of the start-up), pooled over the tables of `tab`.
# Returns list(seconds, n_jobs, reason_class);
# NA seconds with a reason class when the table is not of runner jobs (not_batch_table), no first run is known for a full job (first_run_not_known),
# there is no full first job (no_full_first_job), a job's seconds are unknown (job_seconds_missing) or its start-up is not recorded
# (startup_not_recorded). A partial set is never a median: one unknown job makes it unknown.
sector_item1_round_seconds <- function(tab, per_job) {
  none <- function(why) list(seconds = NA_real_, n_jobs = 0L, reason_class = why)
  if (!is.data.frame(tab) || !all(c("runner_job", "label", "job") %in% names(tab)) || nrow(tab) == 0L) {
    return(none("not_batch_table"))
  }
  j <- sector_first_run_jobs(tab, per_job)
  if (any(j$full & is.na(j$first))) {
    return(none("first_run_not_known"))
  }
  use <- j[j$full & j$first %in% TRUE, , drop = FALSE]
  if (nrow(use) == 0L) {
    return(none("no_full_first_job"))
  }
  if (anyNA(use$job_seconds)) {
    return(none("job_seconds_missing"))
  }
  if (anyNA(use$startup_seconds)) {
    return(none("startup_not_recorded"))
  }
  list(seconds = stats::median(use$job_seconds + use$startup_seconds), n_jobs = nrow(use), reason_class = "ok")
}

# The hours the starts of a stage really took, from the times its job table records: for every label (one dispatch, one start) the span from the
# creation of its first runner job to the end of its last, summed over the labels. A job ends at the latest of its read-back, upload and
# compute-finish times. A job's creation is, best first: the earliest unit start minus the job's start-up and its own setup (basis `started_utc`);
# else its end minus its seconds and start-up (`job_seconds`); else the earliest time the job has at all (`first_time`, later than the real
# start, so the hours read low). Returns list(hours, basis): the least exact basis used, NA hours (and NA basis) when a job has no end or
# no start. Only the public time columns are read.
sector_start_spans <- function(tab) {
  none <- list(hours = NA_real_, basis = NA_character_)
  if (!is.data.frame(tab) || nrow(tab) == 0L || !all(c("label", "runner_job", "job") %in% names(tab))) {
    return(none)
  }
  rows <- tab[!is.na(tab$runner_job), , drop = FALSE]
  if (nrow(rows) == 0L) {
    return(none)
  }
  at_time <- function(k) if (k %in% names(rows)) as.numeric(sector_time(as.character(rows[[k]]))) else rep(NA_real_, nrow(rows))
  started <- at_time("started_utc")
  ended <- cbind(at_time("finished_utc"), at_time("upload_finished_utc"), at_time("readback_finished_utc"))
  setup <- if ("batch_setup_seconds" %in% names(rows)) pilot_num(rows$batch_setup_seconds) else rep(NA_real_, nrow(rows))
  jobs <- sector_runner_jobs(rows, judged = FALSE)
  key <- paste(rows$label, rows$runner_job, sep = "\r")
  basis_names <- c("started_utc", "job_seconds", "first_time")
  known <- function(x) length(x) == 1L && !is.na(x)
  least <- function(x) if (all(is.na(x))) NA_real_ else min(x, na.rm = TRUE)
  per_job_span <- lapply(seq_len(nrow(jobs)), function(i) {
    at <- which(key == paste(jobs$label[i], jobs$runner_job[i], sep = "\r"))
    end <- if (all(is.na(ended[at, ]))) NA_real_ else max(ended[at, ], na.rm = TRUE)
    first_start <- least(started[at])
    if (known(first_start) && known(jobs$startup_seconds[i]) && known(setup[at[1L]])) {
      return(list(label = jobs$label[i], start = first_start - jobs$startup_seconds[i] - setup[at[1L]], end = end, basis = 1L))
    }
    if (known(end) && known(jobs$job_seconds[i]) && known(jobs$startup_seconds[i])) {
      return(list(label = jobs$label[i], start = end - jobs$job_seconds[i] - jobs$startup_seconds[i], end = end, basis = 2L))
    }
    list(label = jobs$label[i], start = least(c(started[at], ended[at, ])), end = end, basis = 3L)
  })
  label <- vapply(per_job_span, function(p) p$label, character(1))
  start <- vapply(per_job_span, function(p) p$start, numeric(1))
  end <- vapply(per_job_span, function(p) p$end, numeric(1))
  if (anyNA(start) || anyNA(end)) {
    return(none)
  }
  seconds <- vapply(unique(label), function(l) max(end[label == l]) - min(start[label == l]), numeric(1))
  list(hours = sum(seconds) / 3600, basis = basis_names[max(vapply(per_job_span, function(p) p$basis, integer(1)))])
}

# ---- the closing -----------------------------------------------------------------------------------------------------------------------

# The readings table of a closed stage and what can be made of it: list(table, state). `state` is "absent" (no file; table NULL), "unusable" (the
# file is there but cannot be read, or is not well formed by the check of the script that wrote it, sector_index_readings_check() with `rounds`
# rounds; the table is then an empty data frame, which the judge reads as readings_unreadable) or "ok".
sector_close_read_readings <- function(path, rounds) {
  if (!file.exists(path)) {
    return(list(table = NULL, state = "absent"))
  }
  tab <- tryCatch(sector_index_readings_read(path), error = function(e) NULL)
  if (!is.null(tab) && identical(sector_index_readings_check(tab, rounds)$outcome, "PASS")) {
    return(list(table = tab, state = "ok"))
  }
  list(table = data.frame(), state = "unusable")
}

# The largest read time (a number) of the rounds of reading `kind` that were read (state "read"); a round the Hub refused or could not be reached
# for has no time and is left out. NA when no round was read, or when a round that was read has no time.
sector_close_max_seconds <- function(readings, kind) {
  if (!is.data.frame(readings) || !all(c("reading", "seconds", "state") %in% names(readings))) {
    return(NA_real_)
  }
  s <- sector_reading_num(readings$seconds[readings$reading %in% kind & readings$state %in% "read"])
  if (length(s) == 0L || anyNA(s)) NA_real_ else max(s)
}

# Close (or check the closing of) a stage. `opts` is sector_record_args() with mode "close" (and `check`); `ctx` is the recorder's context plus
# `held` (what sector_read_inputs() returned, or NULL when it was not read); `inputs` and `job_list` are those of sector_record_main(), and
# `recheck(k)` is its --check of chunk k (passed in, so the two functions do not call each other).
# Record mode writes the gate table and the item 1 row, refuses to overwrite either (exit 2), and writes nothing while an input is missing or
# cannot be used: a chunk table, the readings table (absent, or there and unusable), or a held input that cannot give the number. Then the exit
# is always 3 and the parts are named, also when another part is a measured FAIL (that part and the outcome are still printed): the stage was
# not recorded, so it is not decided. A dry run prints and writes nothing and keeps the outcome's own exit code. A measurement that was made
# and not decided (the Hub unreachable, HTTP 429) is not a missing input: it is recorded. It appends nothing to the run log: no dispatch is read here. Check mode reads the committed tables and recomputes the gate
# table from the committed chunk tables, the readings and item 1's committed row (so the answer is the same with and without the untracked
# file); where the file can be read it also recomputes item 1 and exits 1 when its row differs. A missing table is exit 3.
sector_close_main <- function(opts, ctx, inputs, job_list, recheck, now = Sys.time()) {
  done <- function(exit, outcome, reason, msg = "", table = NULL) {
    cat(if (nzchar(msg)) paste0(msg, "\n"))
    list(exit = exit, outcome = outcome, reason_class = reason, message = msg, table = table)
  }
  stage <- opts$stage
  stages <- ctx$stages
  cfg <- ctx$cfg
  paths <- sector_close_paths(stage, ctx$out_dir, stages)
  units <- job_list[job_list$stage == stage, , drop = FALSE]
  n_chunks <- max(units$chunk)
  chunk_paths <- lapply(seq_len(n_chunks), function(k) sector_record_paths(stage, ctx$out_dir, stages, chunk = k))
  held <- if (is.list(ctx$held)) ctx$held else list(state = "absent")
  slots <- sector_parallel_slots(held)
  check <- isTRUE(opts$check)

  # a table of the closing that is needed to read it again, in check mode
  if (check) {
    need <- c(paths[["gate"]], paths[["item1"]], paths[["readings"]], unlist(chunk_paths))
    if (!all(file.exists(need))) {
      return(done(3L, "INDETERMINATE", "table_absent", paste0("a committed table is absent: ", paste(basename(need[!file.exists(need)]), collapse = ", "))))
    }
  } else if (!opts$dry_run && any(file.exists(paths[c("gate", "item1")]))) {
    return(done(2L, NA_character_, "table_exists", paste0("refusing to overwrite ", paste(basename(paths[c("gate", "item1")][file.exists(paths[c("gate", "item1")])]), collapse = ", "),
                                                          ": a stage is closed once; a later reading is a new, dated table")))
  }

  # every chunk: its own gate as committed, checked against its committed jobs table
  tabs <- list()
  chunk_parts <- list()
  for (k in seq_len(n_chunks)) {
    p <- chunk_paths[[k]]
    if (!all(file.exists(p))) {
      chunk_parts[[paste0("chunk", k)]] <- list(outcome = "INDETERMINATE", reason_class = "chunk_not_recorded")
      next
    }
    tabs[[length(tabs) + 1L]] <- utils::read.csv(p[["jobs"]], stringsAsFactors = FALSE)
    committed <- utils::read.csv(p[["gate"]], stringsAsFactors = FALSE, colClasses = "character")
    verdict <- committed[committed$part %in% "gate" & committed$kind %in% "judged", , drop = FALSE]
    again <- NULL
    utils::capture.output(again <- recheck(k))
    chunk_parts[[paste0("chunk", k)]] <- if (identical(again$exit, 0L) && nrow(verdict) == 1L) {
      list(outcome = verdict$outcome, reason_class = verdict$reason_class)
    } else if (identical(again$exit, 1L)) {
      list(outcome = "FAIL", reason_class = "chunk_gate_differs")
    } else {
      list(outcome = "INDETERMINATE", reason_class = if (identical(again$exit, 3L)) again$reason_class else "chunk_not_checked")
    }
  }
  tab <- if (length(tabs) > 0L) dplyr::bind_rows(tabs) else data.frame()
  completeness <- if (nrow(tab) == 0L) sector_result(unsure = "job_not_reported") else sector_completeness(tab, units$job)
  chunk <- sector_combine(c(chunk_parts, list(units = completeness)))

  # the size rule over everything stored: the stage's chunks, stage 1 and the fill
  layers <- c(cfg$sector_stored_layers, SECTOR_RESULT_LAYERS)
  prior <- sector_prior_tables(ctx$out_dir, stage, n_chunks + 1L, stages, job_list)
  none <- list(accepted = NULL, bytes = 0, stars = 0, shards = 0L, orphan_bytes = 0, repeat_share = NA_real_, n_jobs = 0L, current = list(bytes = 0, stars = 0, shards = 0L))
  reading <- sector_size_reading(none, prior, NULL, job_list, inputs$selection, inputs$hosted, cfg, layers)
  st <- reading$st
  size <- reading$size

  # item 3 from the readings table
  read <- sector_close_read_readings(paths[["readings"]], cfg$sector_index_rounds)
  readings <- read$table
  judged_readings <- sector_judge_readings(readings, stage, cfg)
  item3 <- sector_item3(stage, judged_readings$structural, judged_readings$index, judged_readings$size_test, stages = stages)

  # item 1: from the held number and the starts, or (check mode, no file) from its committed row
  starts <- sector_item1_starts(job_list, cfg$sector_shards_per_job)
  median_job <- sector_item1_round_seconds(tab, cfg$sector_shards_per_job)
  fresh <- sector_item1_one_camera_gate(slots, cfg, starts$runner_jobs, median_job$seconds, median_job$reason_class)
  item1 <- fresh
  if (check) {
    row <- utils::read.csv(paths[["item1"]], stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
    if (nrow(row) != 1L || !identical(names(row), SECTOR_ITEM1_FIELDS)) {
      return(done(3L, "INDETERMINATE", "table_unreadable", paste0("the committed table ", basename(paths[["item1"]]), " is not one row of ", paste(SECTOR_ITEM1_FIELDS, collapse = ", "))))
    }
    item1 <- list(outcome = row$outcome, reason_class = row$reason_class, time_vs_W = row$time_vs_W)
  }
  final <- sector_gate_one_camera(chunk, size, item1, item3)

  spans <- sector_start_spans(tab)
  per_unit <- if (is.na(spans$hours) || nrow(units) == 0L) NA_real_ else spans$hours / nrow(units) * nrow(job_list)
  judged <- function(part, r) data.frame(stage = stage, part = part, kind = "judged", outcome = r$outcome, reason_class = r$reason_class, value = "", stringsAsFactors = FALSE)
  reported <- list(
    stage_units = nrow(units), item1_starts = nrow(starts), item1_first_full_jobs = median_job$n_jobs, item1_round_seconds = median_job$seconds,
    item1_time_vs_W = item1$time_vs_W, stage2_hours_took = if (is.na(spans$hours)) NA_real_ else round(spans$hours, 2),
    stage2_hours_took_all_units = if (is.na(per_unit)) NA_real_ else round(per_unit, 2), stage2_hours_basis = spans$basis,
    stored_bytes = st$bytes, orphan_bytes = st$orphan_bytes, total_bytes = size$total_bytes, lower_bound_bytes = size$lower_bound_bytes,
    budget_bytes = size$budget_bytes, index_read_max_seconds = sector_close_max_seconds(readings, "index"),
    size_test_read_max_seconds = sector_close_max_seconds(readings, "size_test"))
  table <- rbind(do.call(rbind, Map(judged, names(chunk_parts), chunk_parts)), judged("units", completeness), judged("size", size), judged("item1", item1),
                 judged("item3_structural", judged_readings$structural), judged("item3_partial_reading", judged_readings$index),
                 judged("item3_partial_size", judged_readings$size_test), judged("item3", item3),
                 data.frame(stage = stage, part = names(reported), kind = "reported", outcome = "REPORTED", reason_class = "",
                            value = vapply(reported, sector_gate_fmt, character(1), USE.NAMES = FALSE), stringsAsFactors = FALSE),
                 judged("gate", final))
  rownames(table) <- NULL
  j <- table[table$kind == "judged", c("part", "outcome", "reason_class")]
  cat(paste0(format(j$part, width = 22L), " ", format(j$outcome, width = 13L), " ", j$reason_class), sep = "\n")
  cat("GATE (", stage, " closing): ", final$outcome, "  reason class: ", final$reason_class, "\n", sep = "")

  if (check) {
    same_gate <- identical(sector_csv_lines(table), readLines(paths[["gate"]], warn = FALSE))
    same_item1 <- TRUE
    if (identical(slots$reason_class, "ok")) {
      now_row <- c(fresh$outcome, fresh$reason_class, fresh$time_vs_W)
      same_item1 <- identical(unname(now_row), c(item1$outcome, item1$reason_class, item1$time_vs_W))
    }
    msg <- if (same_gate && same_item1) "CHECK: the committed tables equal the recomputation" else
      paste0("CHECK FAILED: ", paste(c(if (!same_gate) "the committed gate table differs from the recomputation", if (!same_item1) "item 1 differs from its recomputation"), collapse = "; "))
    return(done(if (same_gate && same_item1) 0L else 1L, final$outcome, final$reason_class, msg, table))
  }

  absent <- c(names(chunk_parts)[vapply(chunk_parts, function(p) identical(p$reason_class, "chunk_not_recorded"), logical(1))],
               if (!identical(read$state, "ok")) "readings", if (!identical(slots$reason_class, "ok")) slots$reason_class)
  if (length(absent) > 0L) {
    msg <- paste0("an input is missing or cannot be used (", paste(absent, collapse = ", "), "); nothing is written; the outcome so far is ", final$outcome)
    return(done(if (opts$dry_run) sector_exit_code(final$outcome) else 3L, final$outcome, final$reason_class, if (opts$dry_run) "" else msg, table))
  }
  if (!opts$dry_run) {
    dir.create(ctx$out_dir, recursive = TRUE, showWarnings = FALSE)
    utils::write.csv(table, paths[["gate"]], row.names = FALSE)
    utils::write.csv(data.frame(stage = stage, outcome = item1$outcome, reason_class = item1$reason_class, time_vs_W = item1$time_vs_W,
                                read_date = format(now, "%Y-%m-%d", tz = "UTC"), stringsAsFactors = FALSE)[, SECTOR_ITEM1_FIELDS], paths[["item1"]], row.names = FALSE)
    cat("wrote ", paste(basename(paths[c("gate", "item1")]), collapse = " and "), "\n", sep = "")
  }
  list(exit = sector_exit_code(final$outcome), outcome = final$outcome, reason_class = final$reason_class, message = "", table = table)
}
