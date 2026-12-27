# Step 1 of plan 0049 (GitHub #85): the parser of the sector jobs' logs and job records (items 6, 7 and 8). Each shard job prints the
# pilot's PILOT_TIMING lines (R/pilot_shard.R) and one more tagged line, SECTOR_REPORT, with the MAST failures counted by HTTP class.
# `gh run view --log` puts "<job name>\t<step>\t<time> " in front of every line, and a sector job is named "shard <number>", so a
# line is attributed to its job by that prefix. The pilot's parser reads the PILOT_TIMING lines unchanged (one parser, one set of
# checks); this file adds the grouping by job, the HTTP line, the job records and the table that the verdict functions read.
# No function here reads CONFIG, and nothing here touches the network.

SECTOR_REPORT_TAG <- "SECTOR_REPORT"
SECTOR_HTTP_FIELDS <- c("job", "n_failed_429", "n_failed_4xx", "n_failed_5xx", "n_failed_other")

# One report line: the tag, a space and the fields as one JSON object (NA becomes null).
sector_report_line <- function(fields) {
  paste0(SECTOR_REPORT_TAG, " ", jsonlite::toJSON(fields, auto_unbox = TRUE, na = "null", digits = NA, null = "null"))
}

# The failed downloads of a shard manifest counted by the HTTP class of the failure: 429, other 4xx, 5xx, and everything else (no
# status in the message, or a status that is not 4xx or 5xx). Every failed star is counted in exactly one class.
sector_http_classes <- function(manifest) {
  out <- c(n_failed_429 = 0L, n_failed_4xx = 0L, n_failed_5xx = 0L, n_failed_other = 0L)
  if (is.null(manifest) || nrow(manifest) == 0L) {
    return(out)
  }
  failed <- manifest$status == "download_failed" & !is.na(manifest$status)
  msg <- manifest$message[failed]
  m <- regmatches(msg, regexec("HTTP ([0-9]{3})", msg))
  code <- vapply(m, function(x) if (length(x) == 2L) as.integer(x[2L]) else NA_integer_, integer(1))
  out[["n_failed_429"]] <- sum(!is.na(code) & code == 429L)
  out[["n_failed_4xx"]] <- sum(!is.na(code) & code >= 400L & code < 500L & code != 429L)
  out[["n_failed_5xx"]] <- sum(!is.na(code) & code >= 500L & code < 600L)
  out[["n_failed_other"]] <- sum(is.na(code) | code < 400L | code >= 600L)
  out
}

# The columns of a job row: the compute fields, the upload fields and the read-back fields (as pilot_shards_table() names them) and
# the HTTP classes.
sector_log_columns <- function() {
  up <- setdiff(PILOT_UPLOAD_FIELDS, "shard")
  up <- ifelse(up %in% c("peak_rss_bytes", "finished_utc"), paste0("upload_", up), up)
  rb <- setdiff(PILOT_READBACK_FIELDS, "shard")
  rb <- ifelse(rb %in% c("peak_rss_bytes", "finished_utc"), paste0("readback_", rb), rb)
  unique(c(PILOT_COMPUTE_FIELDS, up, rb, "n_failed_4xx", "n_failed_5xx", "n_failed_other"))
}

# One row of NA for a job: unknown, never zero.
sector_empty_row <- function(job, label) {
  cols <- sector_log_columns()
  row <- as.data.frame(stats::setNames(rep(list(NA), length(cols)), cols), stringsAsFactors = FALSE)
  cbind(data.frame(job = as.integer(job), label = label, stringsAsFactors = FALSE), row)
}

# The lines of a log with the pilot's or the sector's tag, as a data frame of runner job and line. The runner job is "shard <n>" (a job
# of one unit, the old form) or "batch <n>" (a job of several units, plan 0053). A tagged line with neither prefix cannot be attributed
# to a job and stops the parser.
sector_tagged_lines <- function(lines) {
  tagged <- grepl(paste0(PILOT_LOG_TAG, " "), lines, fixed = TRUE) | grepl(paste0(SECTOR_REPORT_TAG, " "), lines, fixed = TRUE)
  lines <- lines[tagged]
  m <- regmatches(lines, regexec("^(shard|batch) ([0-9]+)\t", lines))
  ok <- lengths(m) == 3L
  if (!all(ok)) {
    cli::cli_abort("A tagged log line has no {.val shard <number>} or {.val batch <number>} prefix, so no job can be named for it.")
  }
  kind <- vapply(m, function(x) x[2L], character(1))
  num <- vapply(m, function(x) as.integer(x[3L]), integer(1))
  data.frame(kind = kind, job = num, runner_job = paste(kind, num), line = lines, stringsAsFactors = FALSE)
}

# One tagged line as a list (its JSON); stops on a line that is not a JSON object.
sector_line_json <- function(line, who) {
  tag <- if (grepl(paste0(SECTOR_REPORT_TAG, " "), line, fixed = TRUE)) SECTOR_REPORT_TAG else PILOT_LOG_TAG
  txt <- trimws(sub(paste0("^.*?", tag, " "), "", line, perl = TRUE))
  x <- tryCatch(jsonlite::fromJSON(txt, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(x) || is.null(x$phase)) {
    cli::cli_abort("In the log of {who}, a {.val {tag}} line is not a JSON object with a phase.")
  }
  pilot_null_to_na(x)
}

# The SECTOR_REPORT line of one phase from a job's lines: its fields, or NULL when the job printed none. A second line of the same
# phase is an error.
sector_report_phase <- function(lines, who, phase, need) {
  hit <- lines[grepl(paste0(SECTOR_REPORT_TAG, " "), lines, fixed = TRUE)]
  xs <- lapply(hit, sector_line_json, who = who)
  xs <- Filter(function(x) identical(x$phase, phase), xs)
  if (length(xs) == 0L) {
    return(NULL)
  }
  if (length(xs) > 1L) {
    cli::cli_abort("The log of {who} has a second {.val {SECTOR_REPORT_TAG}} line of the phase {phase}.")
  }
  x <- xs[[1L]]
  absent <- setdiff(need, names(x))
  if (length(absent) > 0L) {
    cli::cli_abort("In the log of {who}, the {phase} line lacks {.field {absent}}.")
  }
  x
}

# The HTTP report of one job from its lines: list of the four counts, or NULL when the job printed none. A second report line is an
# error.
sector_http_report <- function(lines, job) {
  who <- paste("job", job)
  hit <- lines[grepl(paste0(SECTOR_REPORT_TAG, " "), lines, fixed = TRUE)]
  phases <- vapply(hit, function(l) as.character(sector_line_json(l, who)$phase), character(1))
  if (any(!phases %in% c("http", "results", "setup", "fill"))) {
    cli::cli_abort("In the log of {who}, the {.val {SECTOR_REPORT_TAG}} line is not a JSON object with the phase http.")
  }
  if (sum(phases == "http") == 0L) {
    return(NULL)
  }
  x <- sector_report_phase(lines, who, "http", SECTOR_HTTP_FIELDS)
  if (!identical(as.integer(x$job), as.integer(job))) {
    cli::cli_abort("In the log of {who}, the http line names job {x$job}; the job numbers disagree.")
  }
  x[setdiff(SECTOR_HTTP_FIELDS, "job")]
}

# The columns only a log of batches has (plan 0053): the runner job, the setup seconds of the job, the bytes uploaded and their layers,
# whether the unit printed anything, the fill's own line (its state and the counts of the stars fetched again and of the search; NA for
# a unit that printed none), and the counts of the results check (NA when the unit printed no results line).
SECTOR_FILL_FIELDS <- c("state", "n_refetched", "n_refetch_failed", "n_refetch_usable", "n_search_ok", "n_search_error")
sector_batch_columns <- function() {
  c("runner_job", "batch_setup_seconds", "upload_bytes", "layers", "unit_state", paste0("fill_", SECTOR_FILL_FIELDS),
    paste0("results_", SECTOR_RESULT_COUNTS))
}

# One row of a unit of a batch log: the compute, upload and read-back fields as for a one-unit job, then the batch columns.
sector_unit_row <- function(unit, label, lines, runner, batch_setup, who, job_list = NULL) {
  row <- sector_empty_row(unit, label)
  for (nm in sector_batch_columns()) row[[nm]] <- NA
  row$runner_job <- runner
  row$batch_setup_seconds <- batch_setup
  row$unit_state <- if (length(lines) == 0L) "not_reported" else "reported"
  if (length(lines) == 0L) {
    return(row)
  }
  timing <- lines[grepl(paste0(PILOT_LOG_TAG, " "), lines, fixed = TRUE)]
  parsed <- pilot_parse_log(timing)
  shards <- pilot_shards_table(parsed)
  if (nrow(shards) > 1L) {
    cli::cli_abort("The log of {who} holds lines of {nrow(shards)} different shards.")
  }
  if (!is.null(job_list)) {
    want <- job_list$shard[job_list$job == unit]
    if (length(want) != 1L) {
      cli::cli_abort("The log names {who}, which is not in the job list.")
    }
    if (nrow(shards) == 1L && !identical(as.integer(shards$shard), as.integer(want))) {
      cli::cli_abort("The log of {who} names shard {shards$shard} but the job list gives that unit shard {want}.")
    }
  }
  if (nrow(shards) == 1L) for (nm in intersect(names(shards), names(row))) row[[nm]] <- shards[[nm]] # a unit that printed only its fill line has none
  up <- Filter(function(x) identical(x$phase, "upload"), lapply(timing, sector_line_json, who = who))
  if (length(up) == 1L) {
    row$upload_bytes <- if (is.null(up[[1L]]$bytes)) NA_real_ else as.numeric(up[[1L]]$bytes)
    row$layers <- if (is.null(up[[1L]]$layers)) NA_character_ else as.character(up[[1L]]$layers)
  }
  http <- sector_http_report(lines, unit)
  if (!is.null(http)) {
    if (!is.na(row$n_failed_429) && !isTRUE(as.numeric(row$n_failed_429) == as.numeric(http$n_failed_429))) {
      cli::cli_abort("In the log of {who}, the 429 counts of the compute line ({row$n_failed_429}) and the http line ({http$n_failed_429}) disagree.")
    }
    for (nm in names(http)) row[[nm]] <- http[[nm]]
  }
  fill <- sector_report_phase(lines, who, "fill", c("job", SECTOR_FILL_FIELDS))
  if (!is.null(fill)) {
    row$fill_state <- as.character(fill$state)
    for (k in setdiff(SECTOR_FILL_FIELDS, "state")) row[[paste0("fill_", k)]] <- as.numeric(fill[[k]])
    # the fill's line also carries the seconds of the search and the peak memory of the unit's process: the columns of the compute line.
    # A line that does not carry them (an older one) leaves the columns unknown.
    if (!is.null(fill$search_seconds)) row$search_seconds <- as.numeric(fill$search_seconds)
    if (!is.null(fill$peak_rss_bytes)) row$peak_rss_bytes <- as.numeric(fill$peak_rss_bytes)
  }
  res <- sector_report_phase(lines, who, "results", c("job", paste0("results_", SECTOR_RESULT_COUNTS)))
  if (!is.null(res)) {
    for (k in SECTOR_RESULT_COUNTS) row[[paste0("results_", k)]] <- as.numeric(res[[paste0("results_", k)]])
  }
  row
}

# The unit a tagged line of a batch is about: the `unit` of a PILOT_TIMING line, the `job` of an http or results line. Stops on a line
# with no unit number.
sector_line_unit <- function(line, runner) {
  x <- sector_line_json(line, runner)
  u <- if (grepl(paste0(SECTOR_REPORT_TAG, " "), line, fixed = TRUE)) x$job else x$unit
  if (is.null(u) || is.na(u)) {
    cli::cli_abort("A line in the log of {runner} has no unit number, so no unit can be named for it.")
  }
  as.integer(u)
}

# The rows of a log of batches: one per unit the setup line of each batch names.
sector_parse_batches <- function(tagged, label, job_list = NULL) {
  seen <- integer()
  rows <- list()
  for (runner in unique(tagged$runner_job)) {
    mine <- tagged$line[tagged$runner_job == runner]
    is_setup <- vapply(mine, function(l) grepl(paste0(SECTOR_REPORT_TAG, " "), l, fixed = TRUE) && identical(sector_line_json(l, runner)$phase, "setup"), logical(1))
    if (sum(is_setup) == 0L) {
      cli::cli_abort("The log of {runner} has no setup line, so the units it was given are not known.")
    }
    if (sum(is_setup) > 1L) {
      cli::cli_abort("The log of {runner} has a second setup line.")
    }
    st <- sector_report_phase(mine, runner, "setup", c("batch", "units", "setup_seconds"))
    units <- as.integer(unlist(st$units))
    body <- mine[!is_setup]
    owner <- vapply(body, sector_line_unit, integer(1), runner = runner)
    stray <- setdiff(unique(owner), units)
    if (length(stray) > 0L) {
      cli::cli_abort("The log of {runner} has lines of unit {stray[1L]}, which the setup line did not give that job.")
    }
    dup <- intersect(units, seen)
    if (length(dup) > 0L) {
      cli::cli_abort("The unit {dup[1L]} is in the setup line of more than one batch of this label.")
    }
    seen <- c(seen, units)
    for (u in units) {
      rows[[length(rows) + 1L]] <- sector_unit_row(u, label, body[owner == u], runner, as.numeric(st$setup_seconds), paste("unit", u), job_list)
    }
  }
  do.call(rbind, rows)
}

# The log of one dispatch as one row per job that printed anything, keyed by `job` and `label`. A phase a job did not print is NA,
# and a job in `expected_jobs` that printed nothing gets a row of NA. With `job_list` (the sector job list) the shard each job
# printed must be the shard the list gives that job. Stops, naming the job, on a line that is not valid, a repeated phase, a job
# absent from the list or a shard that disagrees with it, and when the 429 count of the http line and of the compute line differ.
# A log of batches (plan 0053) gives one row per unit named by the setup lines, keyed by the unit number; a log holds one kind only.
sector_parse_log <- function(lines, label, job_list = NULL, expected_jobs = NULL) {
  tagged <- sector_tagged_lines(lines)
  if (length(unique(tagged$kind)) > 1L) {
    cli::cli_abort("The log mixes jobs named {.val shard <n>} and {.val batch <n>}: one run is of one kind.")
  }
  if (nrow(tagged) > 0L && tagged$kind[1L] == "batch") {
    out <- sector_parse_batches(tagged, label, job_list)
    extra <- setdiff(as.integer(expected_jobs), out$job)
    if (length(extra) > 0L) {
      miss <- do.call(rbind, lapply(extra, function(u) sector_unit_row(u, label, character(), NA_character_, NA_real_, paste("unit", u))))
      out <- rbind(out, miss)
    }
    out <- out[order(out$job), , drop = FALSE]
    rownames(out) <- NULL
    return(out)
  }
  numbers <- sort(unique(tagged$job))
  rows <- lapply(numbers, function(j) {
    mine <- tagged$line[tagged$job == j]
    parsed <- pilot_parse_log(mine)
    shards <- pilot_shards_table(parsed)
    if (nrow(shards) > 1L) {
      cli::cli_abort("The log of job {j} holds lines of {nrow(shards)} different shards.")
    }
    if (!is.null(job_list)) {
      want <- job_list$shard[job_list$job == j]
      if (length(want) != 1L) {
        cli::cli_abort("The log names job {j}, which is not in the job list.")
      }
      if (nrow(shards) == 1L && !identical(as.integer(shards$shard), as.integer(want))) {
        cli::cli_abort("The log of job {j} names shard {shards$shard} but the job list gives that job shard {want}.")
      }
    }
    row <- sector_empty_row(j, label)
    for (nm in intersect(names(shards), names(row))) {
      row[[nm]] <- shards[[nm]]
    }
    http <- sector_http_report(mine, j)
    if (!is.null(http)) {
      if (!is.na(row$n_failed_429) && !isTRUE(as.numeric(row$n_failed_429) == as.numeric(http$n_failed_429))) {
        cli::cli_abort("In the log of job {j}, the 429 counts of the compute line ({row$n_failed_429}) and the http line ({http$n_failed_429}) disagree.")
      }
      for (nm in names(http)) row[[nm]] <- http[[nm]]
    }
    row
  })
  out <- if (length(rows) == 0L) sector_empty_row(0L, label)[0L, , drop = FALSE] else do.call(rbind, rows)
  extra <- setdiff(as.integer(expected_jobs), out$job)
  if (length(extra) > 0L) {
    out <- rbind(out, do.call(rbind, lapply(extra, sector_empty_row, label = label)))
  }
  out <- out[order(out$job), , drop = FALSE]
  rownames(out) <- NULL
  out
}

# ---- the job records ------------------------------------------------------------------------------------------------------------

# One row per shard job of a run's job list (`gh api repos/<repo>/actions/runs/<id>/jobs`): its job number, the seconds of the wait
# for a runner, of the cache restore and of the shell build. The preflight job is not a shard job and is left out.
sector_job_records <- function(text) {
  d <- sector_parse_jobs(text)
  d <- d[d$kind %in% c("shard", "batch"), , drop = FALSE]
  data.frame(runner_job = d$job, job = ifelse(d$kind == "shard", as.integer(sub("^shard ", "", d$job)), NA_integer_), queue_seconds = d$queue_seconds, restore_seconds = d$restore_seconds,
             build_seconds = d$build_seconds, stringsAsFactors = FALSE)
}

sector_job_seconds <- function(tab) pilot_job_seconds(tab)

# The log table joined to the job records by job number (a job with no record has NA there), with the start-up seconds (wait +
# restore + build, as plan 0049 item 7 defines them) and the job seconds.
sector_job_table <- function(log_tab, records) {
  at <- if ("runner_job" %in% names(log_tab)) match(log_tab$runner_job, records$runner_job) else match(log_tab$job, records$job)
  out <- log_tab
  out$queue_seconds <- records$queue_seconds[at]
  out$restore_seconds <- records$restore_seconds[at]
  out$build_seconds <- records$build_seconds[at]
  out$startup_seconds <- out$queue_seconds + out$restore_seconds + out$build_seconds
  out$job_seconds <- sector_job_seconds(out)
  out
}
