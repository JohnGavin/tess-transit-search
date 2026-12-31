# Step 1 of plan 0049 (plans/0049-sector-scale.md, GitHub #85): the job list of the whole sector, its layout in the new dataset and
# the guard that refuses to write anywhere else. Nothing here runs, fetches or uploads by itself: the functions return tables and
# verdicts, and the workflow (.github/workflows/sector-run.yml) and its scripts call them. No function here reads CONFIG:
# settings arrive as arguments. No function here deletes, moves or overwrites anything: a superseded or failed copy is listed as an
# orphan and stays (owner decision 2026-12-24, item 4: no automatic deletion).

# The three stages, in order, are named by CONFIG_SECTOR$sector_stage_keys (config.R, their one home); callers pass them in as
# `stages`, because nothing in R/ reads CONFIG. The `stage` column of the job table holds those keys, in that order; the prose name of
# a key is "the <key with hyphens> stage" (the one-detector stage).
SECTOR_JOB_COLUMNS <- c("job", "stage", "chunk", "chunk_label", "camera", "ccd", "detector", "shard")

# ---- the job list ------------------------------------------------------------------------------------------------------------

# Detectors by star count, fewest first, ties broken by the label of the selection table: the order that makes the one-detector stage.
sector_detector_order <- function(selection) {
  selection[order(selection$n_stars, selection$label), , drop = FALSE]
}

# One row per shard job of the whole sector, numbered once (1, 2, ...) in the order of `stages` and, inside a stage, by camera, CCD
# and shard. The one-detector stage is the smallest detector by star count, the one-camera stage the rest of the smallest camera, the
# rest-of-sector stage the rest of the sector (plan 0049, "Stages"; its letters are mapped in its last section). Every stage is cut into chunks of at most `max_jobs` jobs; a chunk is one dispatch with its own label.
sector_job_list <- function(selection, shard_size, max_jobs, stages) {
  if (!is.character(stages) || length(stages) != 3L || anyNA(stages) || anyDuplicated(stages) > 0L || !all(grepl("^[a-z][a-z_]*$", stages))) {
    cli::cli_abort("The {.arg stages} must be three different names of lower case letters and underscores (CONFIG_SECTOR$sector_stage_keys).")
  }
  need <- c("label", "camera", "ccd", "n_stars")
  absent <- setdiff(need, names(selection))
  if (length(absent) > 0L) {
    cli::cli_abort("The selection table lacks the column{?s} {.field {absent}}; it needs n_stars, camera, ccd and label.")
  }
  if (!is.numeric(shard_size) || length(shard_size) != 1L || is.na(shard_size) || shard_size < 1 || shard_size != round(shard_size)) {
    cli::cli_abort("The {.arg shard_size} must be one whole number of at least 1.")
  }
  if (!is.numeric(max_jobs) || length(max_jobs) != 1L || is.na(max_jobs) || max_jobs < 1 || max_jobs != round(max_jobs)) {
    cli::cli_abort("The {.arg max_jobs} must be one whole number of at least 1.")
  }
  if (nrow(selection) == 0L) {
    cli::cli_abort("The selection table holds no detector.")
  }
  if (!is.numeric(selection$n_stars) || anyNA(selection$n_stars) || any(selection$n_stars < 1)) {
    cli::cli_abort("Every detector needs a known {.field n_stars} of at least 1.")
  }
  ordered <- sector_detector_order(selection)
  first <- ordered[1L, , drop = FALSE]
  by_camera <- tapply(selection$n_stars, selection$camera, sum)
  small_camera <- as.integer(names(by_camera)[which.min(by_camera)])
  per <- ceiling(selection$n_stars / shard_size)
  jobs <- data.frame(
    camera = rep(as.integer(selection$camera), per), ccd = rep(as.integer(selection$ccd), per),
    detector = rep(as.character(selection$label), per), shard = as.integer(unlist(lapply(per, seq_len))),
    stringsAsFactors = FALSE
  )
  jobs$stage <- ifelse(jobs$detector == first$label, stages[1L], ifelse(jobs$camera == small_camera, stages[2L], stages[3L]))
  jobs <- jobs[order(match(jobs$stage, stages), jobs$camera, jobs$ccd, jobs$shard), , drop = FALSE]
  jobs$chunk <- 0L
  for (st in stages) {
    at <- which(jobs$stage == st)
    jobs$chunk[at] <- as.integer((seq_along(at) - 1L) %/% max_jobs) + 1L
  }
  jobs$chunk_label <- paste0(gsub("_", "-", jobs$stage, fixed = TRUE), "-", jobs$chunk) # a run label allows hyphens, not underscores
  jobs$job <- seq_len(nrow(jobs))
  rownames(jobs) <- NULL
  jobs[, SECTOR_JOB_COLUMNS, drop = FALSE]
}

# One row per chunk: stage, chunk, its label, the number of jobs and the first and last job number. Stages come in the order the job
# list holds them.
sector_chunks <- function(jobs) {
  key <- unique(jobs[, c("stage", "chunk", "chunk_label"), drop = FALSE])
  key <- key[order(match(key$stage, unique(jobs$stage)), key$chunk), , drop = FALSE]
  key$n_jobs <- vapply(seq_len(nrow(key)), function(i) sum(jobs$stage == key$stage[i] & jobs$chunk == key$chunk[i]), integer(1))
  key$first_job <- vapply(seq_len(nrow(key)), function(i) min(jobs$job[jobs$stage == key$stage[i] & jobs$chunk == key$chunk[i]]), integer(1))
  key$last_job <- vapply(seq_len(nrow(key)), function(i) max(jobs$job[jobs$stage == key$stage[i] & jobs$chunk == key$chunk[i]]), integer(1))
  rownames(key) <- NULL
  key
}

# The number of dispatches the whole sector needs: one per chunk.
sector_dispatch_count <- function(jobs) nrow(sector_chunks(jobs))

# The rows of one chunk.
sector_chunk_jobs <- function(jobs, stage, chunk) {
  jobs[jobs$stage == stage & jobs$chunk == chunk, , drop = FALSE]
}

# The row of one job number. Stops on a number that is not in the list.
sector_job_row <- function(jobs, n) {
  if (length(n) != 1L || is.na(n) || !n %in% jobs$job) {
    cli::cli_abort("The job number must be one whole number of the job list (1 to {nrow(jobs)}).")
  }
  jobs[jobs$job == n, , drop = FALSE]
}

# The inputs of a dispatch (the workflow's strings) checked and turned into the jobs it runs: list(jobs, max_parallel,
# usage_error). The stage is one of the stage keys the job list holds. On a bad input `usage_error` names it and `jobs` is NULL. `only` lists job numbers of the chunk to run alone (a
# re-run of failed shards under a new label); `max_parallel` is the cap passed at run time ("" = no cap, so all jobs at once).
# `whole_stage` (the fill of stage 1, plan 0053) makes the pool every unit of the stage, not the chunk, so any unit can be run again.
sector_dispatch_plan <- function(jobs, stage, chunk, only = "", max_parallel = "", whole_stage = FALSE) {
  refuse <- function(msg) list(jobs = NULL, max_parallel = NULL, usage_error = msg)
  if (!is.character(stage) || length(stage) != 1L || !stage %in% jobs$stage) {
    return(refuse(paste0("stage must be ", paste(unique(jobs$stage), collapse = ", "))))
  }
  n_chunks <- max(c(0L, jobs$chunk[jobs$stage == stage]))
  k <- pilot_whole_number(chunk)
  if (is.na(k) || k < 1L || k > n_chunks) {
    return(refuse(paste0("chunk must be a whole number from 1 to ", n_chunks, " for stage ", stage)))
  }
  numbers <- jobs$job[jobs$stage == stage & (whole_stage | jobs$chunk == k)] # the fill (whole_stage) may run again any unit of stage 1
  if (is.character(only) && length(only) == 1L && !is.na(only) && nzchar(trimws(only))) {
    parts <- trimws(strsplit(only, ",", fixed = TRUE)[[1L]])
    asked <- vapply(parts, pilot_whole_number, integer(1))
    if (grepl(",\\s*$", only) || anyNA(asked) || anyDuplicated(asked) > 0L || !all(asked %in% numbers)) {
      return(refuse("only must be job numbers of the chunk (of the stage, for the fill), separated by commas, each once"))
    }
    numbers <- sort(unname(asked))
  } else if (!is.character(only) || length(only) != 1L || is.na(only)) {
    return(refuse("only must be text"))
  }
  cap <- length(numbers)
  if (is.character(max_parallel) && length(max_parallel) == 1L && !is.na(max_parallel) && nzchar(trimws(max_parallel))) {
    m <- pilot_whole_number(trimws(max_parallel))
    if (is.na(m) || m < 1L) {
      return(refuse("max_parallel must be a whole number of at least 1, or empty"))
    }
    cap <- min(m, length(numbers))
  } else if (!is.character(max_parallel) || length(max_parallel) != 1L || is.na(max_parallel)) {
    return(refuse("max_parallel must be text"))
  }
  list(jobs = as.integer(numbers), max_parallel = as.integer(cap), usage_error = NULL)
}

# ---- item 2: the job list check ------------------------------------------------------------------------------------------------

# Plan 0049 item 2 on the built list: no chunk over the matrix limit, no shard listed twice, no shard of the selection left out of
# every chunk, and the pilot's median job no longer than the share of the job time limit. FAIL outranks INDETERMINATE: a measured
# failure is not hidden by a missing input.
sector_job_list_check <- function(jobs, selection, shard_size, cfg, job_seconds) {
  if (!is.data.frame(jobs) || !all(SECTOR_JOB_COLUMNS %in% names(jobs))) {
    return(list(outcome = "INDETERMINATE", reason_class = "job_list_not_built"))
  }
  fail <- character()
  unsure <- character()
  sizes <- table(paste(jobs$stage, jobs$chunk))
  if (length(sizes) > 0L && max(sizes) > cfg$sector_matrix_max_jobs) {
    fail <- c(fail, "chunk_over_limit")
  }
  listed <- paste(jobs$detector, jobs$shard)
  if (anyDuplicated(listed) > 0L) {
    fail <- c(fail, "shard_listed_twice")
  }
  readable <- is.data.frame(selection) && all(c("label", "n_stars") %in% names(selection)) && nrow(selection) > 0L &&
    is.numeric(selection$n_stars) && !anyNA(selection$n_stars)
  if (!readable) {
    unsure <- c(unsure, "selection_unreadable")
  } else {
    per <- ceiling(selection$n_stars / shard_size)
    expected <- paste(rep(as.character(selection$label), per), unlist(lapply(per, seq_len)))
    if (length(setdiff(expected, listed)) > 0L) {
      fail <- c(fail, "shard_in_no_chunk")
    }
  }
  if (length(job_seconds) != 1L || !is.numeric(job_seconds) || is.na(job_seconds)) {
    unsure <- c(unsure, "job_seconds_missing")
  } else if (job_seconds > cfg$sector_job_hours_limit * 3600 * cfg$sector_job_share_max) {
    fail <- c(fail, "job_over_time")
  }
  sector_result(fail, unsure)
}

# The outcome of a list of failing and undecided reason classes: FAIL if any fail, else INDETERMINATE if any undecided, else PASS.
sector_result <- function(fail = character(), unsure = character(), ...) {
  if (length(fail) > 0L) {
    list(outcome = "FAIL", reason_class = paste(unique(fail), collapse = "+"), ...)
  } else if (length(unsure) > 0L) {
    list(outcome = "INDETERMINATE", reason_class = paste(unique(unsure), collapse = "+"), ...)
  } else {
    list(outcome = "PASS", reason_class = "ok", ...)
  }
}

# ---- the layout ----------------------------------------------------------------------------------------------------------------

sector_prefix <- function(root, sector) sprintf("%s/s%04d", root, as.integer(sector))

# <root>/s<sector>/<stage label>: the folder one dispatch writes. Stops on a label the run-label rule does not allow.
sector_stage_prefix <- function(root, sector, label) {
  if (!pilot_label_ok(label)) {
    cli::cli_abort(c("x" = "The run label {.val {label}} is not allowed.",
                     "i" = "Use lower case letters, digits and hyphens, at most 24, not starting with a hyphen."))
  }
  paste0(sector_prefix(root, sector), "/", label)
}

# The four hosted paths of one shard: <stage folder>/cam<c>-ccd<d>/<layer>/shard-NNNNN.<ext>, one per layer of the production
# shards (SHARD_LAYERS), named by layer.
# `layers` names the files of the shard that are hosted: the default is the four of SHARD_LAYERS; plan 0053 adds the status and the
# search file (SECTOR_RESULT_LAYERS) and leaves out the layers a stage does not store.
sector_shard_paths <- function(root, sector, label, camera, ccd, shard, layers = names(SHARD_LAYERS)) {
  if (length(shard) != 1L || is.na(shard) || shard < 1L) {
    cli::cli_abort("The shard number must be one whole number of at least 1.")
  }
  base <- paste0(sector_stage_prefix(root, sector, label), "/", sprintf("cam%d-ccd%d", as.integer(camera), as.integer(ccd)), "/")
  out <- vapply(layers, function(layer) paste0(base, sector_layer_file(layer, shard)), character(1))
  out
}

# The hosted path of one file of a shard, relative to the prefix: a layer of SHARD_LAYERS, the status or search file (plan 0053), or the per-star
# file of the 10-minute averages (SECTOR_EXTRA_LAYERS, plan 0054).
sector_layer_file <- function(layer, id) {
  if (layer %in% SECTOR_RESULT_LAYERS) {
    return(paste0(layer, "/", shard_name(id), ".parquet"))
  }
  if (layer %in% names(SECTOR_EXTRA_LAYERS)) {
    return(paste0(layer, "/", shard_name(id), ".", SECTOR_EXTRA_LAYERS[[layer]]))
  }
  if (!layer %in% names(SHARD_LAYERS)) {
    cli::cli_abort("The layer {.val {layer}} is not a layer of a shard or one of the result files.")
  }
  shard_file_path(layer, id)
}

# The index files, under their own index label: one for the sector and one per detector (a label of the selection table).
sector_index_paths <- function(root, sector, index_label, detectors) {
  base <- sector_stage_prefix(root, sector, index_label)
  parts <- strsplit(detectors, "-", fixed = TRUE)
  folders <- vapply(parts, function(p) sprintf("cam%d-ccd%d", as.integer(p[1L]), as.integer(p[2L])), character(1))
  list(sector = paste0(base, "/star_index.parquet"),
       detector = stats::setNames(paste0(base, "/", folders, "/star_index.parquet"), detectors))
}

# ---- the guard -----------------------------------------------------------------------------------------------------------------

# The dataset names of every config object (the production detector, its search and the pilot): the repositories the sector must
# never write to. The sector's own dataset key is left out, so the name the owner sets is not its own conflict.
sector_production_repos <- function(configs) {
  found <- unlist(lapply(configs, function(cfg) {
    keys <- names(cfg)[names(cfg) == "hf_repo" | (grepl("_hf_repo$", names(cfg)) & names(cfg) != "sector_hf_repo")]
    unlist(cfg[keys], use.names = FALSE)
  }), use.names = FALSE)
  sort(unique(found[!is.na(found) & nzchar(found)]))
}

# The guard of one sector run, before any request or write. Returns list(state, reasons, reason_class): state is "PASS", "REFUSE"
# (a rule is broken: never write) or "INDETERMINATE" (the Hub could not say: not a pass); a REFUSE outranks an INDETERMINATE.
# reason_class is the distinguishable class of each reason: dataset_not_set (the name is empty, as it is until the owner creates the
# dataset), dataset_malformed, production_dataset, label_invalid, label_used, prefix_invalid, prefix_published and, in preflight
# only, dataset_missing, prefix_on_hub, hub_unreadable. `mode = "shard"` applies the static rules only; `mode = "preflight"` also asks
# the Hub, through `hub_fn(path)` returning an HTTP status or NA.
sector_guard_check <- function(cfg, sector, label, used_labels, configs, code_paths, mode = c("shard", "preflight"), hub_fn = NULL) {
  mode <- match.arg(mode)
  refuse <- character()
  classes <- character()
  unsure <- character()
  add <- function(class, msg) {
    refuse <<- c(refuse, msg)
    classes <<- c(classes, class)
  }
  repo <- cfg[["sector_hf_repo"]]
  if (is.null(repo) || length(repo) != 1L || is.na(repo) || !is.character(repo) || !nzchar(repo)) {
    add("dataset_not_set", "the sector dataset is not set: the owner creates it and its name goes in config.R")
    repo_ok <- FALSE
  } else if (!grepl("^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", repo)) {
    add("dataset_malformed", "the sector dataset name is not owner/name")
    repo_ok <- FALSE
  } else if (repo %in% sector_production_repos(configs)) {
    add("production_dataset", paste0("the sector dataset is a production or pilot dataset: ", repo))
    repo_ok <- FALSE
  } else {
    repo_ok <- TRUE
  }
  label_ok <- pilot_label_ok(label)
  if (!label_ok) {
    add("label_invalid", "the run label is not lower case letters, digits and hyphens (at most 24, not starting with a hyphen)")
  } else if (label %in% used_labels) {
    add("label_used", paste0("the run label was used already: ", label, " (use a new label)"))
  }
  root <- cfg[["sector_prefix_root"]]
  root_ok <- is.character(root) && length(root) == 1L && !is.na(root) &&
    grepl("^[a-z0-9][a-z0-9._-]*(/[a-z0-9][a-z0-9._-]*)*$", root)
  prefix <- NA_character_
  if (!root_ok) {
    add("prefix_invalid", "the sector prefix root is not folder names of lower case letters, digits and . _ -")
  } else if (label_ok) {
    prefix <- sector_stage_prefix(root, sector, label)
    hit <- pilot_prefix_conflicts(prefix, pilot_published_prefixes(configs, code_paths))
    if (length(hit) > 0L) {
      add("prefix_published", paste0("the prefix equals, contains or lies inside a published folder: ", paste(utils::head(hit, 3L), collapse = ", ")))
    }
  }
  if (mode == "preflight" && length(refuse) == 0L) {
    if (is.null(hub_fn)) {
      unsure <- c(unsure, "no Hub function was given, so the dataset and the prefix could not be checked")
      classes <- c(classes, "hub_unreadable")
    } else {
      repo_ans <- pilot_hub_answer(hub_fn, repo)
      if (is.na(repo_ans$code) || !repo_ans$code %in% c(200L, 404L)) {
        unsure <- c(unsure, pilot_hub_unsure("dataset", repo_ans))
        classes <- c(classes, "hub_unreadable")
      } else if (repo_ans$code == 404L) {
        add("dataset_missing", "the sector dataset does not exist on the Hub: the owner creates it first")
      } else {
        ans <- pilot_hub_answer(hub_fn, paste0(repo, "/tree/main/", prefix))
        if (is.na(ans$code) || !ans$code %in% c(200L, 404L)) {
          unsure <- c(unsure, pilot_hub_unsure("prefix", ans))
          classes <- c(classes, "hub_unreadable")
        } else if (ans$code == 200L) {
          add("prefix_on_hub", paste0("the prefix already exists on the Hub: ", prefix, " (use a new label)"))
        }
      }
    }
  }
  state <- if (length(refuse) > 0L) "REFUSE" else if (length(unsure) > 0L) "INDETERMINATE" else "PASS"
  list(state = state, reasons = c(refuse, unsure), reason_class = unique(classes))
}

# Print the guard's reasons, one per line, each behind its state. A script then exits 3.
sector_guard_report <- function(result) {
  for (r in result$reasons) cat(result$state, ": ", r, "\n", sep = "")
  invisible(result)
}

# The paths one dispatch would write, behind the guard: the guard's result plus `paths` (a data frame, one row per path, with the job
# and the layer), NULL when the guard did not pass. Nothing is written here.
sector_write_plan <- function(cfg, sector, label, jobs, used_labels, configs, code_paths, mode = c("shard", "preflight"), hub_fn = NULL,
                              layers = names(SHARD_LAYERS)) {
  mode <- match.arg(mode)
  g <- sector_guard_check(cfg, sector, label, used_labels, configs, code_paths, mode = mode, hub_fn = hub_fn)
  g$paths <- NULL
  if (!identical(g$state, "PASS")) {
    return(g)
  }
  rows <- lapply(seq_len(nrow(jobs)), function(i) {
    p <- sector_shard_paths(cfg$sector_prefix_root, sector, label, jobs$camera[i], jobs$ccd[i], jobs$shard[i], layers = layers)
    data.frame(job = jobs$job[i], layer = names(p), path = unname(p), stringsAsFactors = FALSE)
  })
  g$paths <- if (length(rows) == 0L) data.frame(job = integer(), layer = character(), path = character()) else do.call(rbind, rows)
  g
}

# ---- re-runs, accepted copies and orphans ------------------------------------------------------------------------------------------

# The label of a re-run: the label with -r<k> appended, k one more than the highest re-run of that label among `used`. A re-run of a
# re-run counts on from its base. Stops on a label that is not allowed or a result that would be longer than 24 characters.
sector_next_label <- function(label, used) {
  if (!pilot_label_ok(label)) {
    cli::cli_abort("The run label {.val {label}} is not allowed.")
  }
  base <- sub("-r[0-9]+$", "", label)
  found <- regmatches(used, regexec(paste0("^", base, "-r([0-9]+)$"), used))
  k <- max(c(0L, vapply(found, function(m) if (length(m) == 2L) as.integer(m[2L]) else 0L, integer(1))))
  out <- paste0(base, "-r", k + 1L)
  if (!pilot_label_ok(out)) {
    cli::cli_abort("The label {.val {out}} would be longer than 24 characters: start from a shorter label.")
  }
  out
}

# The paths of `new` that are already in `existing`: what the append-mode refusal of the upload would stop on.
sector_paths_collide <- function(existing, new) {
  intersect(existing, new)
}

# Accepted copies and orphans of a table of copies (one row per upload attempt of a shard: job, label, camera, ccd, shard, ok,
# finished_utc, bytes). The accepted copy of a shard is the newest one that passed its checks; every other copy, including a failed
# or superseded one, is an orphan, listed with its bytes and never deleted. `sector_prefix` is the sector's folder.
sector_accepted_copies <- function(copies, sector_prefix) {
  need <- c("job", "label", "camera", "ccd", "shard", "ok", "finished_utc", "bytes")
  absent <- setdiff(need, names(copies))
  if (length(absent) > 0L) {
    cli::cli_abort("The table of copies lacks the column{?s} {.field {absent}}.")
  }
  if (nrow(copies) == 0L) {
    return(list(accepted = copies, orphans = data.frame(path = character(), bytes = numeric())))
  }
  key <- paste(copies$camera, copies$ccd, copies$shard)
  newest <- copies[order(copies$ok, copies$finished_utc, decreasing = TRUE), , drop = FALSE]
  take <- !duplicated(paste(newest$camera, newest$ccd, newest$shard)) & newest$ok
  accepted <- newest[take, , drop = FALSE]
  accepted <- accepted[order(accepted$job), , drop = FALSE]
  rownames(accepted) <- NULL
  gone <- copies[!(paste(copies$label, key) %in% paste(accepted$label, paste(accepted$camera, accepted$ccd, accepted$shard))), , drop = FALSE]
  path <- if (nrow(gone) == 0L) character() else {
    paste0(sector_prefix, "/", gone$label, "/", sprintf("cam%d-ccd%d", as.integer(gone$camera), as.integer(gone$ccd)), "/", shard_name(gone$shard))
  }
  orphans <- data.frame(path = path, bytes = as.numeric(gone$bytes), stringsAsFactors = FALSE)
  list(accepted = accepted, orphans = orphans)
}

# ---- the detector check of a shard job -----------------------------------------------------------------------------------------------

# The detector `label` of the committed selection, checked against the live counts of the target list: stops when the live table has
# no such detector or a different star count. Returns list(label, camera, ccd, n_stars).
sector_detector_check <- function(live_counts, selection, label) {
  need <- c("label", "camera", "ccd", "n_stars")
  if (length(setdiff(need, names(selection))) > 0L || length(setdiff(need, names(live_counts))) > 0L) {
    cli::cli_abort("The selection and counts tables need the columns {.field {need}}.")
  }
  row <- selection[selection$label == label, , drop = FALSE]
  if (nrow(row) != 1L) {
    cli::cli_abort("The committed selection table has no single detector {.val {label}}.")
  }
  live <- live_counts[live_counts$label == label, , drop = FALSE]
  if (nrow(live) != 1L) {
    cli::cli_abort("The live target list has no detector {.val {label}}.")
  }
  if (!isTRUE(as.numeric(live$n_stars) == as.numeric(row$n_stars))) {
    cli::cli_abort(c("x" = "The live star count of detector {label} differs from the committed table.",
                     "i" = "Committed {row$n_stars}; live {live$n_stars}."))
  }
  list(label = as.character(row$label), camera = as.integer(row$camera), ccd = as.integer(row$ccd), n_stars = as.numeric(row$n_stars))
}

# ---- plan 0053: several units in one runner job -------------------------------------------------------------------------------------

# The units of one dispatch grouped into runner jobs of `per_job` units each, in the order given: list(batches, usage_error). `batches`
# has one row per runner job (`batch`, `units` as "1,2,3", `n_units`). A dispatch needing more than `max_jobs` runner jobs is refused,
# naming both numbers, and so is nothing to run, a unit twice or a bad `per_job`.
sector_batches <- function(units, per_job, max_jobs) {
  refuse <- function(msg) list(batches = NULL, usage_error = msg)
  if (!is.numeric(per_job) || length(per_job) != 1L || is.na(per_job) || per_job < 1 || per_job != round(per_job)) {
    return(refuse("units per job must be one whole number of at least 1"))
  }
  if (length(units) == 0L || anyNA(units)) {
    return(refuse("there is no unit to run"))
  }
  if (anyDuplicated(units) > 0L) {
    return(refuse("a unit may be named once"))
  }
  n_jobs <- ceiling(length(units) / per_job)
  if (n_jobs > max_jobs) {
    return(refuse(paste0("these ", length(units), " units need ", n_jobs, " runner jobs; at most ", max_jobs, " runner jobs run in one dispatch")))
  }
  group <- (seq_along(units) - 1L) %/% per_job + 1L
  b <- data.frame(batch = seq_len(n_jobs), stringsAsFactors = FALSE)
  b$units <- vapply(seq_len(n_jobs), function(k) paste(units[group == k], collapse = ","), character(1))
  b$n_units <- as.integer(tabulate(group, n_jobs))
  list(batches = b, usage_error = NULL)
}

# The fill of stage 1 (plan 0053): all its units, `per_job` per runner job. list(jobs, batches, usage_error).
sector_fill_plan <- function(jobs, stages, per_job, max_jobs) {
  units <- jobs$job[jobs$stage == stages[1L]]
  b <- sector_batches(units, per_job, max_jobs)
  list(jobs = as.integer(units), batches = b$batches, usage_error = b$usage_error)
}

# The matrix the workflow reads: a JSON array of {n, units}, an array even for one batch.
sector_batch_matrix_json <- function(batches) {
  rows <- lapply(seq_len(nrow(batches)), function(i) list(n = batches$batch[i], units = batches$units[i]))
  as.character(jsonlite::toJSON(rows, auto_unbox = TRUE))
}

# The lines the preflight appends to the workflow's output file.
sector_preflight_output <- function(batches, label, stage, max_parallel) {
  if (!is.numeric(max_parallel) || length(max_parallel) != 1L || is.na(max_parallel) || max_parallel < 1) {
    cli::cli_abort("The {.arg max_parallel} must be one whole number of at least 1.")
  }
  c(paste0("batches=", sector_batch_matrix_json(batches)), paste0("label=", label), paste0("stage=", stage),
    paste0("max_parallel=", as.integer(max_parallel)))
}
