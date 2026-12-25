# Plan 0052 (revised 2026-12-25, "Review round 1 and decisions"): re-time the dashboard pages under a rule fixed before the run.
# This file is the one home of every number of that rule: the batch sizes, the order statistics, the load threshold, the number
# of attempts and the wait. The harness (scripts/time_dashboard.mjs) and the median judge (scripts/dashboard_timing_judge.mjs)
# are unchanged; the page limits stay in the judge and are read from it (retime_limits()).
#
# Three outcomes, never two: PASS, FAIL, INDETERMINATE. A page's verdict comes from two order statistics of its cold-load times
# x(lo) and x(hi) (the k-th smallest): the interval from x(lo) to x(hi) holds the true median with a probability that is
# computed, not typed (retime_interval_probability()), whatever the shape of the times.
#   FAIL            x(lo) is above the limit (the whole interval is over it)
#   PASS            x(hi) is at or under the limit (the whole interval is under it)
#   INDETERMINATE   the interval holds the limit, or the times cannot be used (a missing or non-finite time, or not exactly the
#                   batch size): never PASS or FAIL then, even when the times present would decide it.

RETIME_PAGES <- c("sector", "star", "signal")
RETIME_BATCHES <- list(
  first = list(n = 11L, lo = 3L, hi = 9L),         # 11 cold loads per page, all three pages
  `repeat` = list(n = 21L, lo = 6L, hi = 16L),     # 21 fresh cold loads of one page, allowed once
  # One owner-allowed further batch of one page (plan 0052, "Owner decisions and one further Sector timing", 2026-12-25): the size and
  # order statistics of the repeat. It runs only when a committed allowance row names its page (retime_rule_allows()).
  further = list(n = 21L, lo = 6L, hi = 16L)
)
# source_hash: the build (the hash of the dashboard sources) the allowance was given for; an allowance counts only at that build
RETIME_ALLOWANCE_COLUMNS <- c("page", "kind", "date", "authority", "source_hash")
RETIME_FURTHER_COUNTS <- "yes: owner-allowed further attempt"
RETIME_UNCOUNTED_DECISIONS <- c("DISALLOWED", "SOURCE_MOVED")   # attempts-file rows that are requests refused before any attempt, not batches
RETIME_LOAD_MAX_PER_CORE <- 1.0   # judgement (plan 0052): refuse to start when the 1-minute load average per core is above this
RETIME_MAX_ATTEMPTS <- 3L         # attempts to start one batch
RETIME_WAIT_SECONDS <- 60         # between attempts
# source_hash: the build (the hash of the dashboard sources) the invocation started on, "" when it could not be read. The nine rows of
# 2026-12-25 predate the column; retime_migrate_attempts() derives theirs.
RETIME_ATTEMPT_COLUMNS <- c("utc", "kind", "pages", "attempt", "load1", "cores", "per_core", "decision", "reason", "batch",
                            "load_after", "tree_after", "source_hash")
RETIME_TABLE_COLUMNS <- c("utc", "kind", "batch", "page", "n", "limit_ms", "lo_index", "hi_index", "interval_probability",
                          "times_ms", "x_lo_ms", "median_ms", "x_hi_ms", "slowest_ms", "n_over_limit", "interval_verdict",
                          "reason", "median_verdict", "source_hash", "load_before", "load_after", "cores", "tree_after", "counts")

# P(the interval x(lo) to x(hi) of n runs holds the true median) = 1 - 2 * P(Binomial(n, 0.5) <= lo - 1), with hi = n + 1 - lo.
retime_interval_probability <- function(n, lo) {
  1 - 2 * stats::pbinom(lo - 1L, n, 0.5)
}

retime_whole <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x) && x >= 1 && x == round(x)

judge_retime_interval <- function(times, limit, n, lo, hi) {
  if (!is.numeric(limit) || length(limit) != 1L || !is.finite(limit)) {
    cli::cli_abort(c("x" = "The {.arg limit} must be one finite number of milliseconds."))
  }
  if (!retime_whole(n) || !retime_whole(lo) || !retime_whole(hi) || !(lo < hi)) {
    cli::cli_abort(c("x" = "Need whole numbers with 1 <= {.arg lo} < {.arg hi}, and a whole {.arg n}.",
                     "i" = "Got n = {n}, lo = {lo}, hi = {hi}."))
  }
  unusable <- function(why) list(verdict = "INDETERMINATE", reason = why, x_lo = NA_real_, x_hi = NA_real_)
  if (!is.numeric(times)) {
    return(unusable("the times are not numbers"))
  }
  if (length(times) < hi) {
    return(unusable(sprintf("the interval needs %d runs and there are %d", hi, length(times))))
  }
  if (length(times) != n) {
    return(unusable(sprintf("the batch is %d runs and there are %d", n, length(times))))
  }
  bad <- which(!is.finite(times))
  if (length(bad) > 0L) {
    return(unusable(sprintf("%d of %d runs had no usable time (run %s), so no verdict is called", length(bad), n,
                            paste(bad, collapse = ", "))))
  }
  s <- sort(times)
  x_lo <- s[[lo]]
  x_hi <- s[[hi]]
  if (x_lo > limit) {
    list(verdict = "FAIL", reason = sprintf("x(%d) = %s ms is over the limit of %s ms", lo, format(x_lo), format(limit)),
         x_lo = x_lo, x_hi = x_hi)
  } else if (x_hi <= limit) {
    list(verdict = "PASS", reason = sprintf("x(%d) = %s ms is within the limit of %s ms", hi, format(x_hi), format(limit)),
         x_lo = x_lo, x_hi = x_hi)
  } else {
    list(verdict = "INDETERMINATE",
         reason = sprintf("the interval %s to %s ms holds the limit of %s ms", format(x_lo), format(x_hi), format(limit)),
         x_lo = x_lo, x_hi = x_hi)
  }
}

# The median rule of plan 0041 (kept beside the interval rule): the page time is the median of all runs; a run with no time is
# bounded below by 0 and above by infinity, and the page is PASS or FAIL only if both bounds agree.
retime_median_verdict <- function(times, limit) {
  if (length(times) == 0L) {
    return("INDETERMINATE")
  }
  good <- times[is.finite(times)]
  n_missing <- length(times) - length(good)
  lo <- stats::median(c(good, rep(0, n_missing)))
  hi <- stats::median(c(good, rep(Inf, n_missing)))
  if (hi <= limit) "PASS" else if (lo > limit) "FAIL" else "INDETERMINATE"
}

# ---- the guards ---------------------------------------------------------------------------------------------------------------
# One reading of the machine: REFUSED unless the 1-minute load average per core is at or under the threshold. A reading that is
# not one finite non-negative number, or a core count that is not a positive whole number, is a refusal too.
retime_load_guard <- function(load1, cores, max_per_core = RETIME_LOAD_MAX_PER_CORE) {
  refused <- function(why, per_core = NA_real_) list(decision = "REFUSED", per_core = per_core, reason = why)
  if (!is.numeric(load1) || length(load1) != 1L || !is.finite(load1) || load1 < 0) {
    return(refused("the load average could not be read"))
  }
  if (!is.numeric(cores) || length(cores) != 1L || !is.finite(cores) || cores < 1) {
    return(refused("the number of cores could not be read"))
  }
  per_core <- load1 / cores
  if (per_core > max_per_core) {
    return(refused(sprintf("load per core %.2f is above %.2f", per_core, max_per_core), per_core))
  }
  list(decision = "START", per_core = per_core, reason = "")
}

# Up to RETIME_MAX_ATTEMPTS attempts to start, RETIME_WAIT_SECONDS apart. read_load and read_cores are functions, so a test
# plants the readings; the real script passes the machine's. A reader that fails is a refusal with its message kept.
retime_start_decision <- function(read_load, read_cores, sleep = Sys.sleep, max_attempts = RETIME_MAX_ATTEMPTS,
                                  wait_seconds = RETIME_WAIT_SECONDS) {
  read <- function(f) {
    tryCatch(list(value = f(), why = ""), error = function(e) list(value = NA_real_, why = conditionMessage(e)))
  }
  rows <- list()
  for (k in seq_len(max_attempts)) {
    l <- read(read_load)
    cr <- read(read_cores)
    g <- retime_load_guard(l$value, cr$value)
    why <- paste(c(g$reason, l$why, cr$why)[nzchar(c(g$reason, l$why, cr$why))], collapse = "; ")
    rows[[k]] <- data.frame(attempt = k, load1 = if (length(l$value) == 1L) as.numeric(l$value) else NA_real_,
                            cores = if (length(cr$value) == 1L) as.numeric(cr$value) else NA_real_,
                            per_core = g$per_core, decision = g$decision, reason = why, stringsAsFactors = FALSE)
    if (identical(g$decision, "START")) {
      return(list(start = TRUE, attempts = do.call(rbind, rows), outcome = ""))
    }
    if (k < max_attempts) {
      sleep(wait_seconds)
    }
  }
  list(start = FALSE, attempts = do.call(rbind, rows), outcome = "machine busy")
}

# The 1-minute load average, from the machine's own report: macOS prints "{ 9.84 13.33 21.36 }" for `sysctl -n vm.loadavg`, Linux
# "0.52 0.58 0.59 1/467 12345" in /proc/loadavg. The first number is the 1-minute average; anything else is NA (a refusal).
retime_parse_load <- function(text) {
  if (length(text) != 1L || is.na(text)) {
    return(NA_real_)
  }
  hit <- regmatches(text, regexpr("[0-9]+([.][0-9]+)?", text))
  if (length(hit) == 0L) NA_real_ else as.numeric(hit)
}

retime_read_load <- function() {
  text <- if (file.exists("/proc/loadavg")) {
    readLines("/proc/loadavg", n = 1L)
  } else {
    system2("sysctl", c("-n", "vm.loadavg"), stdout = TRUE, stderr = FALSE)
  }
  retime_parse_load(text[1L])
}

# Lines printed by `git status --porcelain -- dashboard`: none is a clean tree; NULL or NA means git could not answer.
retime_tree_state <- function(porcelain) {
  if (is.null(porcelain) || anyNA(porcelain)) {
    return("unknown")
  }
  if (any(nzchar(trimws(porcelain)))) "dirty" else "clean"
}

retime_read_tree <- function(root) {
  out <- tryCatch(
    system2("git", c("-C", shQuote(root), "status", "--porcelain", "--", "dashboard"), stdout = TRUE, stderr = FALSE),
    warning = function(w) NULL
  )
  if (!is.null(attr(out, "status")) && !identical(attr(out, "status"), 0L)) {
    return("unknown")
  }
  retime_tree_state(out)
}

# The verdict of one page of one batch: the interval verdict, then the tree check on top (a changed tree voids it).
retime_page_verdict <- function(kind, times, limit, tree_after) {
  if (!is.character(kind) || length(kind) != 1L || !kind %in% names(RETIME_BATCHES)) {
    cli::cli_abort(c("x" = "The batch {.arg kind} must be one of {.val {names(RETIME_BATCHES)}}."))
  }
  spec <- RETIME_BATCHES[[kind]]
  j <- judge_retime_interval(times, limit, spec$n, spec$lo, spec$hi)
  if (identical(tree_after, "dirty")) {
    j$verdict <- "INDETERMINATE"
    j$reason <- "source changed during timing"
  } else if (!identical(tree_after, "clean")) {
    j$verdict <- "INDETERMINATE"
    j$reason <- "the state of the dashboard tree after timing could not be read"
  }
  j
}

# ---- the page limits: read from their one home --------------------------------------------------------------------------------
retime_limits <- function(root = getwd()) {
  judge <- normalizePath(file.path(root, "scripts", "dashboard_timing_judge.mjs"), mustWork = FALSE)
  if (!file.exists(judge)) {
    cli::cli_abort(c("x" = "No judge at {.path {judge}}."))
  }
  code <- sprintf("import { LIMITS } from %s; console.log(JSON.stringify(LIMITS));", jsonlite::toJSON(paste0("file://", judge), auto_unbox = TRUE))
  out <- system2("node", c("--input-type=module", "-e", shQuote(code)), stdout = TRUE, stderr = TRUE)
  if (!is.null(attr(out, "status"))) {
    why <- paste(out, collapse = " ")
    cli::cli_abort(c("x" = "node could not read the page limits.", "i" = "{why}"))
  }
  lim <- jsonlite::fromJSON(paste(out, collapse = ""), simplifyVector = FALSE)
  vapply(lim, function(p) as.numeric(p$limitMs), numeric(1))
}

# ---- the rule: one first batch per page, one repeat, and the repeat only after an INDETERMINATE first verdict -----------------------
# `prior` holds the batches that already count (columns kind, page, interval_verdict). A batch is BEGUN when it started or when its
# attempts gave up (a refused start is spent too: the rule counts three refusals as the page's INDETERMINATE verdict). This is the one
# home of the rule: the wrapper asks it before any guard and retime_table() asks it to mark each batch as counting or not.
#
# `build` (plan 0052, "Re-time of all three pages on the current build", 2026-12-25) is the hash of the dashboard sources the request is
# for: only the batches of THAT build count (`prior` then needs a source_hash column), so a first batch at a new build is allowed although
# an older build has one, and a second first batch at the same build is still refused. A batch whose build is unknown ("") counts at every
# build: it can only spend an attempt, never grant one. With `build = NULL` nothing is scoped (the rule as written in section 2).
retime_build_known <- function(x) is.character(x) && length(x) == 1L && !is.na(x) && nzchar(x)

# Which hash charges a batch (plan 0052, "Revision after review (2)", 2026-12-25): the hash its invocation STARTED on, the one the attempts
# row carries. The table cell lists that hash first and then any other hash the run log recorded for the batch, joined with ";", so a batch
# voided by a change of the sources stays spent at the build it began on, and a joined cell still reads as two builds for the verdicts.
# Everything that asks "which build is this batch of?" takes the first element (retime_charged_build()).
retime_batch_hash <- function(start, logged) {
  paste(unique(c(if (retime_build_known(start)) start, logged)), collapse = ";")
}
retime_charged_build <- function(x) sub(";.*$", "", as.character(x))

retime_rule_allows <- function(kind, page, prior, allowances = NULL, build = NULL) {
  if (!is.character(kind) || length(kind) != 1L || !kind %in% names(RETIME_BATCHES)) {
    cli::cli_abort(c("x" = "The batch {.arg kind} must be one of {.val {names(RETIME_BATCHES)}}."))
  }
  no <- function(why) list(allowed = FALSE, reason = why)
  if (!is.null(build)) {
    if (!retime_build_known(build)) {
      cli::cli_abort(c("x" = "The {.arg build} must be one source hash (a non-empty string), or NULL for no scoping."))
    }
    if (!"source_hash" %in% names(prior)) {
      cli::cli_abort(c("x" = "To judge one build the batches in {.arg prior} need a {.val source_hash} column."))
    }
    prior <- prior[is.na(prior$source_hash) | prior$source_hash %in% c(build, ""), , drop = FALSE]
  }
  mine <- prior[prior$page %in% page, , drop = FALSE]
  if (identical(kind, "further")) {
    # The owner's allowance is data: one committed row per page. A row for another page or kind allows nothing here, and the same row
    # twice is still one allowance, so the batch is allowed once however many rows say so. It counts only at the build it was given for.
    a <- retime_check_allowances(allowances)
    named <- a$page %in% page & a$kind %in% "further"
    if (!any(named)) {
      return(no("there is no owner allowance in the committed allowance file for a further batch of this page"))
    }
    if (!is.null(build) && !any(named & a$source_hash %in% build)) {
      return(no("the owner allowance for a further batch of this page was given for another build, and grants nothing on this one"))
    }
    if (any(mine$kind == "further")) {
      return(no("the one further batch of this page was already begun"))
    }
    return(list(allowed = TRUE, reason = ""))
  }
  if (identical(kind, "first")) {
    if (any(mine$kind == "first")) {
      return(no("a first batch of this page was already begun"))
    }
    return(list(allowed = TRUE, reason = ""))
  }
  first <- mine[mine$kind == "first", , drop = FALSE]
  if (nrow(first) == 0L) {
    return(no("there is no first batch of this page yet"))
  }
  if (!identical(as.character(first$interval_verdict[[1L]]), "INDETERMINATE")) {
    return(no(sprintf("the first verdict of this page was %s, which is never re-run", first$interval_verdict[[1L]])))
  }
  if (any(mine$kind == "repeat")) {
    return(no("the one repeat of this page was already used"))
  }
  list(allowed = TRUE, reason = "")
}

# ---- the owner's allowance: a committed, dated row -----------------------------------------------------------------------------------
retime_empty_allowances <- function() {
  as.data.frame(stats::setNames(rep(list(character()), length(RETIME_ALLOWANCE_COLUMNS)), RETIME_ALLOWANCE_COLUMNS), stringsAsFactors = FALSE)
}

# An absent file is no allowance. NULL is no allowance. Anything else must have the columns RETIME_ALLOWANCE_COLUMNS names, or it is an error: a malformed
# allowance never quietly allows or quietly refuses.
retime_check_allowances <- function(allowances) {
  if (is.null(allowances)) {
    return(retime_empty_allowances())
  }
  if (!is.data.frame(allowances) || !all(RETIME_ALLOWANCE_COLUMNS %in% names(allowances))) {
    cli::cli_abort(c("x" = "An allowance table needs the columns {.val {RETIME_ALLOWANCE_COLUMNS}}."))
  }
  allowances
}

retime_read_allowances <- function(path) {
  if (!file.exists(path)) {
    return(retime_empty_allowances())
  }
  utils::read.csv(path, colClasses = "character", na.strings = character())
}

# ---- the attempts file and the result table ------------------------------------------------------------------------------------
retime_read_attempts <- function(path) {
  utils::read.csv(path, colClasses = "character", na.strings = character())
}

retime_empty_attempts <- function() {
  as.data.frame(stats::setNames(rep(list(character()), length(RETIME_ATTEMPT_COLUMNS)), RETIME_ATTEMPT_COLUMNS), stringsAsFactors = FALSE)
}

# One row per attempt for the committed attempts file (all text, so it reads back exactly). `attempts` is the data frame
# retime_start_decision() returns (or one row built for a refusal before any attempt); `batch`, `load_after` and `tree_after` are
# filled on the START row only.
retime_attempt_rows <- function(kind, pages, attempts, utc, batch = "", load_after = NA_real_, tree_after = "", source_hash = "") {
  num <- function(x) ifelse(is.na(x), "", as.character(round(x, 2)))
  start <- attempts$decision == "START"
  build <- if (retime_build_known(source_hash)) source_hash else ""   # a hash that could not be read is an empty string, never a guess
  data.frame(
    utc = utc, kind = kind, pages = paste(pages, collapse = ";"), attempt = as.character(attempts$attempt),
    load1 = num(attempts$load1), cores = num(attempts$cores), per_core = num(attempts$per_core),
    decision = attempts$decision, reason = attempts$reason,
    batch = ifelse(start, batch, ""), load_after = ifelse(start, num(load_after), ""),
    tree_after = ifelse(start, tree_after, ""), source_hash = build, stringsAsFactors = FALSE
  )[, RETIME_ATTEMPT_COLUMNS]
}

# The attempts file from before the source_hash column (the nine rows of 2026-12-25), given the column by code. Their other values are
# never edited. A batch that ran takes the hash its run-log rows carry (more than one joined with ";"); a row that timed nothing (a refused
# attempt) takes the hash of the NEXT row in file order that has one, and failing that the one before; with none anywhere it stays "".
# A row that already has a hash keeps it. This is the one rule; it is used once on the committed file and again by
# retime_append_attempts() for a file that still lacks the column.
retime_migrate_attempts <- function(attempts, run_log) {
  if (!"source_hash" %in% names(attempts)) {
    attempts$source_hash <- rep("", nrow(attempts))
  }
  attempts$source_hash[is.na(attempts$source_hash)] <- ""
  rows_log <- run_log[run_log$stage %in% "dashboard" & startsWith(as.character(run_log$step), "page:"), , drop = FALSE]
  rows_log$batch <- retime_batch_label(as.character(rows_log$run))
  own <- vapply(seq_len(nrow(attempts)), function(i) {
    if (nzchar(attempts$source_hash[i])) {
      return(attempts$source_hash[i])
    }
    b <- attempts$batch[i]
    if (is.na(b) || !nzchar(b)) {
      return("")
    }
    h <- as.character(rows_log$source_hash[rows_log$batch == b])
    paste(unique(h[!is.na(h) & nzchar(h)]), collapse = ";")
  }, character(1))
  derived <- own
  for (i in which(!nzchar(own))) {
    after <- which(seq_along(own) > i & nzchar(own))
    before <- which(seq_along(own) < i & nzchar(own))
    derived[i] <- if (length(after) > 0L) own[after[1L]] else if (length(before) > 0L) own[before[length(before)]] else ""
  }
  attempts$source_hash <- derived
  attempts[, RETIME_ATTEMPT_COLUMNS, drop = FALSE]
}

# Append rows to the attempts file. A file from before the source_hash column is first rewritten with the column (retime_migrate_attempts);
# a file that has it is appended to as it is, so an empty hash (one that could not be read) stays empty. No file: created with its header.
retime_append_attempts <- function(path, rows, run_log) {
  if (file.exists(path)) {
    old <- retime_read_attempts(path)
    if (!"source_hash" %in% names(old)) {
      utils::write.table(retime_migrate_attempts(old, run_log), path, sep = ",", row.names = FALSE, col.names = TRUE, quote = TRUE,
                         qmethod = "double", na = "")
    }
  }
  utils::write.table(rows, path, sep = ",", row.names = FALSE, col.names = !file.exists(path), append = file.exists(path),
                     quote = TRUE, qmethod = "double", na = "")
}

retime_batch_label <- function(run) sub("-r[0-9]+$", "", run)

# The committed result table, recomputed. One row per page and batch of the attempts file: from the page:* rows of the run log
# for a started batch, or an INDETERMINATE row with its reason for a start that never happened (machine busy after the last
# attempt, a dirty tree before the start, or a harness that wrote no timing). Older batches of the run log are not listed in the
# attempts file and never enter. A DISALLOWED row (a request the rule refused) is not a batch and gives no row. The last column,
# counts, says whether the batch is one the rule allows ("yes"; "yes: owner-allowed further attempt" for the one further batch a
# committed allowance row permits) or one beyond it ("no: <why>", still listed with its own times).
#
# The build of every batch is its source_hash column: the hash its invocation started on (recorded in the attempts file), then any other
# hash its run-log rows carry (retime_batch_hash()); the first one charges the batch (retime_charged_build()). The build of the TABLE is the build of its newest batch (the last row with a hash);
# a batch of any other build is still listed with its own times and verdict, and its counts is "no: earlier build". The rule of section 2
# is asked afresh for each build (retime_rule_allows(build =)), so a round at a new build is not limited by what an older build spent. A
# batch whose build is unknown ("") is read as of the current build, so it can only spend an attempt.
retime_table <- function(run_log, attempts, limits, allowances = NULL) {
  allowances <- retime_check_allowances(allowances)
  if (!"source_hash" %in% names(attempts)) {
    attempts$source_hash <- rep("", nrow(attempts))   # a file from before the column: the build is unknown
  }
  attempts$source_hash[is.na(attempts$source_hash)] <- ""
  fmt <- function(x) ifelse(is.na(x), "", format(x, trim = TRUE, scientific = FALSE))
  empty <- function(utc, kind, batch, page, reason, tree_after = "", load_before = "", cores = "", load_after = "", source_hash = "") {
    c(utc = utc, kind = kind, batch = batch, page = page, n = "0", limit_ms = "", lo_index = "", hi_index = "",
      interval_probability = "", times_ms = "", x_lo_ms = "", median_ms = "", x_hi_ms = "", slowest_ms = "",
      n_over_limit = "", interval_verdict = "INDETERMINATE", reason = reason, median_verdict = "INDETERMINATE",
      source_hash = source_hash, load_before = load_before, load_after = load_after, cores = cores, tree_after = tree_after)
  }
  limit_of <- function(page) {
    if (!page %in% names(limits) || !is.finite(limits[[page]])) {
      cli::cli_abort(c("x" = "There is no limit for page {.val {page}}."))
    }
    limits[[page]]
  }
  rows <- list()
  rows_log <- run_log[run_log$stage %in% "dashboard" & startsWith(as.character(run_log$step), "page:"), , drop = FALSE]
  rows_log$batch <- retime_batch_label(as.character(rows_log$run))
  for (i in seq_len(nrow(attempts))) {
    a <- attempts[i, ]
    pages <- strsplit(a$pages, ";", fixed = TRUE)[[1]]
    # the rule refused the request (DISALLOWED), or the sources are not the build the other pages were timed on (SOURCE_MOVED): logged,
    # but not a batch, not a result, and no attempt is spent
    if (a$decision %in% RETIME_UNCOUNTED_DECISIONS) {
      next
    }
    if (a$decision == "REFUSED") {
      final <- a$attempt %in% c("0", as.character(RETIME_MAX_ATTEMPTS))
      if (final) {
        why <- if (a$attempt == "0") "source changed before timing" else "machine busy"
        for (p in pages) {
          rows[[length(rows) + 1L]] <- empty(a$utc, a$kind, "", p, why, load_before = a$load1, cores = a$cores, source_hash = a$source_hash)
        }
      }
      next
    }
    if (!nzchar(a$batch)) {
      for (p in pages) {
        rows[[length(rows) + 1L]] <- empty(a$utc, a$kind, "", p, "no timing was produced by the harness",
                                           tree_after = a$tree_after, load_before = a$load1, cores = a$cores, load_after = a$load_after,
                                           source_hash = a$source_hash)
      }
      next
    }
    in_batch <- rows_log[rows_log$batch == a$batch, , drop = FALSE]
    for (p in RETIME_PAGES[RETIME_PAGES %in% pages]) {
      d <- in_batch[in_batch$step == paste0("page:", p), , drop = FALSE]
      if (nrow(d) == 0L) {
        rows[[length(rows) + 1L]] <- empty(a$utc, a$kind, a$batch, p, "the batch is listed but its runs are not in the run log",
                                           tree_after = a$tree_after, load_before = a$load1, cores = a$cores, load_after = a$load_after,
                                           source_hash = a$source_hash)
        next
      }
      d <- d[order(as.integer(sub("^.*-r", "", d$run))), , drop = FALSE]
      times <- round(as.numeric(d$seconds_sum) * 1000)
      lim <- limit_of(p)
      spec <- RETIME_BATCHES[[a$kind]]
      v <- retime_page_verdict(a$kind, times, lim, a$tree_after)
      good <- times[is.finite(times)]
      shown <- sort(times, na.last = TRUE)
      hashes <- as.character(d$source_hash)
      hashes <- unique(hashes[!is.na(hashes) & nzchar(hashes)])
      rows[[length(rows) + 1L]] <- c(
        utc = a$utc, kind = a$kind, batch = a$batch, page = p, n = as.character(length(times)), limit_ms = fmt(lim),
        lo_index = as.character(spec$lo), hi_index = as.character(spec$hi),
        interval_probability = sprintf("%.4f", retime_interval_probability(spec$n, spec$lo)),
        times_ms = paste(ifelse(is.na(shown), "none", fmt(shown)), collapse = ";"),
        x_lo_ms = fmt(v$x_lo), median_ms = if (length(good) == length(times) && length(times) > 0L) fmt(stats::median(times)) else "",
        x_hi_ms = fmt(v$x_hi), slowest_ms = if (length(good) > 0L) fmt(max(good)) else "",
        n_over_limit = as.character(sum(good > lim)), interval_verdict = v$verdict, reason = v$reason,
        median_verdict = retime_median_verdict(times, lim),
        source_hash = retime_batch_hash(a$source_hash, hashes),
        load_before = a$load1, load_after = a$load_after, cores = a$cores, tree_after = a$tree_after
      )
    }
  }
  if (length(rows) == 0L) {
    out <- as.data.frame(stats::setNames(rep(list(character()), length(RETIME_TABLE_COLUMNS)), RETIME_TABLE_COLUMNS),
                         stringsAsFactors = FALSE)
    return(out)
  }
  out <- as.data.frame(do.call(rbind, rows), stringsAsFactors = FALSE)
  rownames(out) <- NULL
  # In file order, each batch is asked of the rule against the batches that already count: one beyond what the rule allows stays in
  # the table with its own times, marked "no: <why>", so the table cannot be improved by an extra run.
  keys <- c("kind", "page", "interval_verdict", "source_hash")
  counting <- out[0L, keys]
  charged <- retime_charged_build(out$source_hash)
  known <- charged[nzchar(charged)]
  current <- if (length(known) > 0L) known[[length(known)]] else ""   # the build of the newest batch
  out$counts <- vapply(seq_len(nrow(out)), function(i) {
    h <- charged[i]
    if (nzchar(h) && nzchar(current) && !identical(h, current)) {
      return("no: earlier build")
    }
    r <- retime_rule_allows(out$kind[i], out$page[i], counting, allowances, build = if (nzchar(h)) h else NULL)
    if (r$allowed) {
      counting <<- rbind(counting, transform(out[i, keys], source_hash = h))
      if (identical(out$kind[i], "further")) RETIME_FURTHER_COUNTS else "yes"
    } else {
      paste0("no: ", r$reason)
    }
  }, character(1))
  out[, RETIME_TABLE_COLUMNS]
}

# The final verdict of each page: the interval verdict of the LAST batch that counts (counts starts with "yes"), so the owner-allowed
# further batch, once begun, decides its page, and a batch that does not count never improves a page. EVERY page of RETIME_PAGES gets
# a row: one with no counting batch is INDETERMINATE (kind ""), so an empty table gives three INDETERMINATE rows. source_hash is the
# source hash of that batch's runs ("" when there is none; the table joins two hashes of one batch with ";").
#
# It reports on ONE build (plan 0052, 2026-12-25): `build` if given, else the build of the newest counting batch (the table's own current
# build). Only counting batches of that build take part; a batch of an earlier build is marked "no: earlier build" in counts and never
# does, and a build with nothing counting gives INDETERMINATE rows with no hash. A counting batch whose build is unknown ("") takes part
# at every build and keeps its empty hash, so the overall outcome says that no hash is recorded for it.
retime_final_verdicts <- function(table, build = NULL) {
  yes <- table[startsWith(table$counts, "yes"), , drop = FALSE]
  if (is.null(build)) {
    charged <- retime_charged_build(yes$source_hash)
    known <- charged[!is.na(charged) & nzchar(charged)]
    build <- if (length(known) > 0L) known[[length(known)]] else ""
  }
  in_build <- if (nzchar(build)) retime_charged_build(yes$source_hash) %in% c(build, "") else rep(TRUE, nrow(yes))
  yes <- yes[in_build, , drop = FALSE]
  rows <- lapply(RETIME_PAGES, function(p) {
    d <- yes[yes$page == p, , drop = FALSE]
    if (nrow(d) == 0L) {
      data.frame(page = p, kind = "", verdict = "INDETERMINATE", source_hash = "", stringsAsFactors = FALSE)
    } else {
      data.frame(page = p, kind = d$kind[nrow(d)], verdict = d$interval_verdict[nrow(d)],
                 source_hash = as.character(d$source_hash[nrow(d)]), stringsAsFactors = FALSE)
    }
  })
  do.call(rbind, rows)
}

# The outcome of the three pages together, from retime_final_verdicts(). The verdicts may be combined ONLY at one source hash (plan 0052,
# "Revision after review (2026-12-25), before any further batch"): verdicts that come from different builds are never "met", whatever
# they are. Pages with no hash (nothing was timed) take no part in the comparison.
retime_overall_outcome <- function(final) {
  h <- as.character(final$source_hash)
  known <- !is.na(h) & nzchar(h)
  if (any(grepl(";", h[known], fixed = TRUE)) || length(unique(h[known])) > 1L) {
    return("not met for this build: verdicts come from different builds")
  }
  if (any(final$verdict == "FAIL")) {
    return("not met for this build: a page is FAIL")
  }
  if (!all(RETIME_PAGES %in% final$page) || !all(final$verdict == "PASS")) {
    return("not met for this build: a page is INDETERMINATE")
  }
  if (!all(known)) {
    return("not met for this build: no source hash is recorded for a verdict")
  }
  "met for this build"
}

# May a further batch of `page` be timed on the sources as they are now? Only if they are the sources the other pages' final verdicts were
# timed on (`table` is the recomputed result table, `current_hash` is dashboard_source_hash()). With no hash recorded for any other page
# there is no build to mix with, so the answer is yes. A current hash that cannot be read, or other pages on two builds already, is no.
retime_same_build <- function(page, table, current_hash) {
  # only batches that timed something pin a build: a refused start (n = 0) was timed on no sources, though its row records the build it began on
  fv <- retime_final_verdicts(table[as.character(table$n) != "0", , drop = FALSE])
  others <- fv$source_hash[!fv$page %in% page & !is.na(fv$source_hash) & nzchar(fv$source_hash)]
  if (length(others) == 0L) {
    return(list(same = TRUE, reason = ""))
  }
  if (!is.character(current_hash) || length(current_hash) != 1L || is.na(current_hash) || !nzchar(current_hash)) {
    return(list(same = FALSE, reason = paste("the hash of the current dashboard sources could not be read, so they cannot be shown to be",
                                             "the sources the other pages were timed on")))
  }
  if (length(unique(others)) == 1L && identical(unique(others), current_hash)) {
    return(list(same = TRUE, reason = ""))
  }
  short <- function(x) substr(x, 1L, 12L)
  list(same = FALSE, reason = sprintf("the dashboard sources are not the sources the other pages were timed on (they were timed at %s; now %s)",
                                      paste(short(unique(others)), collapse = " and "), short(current_hash)))
}

# The batches that count at `build` (NULL: at no build in particular), from the table's rows in file order: each row is asked of the rule
# against the rows already counted. The rows are those charged at `build` or at no known build; with `build = NULL` all of them.
retime_counting_batches <- function(table, allowances, build = NULL) {
  keys <- c("kind", "page", "interval_verdict", "source_hash")
  counting <- table[0L, keys]
  if (nrow(table) == 0L) {
    return(counting)
  }
  rows <- table[, keys]
  rows$source_hash <- retime_charged_build(rows$source_hash)
  if (!is.null(build)) {
    rows <- rows[rows$source_hash %in% c(build, ""), , drop = FALSE]
  }
  for (i in seq_len(nrow(rows))) {
    if (retime_rule_allows(rows$kind[i], rows$page[i], counting, allowances, build = build)$allowed) {
      counting <- rbind(counting, rows[i, ])
    }
  }
  counting
}

# The status of one wrapper invocation from the verdicts of its own batch rows and their `counts`: 0 every page PASS, 1 a page FAIL, 3 anything
# else, including no row at all. A batch the table does not count ("no: ...") is shown with its own times but never decides the outcome:
# its verdict is read as INDETERMINATE here, so it can neither print PASS with exit 0 nor make a FAIL.
retime_batch_status <- function(verdicts, counts) {
  verdicts <- ifelse(startsWith(counts, "yes"), verdicts, "INDETERMINATE")
  if (length(verdicts) == 0L) 3L else if (any(verdicts == "FAIL")) 1L else if (all(verdicts == "PASS")) 0L else 3L
}

# The wrapper's first question, before any guard and before any attempt row: is this request allowed by the rule, for the build the
# dashboard sources are at now? `table` is the recomputed result table, `build` is dashboard_source_hash() (NA when it cannot be read).
# code 0: allowed. code 4 (DISALLOWED): refused by the rule, which counts only this build's batches, and a further batch only on the build
# its allowance was given for (a further batch on sources of another build is refused HERE, "given for another build", not by code 5).
# code 5 (SOURCE_MOVED): only for a further batch the rule allows: the other pages' final verdicts were timed on other sources than these, or the
# current hash cannot be read. Both refusals time nothing and spend nothing.
#
# The request is judged against the batches of the REQUESTED build itself (plan 0052, "Revision after review (2)"), whichever build is the
# table's newest: the table's own "counts" column marks every batch of a build other than its newest as "no: earlier build", so it is not
# used here. The rows of the requested build (and of unknown build) are re-judged by the rule in file order, a batch being charged at the
# hash its invocation started on (retime_charged_build()). An unreadable build is not scoped: every listed batch of every build is judged
# by the rule as written in section 2, which usually refuses more. A batch it lets through carries no start hash, so the table reads it as
# of its newest listed build: there it counts only if that build's own batches allow it, and it can then spend that build's attempt (plan
# 0052, "Corrections after the review of this revision"). Do not time while the hash cannot be read.
retime_request_check <- function(kind, pages, table, allowances, build) {
  known <- retime_build_known(build)
  counting <- retime_counting_batches(table, allowances, if (known) build else NULL)
  asked <- lapply(pages, function(p) retime_rule_allows(kind, p, counting, allowances, build = if (known) build else NULL))
  allowed <- vapply(asked, function(r) r$allowed, logical(1))
  if (!all(allowed)) {
    why <- paste(sprintf("%s: %s", pages[!allowed], vapply(asked[!allowed], function(r) r$reason, character(1))), collapse = "; ")
    return(list(code = 4L, decision = "DISALLOWED", reason = why))
  }
  if (identical(kind, "further")) {
    same <- retime_same_build(pages, table, build)
    if (!same$same) {
      return(list(code = 5L, decision = "SOURCE_MOVED", reason = same$reason))
    }
  }
  list(code = 0L, decision = "", reason = "")
}

# One reading of the load for the person deciding WHEN to start the one further batch (plan 0052): the same guard as the wrapper's, applied
# once. Starts nothing and writes nothing. status 0 at or under the limit, 1 above it, 3 the load or the core count could not be read.
retime_precheck <- function(read_load, read_cores, max_per_core = RETIME_LOAD_MAX_PER_CORE) {
  read <- function(f) {
    tryCatch(list(value = f(), why = ""), error = function(e) list(value = NA_real_, why = conditionMessage(e)))
  }
  l <- read(read_load)
  cr <- read(read_cores)
  g <- retime_load_guard(l$value, cr$value, max_per_core)
  if (is.na(g$per_core)) {
    why <- paste(c(g$reason, l$why, cr$why)[nzchar(c(g$reason, l$why, cr$why))], collapse = "; ")
    return(list(status = 3L, line = sprintf("load could not be judged: %s", why)))
  }
  shown <- sprintf("load %.2f on %d cores = %.2f per core, %s the guard's limit of %.2f per core", l$value, as.integer(cr$value), g$per_core,
                   if (identical(g$decision, "START")) "at or under" else "above", max_per_core)
  list(status = if (identical(g$decision, "START")) 0L else 1L, line = shown)
}
