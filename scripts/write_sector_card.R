# Write the card (README.md) of the sector's Hugging Face dataset into a local folder (plans/0049-sector-scale.md, GitHub #85).
#   Rscript --vanilla scripts/write_sector_card.R --out=<folder>
# The text is built by R/sector_card.R from the settings and from the committed tables of the stages that were recorded
# (plans/sector_<key>_jobs.csv and plans/sector_<key>_gate.csv). This script uploads NOTHING and touches no token. The one file is
# uploaded by hand, after the owner's approval, by the dataset_card choice of the stage input of .github/workflows/sector-run.yml
# (scripts/upload_sector_card.R): a dry run prints this same text and its SHA-256, and the upload happens only for a text with the
# SHA-256 the owner approved.
# --out is given once and is not empty (a missing, empty or repeated --out is exit 2). Refuses to overwrite a README.md. Exit codes: 0 written, 1 the card holds a local path, user name or email, or the text could not be
# built or the card could not be written, 2 usage (no --out, a README.md already there).
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
out <- sub("^--out=", "", grep("^--out=", args, value = TRUE))
if (length(out) != 1L || !nzchar(out) || length(setdiff(args, grep("^--out=", args, value = TRUE))) > 0L) {
  message("usage: write_sector_card.R --out=<folder>")
  quit(save = "no", status = 2L)
}
out <- normalizePath(out, mustWork = FALSE)
if (file.exists(file.path(out, "README.md"))) {
  message("refusing to overwrite ", file.path(out, "README.md"))
  quit(save = "no", status = 2L)
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

status <- tryCatch({
  jobs <- sector_job_list(utils::read.csv(CONFIG_PILOT$pilot_selection_csv), CONFIG_CCD_FULL$shard_size, CONFIG_SECTOR$sector_matrix_max_jobs,
                          CONFIG_SECTOR$sector_stage_keys)
  records <- sector_card_records(file.path(root, "plans"), CONFIG_SECTOR$sector_stage_keys, jobs)
  path <- sector_card_write(file.path(out, "README.md"), sector_card_lines(CONFIG_SECTOR, CONFIG_PILOT$sector, CONFIG_CCD_FULL$shard_size, SHARD_LAYERS, records))
  cat("wrote", basename(path), "\n")
  0L
}, error = function(e) {
  message("write_sector_card.R: ", conditionMessage(e))
  1L
})
quit(save = "no", status = status)
