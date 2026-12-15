# Starts plan 0032 step 2 when the Sector 110 QLP target list is published (.github/workflows/b110-autostart.yml;
# plans/0042-b110-step2-actions.md, dated note). The rules are in R/b110_autostart.R.
#   Rscript --vanilla scripts/b110_autostart.R
# Exit codes: 0 nothing to do, or started; 1 a person or Claude session must look; 3 INDETERMINATE.
# Needs on PATH: curl, gh (with GH_TOKEN and GH_REPO; permissions actions: write and issues: write). Base R only.
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
status <- tryCatch({
  setwd(dirname(dirname(normalizePath(this_file))))
  source("config.R")
  # the files that are the home of the step-2 file names and of the 200 / 404 rule
  for (f in c("R/evidence_records.R", "R/b110_step2.R", "R/s110_watch.R", "R/b110_autostart.R")) source(f)
  b110_autostart_run(sprintf(CONFIG$confirm_target_list_pattern, CONFIG$b110_sector), CONFIG$b110_sector,
                     b110_step2_paths(CONFIG, CONFIG$plans_dir), CONFIG$download_timeout_s, CONFIG_B110_AUTOSTART)
}, error = function(e) {
  message("INDETERMINATE: the check could not start: ", conditionMessage(e))
  3L
})
quit(status = status)
