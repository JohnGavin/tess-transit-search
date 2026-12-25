# Preflight of one dispatch of the whole-sector run (plans/0049-sector-scale.md, GitHub #85). Runs first, in the workflow's
# `preflight` job, and by hand: it checks the inputs, builds the job list from the committed selection table, runs the guard and prints
# the plan. It writes nothing to the Hub; it asks the Hub two read-only questions: does the sector dataset exist, and is the stage
# folder of this label still absent.
#   Rscript --vanilla scripts/sector_preflight.R --stage=<a key of CONFIG_SECTOR$sector_stage_keys> --chunk=<n> --label=<label> [--only=<jobs>] [--max-parallel=<n>]
# An empty --only means the whole chunk, an empty --max-parallel no cap. With GITHUB_OUTPUT set (Actions) it writes, only when the guard
# passes,
#   jobs=<JSON list of job numbers>, label=<label>, max_parallel=<n>
# for the matrix. Exit codes: 0 the plan is allowed, 2 usage (a bad input), 3 the guard refused or could not decide (for example
# while the dataset name in config.R is still empty).
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

flag <- function(name) {
  hit <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (length(hit) == 0L) "" else sub(paste0("^--", name, "="), "", hit[length(hit)])
}
usage <- function(msg) {
  message("usage: sector_preflight.R --stage=", paste(CONFIG_SECTOR$sector_stage_keys, collapse = "|"), " --chunk=<n> --label=<label> [--only=<jobs>] [--max-parallel=<n>]")
  if (nzchar(msg)) message(msg)
  quit(save = "no", status = 2L)
}
known <- c("stage", "chunk", "label", "only", "max-parallel")
bad <- args[!vapply(args, function(a) any(startsWith(a, paste0("--", known, "="))), logical(1))]
if (length(bad) > 0L) usage("an argument is not one of the flags above")
stage <- flag("stage")
chunk <- flag("chunk")
label <- flag("label")
if (!nzchar(stage) || !nzchar(chunk) || !nzchar(label)) usage("--stage, --chunk and --label are required")
if (!pilot_label_ok(label)) usage("the label is lower case letters, digits and hyphens (at most 24)")

selection <- utils::read.csv(CONFIG_PILOT$pilot_selection_csv)
jobs <- sector_job_list(selection, CONFIG_CCD_FULL$shard_size, CONFIG_SECTOR$sector_matrix_max_jobs, CONFIG_SECTOR$sector_stage_keys)
plan <- sector_dispatch_plan(jobs, stage, chunk, flag("only"), flag("max-parallel"))
if (!is.null(plan$usage_error)) usage(plan$usage_error)

configs <- Filter(is.list, mget(grep("^CONFIG", ls(globalenv()), value = TRUE), envir = globalenv()))
guard <- sector_guard_check(CONFIG_SECTOR, CONFIG_PILOT$sector, label, character(), configs, c("R", "scripts", "tests"),
                            mode = "preflight", hub_fn = pilot_hub_status)
cat("stage:", stage, " chunk:", chunk, " label:", label, "\njobs: ", length(plan$jobs), " (", min(plan$jobs), " to ", max(plan$jobs),
    ")\nguard:", guard$state, "\n")
if (!identical(guard$state, "PASS")) {
  sector_guard_report(guard)
  quit(save = "no", status = 3L)
}
out <- Sys.getenv("GITHUB_OUTPUT")
if (nzchar(out)) {
  cat(paste0("jobs=", jsonlite::toJSON(plan$jobs)), paste0("label=", label), paste0("max_parallel=", plan$max_parallel),
      file = out, sep = "\n", append = TRUE)
}
quit(save = "no", status = 0L)
