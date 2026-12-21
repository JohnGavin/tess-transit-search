# Record what `min_binned_points` does to the stars the runs searched (plans/0047-min-binned-points.md, GitHub #77).
# One row per run, by committed and tested code (R/min_binned.R, tests/testthat/test-min-binned.R); the model reads nothing. Nothing is fetched.
#
# Usage (inside the project's nix shell):
#   Rscript --vanilla scripts/record_min_binned.R <output csv> <stage 1c stars.parquet> <CCD search_results.parquet> <confirm_fresh_fetch.csv> \
#       <other_years.parquet> <other_years_scaled.parquet> <targets store directory>
# The output path is an argument, not a constant: the table is frozen evidence (FROZEN_EVIDENCE) and no code may name it. The store is read
# only (the control star's fetched cadences, as scripts/fold_sector6.R reads them); nothing is built or written there.
# Exit codes: 0 written; 2 usage (a wrong number of arguments, or an input that is missing); 3 INDETERMINATE (an input cannot be read).
args <- commandArgs(trailingOnly = TRUE)
if (length(args) != 7L) {
  message("usage: record_min_binned.R <output csv> <stars.parquet> <search_results.parquet> <confirm_fresh_fetch.csv> <other_years.parquet> <other_years_scaled.parquet> <targets store>")
  quit(status = 2)
}
inputs <- args[-1L]
missing <- inputs[!file.exists(inputs)]
if (length(missing) > 0L) {
  message("an input is missing: ", paste(missing, collapse = ", "))
  quit(status = 2)
}
out_dir <- dirname(args[1L])
if (!dir.exists(out_dir)) {
  message("the output folder does not exist: ", out_dir)
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
inputs <- normalizePath(inputs)
out <- file.path(normalizePath(out_dir), basename(args[1L]))
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

paths <- list(stars = inputs[1L], ccd = inputs[2L], fresh = inputs[3L])
store <- inputs[6L]

# M2: the control star's excluded sector. The row of the other-years table whose search stopped at the minimum picks the sector; its cadences and
# the settings the search used are read from the store.
control <- NULL
unscaled <- as.data.frame(nanoparquet::read_parquet(inputs[4L]))
scaled <- as.data.frame(nanoparquet::read_parquet(inputs[5L]))
hit <- which(unscaled$search_status == "too_few_points")
if (length(hit) == 1L) {
  rd <- function(name) tryCatch(targets::tar_read_raw(name, store = store), error = function(e) { message("could not read ", name, " from the store: ", conditionMessage(e)); NULL })
  plan <- rd("other_plan")
  fetched <- rd("other_fetched")
  cfg_search <- rd("cfg_search")
  key <- function(d) paste(d$tic_id, d$sector, d$year)
  i <- if (is.null(plan)) integer() else which(key(plan) == key(unscaled[hit, ]))
  j <- which(key(scaled) == key(unscaled[hit, ]))
  if (length(i) == 1L && length(j) == 1L && !is.null(fetched) && !is.null(cfg_search) && length(fetched) >= i) {
    control <- list(cadences = fetched[[i]]$cadences, cfg = cfg_search, exptime_s = unscaled$exptime_s[hit], ref_exptime_s = plan$ref_exptime_s[i],
                    label = sprintf("sector %d (%d)", unscaled$sector[hit], unscaled$year[hit]),
                    unscaled = list(stored = unscaled[hit, c("search_status", "n_binned"), drop = FALSE], path = inputs[4L]),
                    scaled = list(stored = scaled[j, c("search_status", "n_binned"), drop = FALSE], path = inputs[5L]))
  }
}
if (is.null(control)) message("the control star's sector could not be measured from the store: its rows are INDETERMINATE")

tab <- min_binned_table(paths, CONFIG$min_binned_points, CONFIG$bin_minutes * 60, CONFIG$confirm_ref_exptime_s, control,
                        "no output of the Sector 110 run (R/b110.R) was present locally when this table was written")
utils::write.csv(tab, out, row.names = FALSE)
cat("min_binned evidence: wrote", nrow(tab), "rows\n")
print(tab[, c("run", "stage", "n_reached", "n_excluded", "fewest", "range_lo", "range_hi", "range_status", "cause")], row.names = FALSE)
quit(status = 0)
