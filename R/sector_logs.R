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

# The lines of a log with the pilot's or the sector's tag, as a data frame of job number and line. A tagged line with no
# "shard <number>" prefix cannot be attributed to a job and stops the parser.
sector_tagged_lines <- function(lines) {
  tagged <- grepl(paste0(PILOT_LOG_TAG, " "), lines, fixed = TRUE) | grepl(paste0(SECTOR_REPORT_TAG, " "), lines, fixed = TRUE)
  lines <- lines[tagged]
  m <- regmatches(lines, regexec("^shard ([0-9]+)\t", lines))
  job <- vapply(m, function(x) if (length(x) == 2L) as.integer(x[2L]) else NA_integer_, integer(1))
  if (anyNA(job)) {
    cli::cli_abort("A tagged log line has no {.val shard <number>} prefix, so no job can be named for it.")
  }
  data.frame(job = job, line = lines, stringsAsFactors = FALSE)
}

# The HTTP report of one job from its lines: list of the four counts, or NULL when the job printed none. A second report line is an
# error.
sector_http_report <- function(lines, job) {
  hit <- lines[grepl(paste0(SECTOR_REPORT_TAG, " "), lines, fixed = TRUE)]
  if (length(hit) == 0L) {
    return(NULL)
  }
  if (length(hit) > 1L) {
    cli::cli_abort("The log of job {job} has a second {.val {SECTOR_REPORT_TAG}} line.")
  }
  txt <- trimws(sub(paste0("^.*", SECTOR_REPORT_TAG, " "), "", hit))
  x <- tryCatch(jsonlite::fromJSON(txt, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(x) || !identical(x$phase, "http")) {
    cli::cli_abort("In the log of job {job}, the {.val {SECTOR_REPORT_TAG}} line is not a JSON object with the phase http.")
  }
  x <- pilot_null_to_na(x)
  absent <- setdiff(SECTOR_HTTP_FIELDS, names(x))
  if (length(absent) > 0L) {
    cli::cli_abort("In the log of job {job}, the http line lacks {.field {absent}}.")
  }
  if (!identical(as.integer(x$job), as.integer(job))) {
    cli::cli_abort("In the log of job {job}, the http line names job {x$job}; the job numbers disagree.")
  }
  x[setdiff(SECTOR_HTTP_FIELDS, "job")]
}

# The log of one dispatch as one row per job that printed anything, keyed by `job` and `label`. A phase a job did not print is NA,
# and a job in `expected_jobs` that printed nothing gets a row of NA. With `job_list` (the sector job list) the shard each job
# printed must be the shard the list gives that job. Stops, naming the job, on a line that is not valid, a repeated phase, a job
# absent from the list or a shard that disagrees with it, and when the 429 count of the http line and of the compute line differ.
sector_parse_log <- function(lines, label, job_list = NULL, expected_jobs = NULL) {
  tagged <- sector_tagged_lines(lines)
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
  d <- d[d$kind == "shard", , drop = FALSE]
  data.frame(job = as.integer(sub("^shard ", "", d$job)), queue_seconds = d$queue_seconds, restore_seconds = d$restore_seconds,
             build_seconds = d$build_seconds, stringsAsFactors = FALSE)
}

sector_job_seconds <- function(tab) pilot_job_seconds(tab)

# The log table joined to the job records by job number (a job with no record has NA there), with the start-up seconds (wait +
# restore + build, as plan 0049 item 7 defines them) and the job seconds.
sector_job_table <- function(log_tab, records) {
  at <- match(log_tab$job, records$job)
  out <- log_tab
  out$queue_seconds <- records$queue_seconds[at]
  out$restore_seconds <- records$restore_seconds[at]
  out$build_seconds <- records$build_seconds[at]
  out$startup_seconds <- out$queue_seconds + out$restore_seconds + out$build_seconds
  out$job_seconds <- sector_job_seconds(out)
  out
}
