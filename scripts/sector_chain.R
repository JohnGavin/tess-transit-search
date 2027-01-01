# The two steps of the chunk chain that need R (plans/0049-sector-scale.md, last fold; GitHub #85), run by .github/workflows/sector-chain.yml in the
# project's Nix shell. The rules are in R/sector_chain.R; this script only reads, calls them and writes the job outputs.
#   Rscript --vanilla scripts/sector_chain.R --phase=identify --run-id=<run id>
#       Which chunk was the finished run? Reads the run, its job list and the log of its preflight job with read-only `gh` calls. A run that is
#       still going (the chain was started by the hand-off job of that run, GitHub #85) is waited for, bounded by
#       CONFIG_SECTOR$sector_chain_wait_limit_s and polled every CONFIG_SECTOR$sector_chain_wait_poll_s; past the limit: INDETERMINATE. Outputs:
#       act (true when it is a chunk of an allowed stage, so it is to be recorded), stage, chunk, label, action (none or notice), state,
#       reason, notice, exit.
#   Rscript --vanilla scripts/sector_chain.R --phase=record --run-id=<run id> --stage=<key> --chunk=<n> --label=<label>
#       Records the chunk with scripts/record_sector_gate.R (the recorder, unchanged), reads the verdict from the committed gate table, checks
#       that only the recorder's own files changed, and decides what follows (R/sector_chain.R, sector_chain_decide()). Outputs: recorded
#       (true when the tables are there and nothing else changed), resumed, verdict, action (dispatch, notice or none; none also when a run of
#       the sector workflow already holds the next chunk's label: the second chain run for one chunk), state, reason, notice,
#       next_stage, next_chunk, next_label, exit. It writes only the recorder's tables and the run log under plans/; it commits and pushes nothing.
# The kill switch is the repository variable named by CONFIG_SECTOR$sector_chain_switch_var, passed as an environment variable of that name;
# an unset or `true` value lets the chain act, any other stops it (nothing is read, nothing is recorded). The outputs go to the file named by
# GITHUB_OUTPUT when it is set, and are printed otherwise. The workflow's token is read by `gh` from GH_TOKEN. Nothing here uploads to the Hub.
# Exit codes: 0 PASS or nothing to do, 1 FAIL, 2 usage (a bad flag, or a chunk the chain may not record), 3 INDETERMINATE (or an unexpected
# error: the message is printed, nothing is judged).
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

usage <- function(msg) {
  message("usage: sector_chain.R --phase=identify --run-id=<run id>")
  message("   or: sector_chain.R --phase=record --run-id=<run id> --stage=<", paste(CONFIG_SECTOR$sector_chain_stages, collapse = "|"), "> --chunk=<n> --label=<label>")
  if (nzchar(msg)) message(msg)
  quit(save = "no", status = 2L)
}
known <- c("phase", "run-id", "stage", "chunk", "label")
bad <- args[!vapply(args, function(a) any(startsWith(a, paste0("--", known, "="))), logical(1))]
if (length(bad) > 0L) usage("an argument is not one of the flags above")
flag <- function(name) {
  hit <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (length(hit) > 1L) usage(paste0("--", name, " is given once"))
  if (length(hit) == 0L) NA_character_ else sub(paste0("^--", name, "="), "", hit)
}
phase <- flag("phase")
run_id <- flag("run-id")
if (is.na(phase) || !phase %in% c("identify", "record")) usage("--phase is identify or record")
if (is.na(run_id) || !grepl("^[0-9]+$", run_id)) usage("--run-id is the number of the run")
stage <- flag("stage")
chunk_txt <- flag("chunk")
label <- flag("label")
if (identical(phase, "identify") && !all(is.na(c(stage, chunk_txt, label)))) usage("--stage, --chunk and --label are for --phase=record")
chunk <- NA_integer_
if (identical(phase, "record")) {
  if (is.na(stage) || !stage %in% CONFIG_SECTOR$sector_stage_keys) usage("--stage is one of the stage keys")
  chunk <- if (is.na(chunk_txt)) NA_integer_ else pilot_whole_number(chunk_txt)
  if (is.na(chunk) || chunk < 1L) usage("--chunk is a whole number of at least 1")
  if (is.na(label) || !pilot_label_ok(label)) usage("--label is lower case letters, digits and hyphens (at most 24)")
}

enabled <- sector_chain_enabled(Sys.getenv(CONFIG_SECTOR$sector_chain_switch_var, ""))
repo <- CONFIG_SECTOR$sector_gh_repo
stages <- CONFIG_SECTOR$sector_stage_keys
allowed <- CONFIG_SECTOR$sector_chain_stages
workflow_path <- paste0(".github/workflows/", CONFIG_SECTOR$sector_chain_run_workflow)
run_url <- sprintf("https://github.com/%s/actions/runs/%s", repo, run_id)

# the outputs of a step: to the file GitHub reads, or to the screen when run by hand
emit <- function(x) {
  lines <- sector_chain_output_lines(x)
  out <- Sys.getenv("GITHUB_OUTPUT")
  if (nzchar(out)) cat(lines, file = out, sep = "\n", append = TRUE) else cat(lines, sep = "\n")
  cat("sector chain: ", paste(x$state %||% "", x$reason %||% ""), "\n", sep = "")
}
none <- function(state, reason) emit(list(act = "false", action = "none", state = state, reason = reason, notice = NA, exit = 0L))
finish <- function(exit) quit(save = "no", status = as.integer(exit))

# an unexpected error is printed and is exit 3, never the FAIL code 1 and never a pass
run_phase <- function() {
  if (!enabled) {
    none("OFF", "the kill switch is off")
    return(0L)
  }
  selection <- utils::read.csv(CONFIG_PILOT$pilot_selection_csv, stringsAsFactors = FALSE)
  job_list <- sector_job_list(selection, CONFIG_CCD_FULL$shard_size, CONFIG_SECTOR$sector_chunk_units, stages)
  tries <- CONFIG_SECTOR$sector_gate_gh_tries
  wait_s <- CONFIG_SECTOR$sector_gate_gh_wait_s
  read <- sector_chain_read_run(run_id, repo, sector_chain_gh_fn, tries, wait_s)

  if (identical(phase, "identify")) {
    # GitHub #85: a chain started by the hand-off job of the run starts while that run is still going (the hand-off is its last job): wait, bounded,
    # for the run to complete. A run that does not complete in time, or cannot be read, is INDETERMINATE and a person is told; nothing is started.
    if (isTRUE(read$run$ok) && !identical(read$run$status, "completed")) {
      w <- sector_chain_wait_completed(function() sector_chain_read_run(run_id, repo, sector_chain_gh_fn, tries, wait_s)$run,
                                       CONFIG_SECTOR$sector_chain_wait_limit_s, CONFIG_SECTOR$sector_chain_wait_poll_s)
      cat("wait for the run to finish: ", w$state, " after ", w$waited_s, " s ", w$reason, "\n", sep = "")
      if (!identical(w$state, "PASS")) {
        unknown <- list(state = "INDETERMINATE", reason = w$reason, stage = NA_character_, chunk = NA_integer_, label = NA_character_)
        d <- sector_chain_decide(unknown, NULL, job_list, allowed, enabled, 0L, 0L, FALSE, FALSE, run_url)
        emit(list(act = "false", stage = d$stage, chunk = d$chunk, label = d$label, action = d$action, state = d$state, reason = d$reason, notice = d$notice, exit = d$exit))
        return(d$exit)
      }
      read <- sector_chain_read_run(run_id, repo, sector_chain_gh_fn, tries, wait_s) # the jobs of the finished run
    }
    ident <- sector_chain_identify(read$run, read$states, read$log_fn, job_list, stages, allowed, workflow_path)
    if (identical(ident$state, "IDENTIFIED")) {
      emit(list(act = "true", stage = ident$stage, chunk = ident$chunk, label = ident$label, action = "", state = "IDENTIFIED", reason = "", notice = NA, exit = 0L))
      return(0L)
    }
    d <- sector_chain_decide(ident, NULL, job_list, allowed, enabled, 0L, 0L, FALSE, FALSE, run_url)
    emit(list(act = "false", stage = d$stage, chunk = d$chunk, label = d$label, action = d$action, state = d$state, reason = d$reason, notice = d$notice, exit = d$exit))
    return(d$exit)
  }

  # phase = record: the chunk must be one the chain may record, as the identification said (checked again here: usage error otherwise)
  here <- job_list[job_list$stage == stage & job_list$chunk == chunk, , drop = FALSE]
  if (!stage %in% allowed || nrow(here) == 0L || !identical(label, here$chunk_label[1L])) {
    message("the chain may not record this chunk: the stage is not in its allow-list, the chunk does not exist, or the label is not the chunk's")
    return(2L)
  }
  ident <- list(state = "IDENTIFIED", reason = "", stage = stage, chunk = chunk, label = label)
  out_dir <- file.path(root, dirname(CONFIG$run_log_csv))
  recorder_fn <- function(stage, chunk, run_id, label) {
    rs <- file.path(R.home("bin"), "Rscript")
    system2(rs, c("--vanilla", shQuote(file.path(root, "scripts", "record_sector_gate.R")), paste0("--stage=", stage), paste0("--chunk=", chunk),
                  paste0("--run=", run_id, ":", label)))
  }
  rec <- sector_chain_record(stage, chunk, run_id, label, out_dir, stages, recorder_fn)
  cat("record: ", rec$verdict, " (", rec$reason, ")", if (rec$resumed) " [tables were already there]", "\n", sep = "")
  changes <- suppressWarnings(system2("git", c("status", "--porcelain"), stdout = TRUE, stderr = TRUE))
  if (!is.null(attr(changes, "status"))) {
    changes <- NULL
  }
  if (is.null(changes)) {
    d <- sector_chain_decide(utils::modifyList(ident, list(state = "INDETERMINATE", reason = "git status could not be read, so what the recorder changed is unknown")),
                             NULL, job_list, allowed, enabled, 0L, 0L, FALSE, FALSE, run_url)
    emit(list(recorded = "false", resumed = "false", verdict = "INDETERMINATE", action = d$action, state = d$state, reason = d$reason, notice = d$notice,
              next_stage = NA, next_chunk = NA, next_label = NA, exit = d$exit))
    return(d$exit)
  }
  extra <- sector_chain_unexpected_changes(changes, stage, chunk, stages, CONFIG$run_log_csv)
  if (length(extra) > 0L) {
    why <- paste0("the recorder changed files it may not: ", paste(utils::head(extra, 5L), collapse = ", "))
    d <- sector_chain_decide(utils::modifyList(ident, list(state = "INDETERMINATE", reason = why)), NULL, job_list, allowed, enabled, 0L, 0L, FALSE, FALSE, run_url)
    emit(list(recorded = "false", resumed = "false", verdict = "INDETERMINATE", action = d$action, state = d$state, reason = d$reason, notice = d$notice,
              next_stage = NA, next_chunk = NA, next_label = NA, exit = d$exit))
    return(d$exit)
  }

  # what is going on beside this run, and whether the next chunk is already recorded or labelled; each is NA when it cannot be told
  nx <- sector_chain_next(job_list, stage, chunk)
  runs <- sector_gh_call(c("api", sprintf("repos/%s/actions/workflows/%s/runs?per_page=100", repo, CONFIG_SECTOR$sector_chain_run_workflow)), sector_chain_gh_fn, tries, wait_s)
  has_next <- !is.na(nx$next_chunk)
  # next_started: a run of the sector workflow already holds the next chunk's label (the second chain run for one chunk finds the chunk the first started)
  state <- if (runs$ok && isTRUE(read$run$ok)) {
    sector_chain_runs_state(runs$out, run_id, read$run$created_at, nx$next_label)
  } else {
    list(ok = FALSE, busy = NA_integer_, newer = NA_integer_, next_started = NA)
  }
  next_recorded <- if (has_next) sector_chain_next_recorded(out_dir, stage, nx$next_chunk, stages) else FALSE
  label_used <- if (has_next) sector_chain_label_used(file.path(root, CONFIG$run_log_csv), nx$next_label) else FALSE
  d <- sector_chain_decide(ident, list(outcome = rec$verdict, reason_class = rec$reason), job_list, allowed, enabled, state$busy, state$newer, next_recorded,
                           label_used, run_url, next_started = if (has_next) state$next_started else FALSE)
  emit(list(recorded = if (rec$recorded) "true" else "false", resumed = if (rec$resumed) "true" else "false", verdict = rec$verdict, action = d$action, state = d$state,
            reason = d$reason, notice = d$notice, next_stage = if (identical(d$action, "dispatch")) stage else NA, next_chunk = d$next_chunk, next_label = d$next_label,
            exit = d$exit))
  d$exit
}

status <- tryCatch(run_phase(), error = function(e) {
  message("sector_chain.R: unexpected error, nothing is judged: ", gsub("\\s+", " ", conditionMessage(e)))
  3L
})
finish(status)
