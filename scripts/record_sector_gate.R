# Record the gate of one stage of the whole-sector run (plans/0049-sector-scale.md, GitHub #85) from the jobs of its dispatches.
#   Rscript --vanilla scripts/record_sector_gate.R --stage=<key> --run=<run id>:<run label> [--run=...] [--max-parallel=<n>]
#       [--save=<folder>] [--dry-run] [--out=<folder>]
#   Rscript --vanilla scripts/record_sector_gate.R --stage=<key> --from-dir=<folder>:<run label> [--from-dir=...] [--max-parallel=<n>]
#       [--dry-run] [--out=<folder>]
#   Rscript --vanilla scripts/record_sector_gate.R --stage=<key> --check [--from-dir=<folder>:<run label> ...] [--out=<folder>]
#       (--check takes no --max-parallel: it reads the cap from the committed gate table)
# --run reads a run with read-only `gh` calls (its job list and the log of every finished shard job; a lost network is waited out and
# retried, past CONFIG_SECTOR$sector_gate_gh_tries it ends INDETERMINATE) and saves what it fetched in --save (default: a temporary
# folder, so no raw log is ever committed). --from-dir reads a folder saved that way, with no network. A saved folder keeps the run id
# (run_id.txt), so a stage recorded with --run is checked later with --check --from-dir=<the --save folder>:<run label>. <run label> is the label the
# dispatch was started with (one-detector-1). Each label is given once across the --run and --from-dir values, and each run id once (else exit 2,
# naming it): the label is the only key of an attempt. --max-parallel is the cap that was typed as the dispatch's input, a public number; the
# gate table then reports it and the start-up without the wait for the cap beside item 7.
# The jobs are parsed by R/sector_logs.R and judged by R/sector_verdict.R; nothing is typed. Writes plans/sector_<key>_jobs.csv (one row
# per job) and plans/sector_<key>_gate.csv (each part's outcome and the figures it reports), and appends the run log rows
# (plans/run_log.csv, stage sector-gate). It refuses to overwrite a table, and writes nothing while a shard job is still running.
# Only the one-detector gate is built. The one-detector gate needs nothing from the untracked inputs file of step 0.
# --out=<folder> is given once and not empty (else exit 2): the tables, the run log and its data folder are written only under it; with no
# --out the default plans/ folder is used. A log is saved under a temporary name and renamed when complete, so a killed run leaves no
# truncated log (a leftover *.part file is ignored and overwritten). A --save folder that already holds another run's id (run_id.txt) is
# refused (exit 2, both ids named, nothing fetched or written). A finished shard job whose record says it produced no log (conclusion
# skipped, or a steps list in which no step ran) is not fetched and is recorded as log_missing, its reason printed as a "log note" line,
# and the gate then cannot decide that job (INDETERMINATE, exit 3, unless a measured FAIL elsewhere outranks it). A job cancelled after at
# least one step ran, or a record with no steps field, is fetched and read like any log.
# Exit codes: 0 PASS, 1 FAIL, 2 usage (or a table already exists, or a --save folder of another run), 3 INDETERMINATE (a job still running,
# a log missing or rejected, a lost network past its cap, a log that could not be fetched and may be fetched later (a gh error other than
# HTTP 410: the job and the error are named and nothing is written, so the stage can still be recorded; only an expired log, HTTP 410, or a
# job record that says no log was made is recorded as missing), a run that lists no shard job, a committed table unreadable, or an
# unexpected error (its message is printed). With --check: 0 the committed tables equal the recomputation, 1 they differ (a saved log or a
# table was altered), 3 they could not be read; the gate outcome is printed.
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

opts <- sector_record_args(args, CONFIG_SECTOR$sector_stage_keys)
if (!is.null(opts$usage_error)) {
  message("usage: record_sector_gate.R --stage=<", paste(CONFIG_SECTOR$sector_stage_keys, collapse = "|"),
          "> (--run=<id>:<label> ... | --from-dir=<folder>:<label> ... | --check) [--max-parallel=<n>] [--save=<folder>] [--dry-run] [--out=<folder>]")
  message(opts$usage_error)
  quit(save = "no", status = 2L)
}

# one read-only gh call: its exit status, its output lines and its error lines (a missing gh is status 127, a gh_error, not a network loss)
gh_fn <- function(args) {
  err <- tempfile(fileext = ".err")
  on.exit(unlink(err), add = TRUE)
  out <- tryCatch(withCallingHandlers(system2("gh", shQuote(args), stdout = TRUE, stderr = err), warning = function(w) invokeRestart("muffleWarning")),
                  error = function(e) structure(character(), status = 127L))
  status <- attr(out, "status")
  list(status = if (is.null(status)) 0L else as.integer(status), out = as.character(out), err = if (file.exists(err)) readLines(err, warn = FALSE) else character())
}

out_dir <- if (is.na(opts$out)) file.path(root, "plans") else normalizePath(opts$out, mustWork = FALSE)
sha <- tryCatch(system2("git", c("rev-parse", "--short=12", "HEAD"), stdout = TRUE, stderr = FALSE), error = function(e) NA_character_, warning = function(w) NA_character_)
ctx <- list(root = root, cfg = c(CONFIG_PILOT, CONFIG_SECTOR), shard_size = CONFIG_CCD_FULL$shard_size, stages = CONFIG_SECTOR$sector_stage_keys,
            repo = CONFIG_SECTOR$sector_gh_repo, tries = CONFIG_SECTOR$sector_gate_gh_tries, wait_s = CONFIG_SECTOR$sector_gate_gh_wait_s,
            out_dir = out_dir, run_log_csv = if (is.na(opts$out)) CONFIG$run_log_csv else file.path(out_dir, "run_log.csv"),
            data_dir = if (is.na(opts$out)) CONFIG$data_dir else file.path(out_dir, "data"), git_sha = if (length(sha) == 1L) sha else NA_character_)
res <- sector_record_run(opts, ctx, gh_fn) # an unexpected error is printed and exits 3, never the gate-FAIL code 1
quit(save = "no", status = res$exit)
