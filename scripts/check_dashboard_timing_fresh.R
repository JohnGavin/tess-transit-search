# Is the newest dashboard timing in plans/run_log.csv still true of the dashboard sources as they are now?
# Compares the source hash recorded with the timing rows (scripts/record_dashboard_timing.R) with the hash of
# dashboard/ now (R/dashboard_staleness.R). Run inside the project's nix shell:
#   Rscript --vanilla scripts/check_dashboard_timing_fresh.R
# Exit codes: 0 FRESH (same sources), 1 STALE (sources changed since the timing), 3 INDETERMINATE (no usable
# recorded hash, or nothing to compare), 2 usage. Writes nothing.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 0) {
  message("usage: check_dashboard_timing_fresh.R   (no arguments)")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  message("check_dashboard_timing_fresh.R: no config.R in the project root ", root)
  quit(status = 2)
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

if (!file.exists(CONFIG$run_log_csv)) {
  cat("INDETERMINATE: no run log at ", CONFIG$run_log_csv, "\n", sep = "")
  quit(status = 3)
}
log <- read_run_log(CONFIG$run_log_csv)
r <- dashboard_timing_staleness(log, dashboard_source_hash(root))
cat(sprintf("%s: %s\n", r$status, r$reason))
cat(sprintf("recorded: %s\ncurrent:  %s\n", if (is.na(r$recorded)) "none" else r$recorded,
            if (is.na(r$current)) "none" else r$current))
quit(status = dashboard_staleness_exit(r$status))
