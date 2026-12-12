# Is the weekly Sector 110 release watch still running? (plans/0037-s110-scoring.md, dated note of 2026-12-10; GitHub #60 batch.)
# On 2026-12-08 the only scheduled run of the watch was cancelled by its 10-minute limit before it probed anything, and nothing said
# so: a cancelled run is not a failure that anyone is told about as a missed week. scripts/s110_watch_staleness.R, run daily by
# .github/workflows/s110-watch-staleness.yml, goes red when the last scheduled run of the watch that COMPLETED and was NOT cancelled
# is more than `max_age_days` old. Three outcomes, as everywhere in this repo: fresh (exit 0), stale (exit 1), INDETERMINATE (exit 3,
# with the reason: `gh` could not answer, a reply could not be read, or the watch is too young to call stale).
# Base R only (the staleness workflow installs no R package), and no function here reads CONFIG: settings come in as arguments.
# A run that failed (red) still counts as a run that happened; it is red on its own and tells the owner so.

# The exit status: 0 fresh, 1 stale, 3 INDETERMINATE (anything else is INDETERMINATE).
s110_staleness_exit_status <- function(outcome) {
  if (identical(outcome, "fresh")) 0L else if (identical(outcome, "stale")) 1L else 3L
}

s110_staleness_result <- function(outcome, reason, last_utc = NA_character_, age_days = NA_real_) {
  list(outcome = outcome, reason = reason, last_utc = last_utc, age_days = age_days)
}

# One GitHub time as UTC POSIXct: "2026-12-08T15:54:32Z" (a run's createdAt) or "2026-12-05T07:47:48.000+00:00" (the REST API's
# created_at). Any other shape, an offset that is not zero included, is NA (never guessed).
s110_staleness_time <- function(x) {
  x <- as.character(x)
  ok <- !is.na(x) & grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\\.[0-9]+)?(Z|\\+00:00)$", x)
  out <- rep(as.POSIXct(NA, tz = "UTC"), length(x))
  if (any(ok)) {
    out[ok] <- as.POSIXct(substr(x[ok], 1L, 19L), format = "%Y-%m-%dT%H:%M:%S", tz = "UTC")
  }
  out
}

# The decision. `runs`: a data frame of the newest scheduled runs, columns status, conclusion, created_utc (text, any order).
# `created_utc`: when the workflow was added (text, or NA when unknown; `created_why` then says why). `limit`: how many runs were
# asked for. Returns list(outcome = "fresh" | "stale" | "INDETERMINATE", reason, last_utc, age_days).
#   counted run : status "completed" and a conclusion that is not cancelled, timed_out, startup_failure or skipped (a completed run with no conclusion is INDETERMINATE)
#   fresh       : the newest counted run is at most max_age_days old
#   stale       : it is more than max_age_days old; or there is no counted run and the workflow was added more than max_age_days ago
#   INDETERMINATE: no counted run and the workflow is younger than max_age_days (too young to call), or its date is unknown, or the
#                 list is as long as `limit` (a counted run may lie beyond it), or a time cannot be read, or a run is dated after now
s110_staleness_decide <- function(runs, created_utc, now, max_age_days, limit, created_why = NA_character_) {
  bad <- function(why) s110_staleness_result("INDETERMINATE", why)
  # conclusions of a run that never did the watch's work (a limit hit, a start that failed, a skip): not a real run
  not_a_run <- c("cancelled", "timed_out", "startup_failure", "skipped")
  if (!inherits(now, "POSIXct") || length(now) != 1L || is.na(now)) {
    return(bad("the current time is not a usable time"))
  }
  if (!is.numeric(max_age_days) || length(max_age_days) != 1L || !is.finite(max_age_days) || max_age_days <= 0) {
    return(bad("the age limit is not a positive number of days"))
  }
  if (!is.data.frame(runs) || !all(c("status", "conclusion", "created_utc") %in% names(runs))) {
    return(bad("the run list has not the columns status, conclusion and created_utc"))
  }
  counted <- !is.na(runs$status) & runs$status == "completed" & !is.na(runs$conclusion) & !(runs$conclusion %in% not_a_run)
  no_conclusion <- !is.na(runs$status) & runs$status == "completed" & (is.na(runs$conclusion) | !nzchar(runs$conclusion))
  if (any(no_conclusion)) {
    return(bad(sprintf("%d completed run(s) have no conclusion, so it cannot be told whether they were cancelled", sum(no_conclusion))))
  }
  counted <- counted & nzchar(runs$conclusion)
  if (any(counted)) {
    when <- s110_staleness_time(runs$created_utc[counted])
    if (anyNA(when)) {
      return(bad("the time of a completed, not cancelled run could not be read"))
    }
    last <- max(when)
    age <- as.numeric(difftime(now, last, units = "days"))
    last_txt <- format(last, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
    if (age < 0) {
      return(s110_staleness_result("INDETERMINATE", sprintf("the newest counted run is dated %s, after the current time", last_txt), last_txt, age))
    }
    if (age > max_age_days) {
      return(s110_staleness_result("stale", sprintf("the last completed, not cancelled scheduled run was at %s, %.1f days ago, more than %g", last_txt, age, max_age_days), last_txt, age))
    }
    return(s110_staleness_result("fresh", sprintf("the last completed, not cancelled scheduled run was at %s, %.1f days ago, at most %g", last_txt, age, max_age_days), last_txt, age))
  }
  # no counted run: cancelled, still running or never run
  if (nrow(runs) >= limit) {
    return(bad(sprintf("the %d newest scheduled runs include no completed, not cancelled one, and the list is as long as its limit: one may lie beyond it", nrow(runs))))
  }
  made <- s110_staleness_time(created_utc)
  if (length(made) != 1L || is.na(made)) {
    return(bad(sprintf("no completed, not cancelled scheduled run in the list, and when the workflow was added is unknown (%s)",
                       if (is.na(created_why)) "the date could not be read" else created_why)))
  }
  age <- as.numeric(difftime(now, made, units = "days"))
  if (age > max_age_days) {
    return(s110_staleness_result("stale", sprintf("no completed, not cancelled scheduled run in the %d listed, and the workflow was added %.1f days ago, more than %g", nrow(runs), age, max_age_days), NA_character_, age))
  }
  bad(sprintf("no completed, not cancelled scheduled run yet (%d listed), but the workflow was added only %.1f days ago, at most %g: too young to call stale", nrow(runs), age, max_age_days))
}

# `gh` with these arguments (each quoted for the shell): list(code, out, err). code 127 when `gh` is not on the PATH. The stderr
# text is returned, never printed here (it can name the repository), and no token is read or passed on the command line.
s110_staleness_gh <- function(args) {
  errf <- tempfile("s110_gh_err")
  on.exit(unlink(errf), add = TRUE)
  out <- suppressWarnings(system2("gh", shQuote(args), stdout = TRUE, stderr = errf))
  code <- attr(out, "status")
  err <- if (file.exists(errf)) readLines(errf, warn = FALSE) else character()
  list(code = if (is.null(code)) 0L else as.integer(code), out = as.character(out), err = err)
}

# The scheduled runs of `workflow` (newest `limit`) and the date the workflow was added, through `gh` (injected, so a test needs no
# network). Returns list(status = "ok" | "failed", message, runs, created_utc, created_why). A failed run list is "failed" with the
# reason; a failed creation date is not an error (created_utc NA with created_why): it matters only when no run counts.
s110_staleness_read <- function(workflow, limit, gh = s110_staleness_gh) {
  failed <- function(why) list(status = "failed", message = why, runs = NULL, created_utc = NA_character_, created_why = NA_character_)
  first <- function(r) if (length(r$err) > 0L) r$err[1L] else "no message"
  jq <- ".[] | [.status, .conclusion, .createdAt] | @tsv"
  r <- gh(c("run", "list", "--workflow", workflow, "--event", "schedule", "--limit", as.character(limit),
            "--json", "status,conclusion,createdAt", "--jq", jq))
  if (!identical(r$code, 0L)) {
    return(failed(sprintf("`gh run list` ended with status %s: %s", r$code, first(r))))
  }
  parts <- strsplit(r$out, "\t", fixed = TRUE)
  if (length(parts) > 0L && any(lengths(parts) != 3L)) {
    return(failed("`gh run list` gave a line that is not status, conclusion and createdAt"))
  }
  runs <- data.frame(status = vapply(parts, `[`, "", 1L), conclusion = vapply(parts, `[`, "", 2L),
                     created_utc = vapply(parts, `[`, "", 3L), stringsAsFactors = FALSE)
  w <- gh(c("api", paste0("repos/{owner}/{repo}/actions/workflows/", workflow), "--jq", ".created_at"))
  created <- if (identical(w$code, 0L) && length(w$out) == 1L) w$out else NA_character_
  why <- if (is.na(created)) sprintf("`gh api` ended with status %s: %s", w$code, first(w)) else NA_character_
  list(status = "ok", message = NA_character_, runs = runs, created_utc = created, created_why = why)
}

# One run of the check as scripts/s110_watch_staleness.R makes it: read, decide, report, and return the exit status (0 fresh,
# 1 stale, 3 INDETERMINATE). Any error is INDETERMINATE, never fresh.
s110_staleness_run <- function(workflow, max_age_days, limit, gh = s110_staleness_gh, now = Sys.time()) {
  tryCatch({
    rd <- s110_staleness_read(workflow, limit, gh)
    res <- if (identical(rd$status, "ok")) {
      s110_staleness_decide(rd$runs, rd$created_utc, now, max_age_days, limit, rd$created_why)
    } else {
      s110_staleness_result("INDETERMINATE", rd$message)
    }
    message(sprintf("%s: %s", res$outcome, res$reason))
    s110_staleness_exit_status(res$outcome)
  }, error = function(e) {
    message("INDETERMINATE: the staleness check stopped: ", conditionMessage(e))
    3L
  })
}
