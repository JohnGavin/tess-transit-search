# The manual upload of the sector dataset's card, README.md (plans/0049-sector-scale.md, GitHub #85). Started by hand only: the
# `dataset_card` choice of the stage input of .github/workflows/sector-run.yml runs its three phases as steps of the `card` job.
#   Rscript --vanilla scripts/upload_sector_card.R --phase=build|upload|readback [--sha256=<digest>]
# build     builds the card (R/sector_card.R, from the settings and the committed stage tables), prints the whole text and its SHA-256. With
#           no --sha256 (or an empty one) it is a DRY RUN and uploads nothing; with one, it checks that the text has exactly that SHA-256.
# upload    needs --sha256. Uploads ONLY the file README.md, only when the freshly built text has exactly that SHA-256, only to the sector's
#           own dataset (never a production or pilot dataset), and only when a stage has been recorded in plans/. It prints the SHA-256 of
#           the README.md already hosted (or that there is none) before replacing it, and leaves an equal one alone. The only phase that
#           has HF_TOKEN, which the `hf` program reads from the environment: this script never reads, prints or passes it.
# readback  needs --sha256. Reads the hosted README.md back anonymously and compares its SHA-256 with the digest. No token.
# Each flag is given once. Exit codes: 0 pass, 1 fail (a wrong digest, a failed upload, a hosted copy that differs, a card that cannot be
# built), 2 usage (an unknown phase or flag, a malformed or missing digest), 3 could not decide (a refusal: the dataset is empty, malformed
# or a production dataset, or no stage is recorded; a Hub that cannot be read; the committed tables cannot be read). The logic is in
# R/sector_card_upload.R, where the Hub read and the upload are arguments.
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

usage <- function(msg) {
  message("usage: upload_sector_card.R --phase=", paste(SECTOR_CARD_PHASES, collapse = "|"), " [--sha256=<64 lower case hex>]")
  if (nzchar(msg)) message(msg)
  quit(save = "no", status = 2L)
}
flag <- function(name) sub(paste0("^--", name, "="), "", grep(paste0("^--", name, "="), args, value = TRUE))
known <- c("phase", "sha256")
bad <- args[!vapply(args, function(a) any(startsWith(a, paste0("--", known, "="))), logical(1))]
if (length(bad) > 0L) usage("an argument is not one of the flags above")
if (length(flag("phase")) != 1L || length(flag("sha256")) > 1L) usage("--phase is given once, --sha256 at most once")
phase <- flag("phase")
digest <- if (length(flag("sha256")) == 1L) flag("sha256") else ""
if (!phase %in% SECTOR_CARD_PHASES) usage("the phase is not one of the three above")

status <- tryCatch({
  selection <- utils::read.csv(CONFIG_PILOT$pilot_selection_csv)
  jobs <- sector_job_list(selection, CONFIG_CCD_FULL$shard_size, CONFIG_SECTOR$sector_matrix_max_jobs, CONFIG_SECTOR$sector_stage_keys)
  records <- sector_card_records(file.path(root, "plans"), CONFIG_SECTOR$sector_stage_keys, jobs)
  ctx <- list(cfg = CONFIG_SECTOR, sector = CONFIG_PILOT$sector, shard_size = CONFIG_CCD_FULL$shard_size, layers = SHARD_LAYERS, records = records,
              configs = Filter(is.list, mget(grep("^CONFIG", ls(globalenv()), value = TRUE), envir = globalenv())),
              tries = CONFIG_SECTOR$sector_card_hub_tries, wait_s = CONFIG_SECTOR$sector_card_hub_wait_s)
  sector_card_run(phase, digest, ctx, sector_card_hosted_read, sector_card_upload_fn(CONFIG_PILOT$pilot_hf_nix))$exit
}, error = function(e) {
  cat("INDETERMINATE: upload_sector_card.R could not run: ", gsub("\\s+", " ", conditionMessage(e)), "\n", sep = "")
  3L
})
quit(save = "no", status = status)
