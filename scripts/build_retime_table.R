# Write plans/dashboard_retime_0052.csv: the result table of the plan 0052 re-time, recomputed by code from the committed
# page:* rows of plans/run_log.csv and the committed plans/dashboard_retime_0052_attempts.csv, with the owner's dated allowance in
# plans/dashboard_retime_0052_allowances.csv (an absent file allows nothing): the one owner-allowed batch of kind `further` is marked
# "yes: owner-allowed further attempt" in the counts column, a further batch without a row "no: ...". Never typed.
#   Rscript --vanilla scripts/build_retime_table.R           write the table
#   Rscript --vanilla scripts/build_retime_table.R --check   compare the committed table with the recomputation
# Exit codes: 0 written, or (with --check) identical; 1 --check found a difference; 2 usage or setup;
# 3 INDETERMINATE (an input file is missing, so nothing can be recomputed, or an unexpected error: its message is printed).
args <- commandArgs(trailingOnly = TRUE)
if (length(setdiff(args, "--check")) > 0L) {
  message("usage: build_retime_table.R [--check]")
  quit(status = 2)
}
# Everything after the arguments runs in main(): an error nobody expected exits 3 with its message, never the 1 that means "--check
# found a difference".
main <- function() {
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
  fresh <- retime_table(read_run_log(CONFIG$run_log_csv), retime_read_attempts(attempts_csv), retime_limits(root),
                        retime_read_allowances(file.path("plans", "dashboard_retime_0052_allowances.csv")))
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
}

tryCatch(main(), error = function(e) {
  message("build_retime_table.R: unexpected error: ", gsub("\n", " ", conditionMessage(e)))
  message("build_retime_table.R: nothing was written or judged (exit 3, INDETERMINATE)")
  quit(status = 3)
})
