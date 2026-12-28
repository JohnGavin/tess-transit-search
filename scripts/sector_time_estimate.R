# The simulated hours of stages 2 and 3 of a sector run, and the machine speeds of stage 1 (plans/0053, GitHub #85; the functions are in
# R/sector_time.R, the settings in CONFIG_SECTOR$sector_time_* of config.R). Reads the committed table of stage 1
# (plans/sector_one_detector_jobs.csv) and the committed selection table (the units of each stage come from the sector job list), and
# writes plans/sector_time_estimate.csv (hours for each pair of jobs at a time and units per job) and plans/sector_machine_speeds.csv
# (the shards, setup, seconds of a unit and hours of a job in each speed class).
#   Rscript --vanilla scripts/sector_time_estimate.R [--check] [--plans-dir=<folder>]
#   --check             recompute and compare with the files on disk; write nothing
#   --plans-dir=<dir>   the folder that holds the three tables (default: the folder of the committed ones)
# Exit codes: 0 written, or (--check) the files equal the recomputation; 1 (--check) a file differs; 2 usage; 3 could not decide (a file
# is missing or unreadable, or the table of stage 1 cannot give the speeds; nothing written).
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

usage <- function(msg) {
  message("usage: sector_time_estimate.R [--check] [--plans-dir=<folder>]")
  message(msg)
  quit(save = "no", status = 2L)
}
check <- "--check" %in% args
rest <- setdiff(args, "--check")
dir_flag <- grep("^--plans-dir=", rest, value = TRUE)
if (length(dir_flag) > 1L || length(setdiff(rest, dir_flag)) > 0L) usage("an argument is not one of the flags above")
cfg <- CONFIG_SECTOR
place <- function(path) if (length(dir_flag) == 1L) file.path(sub("^--plans-dir=", "", dir_flag), basename(path)) else path
jobs_path <- place(cfg$sector_time_jobs_csv)
estimate_path <- place(cfg$sector_time_estimate_csv)
speeds_path <- place(cfg$sector_time_speeds_csv)

indeterminate <- function(why) {
  message("INDETERMINATE: ", why, "; nothing written")
  quit(save = "no", status = 3L)
}
read_table <- function(path) {
  if (!file.exists(path)) indeterminate(paste(path, "is missing"))
  tryCatch(utils::read.csv(path, stringsAsFactors = FALSE), error = function(e) indeterminate(paste(path, "could not be read")))
}
jobs <- read_table(jobs_path)
selection <- read_table(CONFIG_PILOT$pilot_selection_csv)
if (check) {
  committed <- list(estimate = read_table(estimate_path), speeds = read_table(speeds_path))
}
now <- tryCatch(sector_time_estimate(jobs, selection, CONFIG_CCD_FULL$shard_size, cfg),
                error = function(e) indeterminate(paste("the hours could not be computed:", conditionMessage(e))))

if (check) {
  differs <- c(estimate_path[!sector_time_same(committed$estimate, now$estimate)], speeds_path[!sector_time_same(committed$speeds, now$speeds)])
  if (length(differs) > 0L) {
    message("DIFFERENT from the recomputation: ", paste(differs, collapse = ", "))
    quit(save = "no", status = 1L)
  }
  cat("the committed tables equal the recomputation\n")
  quit(save = "no", status = 0L)
}
utils::write.csv(now$estimate, estimate_path, row.names = FALSE)
utils::write.csv(now$speeds, speeds_path, row.names = FALSE)
cat("wrote", estimate_path, "and", speeds_path, "\n")
quit(save = "no", status = 0L)
