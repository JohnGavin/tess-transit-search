# Re-time the dashboard pages by the rule of plan 0052 (revised 2026-12-25): guards around the UNCHANGED harness
# scripts/time_dashboard.mjs, then the runs recorded through the existing recorder scripts/record_dashboard_timing.R.
#
#   Rscript --vanilla scripts/retime_dashboard.R --kind first               11 cold loads of sector, star and signal
#   Rscript --vanilla scripts/retime_dashboard.R --kind repeat --page star  21 fresh cold loads of that one page (allowed once,
#                                                                           only for a page whose first verdict is INDETERMINATE)
# Run inside the project's nix shell, after `Rscript --vanilla scripts/build_dashboard.R` rendered dashboard/_site, and in the
# foreground. The batch size, the order statistics, the load threshold (1.0 per core), the 3 attempts and the 60 s wait are
# fixed in R/dashboard_retime.R: there is no option and no environment variable that changes or skips a guard.
#
# Steps: (1) `git status --porcelain -- dashboard` must print nothing, else refuse (INDETERMINATE, nothing timed); (2) read the
# 1-minute load average and the core count; refuse above 1.0 per core, up to 3 attempts 60 s apart, then give up with "machine
# busy"; (3) run the harness; (4) read the load average and the tree again; (5) record the runs in plans/run_log.csv; (6) append
# every attempt (refused ones too) to plans/dashboard_retime_0052_attempts.csv; (7) print the verdict of each page.
# Exit codes: 0 every page PASS, 1 a page FAIL, 3 INDETERMINATE (a page could not be decided, or nothing was timed), 2 usage.
args <- commandArgs(trailingOnly = TRUE)
usage <- function(msg) {
  message("retime_dashboard.R: ", msg)
  message("usage: retime_dashboard.R --kind first | --kind repeat --page <sector|star|signal>")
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
if (is.na(kind) || !kind %in% c("first", "repeat")) usage("--kind must be first or repeat")
if (kind == "first" && !is.na(page)) usage("a first batch times all three pages; --page belongs to a repeat")
if (kind == "repeat" && (is.na(page) || !page %in% c("sector", "star", "signal"))) usage("a repeat names its page: sector, star or signal")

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
  tab <- retime_table(read_run_log(CONFIG$run_log_csv), retime_read_attempts(attempts_csv), limits)
  mine <- tab[tab$utc == utc & tab$kind == kind & tab$page %in% pages, , drop = FALSE]
  for (k in seq_len(nrow(mine))) {
    cat(sprintf("%-7s %-13s %s (n %s, x_lo %s, median %s, x_hi %s, limit %s; median rule %s)\n", mine$page[k], mine$interval_verdict[k],
                mine$reason[k], mine$n[k], mine$x_lo_ms[k], mine$median_ms[k], mine$x_hi_ms[k], mine$limit_ms[k], mine$median_verdict[k]))
  }
  verdicts <- mine$interval_verdict
  status <- if (length(verdicts) == 0L) 3L else if (any(verdicts == "FAIL")) 1L else if (all(verdicts == "PASS")) 0L else 3L
  cat(sprintf("overall: %s\n", c("PASS", "FAIL", "", "INDETERMINATE")[status + 1L]))
  quit(status = status)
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
  read_load = function() Sys.getloadavg()[[1]],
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
load_after <- Sys.getloadavg()[[1]]
tree_after <- retime_read_tree(root)

# (5) record the runs, if the harness wrote any
batch <- ""
if (file.exists(json) && harness_status %in% c(0L, 1L, 3L)) {
  rec <- system2("Rscript", c("--vanilla", "scripts/record_dashboard_timing.R", shQuote(json)))
  if (identical(as.integer(rec), 0L)) {
    res <- read_dashboard_timing(json)
    batch <- retime_batch_label(sprintf("dashboard-timing-%s-r1", gsub("[-:]", "", res$started_utc)))
    sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE), error = function(e) NA_character_)
    row <- run_log_row(stage = "plan0052", run = sprintf("plan0052-retime-%s-%s-%druns", gsub("[-:]", "", res$started_utc), kind, as.integer(spec$n)),
                       step = "retime", n_stars = NA_integer_, n_workers = NA_integer_, seconds_sum = round(wall),
                       timestamp_utc = now_utc(), git_sha = sha, source_hash = dashboard_source_hash(root))
    append_run_log(row, CONFIG$run_log_csv, CONFIG$data_dir)
  } else {
    cat(sprintf("the recorder exited %s; the runs were not recorded, so the batch has no result\n", rec))
  }
} else {
  cat(sprintf("the harness exited %s and wrote no timing file\n", harness_status))
}

# (6) every attempt, then (7) the verdicts
append_attempts(retime_attempt_rows(kind, pages, decision$attempts, utc, batch = batch, load_after = load_after, tree_after = tree_after))
finish()
