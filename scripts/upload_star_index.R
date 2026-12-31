# The manual upload of the star index of the sector run (plans/0054-stage-2-check.md, GitHub #85). Started by hand only: the `star_index`
# choice of the stage input of .github/workflows/sector-run.yml runs its three phases as steps of the `star_index` job.
#   Rscript --vanilla scripts/upload_star_index.R --phase=build|upload|readback --scope=<stage key> --label=<index label>
#                                                 [--size-test-label=<label>] [--per-star-test-label=<label>] [--out=<staging folder>]
# build     no token. Reads the status file of every unit in scope from the public dataset, builds the index (R/sector_index.R), checks it
#           against the committed job tables and stages it (with a MANIFEST.csv) in <out>/index. With --size-test-label it also stages the
#           made-up index of full size in <out>/size_test. Uploads nothing.
# upload    the only phase that has HF_TOKEN, which the `hf` program reads from the environment: this script never reads, prints or passes
#           it. Checks every staged file against its manifest, then uploads each staged folder once to its NEW folder of the sector's own
#           dataset (never a production or pilot dataset).
# readback  no token. Reads every uploaded file back anonymously and compares its size and SHA-256 with the staged copy. Exit 0 only when
#           every file is accepted.
# --scope is the stage key in scope: every unit of that stage and of the stages before it must have an accepted copy. An empty
# --size-test-label means no made-up index, and an empty --per-star-test-label no made-up per-star files. Each flag is given once. Exit codes: 0 pass, 1 fail (a staged file changed, a failed upload,
# a hosted file that differs or is absent), 2 usage (an unknown phase or flag, a missing or malformed label or scope), 3 could not decide
# (a refusal: the dataset is empty or malformed, a label used already, a folder already on the Hub, nothing staged; a Hub or a committed
# table that cannot be read; a unit with no accepted copy). The logic is in R/sector_index_upload.R, where the Hub reads and the upload
# are arguments.
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

usage <- function(msg) {
  message("usage: upload_star_index.R --phase=", paste(SECTOR_INDEX_PHASES, collapse = "|"), " --scope=<stage key> --label=<label> [--size-test-label=<label>] [--out=<folder>]")
  if (nzchar(msg)) message(msg)
  quit(save = "no", status = 2L)
}
flag <- function(name) sub(paste0("^--", name, "="), "", grep(paste0("^--", name, "="), args, value = TRUE))
known <- c("phase", "scope", "label", "size-test-label", "per-star-test-label", "out")
bad <- args[!vapply(args, function(a) any(startsWith(a, paste0("--", known, "="))), logical(1))]
if (length(bad) > 0L) usage("an argument is not one of the flags above")
if (any(vapply(known, function(k) length(flag(k)), integer(1)) > 1L)) usage("each flag is given once")
phase <- if (length(flag("phase")) == 1L) flag("phase") else ""
scope <- if (length(flag("scope")) == 1L) flag("scope") else ""
label <- if (length(flag("label")) == 1L) flag("label") else ""
size_label <- if (length(flag("size-test-label")) == 1L) flag("size-test-label") else ""
per_star_label <- if (length(flag("per-star-test-label")) == 1L) flag("per-star-test-label") else ""
out <- if (length(flag("out")) == 1L) flag("out") else file.path(root, CONFIG_PILOT$data_dir, "star_index")
if (!phase %in% SECTOR_INDEX_PHASES) usage("the phase is not one of the three above")
if (!scope %in% CONFIG_SECTOR$sector_stage_keys) usage("--scope is one of the stage keys of CONFIG_SECTOR$sector_stage_keys")
if (!pilot_label_ok(label)) usage("--label is lower case letters, digits and hyphens (at most 24)")
if (nzchar(size_label) && !pilot_label_ok(size_label)) usage("--size-test-label is empty or lower case letters, digits and hyphens (at most 24)")
if (nzchar(per_star_label) && !pilot_label_ok(per_star_label)) usage("--per-star-test-label is empty or lower case letters, digits and hyphens (at most 24)")
if (!nzchar(out)) usage("--out is not empty")

status <- tryCatch({
  selection <- utils::read.csv(CONFIG_PILOT$pilot_selection_csv, stringsAsFactors = FALSE)
  jobs <- sector_job_list(selection, CONFIG_CCD_FULL$shard_size, CONFIG_SECTOR$sector_chunk_units, CONFIG_SECTOR$sector_stage_keys)
  cfg <- CONFIG_SECTOR
  ctx <- list(cfg = cfg, sector = CONFIG_PILOT$sector, label = label, size_label = size_label, per_star_label = per_star_label, scope = scope, stages = cfg$sector_stage_keys,
              job_list = jobs, selection = selection, shard_size = CONFIG_CCD_FULL$shard_size,
              configs = Filter(is.list, mget(grep("^CONFIG", ls(globalenv()), value = TRUE), envir = globalenv())),
              code_paths = c("R", "scripts", "tests"), dir = out, tries = cfg$sector_index_hub_tries, wait_s = cfg$sector_index_hub_wait_s,
              seed = cfg$sector_index_seed, rounds = cfg$sector_index_rounds)
  repo <- cfg[["sector_hf_repo"]]
  script <- file.path(root, "scripts", "upload_hf.sh")
  fns <- list(tables = function() sector_index_tables_load(file.path(root, "plans"), cfg$sector_stage_keys, jobs),
              get_fn = sector_card_http_get, hub_fn = pilot_hub_status,
              upload_fn_of = function(prefix) pilot_make_upload_fn(script, repo, prefix, CONFIG_PILOT$pilot_hf_nix, apply = TRUE),
              sleep_fn = Sys.sleep)
  sector_index_run(phase, ctx, fns)$exit
}, error = function(e) {
  cat("INDETERMINATE: upload_star_index.R could not run: ", gsub("\\s+", " ", conditionMessage(e)), "\n", sep = "")
  3L
})
quit(save = "no", status = status)
