# Plan 0049 (GitHub #85): the recorder of the sector gates. A finished dispatch of the sector run is read from its job records and
# its job logs (fetched read-only with `gh`, or already saved in a folder), parsed by R/sector_logs.R, judged by the verdict functions of
# R/sector_verdict.R, and written as two committed tables (one row per job, and the gate with each part's outcome and the figures it
# reports) and as rows of the run log. Results are read from the logs, never typed. A later stage is recorded one chunk at a time; plan 0054's
# --close mode (R/sector_close.R) closes the one-camera stage from the committed tables of its chunks and its readings table. The closing of
# the rest-of-sector stage is not built.
# Outcomes are PASS, FAIL and INDETERMINATE and never share an exit: 0, 1 and 3 (2 is usage). A job that is still running, a log that is
# missing, a log the parser rejects, a lost network past its cap: INDETERMINATE with a reason class, never FAIL.
# No function here reads CONFIG: the settings arrive in `ctx` (the script builds it) and in `cfg`. The one-detector gate reads nothing
# from the untracked inputs file of step 0: the account's job allowance enters at the one-camera gate (item 1), not here.

SECTOR_RECORD_LOG_STAGE <- "sector-gate" # the `stage` column of the run-log rows of the recorded dispatches
SECTOR_GATE_FIELDS <- c("stage", "part", "kind", "outcome", "reason_class", "value")
SECTOR_JOBS_PER_PAGE <- 100L # the most jobs one page of the Actions API lists (its documented maximum)
SECTOR_MAX_JOB_PAGES <- 20L # a run lists far fewer pages than this; more means the page argument was ignored
SECTOR_RUN_ID_FILE <- "run_id.txt" # the file a saved run keeps its run id in (written by sector_fetch_run())
# the committed tables the baseline, the hosted floor and the size projection are derived from (one home for these three paths)
SECTOR_COMMITTED_TABLES <- c(pilot_verdict = "plans/actions_pilot_verdict.csv", pilot_shards = "plans/actions_pilot_shards.csv",
                             full_run = "plans/ccd_full_run.csv")

# ---- names ------------------------------------------------------------------------------------------------------------------------

# The two tables of a stage: plans/sector_<stage key>_jobs.csv and plans/sector_<stage key>_gate.csv. A later stage is recorded one chunk
# at a time (plan 0053), so its tables carry the chunk: sector_<stage key>_chunk<k>_jobs.csv; the fill of stage 1 is its own stage key
# (SECTOR_FILL_STAGE) with no chunk.
sector_record_paths <- function(stage, dir, stages, chunk = NA_integer_) {
  if (!is.character(stage) || length(stage) != 1L || is.na(stage) || !stage %in% c(stages, SECTOR_FILL_STAGE)) {
    cli::cli_abort("The {.arg stage} must be one of the stage keys {.val {c(stages, SECTOR_FILL_STAGE)}}.")
  }
  key <- stage
  if (!is.na(chunk)) {
    if (!is.numeric(chunk) || length(chunk) != 1L || chunk < 1 || chunk != round(chunk)) {
      cli::cli_abort("The {.arg chunk} must be one whole number of at least 1.")
    }
    key <- sprintf("%s_chunk%d", stage, as.integer(chunk))
  }
  stats::setNames(file.path(dir, sprintf("sector_%s_%s.csv", key, c("jobs", "gate"))), c("jobs", "gate"))
}

# The log file a saved run keeps for a runner job: shard-<n>.log (old jobs of one unit) or batch-<n>.log.
sector_job_log_file <- function(kind, number) sprintf("%s-%d.log", kind, as.integer(number))

# A raw job log (`gh api repos/<repo>/actions/jobs/<id>/logs`) has a time in front of every line and no job name; the parser of
# R/sector_logs.R attributes a line to its job by the "<job name>\t<step>\t" that `gh run view --log` puts there, so put one there.
sector_prefix_job_log <- function(name, lines) {
  paste0(name, "\tlog\t", sub("\r$", "", lines))
}

# ---- the job pages ------------------------------------------------------------------------------------------------------------------

# The pages of `gh api repos/<repo>/actions/runs/<id>/jobs?per_page=100&page=<k>` as one job list (the JSON text of {"jobs": [...]}),
# so a run of more than 100 jobs reads like one of fewer.
sector_merge_job_pages <- function(texts) {
  if (length(texts) == 0L) {
    cli::cli_abort("There is no job page to merge.")
  }
  jobs <- list()
  for (t in texts) {
    x <- tryCatch(jsonlite::fromJSON(t, simplifyVector = FALSE), error = function(e) NULL)
    if (!is.list(x) || !is.list(x$jobs)) {
      cli::cli_abort("A job page is not a JSON object with a {.field jobs} list.")
    }
    jobs <- c(jobs, x$jobs)
  }
  as.character(jsonlite::toJSON(list(jobs = jobs), auto_unbox = TRUE, null = "null", digits = NA))
}

# Why a finished job's record says it left no log, from the record alone (no fetch): NA when it may have one. A job that is completed
# with conclusion skipped, or whose record lists steps and none of them ran (empty list, or every step skipped or cancelled), is one a
# runner never ran: the log endpoint may answer with an error on every attempt, so it is not fetched. The steps decide, not the
# conclusion alone: a job cancelled after at least one step ran (a hand-cancelled run, a timeout) has a log and IS fetched. A record
# without a `steps` field at all is unknown, not "no step ran", and is fetched.
sector_no_log_reason <- function(j) {
  if (!identical(j$status, "completed")) {
    return(NA_character_)
  }
  if (identical(j$conclusion %||% "", "skipped")) {
    return("the job record says it was skipped, so it produced no log")
  }
  if (is.list(j$steps)) {
    ran <- vapply(j$steps, function(s) !is.null(s$conclusion) && !s$conclusion %in% c("skipped", "cancelled"), logical(1))
    if (!any(ran)) {
      return(sprintf("the job record lists no step that ran (conclusion %s), so it produced no log", j$conclusion %||% "unknown"))
    }
  }
  NA_character_
}

# Whether the upload step of a finished job ran, from its record alone: FALSE when the record lists steps and none named "Upload..." has
# run (the step is absent or skipped), TRUE when one ran (any other conclusion, a cancelled one included), NA when there is no `steps` list.
sector_upload_ran <- function(j) {
  if (!is.list(j$steps)) {
    return(NA)
  }
  up <- Filter(function(s) grepl("^Upload", s$name %||% ""), j$steps)
  any(vapply(up, function(s) !is.null(s$conclusion) && !identical(s$conclusion, "skipped"), logical(1)))
}

# One row per job of a job list: name, id, status, conclusion, no_log_reason, upload_ran, and `job` (the shard job's number, NA for the preflight job).
sector_job_states <- function(text) {
  x <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(x) || !is.list(x$jobs)) {
    cli::cli_abort("The job list is not a JSON object with a {.field jobs} list.")
  }
  rows <- lapply(x$jobs, function(j) {
    data.frame(name = as.character(j$name %||% NA), id = as.numeric(j$id %||% NA), status = as.character(j$status %||% NA),
               conclusion = as.character(j$conclusion %||% NA), no_log_reason = sector_no_log_reason(j),
               upload_ran = sector_upload_ran(j), stringsAsFactors = FALSE)
  })
  d <- if (length(rows) == 0L) data.frame(name = character(), id = numeric(), status = character(), conclusion = character(),
                                          no_log_reason = character(), upload_ran = logical()) else do.call(rbind, rows)
  d$job <- NA_integer_
  hit <- grepl("^shard [0-9]+$", d$name)
  d$job[hit] <- as.integer(sub("^shard ", "", d$name[hit]))
  # plan 0053: a runner job is "shard <n>" (one unit) or "batch <n>" (several units); `kind` and `number` name it
  d$kind <- ifelse(hit, "shard", ifelse(grepl("^batch [0-9]+$", d$name), "batch", NA_character_))
  d$number <- as.integer(ifelse(is.na(d$kind), NA_character_, sub("^(shard|batch) ", "", d$name)))
  d
}

# ---- one gh call --------------------------------------------------------------------------------------------------------------------

# The class of a failed `gh` call from its error text: "network" (a lost connection, a timeout, a busy answer: worth waiting for),
# "log_gone" (HTTP 410, a log past its retention) or "gh_error" (anything else: waiting does not help).
sector_gh_failure_class <- function(err) {
  err <- paste(err, collapse = " ")
  if (grepl("HTTP 410|\\bGone\\b", err)) {
    return("log_gone")
  }
  net <- paste0("dial tcp|no such host|i/o timeout|timed out|timeout|connection (reset|refused|closed)|unexpected EOF|\\bEOF\\b|",
                "TLS handshake|network is unreachable|could not resolve|Temporary failure|HTTP (429|502|503|504)|rate limit")
  if (grepl(net, err, ignore.case = TRUE)) "network" else "gh_error"
}

# One read-only `gh` call, `gh_fn(args)` returning list(status, out, err). A network failure waits `wait_s` seconds and tries again, up to
# `tries` tries in all; past that the answer is reason class "network_cap" (the caller ends INDETERMINATE, never FAIL). Any other failure
# is returned at once. Returns list(ok, out, reason_class, detail).
sector_gh_call <- function(args, gh_fn, tries, wait_s, sleep_fn = Sys.sleep) {
  if (!is.numeric(tries) || length(tries) != 1L || is.na(tries) || tries < 1) {
    cli::cli_abort("The {.arg tries} must be one whole number of at least 1.")
  }
  detail <- ""
  for (i in seq_len(tries)) {
    r <- gh_fn(args)
    if (identical(as.integer(r$status), 0L)) {
      return(list(ok = TRUE, out = r$out, reason_class = "ok", detail = ""))
    }
    cls <- sector_gh_failure_class(r$err)
    detail <- substr(paste(r$err, collapse = " "), 1L, 200L)
    if (!identical(cls, "network")) {
      return(list(ok = FALSE, out = r$out, reason_class = cls, detail = detail))
    }
    if (i < tries) {
      sleep_fn(wait_s)
    }
  }
  list(ok = FALSE, out = character(), reason_class = "network_cap", detail = detail)
}

# ---- fetching a run into a folder -------------------------------------------------------------------------------------------------------

# Save a run in `save_dir`: its job pages (read again every time, since their states change) and the log of every shard job that has
# finished (a saved log is not fetched again: a run resumes where it stopped; a log is written under a temporary name and renamed when
# complete, so a killed run never leaves a truncated log under the final name). A finished job whose record says it produced no log
# (the rule is sector_no_log_reason()) is not fetched; sector_run_read() reads it as log_missing. Read-only calls only. Returns
# list(ok, reason_class, detail, failed): `failed` are the shard jobs whose log is gone (HTTP 410), recorded as missing; any other log
# error, a lost network past the cap included, ends the fetch with ok = FALSE, its reason class and a detail naming the job, and what
# was saved stays.
sector_fetch_run <- function(run_id, repo, gh_fn, tries, wait_s, save_dir, sleep_fn = Sys.sleep) {
  dir.create(save_dir, recursive = TRUE, showWarnings = FALSE)
  unlink(list.files(save_dir, pattern = "^jobs_page[0-9]+[.]json$", full.names = TRUE))
  writeLines(as.character(run_id), file.path(save_dir, SECTOR_RUN_ID_FILE)) # the id stays with the saved run (read by sector_run_read())
  fail <- function(r, failed = integer()) list(ok = FALSE, reason_class = r$reason_class, detail = r$detail, failed = failed)
  pages <- character()
  page <- 1L
  repeat {
    r <- sector_gh_call(c("api", sprintf("repos/%s/actions/runs/%s/jobs?per_page=%d&page=%d", repo, run_id, SECTOR_JOBS_PER_PAGE, page)),
                        gh_fn, tries, wait_s, sleep_fn)
    if (!r$ok) {
      return(fail(r))
    }
    txt <- paste(r$out, collapse = "\n")
    x <- tryCatch(jsonlite::fromJSON(txt, simplifyVector = FALSE), error = function(e) NULL)
    if (!is.list(x) || !is.list(x$jobs)) {
      return(list(ok = FALSE, reason_class = "jobs_unreadable", detail = "a job page is not a JSON object with a jobs list", failed = integer()))
    }
    if (length(x$jobs) > 0L) {
      writeLines(txt, file.path(save_dir, sprintf("jobs_page%d.json", page)))
      pages <- c(pages, txt)
    }
    if (length(x$jobs) < SECTOR_JOBS_PER_PAGE) {
      break
    }
    page <- page + 1L
    if (page > SECTOR_MAX_JOB_PAGES) {
      return(list(ok = FALSE, reason_class = "jobs_unreadable", detail = "the job pages never ended", failed = integer()))
    }
  }
  if (length(pages) == 0L) {
    return(list(ok = FALSE, reason_class = "jobs_unreadable", detail = "the run lists no job", failed = integer()))
  }
  states <- sector_job_states(sector_merge_job_pages(pages))
  done <- states[!is.na(states$kind) & states$status %in% "completed", , drop = FALSE]
  failed <- integer()
  for (i in seq_len(nrow(done))) {
    f <- file.path(save_dir, sector_job_log_file(done$kind[i], done$number[i]))
    if (file.exists(f) || !is.na(done$no_log_reason[i])) {
      next
    }
    r <- sector_gh_call(c("api", sprintf("repos/%s/actions/jobs/%.0f/logs", repo, done$id[i]), "--allow-escape-sequences"),
                        gh_fn, tries, wait_s, sleep_fn)
    if (r$ok) {
      # the existence of `f` is the "already fetched" marker, so it appears only once the whole log is written; a leftover temporary
      # file of a killed run is overwritten here
      tmp <- paste0(f, ".part")
      writeLines(r$out, tmp)
      if (!isTRUE(file.rename(tmp, f))) {
        unlink(tmp)
        cli::cli_abort(c("x" = "The log of job {done$name[i]} could not be moved to {.file {basename(f)}}.", "i" = "No log was saved for that job."))
      }
    } else if (identical(r$reason_class, "log_gone")) {
      failed <- c(failed, done$number[i]) # a log that is really gone (HTTP 410): recorded as missing
    } else {
      # a lost network past the cap, an HTTP 500, a 404 just after completion, an auth error: a later run may still fetch it, so the
      # fetch ends here (the caller exits 3 and writes nothing) and names the job and the gh error
      r$detail <- sprintf("the log of job %s: %s", if (identical(done$kind[i], "shard")) done$number[i] else done$name[i], r$detail)
      return(fail(r, failed))
    }
  }
  list(ok = TRUE, reason_class = "ok", detail = "", failed = failed)
}

# ---- reading a saved run ------------------------------------------------------------------------------------------------------------------

# The run id a folder was saved for (its SECTOR_RUN_ID_FILE), NA when there is none or it is empty.
sector_saved_run_id <- function(dir) {
  id_file <- file.path(dir, SECTOR_RUN_ID_FILE)
  id <- if (file.exists(id_file)) trimws(paste(readLines(id_file, warn = FALSE), collapse = " ")) else NA_character_
  if (is.na(id) || !nzchar(id)) NA_character_ else id
}

# A saved run (its job pages and logs) as the job table of R/sector_logs.R: one row per shard job of the run, with the job records
# joined and a `read_state` per job: ok, job_running (not finished), log_missing (finished, no saved log) or log_rejected (the parser
# refused the log: the other jobs are still read). Returns list(outcome = "OK" or "INDETERMINATE", reason_class, tab, running,
# missing, rejected, detail); a run that cannot be read at all has no `tab`. `run_id` is the run's id; when it is NA the id the fetch saved
# beside the logs (SECTOR_RUN_ID_FILE) is used, and NA when there is none. A run that lists no shard job is INDETERMINATE "no_shard_job".
sector_run_read <- function(dir, label, job_list, run_id = NA_character_) {
  stop_with <- function(why) list(outcome = "INDETERMINATE", reason_class = why, tab = NULL, running = integer(), missing = integer(),
                                  rejected = integer(), detail = character())
  files <- list.files(dir, pattern = "^jobs_page[0-9]+[.]json$", full.names = TRUE)
  if (length(files) == 0L) {
    return(stop_with("jobs_missing"))
  }
  files <- files[order(as.integer(sub("^.*jobs_page([0-9]+)[.]json$", "\\1", files)))]
  texts <- vapply(files, function(p) paste(readLines(p, warn = FALSE), collapse = "\n"), character(1), USE.NAMES = FALSE)
  merged <- tryCatch(sector_merge_job_pages(texts), error = function(e) NULL)
  if (is.null(merged)) {
    return(stop_with("jobs_unreadable"))
  }
  states <- sector_job_states(merged)
  if (any(states$kind %in% "batch")) {
    return(sector_run_read_batches(dir, label, job_list, run_id, merged, states, stop_with))
  }
  shard <- states[!is.na(states$job), , drop = FALSE]
  if (nrow(shard) == 0L) {
    return(stop_with("no_shard_job")) # a preflight that failed, a matrix that never expanded: nothing to record
  }
  if (is.na(run_id)) {
    run_id <- sector_saved_run_id(dir)
  }
  records <- sector_job_records(merged)
  detail <- character()
  state <- stats::setNames(rep("ok", nrow(shard)), shard$job)
  rows <- lapply(seq_len(nrow(shard)), function(i) {
    j <- shard$job[i]
    f <- file.path(dir, sprintf("shard-%d.log", j))
    if (!identical(shard$status[i], "completed")) {
      state[[as.character(j)]] <<- "job_running"
      return(sector_empty_row(j, label))
    }
    if (!file.exists(f)) {
      state[[as.character(j)]] <<- "log_missing"
      if (!is.na(shard$no_log_reason[i])) {
        detail <<- c(detail, sprintf("job %d: %s", j, shard$no_log_reason[i]))
      }
      return(sector_empty_row(j, label))
    }
    lines <- iconv(readLines(f, warn = FALSE, encoding = "UTF-8"), "UTF-8", "UTF-8", sub = "")
    tryCatch(sector_parse_log(sector_prefix_job_log(sprintf("shard %d", j), lines), label, job_list = job_list, expected_jobs = j),
             error = function(e) {
               state[[as.character(j)]] <<- "log_rejected"
               detail <<- c(detail, sprintf("job %d: %s", j, gsub("\\s+", " ", conditionMessage(e))))
               sector_empty_row(j, label)
             })
  })
  tab <- if (length(rows) == 0L) sector_empty_row(0L, label)[0L, , drop = FALSE] else do.call(rbind, rows)
  tab <- sector_job_table(tab, records)
  tab$run_id <- rep(as.character(run_id), nrow(tab))
  tab$read_state <- unname(state[as.character(tab$job)])
  tab <- tab[order(tab$job), c("job", "label", "run_id", setdiff(names(tab), c("job", "label", "run_id"))), drop = FALSE]
  rownames(tab) <- NULL
  pick <- function(s) as.integer(tab$job[tab$read_state %in% s])
  reasons <- c(if (length(pick("job_running")) > 0L) "job_running", if (length(pick("log_missing")) > 0L) "log_missing",
               if (length(pick("log_rejected")) > 0L) "log_rejected")
  list(outcome = if (length(reasons) == 0L) "OK" else "INDETERMINATE", reason_class = if (length(reasons) == 0L) "ok" else paste(reasons, collapse = "+"),
       tab = tab, running = pick("job_running"), missing = pick("log_missing"), rejected = pick("log_rejected"), detail = detail)
}

# A saved run of batch jobs (plan 0053) as the job table: one row per unit that a batch log named (the units of its setup line). A batch
# that is not finished, has no saved log or is rejected by the parser gives no row: its units are not known without the log. The classes
# of such batches are in `problem`, and `unread` counts the batches whose log was never read (missing or rejected); sector_bind_runs() gives
# the units no run reported their rows, once over all runs, so a re-run that covers them cures them. The files such a batch stored are not
# counted, which the gate reports (sector_gate_record(), `unread_batches`).
sector_run_read_batches <- function(dir, label, job_list, run_id, merged, states, stop_with) {
  batches <- states[states$kind %in% "batch", , drop = FALSE]
  if (is.na(run_id)) {
    run_id <- sector_saved_run_id(dir)
  }
  records <- sector_job_records(merged)
  detail <- character()
  problem <- character()
  unread <- 0L # the batches whose log was never read, except one that cannot have stored anything
  time_lost <- FALSE # TRUE when a batch that ran has no readable log: its seconds are unknown, whatever it stored
  parts <- list()
  for (i in seq_len(nrow(batches))) {
    f <- file.path(dir, sector_job_log_file("batch", batches$number[i]))
    if (!identical(batches$status[i], "completed")) {
      problem <- c(problem, "job_running")
    } else if (!file.exists(f)) {
      problem <- c(problem, "log_missing")
      if (!is.na(batches$no_log_reason[i])) {
        detail <- c(detail, sprintf("%s: %s", batches$name[i], batches$no_log_reason[i]))
      } else {
        time_lost <- TRUE
        if (!identical(batches$upload_ran[i], FALSE)) unread <- unread + 1L # an upload that did not run stored nothing
      }
    } else {
      lines <- iconv(readLines(f, warn = FALSE, encoding = "UTF-8"), "UTF-8", "UTF-8", sub = "")
      reject <- function(why) {
        problem <<- c(problem, "log_rejected")
        detail <<- c(detail, sprintf("%s: %s", batches$name[i], gsub("\\s+", " ", why)))
        time_lost <<- TRUE
        if (!identical(batches$upload_ran[i], FALSE)) unread <<- unread + 1L # an upload that did not run stored nothing
        NULL
      }
      part <- tryCatch(sector_parse_log(sector_prefix_job_log(batches$name[i], lines), label, job_list = job_list),
                       error = function(e) reject(conditionMessage(e)))
      if (is.data.frame(part) && nrow(part) == 0L) {
        reject("the log gives no row: it has no setup line, so the units this batch was given are not known")
      } else if (is.data.frame(part)) {
        parts[[length(parts) + 1L]] <- part
      }
    }
  }
  tab <- if (length(parts) == 0L) {
    none <- sector_empty_row(0L, label)[0L, , drop = FALSE]
    for (nm in sector_batch_columns()) none[[nm]] <- logical(0)
    none
  } else {
    do.call(rbind, parts)
  }
  tab <- sector_job_table(tab, records)
  tab$run_id <- rep(as.character(run_id), nrow(tab))
  tab$read_state <- rep("ok", nrow(tab))
  tab <- tab[order(tab$job), c("job", "label", "run_id", setdiff(names(tab), c("job", "label", "run_id"))), drop = FALSE]
  rownames(tab) <- NULL
  reasons <- intersect(c("job_running", "log_missing", "log_rejected"), problem)
  list(kind = "batch", label = label, run_id = as.character(run_id),
       outcome = if (length(reasons) == 0L) "OK" else "INDETERMINATE", reason_class = if (length(reasons) == 0L) "ok" else paste(reasons, collapse = "+"),
       tab = tab, running = integer(), running_batches = batches$name[!batches$status %in% "completed"], missing = integer(), rejected = integer(),
       detail = detail, problem = reasons, unread = unread, time_lost = time_lost)
}

# The job table of every run read: the tables bound as they are for one-unit jobs. For batches (plan 0053) a run holds rows only for the
# units its logs named; the units of `job_list` that no run named are worked out once, over all runs: each gets a row of NA with the unit
# state "not_reported" and the read state of the worst problem any run had (job_running, log_missing, log_rejected), else "ok". A unit
# that any run reported, a re-run of one unit included, has no such row, so a re-run cures the units of a batch whose log was lost.
sector_bind_runs <- function(reads, job_list) {
  tabs <- lapply(reads, function(r) r$tab)
  if (!any(vapply(reads, function(r) identical(r$kind, "batch"), logical(1)))) {
    return(do.call(rbind, tabs))
  }
  full <- Filter(function(t) nrow(t) > 0L, tabs)
  tab <- if (length(full) == 0L) tabs[[1L]] else do.call(rbind, full)
  unseen <- setdiff(job_list$job, tab$job)
  if (length(unseen) == 0L) {
    return(tab)
  }
  problems <- unlist(lapply(reads, function(r) r$problem))
  worst <- intersect(c("job_running", "log_missing", "log_rejected"), problems)
  from <- which(vapply(reads, function(r) length(r$problem) > 0L, logical(1)))
  src <- reads[[if (length(from) > 0L) from[1L] else 1L]]
  miss <- do.call(rbind, lapply(unseen, function(u) {
    r <- sector_empty_row(u, src$label)
    for (nm in setdiff(names(tab), names(r))) r[[nm]] <- NA
    r <- r[, names(tab), drop = FALSE]
    r$unit_state <- "not_reported"
    r$run_id <- src$run_id
    r$read_state <- if (length(worst) > 0L) worst[1L] else "ok"
    r
  }))
  out <- rbind(tab, miss)
  out <- out[order(out$job), , drop = FALSE]
  rownames(out) <- NULL
  out
}

# ---- the hosted copies ----------------------------------------------------------------------------------------------------------------------

# The table of copies sector_accepted_copies() reads, one row per job attempt of `tab`: a copy is ok when its upload was accepted and
# its read back passed; its time is the read back's, else the upload's, else the compute's finish.
sector_copy_table <- function(tab, job_list) {
  at <- match(tab$job, job_list$job)
  txt <- function(x) as.character(x)
  # an attempt known to have uploaded nothing, in a log that was read, counts 0 bytes: a unit that printed nothing (the upload phase skips a
  # unit that is not finished), and a fill unit that stopped INDETERMINATE and printed no upload (it staged nothing). A unit with a compute
  # line and no upload line may have uploaded before its log ended, so its bytes stay unknown (NA), never zero.
  nothing <- rep(FALSE, nrow(tab))
  if (all(c("unit_state", "read_state") %in% names(tab))) {
    stopped <- if ("fill_state" %in% names(tab)) tab$fill_state %in% "indeterminate" & is.na(tab$upload_status) else rep(FALSE, nrow(tab))
    nothing <- tab$read_state %in% "ok" & (tab$unit_state %in% "not_reported" | stopped)
  }
  fin <- ifelse(!is.na(txt(tab$readback_finished_utc)), txt(tab$readback_finished_utc),
                ifelse(!is.na(txt(tab$upload_finished_utc)), txt(tab$upload_finished_utc), txt(tab$finished_utc)))
  data.frame(job = as.integer(tab$job), label = as.character(tab$label), camera = job_list$camera[at], ccd = job_list$ccd[at],
             shard = job_list$shard[at], ok = tab$upload_status %in% c("uploaded", "already_on_hub") & tab$readback_state %in% "PASS",
             finished_utc = fin, bytes = ifelse(nothing, 0, if ("upload_bytes" %in% names(tab)) pilot_num(tab$upload_bytes) else pilot_num(tab$bytes)),
             n_stars = pilot_num(tab$n_stars), layers = if ("layers" %in% names(tab)) as.character(tab$layers) else rep(NA_character_, nrow(tab)),
             stringsAsFactors = FALSE)
}

# The accepted copies of the jobs `jobs` and what is left over: list(accepted = rows, bytes, stars, shards, orphan_bytes, repeat_share).
# An orphan is any attempt that is not the accepted copy of its job; its bytes are the shard's own bytes as its compute line reported
# them, and NA (unknown, never zero) when an attempt reported none. repeat_share is the share of the jobs with more than one attempt.
# Plan 0053: a table that carries the bytes uploaded (`upload_bytes`) counts those, not the bytes the compute line wrote; `current_layers`
# (the layers the stages still to run store, with the status and search files) adds `current` = list(bytes, stars, shards) of the
# accepted copies stored with exactly those layers, the rate item 4 projects from. NULL for a table of the older kind.
sector_copy_summary <- function(tab, job_list, jobs, current_layers = NULL) {
  t <- tab[tab$job %in% jobs, , drop = FALSE]
  if (nrow(t) == 0L) {
    return(list(accepted = sector_copy_table(t, job_list), bytes = 0, stars = 0, shards = 0L, orphan_bytes = NA_real_, repeat_share = NA_real_,
                n_jobs = 0L, current = if (is.null(current_layers)) NULL else list(bytes = 0, stars = 0, shards = 0L)))
  }
  copies <- sector_copy_table(t, job_list)
  acc <- sector_accepted_copies(copies, "")$accepted
  is_acc <- paste(copies$label, copies$job) %in% paste(acc$label, acc$job)
  left <- copies$bytes[!is_acc]
  per_job <- table(copies$job)
  current <- NULL
  if (!is.null(current_layers)) {
    is_cur <- vapply(acc$layers, function(l) !is.na(l) && setequal(strsplit(l, ",", fixed = TRUE)[[1L]], current_layers), logical(1))
    current <- list(bytes = sum(acc$bytes[is_cur], na.rm = TRUE), stars = sum(acc$n_stars[is_cur], na.rm = TRUE), shards = sum(is_cur))
  }
  list(accepted = acc, bytes = sum(acc$bytes, na.rm = TRUE), stars = sum(acc$n_stars, na.rm = TRUE), shards = nrow(acc),
       orphan_bytes = if (length(left) == 0L) 0 else if (anyNA(left)) NA_real_ else sum(left), repeat_share = sum(per_job > 1L) / length(per_job),
       n_jobs = length(per_job), current = current)
}

# ---- the gate ----------------------------------------------------------------------------------------------------------------------------------

# The start-up of a job without the wait for a runner (restore plus shell build): median seconds and its share of the median job.
# Reported next to item 7, never judged: a dispatch that caps the jobs at once makes the later jobs wait for the earlier ones, and
# item 7 as the plan words it counts that wait.
sector_item7_without_wait <- function(tab) {
  r <- sector_runner_jobs(tab) # over the runner jobs, as item 7 is: the start-up of a job is paid once for all its units
  secs <- sector_median(r$startup_no_wait_seconds)
  job <- sector_median(r$job_seconds)
  list(seconds = secs, share = if (is.na(secs) || is.na(job) || job <= 0) NA_real_ else secs / job)
}

sector_gate_fmt <- function(x) {
  if (length(x) != 1L || is.na(x)) "" else if (is.numeric(x)) format(x, digits = 12, scientific = FALSE, trim = TRUE) else as.character(x)
}

# What is stored after a chunk (plan 0053): this chunk's summary `s` and, for a later stage, the `prior` tables. Returns list(bytes, stars,
# shards, orphan_bytes, repeat_share, rate, unsure, before_bytes). With no prior it is the chunk's own summary (the stage 1 reading). An
# unknown byte count is never zero: a sum that holds one is NA. An earlier table that is absent is named in `unsure`.
sector_stored_totals <- function(s, prior, job_list, current_layers) {
  if (is.null(prior)) {
    return(list(bytes = s$bytes, stars = s$stars, shards = s$shards, orphan_bytes = s$orphan_bytes, repeat_share = s$repeat_share, rate = s$current,
                unsure = character(), before_bytes = NA_real_))
  }
  sum_na <- function(x) if (anyNA(x)) NA_real_ else sum(x)
  summ <- function(t, layers = NULL) sector_copy_summary(t, job_list, unique(t$job), layers)
  stage1 <- if (is.null(prior$stage1)) NULL else summ(prior$stage1)
  fill <- if (is.null(prior$fill)) NULL else summ(prior$fill)
  chunks <- lapply(prior$chunks, summ, layers = current_layers)
  counted <- c(list(s), if (!is.null(stage1)) list(stage1), chunks) # the tables whose stars and shards are done
  stored <- c(counted, if (!is.null(fill)) list(fill))
  num <- function(x, k) vapply(x, function(y) as.numeric(y[[k]]), numeric(1))
  weight <- num(counted, "n_jobs")
  share <- num(counted, "repeat_share")
  rated <- c(list(s), chunks)
  list(bytes = sum_na(num(stored, "bytes")), stars = sum(num(counted, "stars")), shards = sum(num(counted, "shards")),
       orphan_bytes = sum_na(num(stored, "orphan_bytes")),
       repeat_share = if (sum(weight) == 0 || anyNA(share[weight > 0])) NA_real_ else sum(share[weight > 0] * weight[weight > 0]) / sum(weight),
       rate = if (is.null(s$current)) NULL else list(bytes = sum(vapply(rated, function(y) y$current$bytes, numeric(1))),
                                                    stars = sum(vapply(rated, function(y) y$current$stars, numeric(1))),
                                                    shards = sum(vapply(rated, function(y) as.numeric(y$current$shards), numeric(1)))),
       unsure = if (is.null(prior$stage1) || length(prior$missing) > 0L) "earlier_chunk_not_recorded" else character(),
       before_bytes = sum_na(c(num(stored[-1L], "bytes"), num(stored[-1L], "orphan_bytes"))))
}

# The number of batches a recorded table never read, from the `unread_batches` row of its gate table: 0 for a table recorded without the
# row (stage 1 and the other tables of one-unit jobs have none to lose), NA (unknown, never 0) when the gate table is absent.
sector_gate_unread <- function(gate_path) {
  if (!file.exists(gate_path)) {
    return(NA_real_)
  }
  g <- utils::read.csv(gate_path, stringsAsFactors = FALSE, colClasses = "character")
  v <- g$value[g$part %in% "unread_batches"]
  if (length(v) == 0L) 0 else as.numeric(pilot_whole_number(v[1L]))
}

# The committed tables of what is stored before a chunk of a later stage: list(stage1, fill, chunks, missing, counted, unread). `fill` is
# optional (NULL when it was not recorded, which is no gap); `missing` names the tables that should exist and do not: stage 1, and each
# chunk of an earlier stage and each earlier chunk of this one. `counted` is the file name of each jobs table that was read, in the order
# read, and `unread` the unread batches its gate table reports (sector_gate_unread()), one for each.
sector_prior_tables <- function(out_dir, stage, chunk, stages, job_list) {
  counted <- character()
  unread <- numeric()
  read <- function(p) {
    if (!file.exists(p)) {
      return(NULL)
    }
    counted <<- c(counted, basename(p))
    unread <<- c(unread, sector_gate_unread(sub("_jobs[.]csv$", "_gate.csv", p)))
    utils::read.csv(p, stringsAsFactors = FALSE)
  }
  stage1 <- read(sector_record_paths(stages[1L], out_dir, stages)[["jobs"]])
  fill <- read(sector_record_paths(SECTOR_FILL_STAGE, out_dir, stages)[["jobs"]])
  missing <- if (is.null(stage1)) stages[1L] else character()
  chunks <- list()
  for (st in stages[-1L]) {
    before <- match(st, stages) - match(stage, stages)
    upto <- if (before < 0L) max(job_list$chunk[job_list$stage == st], na.rm = TRUE) else if (before == 0L) chunk - 1L else 0L
    for (k in seq_len(upto)) {
      t <- read(sector_record_paths(st, out_dir, stages, chunk = k)[["jobs"]])
      if (is.null(t)) missing <- c(missing, paste(st, "chunk", k)) else chunks[[length(chunks) + 1L]] <- t
    }
  }
  list(stage1 = stage1, fill = fill, chunks = chunks, missing = missing, counted = counted, unread = unread)
}

# The earlier tables a recorded chunk counted, read again by the names its gate table holds (the `prior_tables` row) and not by what is in
# the folder now: a table recorded afterwards is not counted, a counted table that changed is read as it is. `tables` and `missing` are the
# texts of the `prior_tables` and `prior_missing` rows (names joined by ";"). Returns list(prior, absent): `absent` names the counted
# tables that are no longer there, and `prior` is then NULL.
sector_prior_named <- function(out_dir, tables, missing, stages) {
  split <- function(x) if (length(x) == 1L && !is.na(x) && nzchar(x)) strsplit(x, ";", fixed = TRUE)[[1L]] else character()
  names_ <- basename(split(tables))
  paths <- file.path(out_dir, names_)
  if (!all(file.exists(paths))) {
    return(list(prior = NULL, absent = names_[!file.exists(paths)]))
  }
  stage1_name <- basename(sector_record_paths(stages[1L], out_dir, stages)[["jobs"]])
  fill_name <- basename(sector_record_paths(SECTOR_FILL_STAGE, out_dir, stages)[["jobs"]])
  prior <- list(stage1 = NULL, fill = NULL, chunks = list(), missing = split(missing), counted = names_, unread = numeric())
  for (i in seq_along(names_)) {
    t <- utils::read.csv(paths[i], stringsAsFactors = FALSE)
    prior$unread <- c(prior$unread, sector_gate_unread(sub("_jobs[.]csv$", "_gate.csv", paths[i])))
    if (identical(names_[i], stage1_name)) {
      prior$stage1 <- t
    } else if (identical(names_[i], fill_name)) {
      prior$fill <- t
    } else {
      prior$chunks[[length(prior$chunks) + 1L]] <- t
    }
  }
  list(prior = prior, absent = character())
}

# The size rule (item 4) over everything stored, for a chunk's record and for the closing of a stage (one function, so the two read it alike):
# `s` is the summary of the copies the reading is about (sector_copy_summary()), `prior` what was recorded before it (sector_prior_tables(), or
# NULL), `unread_batches` the batch logs of this recording that were never read (NULL: not counted). The unread batches of the earlier tables
# (`prior$unread`) count the same way, and NA among them is `unread_batch_unknown`. Returns list(st = sector_stored_totals(), size =
# sector_item4_size()).
sector_size_reading <- function(s, prior, unread_batches, job_list, selection, hosted, cfg, current_layers) {
  st <- sector_stored_totals(s, prior, job_list, current_layers)
  unread_all <- (if (is.null(unread_batches)) 0 else as.numeric(unread_batches)) + (if (is.null(prior$unread)) 0 else if (anyNA(prior$unread)) NA_real_ else sum(prior$unread))
  unread_reason <- if (is.na(unread_all)) "unread_batch_unknown" else if (unread_all > 0) "unread_batch" else character()
  size <- sector_item4_size(st$bytes, st$stars, st$shards, stars_left = sum(selection$n_stars) - st$stars, shards_left = nrow(job_list) - st$shards,
                            orphan_bytes = st$orphan_bytes, repeat_share = st$repeat_share, hosted_before = hosted$total, cfg = cfg,
                            rate = st$rate, extra_unsure = c(st$unsure, unread_reason))
  list(st = st, size = size)
}

# The one-detector gate of the jobs of `stage` in `tab` (the job table of every dispatch of the stage, a re-run under its own label
# included): the chunk reading (items 6, 4, 7, 8, memory, completeness, search errors) and the running size projection, both by the
# functions of R/sector_verdict.R, plus a `logs` part (INDETERMINATE when a log was missing or rejected). `baseline` is
# sector_baseline(), `hosted` is sector_hosted_bytes(), `cfg` the pilot's and the sector's settings together. Returns list(outcome,
# reason_class, table = the committed gate table, result = the combined verdict).
# Plan 0053: `jobs` (default: every job of the stage) names the units of one chunk, and `current_layers` (default NULL) the layers whose
# copies set the bytes per star of the size projection. `prior` (default NULL: the stage 1 reading, unchanged) is what the stages recorded
# before this chunk already store, from sector_prior_tables(): list(stage1, fill, chunks, missing). Its bytes count in full, accepted and
# orphan, and its stars and shards are not projected again; the fill adds bytes but no stars or shards; the rate for the stars still to
# run comes from every copy stored with the current layers, this chunk's and the earlier chunks'.
# `unread_batches` (default NULL: not counted, as for the stage 1 tables of one-unit jobs) is the number of batch logs of this recording that
# were never read (a log lost, expired or rejected, even when a re-run covers its units): the files that attempt stored may not be counted
# in the bytes, so the size rule is undecided (`unread_batch`; a known part over the bound is still FAIL). The unread batches of the earlier
# tables (`prior$unread`, from their gate tables) count the same way, and NA among them is `unread_batch_unknown`. The gate table reports the
# number, and with a `prior` also the names of the earlier tables counted and of those that were missing, so --check reads exactly those.
sector_gate_record <- function(stage, tab, job_list, selection, baseline, cfg, hosted, max_parallel = NA_integer_, jobs = NULL,
                               current_layers = NULL, prior = NULL, unread_batches = NULL) {
  if (is.null(jobs)) jobs <- job_list$job[job_list$stage == stage]
  parts <- sector_chunk_results(tab, jobs, baseline, cfg)
  chunk <- sector_combine(parts)
  s <- sector_copy_summary(tab, job_list, jobs, current_layers)
  reading <- sector_size_reading(s, prior, unread_batches, job_list, selection, hosted, cfg, current_layers)
  st <- reading$st
  size <- reading$size
  bad <- if ("read_state" %in% names(tab)) setdiff(unique(tab$read_state[tab$job %in% jobs]), c("ok", NA)) else character()
  logs <- if (length(bad) == 0L) list(outcome = "PASS", reason_class = "ok") else list(outcome = "INDETERMINATE", reason_class = paste(sort(bad), collapse = "+"))
  base <- sector_gate_one_detector(chunk, size)
  final <- sector_combine(list(gate = base, logs = logs))

  judged <- function(part, r) data.frame(stage = stage, part = part, kind = "judged", outcome = r$outcome, reason_class = r$reason_class, value = "",
                                         stringsAsFactors = FALSE)
  rep_row <- function(part, x) data.frame(stage = stage, part = part, kind = "reported", outcome = "REPORTED", reason_class = "", value = sector_gate_fmt(x),
                                          stringsAsFactors = FALSE)
  t <- tab[tab$job %in% jobs, , drop = FALSE]
  no_wait <- sector_item7_without_wait(t)
  reported <- list(
    failed_429_share = parts$item6_mast$reported$failed_429_share, nonok_share = parts$item6_mast$reported$nonok_share,
    fetch_ratio = parts$item6_mast$reported$fetch_ratio, startup_seconds_median = parts$item7_nix_start$startup_seconds,
    job_seconds_median = parts$item7_nix_start$job_seconds, startup_no_wait_seconds = no_wait$seconds, startup_no_wait_share = no_wait$share,
    stars_searched_per_job = parts$item8_job_seconds$reported$stars_searched_per_job,
    search_seconds_per_star = parts$item8_job_seconds$reported$search_seconds_per_star, job_seconds_ratio = parts$item8_job_seconds$reported$ratio,
    peak_rss_bytes_max = parts$memory$max_peak_bytes, peak_rss_limit_bytes = parts$memory$limit_bytes, search_error_share = parts$search_errors$share,
    accepted_shards = s$shards, accepted_stars = s$stars, accepted_bytes = s$bytes,
    bytes_per_star = if (s$stars > 0) s$bytes / s$stars else NA_real_, orphan_bytes = s$orphan_bytes, repeat_share = s$repeat_share,
    hosted_before_bytes = hosted$total, total_bytes = size$total_bytes, lower_bound_bytes = size$lower_bound_bytes, budget_bytes = size$budget_bytes,
    jobs_expected = length(jobs), jobs_reported = length(unique(t$job[!is.na(t$n_stars)])))
  if (!is.null(prior)) {
    reported <- c(reported, list(stored_before_bytes = st$before_bytes, prior_tables = paste(prior$counted, collapse = ";"),
                                 prior_missing = paste(prior$missing, collapse = ";")))
  }
  if (!is.null(unread_batches)) {
    reported <- c(reported, list(unread_batches = unread_batches))
  }
  if (!is.na(max_parallel)) {
    reported <- c(reported, list(max_parallel_input = max_parallel))
  }
  table <- rbind(do.call(rbind, Map(judged, names(parts), parts)), judged("chunk", chunk), judged("size", size), judged("logs", logs),
                 do.call(rbind, Map(rep_row, names(reported), reported)), judged("gate", final))
  rownames(table) <- NULL
  list(outcome = final$outcome, reason_class = final$reason_class, table = table, result = final)
}

# The record of the fill of stage 1 (plan 0053): the results rule over its units and the state of their logs. Returns the same list as
# sector_gate_record(): list(outcome, reason_class, table, result). `unread_batches` (default NULL: no row) is the number of batch logs of the
# recording that were never read, reported for the chunks that read this table's bytes (see sector_gate_record()).
sector_fill_gate_record <- function(tab, jobs, unread_batches = NULL) {
  t <- tab[tab$job %in% jobs, , drop = FALSE]
  j <- sector_judged_rows(t) # each unit by its accepted attempt: the figures of a re-run replace those of the attempt it cured
  tot <- function(k) if (!k %in% names(j) || anyNA(j[[k]])) NA_real_ else sum(j[[k]])
  rule <- sector_results_check(t, length(jobs))
  bad <- if ("read_state" %in% names(t)) setdiff(unique(t$read_state), c("ok", NA)) else character()
  logs <- if (length(bad) == 0L) list(outcome = "PASS", reason_class = "ok") else list(outcome = "INDETERMINATE", reason_class = paste(sort(bad), collapse = "+"))
  upl <- sector_item4_commits(t, length(jobs), list(pilot_upload_tries = Inf))
  final <- sector_combine(list(results = rule, uploads = upl, logs = logs))
  judged <- function(part, r) data.frame(stage = SECTOR_FILL_STAGE, part = part, kind = "judged", outcome = r$outcome, reason_class = r$reason_class,
                                         value = "", stringsAsFactors = FALSE)
  reported <- list(jobs_expected = length(jobs), jobs_reported = sum(j$unit_state %in% "reported"), stars_refetched = tot("fill_n_refetched"),
                   refetch_failed = tot("fill_n_refetch_failed"), refetch_usable = tot("fill_n_refetch_usable"))
  if (!is.null(unread_batches)) reported <- c(reported, list(unread_batches = unread_batches))
  table <- rbind(judged("results", rule), judged("uploads", upl), judged("logs", logs),
                 data.frame(stage = SECTOR_FILL_STAGE, part = names(reported), kind = "reported", outcome = "REPORTED", reason_class = "",
                            value = vapply(reported, sector_gate_fmt, character(1), USE.NAMES = FALSE), stringsAsFactors = FALSE),
                 judged("gate", final))
  rownames(table) <- NULL
  list(outcome = final$outcome, reason_class = final$reason_class, table = table, result = final)
}

# ---- the run log ----------------------------------------------------------------------------------------------------------------------------------

# Run-log rows of one label of `tab`: the seconds of each step summed over the jobs (setup, fetch and write, search, upload and listing,
# read back, start-up, the whole job) and the hosted bytes of the upload step. `n_workers` is the cap on the jobs at once (or the number of jobs).
# A table of batches (it has a `runner_job` column, plan 0053) pays the setup and the start-up once for each runner job, not once for each
# unit: its setup rows are the setup seconds of the jobs (from their setup lines), its start-up the start-up of each job once and its whole
# job the seconds of each job (sector_runner_jobs()). The steps of the units themselves are summed over the units as before.
sector_run_log_rows <- function(tab, label, n_workers, timestamp_utc, git_sha, unread_labels = character()) {
  t <- tab[tab$label == label, , drop = FALSE]
  if (nrow(t) == 0L) {
    cli::cli_abort("The job table has no row of the label {.val {label}}.")
  }
  ssum <- function(x) if (all(is.na(x))) NA_real_ else sum(x, na.rm = TRUE)
  steps <- list(setup = pilot_num(t$setup_seconds), fetch_write = pilot_num(t$fetch_seconds) + pilot_num(t$write_seconds),
                search = pilot_num(t$search_seconds), upload = pilot_num(t$upload_seconds) + pilot_num(t$verify_seconds),
                readback = pilot_num(t$readback_seconds), startup = pilot_num(t$startup_seconds), job_total = pilot_job_seconds(t))
  if ("runner_job" %in% names(t)) {
    jobs <- sector_runner_jobs(t)
    first <- !duplicated(t$runner_job) & !is.na(t$runner_job)
    steps$setup <- if ("batch_setup_seconds" %in% names(t)) pilot_num(t$batch_setup_seconds[first]) else NA_real_
    steps$startup <- jobs$startup_seconds
    # a partial sum is never shown as the total: not when a runner job's seconds are unknown, nor when a batch of this label that ran was never read
    steps$job_total <- if (anyNA(jobs$job_seconds) || label %in% unread_labels) NA_real_ else jobs$job_seconds
  }
  stars <- ssum(pilot_num(t$n_stars))
  dplyr::bind_rows(lapply(names(steps), function(s) {
    run_log_row(SECTOR_RECORD_LOG_STAGE, label, s, stars, n_workers, ssum(steps[[s]]),
                bytes_out = if (s == "upload") ssum(pilot_num(if ("upload_bytes" %in% names(t)) t$upload_bytes else t$bytes)) else NA_real_, timestamp_utc = timestamp_utc, git_sha = git_sha)
  }))
}

# ---- the card's records -----------------------------------------------------------------------------------------------------------------------------

# One row per stage for the dataset card: the jobs planned, the jobs hosted (accepted copies), their stars and bytes and the gate outcome,
# read from the committed tables of the stages that were recorded (NA for a stage that was not).
sector_card_records <- function(plans_dir, stages, job_list) {
  worst <- function(x) if ("FAIL" %in% x) "FAIL" else if (all(x %in% "PASS")) "PASS" else "INDETERMINATE"
  rows <- lapply(stages, function(st) {
    jobs <- job_list$job[job_list$stage == st]
    out <- data.frame(stage = st, jobs_planned = length(jobs), jobs_hosted = NA_integer_, stars = NA_real_, bytes = NA_real_, gate = NA_character_,
                      stringsAsFactors = FALSE)
    # stage 1 is recorded whole; a later stage is recorded one chunk at a time (plan 0053): the jobs, stars and bytes of the chunks recorded
    # so far are summed, and the stage's gate is reported only when every chunk is recorded
    paths <- if (identical(st, stages[1L])) {
      list(sector_record_paths(st, plans_dir, stages))
    } else {
      lapply(seq_len(max(job_list$chunk[job_list$stage == st], na.rm = TRUE)), function(k) sector_record_paths(st, plans_dir, stages, chunk = k))
    }
    have_jobs <- vapply(paths, function(p) file.exists(p[["jobs"]]), logical(1))
    if (any(have_jobs)) {
      sums <- lapply(paths[have_jobs], function(p) {
        t <- utils::read.csv(p[["jobs"]], stringsAsFactors = FALSE)
        sector_copy_summary(t, job_list, unique(t$job))
      })
      out$jobs_hosted <- as.integer(sum(vapply(sums, function(y) as.numeric(y$shards), numeric(1))))
      out$stars <- sum(vapply(sums, function(y) y$stars, numeric(1)))
      out$bytes <- sum(vapply(sums, function(y) y$bytes, numeric(1)))
    }
    have_gate <- vapply(paths, function(p) file.exists(p[["gate"]]), logical(1))
    if (all(have_gate)) {
      out$gate <- worst(vapply(paths, function(p) {
        g <- utils::read.csv(p[["gate"]], stringsAsFactors = FALSE)
        g$outcome[g$part == "gate" & g$kind == "judged"][1L]
      }, character(1)))
    }
    out
  })
  do.call(rbind, rows)
}

# ---- arguments -----------------------------------------------------------------------------------------------------------------------------------------

# The arguments of scripts/record_sector_gate.R. Returns list(usage_error = NULL or text, stage, mode = "record", "check" or "close" (--close, the
# closing of the one-camera stage: R/sector_close.R), check, runs, dry_run, max_parallel, save, out). `runs` has one row per --run=<id>:<label> (kind "run") or --from-dir=<folder>:<label> (kind "dir").
sector_record_args <- function(args, stages) {
  bad <- function(msg) list(usage_error = msg)
  flags <- c("stage", "run", "from-dir", "max-parallel", "save", "out", "chunk")
  switches <- c("check", "dry-run", "close")
  known <- vapply(args, function(a) any(startsWith(a, paste0("--", flags, "="))) || a %in% paste0("--", switches), logical(1))
  if (!all(known)) {
    return(bad(paste0("unknown argument: ", args[!known][1L])))
  }
  val <- function(name) sub(paste0("^--", name, "="), "", grep(paste0("^--", name, "="), args, value = TRUE))
  stage <- val("stage")
  if (length(stage) != 1L || !stage %in% c(stages, SECTOR_FILL_STAGE)) {
    return(bad(paste0("--stage=<one of ", paste(c(stages, SECTOR_FILL_STAGE), collapse = ", "), "> is required, once")))
  }
  # plan 0053: a later stage is recorded one chunk at a time (--chunk=<k>); stage 1 and the fill are recorded whole
  chunk_txt <- val("chunk")
  chunk <- NA_integer_
  if (length(chunk_txt) > 1L) {
    return(bad("--chunk is given once"))
  }
  # plan 0054: --close closes the one-camera stage from the committed tables of all its chunks, so it takes no chunk, run or folder
  close <- "--close" %in% args
  if (close && identical(stage, stages[3L])) {
    return(bad(paste0("closing of the stage ", stage, " is not built here")))
  }
  if (close && !identical(stage, stages[2L])) {
    return(bad(paste0("--close is for the stage ", stages[2L], " only")))
  }
  if (close) {
    if (length(chunk_txt) > 0L) {
      return(bad("--chunk is not used with --close: the closing reads every chunk"))
    }
  } else if (stage %in% stages[-1L]) {
    chunk <- if (length(chunk_txt) == 1L) pilot_whole_number(chunk_txt) else NA_integer_
    if (is.na(chunk) || chunk < 1L) {
      return(bad(paste0("--chunk=<a whole number of at least 1> is required for the stage ", stage)))
    }
  } else if (length(chunk_txt) > 0L) {
    return(bad(paste0("--chunk is for the later stages only: the stage ", stage, " is recorded whole")))
  }
  check <- "--check" %in% args
  split_label <- function(x) data.frame(head = sub(":[^:]*$", "", x), label = sub("^.*:", "", x), has = grepl(":", x, fixed = TRUE), stringsAsFactors = FALSE)
  runs <- split_label(val("run"))
  dirs <- split_label(val("from-dir"))
  if (close && (nrow(runs) + nrow(dirs) > 0L || length(val("max-parallel")) > 0L || length(val("save")) > 0L)) {
    return(bad("--close reads the committed tables only: --run, --from-dir, --max-parallel and --save are not allowed with it"))
  }
  if (nrow(runs) > 0L && (!all(runs$has) || !all(grepl("^[0-9]+$", runs$head)) || !all(vapply(runs$label, pilot_label_ok, logical(1))))) {
    return(bad("--run=<run id (digits)>:<label (lower case letters, digits, hyphens)>"))
  }
  if (nrow(dirs) > 0L && (!all(dirs$has) || any(!nzchar(dirs$head)) || !all(vapply(dirs$label, pilot_label_ok, logical(1))))) {
    return(bad("--from-dir=<folder>:<label (lower case letters, digits, hyphens)>"))
  }
  if (nrow(runs) > 0L && nrow(dirs) > 0L) {
    return(bad("--run and --from-dir cannot be mixed"))
  }
  # the label is the only attempt key downstream (copy summary, run log rows), so it is given once; so is a run id
  all_labels <- c(runs$label, dirs$label)
  if (anyDuplicated(all_labels) > 0L) {
    return(bad(paste0("the label ", all_labels[duplicated(all_labels)][1L], " is given more than once: each --run or --from-dir needs its own label")))
  }
  if (anyDuplicated(runs$head) > 0L) {
    return(bad(paste0("the run id ", runs$head[duplicated(runs$head)][1L], " is given more than once with --run")))
  }
  if (check && length(val("max-parallel")) > 0L) {
    return(bad("--max-parallel is not allowed with --check: the check reads the cap from the committed gate table"))
  }
  if (check && nrow(runs) > 0L) {
    return(bad("--check reads the committed tables and, with --from-dir, saved logs; it fetches nothing, so --run is not allowed"))
  }
  if (!check && !close && nrow(runs) + nrow(dirs) == 0L) {
    return(bad("give at least one --run=<id>:<label> or --from-dir=<folder>:<label>, or --check"))
  }
  mp <- val("max-parallel")
  max_parallel <- NA_integer_
  if (length(mp) > 0L) {
    max_parallel <- if (length(mp) == 1L) pilot_whole_number(mp) else NA_integer_
    if (is.na(max_parallel) || max_parallel < 1L) {
      return(bad("--max-parallel must be one whole number of at least 1 (the cap that was typed as the dispatch's input)"))
    }
  }
  save <- val("save")
  if (length(save) > 1L || (length(save) == 1L && (nrow(runs) == 0L || !nzchar(save)))) {
    return(bad("--save=<folder> is for --run only, once"))
  }
  out <- val("out")
  if (length(out) > 1L || (length(out) == 1L && !nzchar(out))) {
    return(bad("--out=<folder> is given once and is not empty"))
  }
  list(usage_error = NULL, stage = stage, chunk = chunk, mode = if (close) "close" else if (check) "check" else "record", check = check,
       runs = rbind(data.frame(kind = character(), id = character(), dir = character(), label = character(), stringsAsFactors = FALSE),
                    if (nrow(runs) > 0L) data.frame(kind = "run", id = runs$head, dir = NA_character_, label = runs$label, stringsAsFactors = FALSE),
                    if (nrow(dirs) > 0L) data.frame(kind = "dir", id = NA_character_, dir = dirs$head, label = dirs$label, stringsAsFactors = FALSE)),
       dry_run = "--dry-run" %in% args, max_parallel = max_parallel, save = if (length(save) == 1L) save else NA_character_,
       out = if (length(out) == 1L) out else NA_character_)
}

# ---- the main routine -----------------------------------------------------------------------------------------------------------------------------------

# The committed tables the gate is derived from, read from `root`: list(selection, baseline, hosted) or NULL with an error text.
sector_record_inputs <- function(ctx) {
  p <- function(rel) file.path(ctx$root, rel)
  tryCatch({
    selection <- utils::read.csv(p(ctx$cfg$pilot_selection_csv), stringsAsFactors = FALSE)
    baseline <- sector_baseline(utils::read.csv(p(ctx$cfg$pilot_baseline_branches)), utils::read.csv(p(SECTOR_COMMITTED_TABLES[["pilot_verdict"]])))
    hosted <- sector_hosted_bytes(utils::read.csv(p(SECTOR_COMMITTED_TABLES[["full_run"]])), utils::read.csv(p(SECTOR_COMMITTED_TABLES[["pilot_shards"]])))
    list(selection = selection, baseline = baseline, hosted = hosted, error = NULL)
  }, error = function(e) list(error = conditionMessage(e)))
}

# One committed table as the lines write.csv() gives it, so a recomputation can be compared with the file.
sector_csv_lines <- function(d) {
  f <- tempfile(fileext = ".csv")
  on.exit(unlink(f), add = TRUE)
  utils::write.csv(d, f, row.names = FALSE)
  readLines(f, warn = FALSE)
}

# Record (or check) the gate of one stage. `opts` is sector_record_args(); `ctx` holds the settings (root, cfg, shard_size, stages, repo,
# tries, wait_s, out_dir, run_log_csv, data_dir, git_sha); `gh_fn(args)` runs one read-only `gh` call. Returns list(exit, outcome,
# reason_class, message): record mode exits 0 PASS, 1 FAIL, 3 INDETERMINATE (nothing is written while a job still runs); check mode
# exits 0 when the committed tables equal the recomputation, 1 when they differ, 3 when they cannot be read; 2 is usage.
sector_record_main <- function(opts, ctx, gh_fn, sleep_fn = Sys.sleep, now = Sys.time()) {
  done <- function(exit, outcome, reason, msg = "") {
    cat(if (nzchar(msg)) paste0(msg, "\n"))
    list(exit = exit, outcome = outcome, reason_class = reason, message = msg)
  }
  if (!is.null(opts$usage_error)) {
    return(done(2L, NA_character_, "usage", opts$usage_error))
  }
  stage <- opts$stage
  is_fill <- identical(stage, SECTOR_FILL_STAGE)
  chunk <- if (is.null(opts$chunk)) NA_integer_ else opts$chunk
  inputs <- sector_record_inputs(ctx)
  if (!is.null(inputs$error)) {
    return(done(3L, "INDETERMINATE", "committed_table_unreadable", paste0("a committed table could not be read: ", inputs$error)))
  }
  job_list <- sector_job_list(inputs$selection, ctx$shard_size, ctx$cfg$sector_chunk_units, ctx$stages)
  if (identical(opts$mode, "close")) {
    recheck <- function(k) {
      sector_record_main(sector_record_args(c(paste0("--stage=", stage), paste0("--chunk=", k), "--check"), ctx$stages), ctx,
                         gh_fn = function(args) cli::cli_abort("The closing reads no run."), now = now)
    }
    return(sector_close_main(opts, ctx, inputs, job_list, recheck, now))
  }
  # the units the table covers: the whole stage 1, the whole fill (the units of stage 1), or one chunk of a later stage
  base_stage <- if (is_fill) ctx$stages[1L] else stage
  in_chunk <- if (is.na(chunk)) rep(TRUE, nrow(job_list)) else job_list$chunk == chunk
  stage_jobs <- job_list[job_list$stage == base_stage & in_chunk, , drop = FALSE]
  if (nrow(stage_jobs) == 0L) {
    return(done(2L, NA_character_, "no_such_chunk", paste0("the stage ", stage, " has no chunk ", chunk)))
  }
  paths <- sector_record_paths(stage, ctx$out_dir, ctx$stages, chunk)
  later <- !is_fill && !identical(stage, ctx$stages[1L])
  current_layers <- if (later) c(ctx$cfg$sector_stored_layers, SECTOR_RESULT_LAYERS) else NULL
  # what the earlier tables already store counts in the size of a later chunk; stage 1 and the fill are read as they were recorded
  prior <- if (later) sector_prior_tables(ctx$out_dir, stage, chunk, ctx$stages, job_list) else NULL
  # the batch logs this recording never read (NULL when the runs are of one-unit jobs: nothing is counted for them)
  unread_of <- function(reads) {
    if (!any(vapply(reads, function(r) identical(r$kind, "batch"), logical(1)))) {
      return(NULL)
    }
    sum(vapply(reads, function(r) as.integer(r$unread %||% 0L), integer(1)))
  }
  gate_of <- function(tab, max_parallel = opts$max_parallel, unread = NULL, prior_used = prior) {
    if (is_fill) {
      return(sector_fill_gate_record(tab, stage_jobs$job, unread_batches = unread))
    }
    sector_gate_record(stage, tab, job_list, inputs$selection, inputs$baseline, ctx$cfg, inputs$hosted, max_parallel, jobs = stage_jobs$job,
                       current_layers = current_layers, prior = prior_used, unread_batches = unread)
  }
  show <- function(g) {
    j <- g$table[g$table$kind == "judged", c("part", "outcome", "reason_class")]
    cat(paste0(format(j$part, width = 18L), " ", format(j$outcome, width = 13L), " ", j$reason_class), sep = "\n")
    cat("GATE (", stage, "): ", g$outcome, "  reason class: ", g$reason_class, "\n", sep = "")
  }

  # the runs, as job tables
  read_runs <- function() {
    reads <- list()
    for (i in seq_len(nrow(opts$runs))) {
      r <- opts$runs[i, ]
      if (identical(r$kind, "run")) {
        dir <- if (is.na(opts$save)) file.path(tempdir(), paste0("sector_run_", r$id)) else if (nrow(opts$runs) == 1L) opts$save else file.path(opts$save, r$id)
        held <- sector_saved_run_id(dir)
        if (!is.na(held) && !identical(held, r$id)) {
          # a folder saved for another run: its logs would be read as this run's. Nothing is fetched or written.
          return(list(stop = done(2L, NA_character_, "save_dir_other_run",
                                  paste0("the --save folder ", dir, " already holds run ", held, ", not run ", r$id, ": use another folder (nothing was fetched or written)"))))
        }
        f <- sector_fetch_run(r$id, ctx$repo, gh_fn, ctx$tries, ctx$wait_s, dir, sleep_fn)
        if (!f$ok) {
          return(list(stop = done(3L, "INDETERMINATE", f$reason_class, paste0("run ", r$id, " could not be read (", f$reason_class, "): ", f$detail))))
        }
        reads[[i]] <- sector_run_read(dir, r$label, stage_jobs, r$id)
      } else {
        reads[[i]] <- sector_run_read(r$dir, r$label, stage_jobs)
      }
      if (reads[[i]]$reason_class %in% c("jobs_missing", "jobs_unreadable", "no_shard_job")) {
        why <- if (identical(reads[[i]]$reason_class, "no_shard_job")) " lists no shard job" else " has no readable job page"
        return(list(stop = done(3L, "INDETERMINATE", reads[[i]]$reason_class, paste0("the run of label ", r$label, why, " (", reads[[i]]$reason_class, ")"))))
      }
    }
    list(reads = reads)
  }

  if (identical(opts$mode, "check")) {
    if (!all(file.exists(paths))) {
      return(done(3L, "INDETERMINATE", "table_absent", paste0("a committed table is absent: ", paste(basename(paths[!file.exists(paths)]), collapse = ", "))))
    }
    committed <- utils::read.csv(paths[["jobs"]], stringsAsFactors = FALSE)
    tab <- committed[, setdiff(names(committed), "stage"), drop = FALSE]
    # the cap that was typed as the dispatch's input is the committed gate table's own row (none: NA), never retyped here
    committed_gate <- utils::read.csv(paths[["gate"]], stringsAsFactors = FALSE, colClasses = "character")
    cap_text <- committed_gate$value[committed_gate$part %in% "max_parallel_input"]
    cap <- if (length(cap_text) == 1L) pilot_whole_number(cap_text) else NA_integer_
    # the number of unread batches is the table's own row (none: not counted), and a chunk reads exactly the earlier tables it counted
    unread_text <- committed_gate$value[committed_gate$part %in% "unread_batches"]
    unread <- if (length(unread_text) == 1L) pilot_whole_number(unread_text) else NULL
    prior_used <- prior
    counted_text <- committed_gate$value[committed_gate$part %in% "prior_tables"]
    if (later && length(counted_text) == 1L) {
      named <- sector_prior_named(ctx$out_dir, counted_text, committed_gate$value[committed_gate$part %in% "prior_missing"], ctx$stages)
      if (length(named$absent) > 0L) {
        return(done(3L, "INDETERMINATE", "table_absent", paste0("a table this chunk counted is absent: ", paste(named$absent, collapse = ", "))))
      }
      prior_used <- named$prior
    }
    g <- gate_of(tab, cap, unread, prior_used)
    show(g)
    same_gate <- identical(sector_csv_lines(g$table), readLines(paths[["gate"]], warn = FALSE))
    same_jobs <- TRUE
    if (nrow(opts$runs) > 0L) {
      rr <- read_runs()
      if (!is.null(rr$stop)) {
        return(rr$stop)
      }
      fresh <- sector_bind_runs(rr$reads, stage_jobs)
      same_jobs <- identical(sector_csv_lines(cbind(stage = stage, fresh)), readLines(paths[["jobs"]], warn = FALSE)) &&
        identical(unread_of(rr$reads), if (is.null(unread)) NULL else as.integer(unread)) # the logs that were never read are part of the record
    }
    msg <- if (same_gate && same_jobs) "CHECK: the committed tables equal the recomputation" else
      paste0("CHECK FAILED: the committed ", paste(c(if (!same_gate) "gate table", if (!same_jobs) "jobs table"), collapse = " and "), " differ from the recomputation")
    res <- done(if (same_gate && same_jobs) 0L else 1L, g$outcome, g$reason_class, msg)
    return(res)
  }

  if (!opts$dry_run && any(file.exists(paths))) {
    return(done(2L, NA_character_, "table_exists", paste0("refusing to overwrite ", paste(basename(paths[file.exists(paths)]), collapse = ", "),
                                                          ": a stage is recorded once; a later reading is a new, dated table")))
  }
  rr <- read_runs()
  if (!is.null(rr$stop)) {
    return(rr$stop)
  }
  running <- sort(unique(unlist(lapply(rr$reads, function(r) r$running))))
  running_batches <- unique(unlist(lapply(rr$reads, function(r) r$running_batches)))
  if (length(running) > 0L) {
    return(done(3L, "INDETERMINATE", "job_running", paste0(length(running), " shard job(s) have not finished; nothing is written (first: job ", running[1L], ")")))
  }
  if (length(running_batches) > 0L) {
    return(done(3L, "INDETERMINATE", "job_running", paste0(length(running_batches), " batch job(s) have not finished; nothing is written (first: ", running_batches[1L], ")")))
  }
  tab <- sector_bind_runs(rr$reads, stage_jobs)
  for (d in unlist(lapply(rr$reads, function(r) r$detail))) cat("log note: ", d, "\n", sep = "")
  g <- gate_of(tab, unread = unread_of(rr$reads))
  show(g)
  if (!opts$dry_run) {
    dir.create(ctx$out_dir, recursive = TRUE, showWarnings = FALSE)
    stamp <- format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    # the rows of every label are bound and appended in ONE call: append_run_log() checks every (stage, run) key before it writes, so a
    # label the log already holds refuses all of them. The two tables are written only after it, so a refusal leaves nothing behind.
    unread_labels <- unlist(lapply(rr$reads, function(r) if (isTRUE(r$time_lost)) r$label)) # the labels with a batch that ran and whose log nobody read
    logged <- tryCatch({
      log_rows <- dplyr::bind_rows(lapply(unique(tab$label), function(lab) {
        workers <- if (is.na(opts$max_parallel)) sum(tab$label == lab) else opts$max_parallel
        sector_run_log_rows(tab, lab, workers, stamp, ctx$git_sha, unread_labels = unread_labels)
      }))
      append_run_log(log_rows, ctx$run_log_csv, ctx$data_dir)
      TRUE
    }, error = function(e) conditionMessage(e))
    if (!isTRUE(logged)) {
      return(done(2L, NA_character_, "run_log_refused", paste0("the run log was not appended and nothing was written: ", logged)))
    }
    utils::write.csv(cbind(stage = stage, tab), paths[["jobs"]], row.names = FALSE)
    utils::write.csv(g$table, paths[["gate"]], row.names = FALSE)
    cat("wrote ", paste(basename(paths), collapse = " and "), " and the run log rows\n", sep = "")
  }
  list(exit = sector_exit_code(g$outcome), outcome = g$outcome, reason_class = g$reason_class, message = "")
}

# sector_record_main() with an unexpected error turned into exit 3 (INDETERMINATE, as scripts/record_sector_step0.R does) and never the
# gate-FAIL code 1: the error text is printed, not swallowed.
sector_record_run <- function(opts, ctx, gh_fn, sleep_fn = Sys.sleep, now = Sys.time()) {
  tryCatch(sector_record_main(opts, ctx, gh_fn, sleep_fn, now), error = function(e) {
    msg <- gsub("\\s+", " ", conditionMessage(e))
    message("record_sector_gate.R: unexpected error, nothing is judged: ", msg)
    list(exit = 3L, outcome = "INDETERMINATE", reason_class = "unexpected_error", message = msg)
  })
}
