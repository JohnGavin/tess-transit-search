# Re-time the dashboard pages by the rule of plan 0052 (revised 2026-12-25): guards around the UNCHANGED harness
# scripts/time_dashboard.mjs, then the runs recorded through the existing recorder scripts/record_dashboard_timing.R.
#
#   Rscript --vanilla scripts/retime_dashboard.R --kind first               11 cold loads of sector, star and signal (once)
#   Rscript --vanilla scripts/retime_dashboard.R --kind repeat --page star  21 fresh cold loads of that one page (allowed once,
#                                                                           only for a page whose first verdict is INDETERMINATE)
#   Rscript --vanilla scripts/retime_dashboard.R --kind further --page sector   the ONE owner-allowed further batch (21 cold loads),
#                                                                           allowed only while plans/dashboard_retime_0052_allowances.csv
#                                                                           holds the dated row for that page (plan 0052, 2026-12-25)
# Run inside the project's nix shell, after `Rscript --vanilla scripts/build_dashboard.R` rendered dashboard/_site, and in the
# foreground. The batch size, the order statistics, the load threshold (1.0 per core), the 3 attempts and the 60 s wait are
# fixed in R/dashboard_retime.R: there is no option and no environment variable that changes or skips a guard.
#
# Steps: (0) the rule: read the committed attempts file and run log and refuse a request the rule does not allow (a repeat unless
# that page's first verdict is INDETERMINATE and no repeat was begun, a second first batch): nothing is timed, one DISALLOWED row is
# logged, exit 4; (1) `git status --porcelain -- dashboard` must print nothing, else refuse (INDETERMINATE, nothing timed); (2) read
# the 1-minute load average and the core count; refuse above 1.0 per core, up to 3 attempts 60 s apart, then give up with "machine
# busy"; (3) run the harness; (4) read the load average and the tree again; (5) list the batch in the attempts file (every attempt,
# refused ones too); (6) record the runs in plans/run_log.csv; (7) print the verdict of each page.
# Exit codes: 0 every page PASS, 1 a page FAIL, 3 INDETERMINATE (a page could not be decided, nothing was timed, or an unexpected
# error: its message is printed), 2 usage, 4 refused by the rule (nothing timed).
args <- commandArgs(trailingOnly = TRUE)
usage <- function(msg) {
  message("retime_dashboard.R: ", msg)
  message("usage: retime_dashboard.R --kind first | --kind repeat --page <sector|star|signal> | --kind further --page <page>")
  quit(status = 2)
}
kind <- NA_character_
page <- NA_character_
i <- 1L
while (i <= length(args)) {
  if (args[[i]] %in% c("--kind", "--page") && i < length(args)) {
    if (args[[i]] == "--kind") kind <- args[[i + 1L]] else page <- args[[i + 1L]]
    i <- i + 2L
  } else {
    usage(paste("unknown or incomplete argument", args[[i]]))
  }
}
if (is.na(kind) || !kind %in% c("first", "repeat", "further")) usage("--kind must be first, repeat or further")
if (kind == "first" && !is.na(page)) usage("a first batch times all three pages; --page belongs to a repeat")
if (kind %in% c("repeat", "further") && (is.na(page) || !page %in% c("sector", "star", "signal"))) {
  usage("a repeat or a further batch names its page: sector, star or signal")
}

# Everything after the arguments runs in main(): an error nobody expected exits 3 with its message, never the 1 that means "a page FAIL".
main <- function() {
  this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
  root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
  if (!file.exists(file.path(root, "config.R"))) {
    message("retime_dashboard.R: no config.R in the project root ", root)
    quit(status = 2)
  }
  setwd(root)
  source("config.R")
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

  attempts_csv <- file.path("plans", "dashboard_retime_0052_attempts.csv")
  # The owner's allowance for one further batch is a committed, dated row, read here and nowhere else (an absent file allows nothing).
  allowances <- retime_read_allowances(file.path("plans", "dashboard_retime_0052_allowances.csv"))
  now_utc <- function() format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  append_attempts <- function(rows) {
    utils::write.table(rows, attempts_csv, sep = ",", row.names = FALSE, col.names = !file.exists(attempts_csv), append = file.exists(attempts_csv),
                       quote = TRUE, qmethod = "double", na = "")
  }
  spec <- RETIME_BATCHES[[kind]]
  pages <- if (kind == "first") RETIME_PAGES else page
  limits <- retime_limits(root)
  utc <- now_utc()
  finish <- function() {
    tab <- retime_table(read_run_log(CONFIG$run_log_csv), retime_read_attempts(attempts_csv), limits, allowances)
    mine <-tab[tab$utc == utc & tab$kind == kind & tab$page %in% pages, , drop = FALSE]
    for (k in seq_len(nrow(mine))) {
      cat(sprintf("%-7s %-13s %s (n %s, x_lo %s, median %s, x_hi %s, limit %s; median rule %s)\n", mine$page[k], mine$interval_verdict[k],
                  mine$reason[k], mine$n[k], mine$x_lo_ms[k], mine$median_ms[k], mine$x_hi_ms[k], mine$limit_ms[k], mine$median_verdict[k]))
    }
    verdicts <- mine$interval_verdict
    status <- if (length(verdicts) == 0L) 3L else if (any(verdicts == "FAIL")) 1L else if (all(verdicts == "PASS")) 0L else 3L
    cat(sprintf("overall: %s\n", c("PASS", "FAIL", "", "INDETERMINATE")[status + 1L]))
    quit(status = status)
  }

  # (0) the rule, asked before any guard: the batches that already count come from the committed files, recomputed
  prior <- if (file.exists(attempts_csv)) retime_read_attempts(attempts_csv) else retime_empty_attempts()
  before_table <- retime_table(read_run_log(CONFIG$run_log_csv), prior, limits, allowances)
  counting <- before_table[startsWith(before_table$counts, "yes"), , drop = FALSE]
  asked <- lapply(pages, function(p) retime_rule_allows(kind, p, counting, allowances))
  not_allowed <- !vapply(asked, function(r) r$allowed, logical(1))
  if (any(not_allowed)) {
    why <- paste(sprintf("%s: %s", pages[not_allowed], vapply(asked[not_allowed], function(r) r$reason, character(1))), collapse = "; ")
    cat(sprintf("NOT ALLOWED by the rule of plan 0052 (%s): %s; nothing was timed\n", kind, why))
    disallowed <- data.frame(attempt = 0L, load1 = NA_real_, cores = NA_real_, per_core = NA_real_, decision = "DISALLOWED",
                             reason = why, stringsAsFactors = FALSE)
    append_attempts(retime_attempt_rows(kind, pages, disallowed, utc))
    quit(status = 4)
  }

  # (1) a clean tree before the first load
  before <- retime_read_tree(root)
  if (!identical(before, "clean")) {
    cat(sprintf("REFUSED: the dashboard tree is %s before timing (git status --porcelain -- dashboard); nothing was timed\n", before))
    refusal <- data.frame(attempt = 0L, load1 = NA_real_, cores = NA_real_, per_core = NA_real_, decision = "REFUSED",
                          reason = "the dashboard tree was not clean before timing", stringsAsFactors = FALSE)
    append_attempts(retime_attempt_rows(kind, pages, refusal, utc))
    finish()
  }

  # (2) the load guard
  decision <- retime_start_decision(
    read_load = retime_read_load,
    read_cores = function() parallel::detectCores(logical = TRUE)
  )
  if (!decision$start) {
    cat(sprintf("REFUSED: %s after %d attempts; nothing was timed\n", decision$outcome, nrow(decision$attempts)))
    append_attempts(retime_attempt_rows(kind, pages, decision$attempts, utc))
    finish()
  }
  cat(sprintf("PROGRESS: starting %s batch, %d cold loads of %s (load %.2f on %d cores)\n", kind, spec$n, paste(pages, collapse = ", "),
              decision$attempts$load1[nrow(decision$attempts)], as.integer(decision$attempts$cores[nrow(decision$attempts)])))

  # (3) the unchanged harness
  json <- tempfile(fileext = ".json")
  t0 <- Sys.time()
  harness_status <- system2("node", c("scripts/time_dashboard.mjs", "--runs", spec$n, "--pages", paste(pages, collapse = ","), "--json", json))
  wall <- as.numeric(difftime(Sys.time(), t0, units = "secs"))

  # (4) the machine and the tree after
  load_after <- retime_read_load()
  tree_after <- retime_read_tree(root)

  # (5) the batch is listed in the attempts file BEFORE anything else is written about it, so a recorded batch is always listed
  batch <- ""
  res <- NULL
  if (file.exists(json) && harness_status %in% c(0L, 1L, 3L)) {
    res <- tryCatch(read_dashboard_timing(json), error = function(e) {
      message("retime_dashboard.R: the harness's timing file could not be read: ", gsub("\n", " ", conditionMessage(e)))
      NULL
    })
  } else {
    cat(sprintf("the harness exited %s and wrote no timing file\n", harness_status))
  }
  if (!is.null(res)) {
    batch <- retime_batch_label(sprintf("dashboard-timing-%s-r1", gsub("[-:]", "", res$started_utc)))
  }
  append_attempts(retime_attempt_rows(kind, pages, decision$attempts, utc, batch = batch, load_after = load_after, tree_after = tree_after))

  # (6) record the runs, then one extra row for the timing invocation
  if (!is.null(res)) {
    rec <- system2("Rscript", c("--vanilla", "scripts/record_dashboard_timing.R", shQuote(json)))
    if (identical(as.integer(rec), 0L)) {
      sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE), error = function(e) NA_character_)
      row <- run_log_row(stage = "plan0052", run = sprintf("plan0052-retime-%s-%s-%druns", gsub("[-:]", "", res$started_utc), kind, as.integer(spec$n)),
                         step = "retime", n_stars = NA_integer_, n_workers = NA_integer_, seconds_sum = round(wall),
                         timestamp_utc = now_utc(), git_sha = sha, source_hash = dashboard_source_hash(root))
      append_run_log(row, CONFIG$run_log_csv, CONFIG$data_dir)
    } else {
      cat(sprintf("the recorder exited %s; the runs were not recorded, so the batch has no result\n", rec))
    }
  }

  # (7) the verdicts
  finish()
}

tryCatch(main(), error = function(e) {
  message("retime_dashboard.R: unexpected error: ", gsub("\n", " ", conditionMessage(e)))
  message("retime_dashboard.R: nothing was judged (exit 3, INDETERMINATE); the attempts file lists every batch that started")
  quit(status = 3)
})
