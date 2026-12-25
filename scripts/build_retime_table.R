# Write plans/dashboard_retime_0052.csv: the result table of the plan 0052 re-time, recomputed by code from the committed
# page:* rows of plans/run_log.csv and the committed plans/dashboard_retime_0052_attempts.csv. Never typed.
#   Rscript --vanilla scripts/build_retime_table.R           write the table
#   Rscript --vanilla scripts/build_retime_table.R --check   compare the committed table with the recomputation
# Exit codes: 0 written, or (with --check) identical; 1 --check found a difference; 2 usage or setup;
# 3 INDETERMINATE (an input file is missing, so nothing can be recomputed).
args <- commandArgs(trailingOnly = TRUE)
if (length(setdiff(args, "--check")) > 0L) {
  message("usage: build_retime_table.R [--check]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
if (!file.exists(file.path(root, "config.R"))) {
  message("build_retime_table.R: no config.R in the project root ", root)
  quit(status = 2)
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

table_csv <- file.path("plans", "dashboard_retime_0052.csv")
attempts_csv <- file.path("plans", "dashboard_retime_0052_attempts.csv")
needed <- c(CONFIG$run_log_csv, attempts_csv)
if (!all(file.exists(needed))) {
  cat("INDETERMINATE: missing input ", paste(needed[!file.exists(needed)], collapse = ", "), "\n", sep = "")
  quit(status = 3)
}
fresh <- retime_table(read_run_log(CONFIG$run_log_csv), retime_read_attempts(attempts_csv), retime_limits(root))
if ("--check" %in% args) {
  if (!file.exists(table_csv)) {
    cat("INDETERMINATE: no committed table at ", table_csv, "\n", sep = "")
    quit(status = 3)
  }
  committed <- utils::read.csv(table_csv, colClasses = "character", na.strings = character())
  same <- identical(committed, fresh)
  cat(if (same) "table matches the recomputation\n" else "table DIFFERS from the recomputation\n")
  quit(status = if (same) 0L else 1L)
}
utils::write.csv(fresh, table_csv, row.names = FALSE, na = "")
cat(sprintf("wrote %d rows to %s\n", nrow(fresh), table_csv))
quit(status = 0)
