# Is the weekly Sector 110 release watch still running? (plans/0037-s110-scoring.md, dated note of 2026-12-10)
# Asks GitHub (the `gh` command, which needs GH_TOKEN and GH_REPO set in Actions, or a logged-in `gh` and a git checkout locally) for
# the newest scheduled runs of the watch workflow and compares the last one that completed and was not cancelled with now.
# Usage (any working directory):
#   Rscript --vanilla scripts/s110_watch_staleness.R
# Exit codes: 0 fresh (that run is at most CONFIG_S110_STALENESS$max_age_days old); 1 stale (older, or none since the workflow was
# added more than that long ago); 3 INDETERMINATE (`gh` could not answer, a reply could not be read, or the watch is too young to
# call stale; the reason is printed); 2 usage. An error of any kind is 3, never 0.
# It reads and writes nothing in the repository, opens no issue and makes no GitHub change: `gh run list` and one `gh api` GET.
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 0L) {
  message("usage: s110_watch_staleness.R (no arguments)")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()

status <- tryCatch({
  setwd(root)
  source("config.R")
  source("R/s110_watch_staleness.R")
  s110_staleness_run(CONFIG_S110_STALENESS$workflow, CONFIG_S110_STALENESS$max_age_days, CONFIG_S110_STALENESS$runs_limit)
}, error = function(e) {
  message("INDETERMINATE: the staleness check could not start: ", conditionMessage(e))
  3L
})
quit(status = status)
