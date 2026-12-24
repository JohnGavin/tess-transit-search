# Record step 0 of plans/0049-sector-scale.md (GitHub #85): the reads and gate 0.
#   Rscript --vanilla scripts/record_sector_step0.R --jobs=<json> --cache=<json> --retention=<json> --syntax-html=<html>
#       --log=<file> --date=<YYYY-MM-DD> [--out=<dir>]
# The five input files are what read-only calls returned; each call is written into the `source` column of
# plans/sector_step0_reads.csv, so the reads can be repeated:
#   --jobs       gh api "repos/<repo>/actions/runs/<run id>/jobs?per_page=100"
#   --cache      gh cache list --repo <repo> --limit 100 --json id,key,ref,sizeInBytes,createdAt,lastAccessedAt
#   --retention  gh api repos/<repo>/actions/permissions/artifact-and-log-retention
#   --syntax-html  curl -L <the workflow syntax page>
#   --log        gh api repos/<repo>/actions/jobs/<id of shard 1>/logs --allow-escape-sequences
# Nothing is typed from a reading: R/sector_step0.R parses each file. The account's concurrent-job number and the reserve
# of jobs are read from the one untracked file (CONFIG_SECTOR$sector_inputs_path) and never written here: the committed
# tables hold the outcome of gate 0, a reason class and whether each wall time is at most W or above it.
# Writes plans/sector_step0_reads.csv and plans/sector_step0_gate0.csv; refuses to overwrite either.
# Exit codes: 0 recorded (the gate outcome is printed; it is not the exit code), 1 an input was malformed or a table already
# exists, 2 usage.
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
valued <- function(name) {
  hit <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (length(hit) == 0L) "" else sub(paste0("^--", name, "="), "", hit[length(hit)])
}
need <- c("jobs", "cache", "retention", "syntax-html", "log", "date")
paths <- vapply(need[1:5], function(n) valued(n), character(1))
date_read <- valued("date")
unknown <- setdiff(sub("=.*$", "", sub("^--", "", args)), c(need, "out"))
if (any(!nzchar(paths)) || !grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", date_read) || length(unknown) > 0L ||
    any(!file.exists(paths))) {
  message("usage: record_sector_step0.R --jobs=<json> --cache=<json> --retention=<json> --syntax-html=<html> --log=<file> --date=<YYYY-MM-DD> [--out=<dir>]")
  quit(save = "no", status = 2L)
}
out_dir <- if (nzchar(valued("out"))) normalizePath(valued("out"), mustWork = FALSE) else file.path(root, "plans")
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
cfg <- CONFIG_SECTOR

res <- tryCatch({
  slurp <- function(p) paste(readLines(p, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  tabs <- list(verdict = utils::read.csv("plans/actions_pilot_verdict.csv"), shards = utils::read.csv("plans/actions_pilot_shards.csv"),
               full_run = utils::read.csv("plans/ccd_full_run.csv"))
  job_median <- tabs$verdict$value[tabs$verdict$check == "job_seconds_median"]
  jobs_text <- slurp(paths[["jobs"]])
  jobs <- sector_parse_jobs(jobs_text)
  st <- sector_startup_read(jobs, job_median)
  cache <- sector_cache_summary(slurp(paths[["cache"]]))
  retention_text <- slurp(paths[["retention"]])
  retention <- sector_retention_days(retention_text)
  sentence <- sector_maxparallel_sentence(paste(readLines(paths[["syntax-html"]], warn = FALSE, encoding = "UTF-8"), collapse = "\n"))
  n_timing <- sector_log_timing_lines(readLines(paths[["log"]], warn = FALSE, encoding = "UTF-8"))
  hosted <- sector_hosted_bytes(tabs$full_run, tabs$shards)
  budget <- sector_budget_bytes(cfg)
  inputs <- sector_read_inputs(cfg$sector_inputs_path)
  ns <- unique(sub("/.*$", "", c(CONFIG_CCD_FULL$hf_repo, CONFIG_PILOT$pilot_hf_repo)))
  run_day <- if (is.na(st$first_created_at)) NA_character_ else substr(st$first_created_at, 1L, 10L)
  age_days <- if (is.na(run_day)) NA_real_ else as.numeric(as.Date(date_read) - as.Date(run_day))
  shard1 <- jsonlite::fromJSON(jobs_text, simplifyVector = FALSE)$jobs
  shard1 <- Filter(function(j) identical(j$name, "shard 1"), shard1)
  log_cmd <- if (length(shard1) == 1L) sprintf("gh api repos/%s/actions/jobs/%s/logs --allow-escape-sequences", cfg$sector_gh_repo, shard1[[1L]]$id) else NA_character_

  num <- function(x) if (is.na(x)) "" else format(x, digits = 15, scientific = FALSE, trim = TRUE)
  rows <- list()
  add <- function(read, item, value, unit, source, status, note = "") {
    rows[[length(rows) + 1L]] <<- data.frame(read = read, item = item, value = value, unit = unit, source = source,
                                             date_read = date_read, status = status, note = note, stringsAsFactors = FALSE)
  }
  jobs_cmd <- sprintf("gh api \"repos/%s/actions/runs/%s/jobs?per_page=100\" (run %s); parsed by sector_parse_jobs(), median over the %d shard jobs",
                      cfg$sector_gh_repo, cfg$sector_pilot_run_id, cfg$sector_pilot_run_id, st$n_shard_jobs)
  step <- function(read, value, unit, what) {
    add(read, "7", num(value), unit, jobs_cmd, if (is.na(value)) "NOT READ" else "READ", what)
  }
  step("pilot_runner_queue_seconds_median", st$queue_seconds, "seconds", "job created to job started; whole seconds in the record")
  step("pilot_nix_restore_seconds_median", st$restore_seconds, "seconds", "step Restore the Nix store cache")
  step("pilot_nix_build_seconds_median", st$build_seconds, "seconds", "step Build the Nix shell")
  step("pilot_startup_seconds_median", st$startup_seconds, "seconds", "per job: runner queue plus restore plus shell build, then the median; not judged here (plan 0049 item 7 judges the stage's own jobs at gate A)")
  add("pilot_startup_share_of_job_median", "7", num(st$share_of_job), "ratio",
      "derived: pilot_startup_seconds_median divided by job_seconds_median of plans/actions_pilot_verdict.csv", if (is.na(st$share_of_job)) "NOT READ" else "DERIVED",
      "reported, not judged: the 10 percent rule of item 7 is judged on a stage's own jobs")
  add("log_retention_days", "7", num(retention), "days",
      sprintf("gh api repos/%s/actions/permissions/artifact-and-log-retention returned %s", cfg$sector_gh_repo, gsub("[[:space:]]+", "", retention_text)),
      "READ", "repository setting: run logs older than this are deleted")
  add("pilot_log_readable", "7", num(n_timing), "PILOT_TIMING lines in one shard job's log",
      if (is.na(log_cmd)) "no job named shard 1 in the job list" else log_cmd, if (n_timing > 0L && !is.na(log_cmd)) "READ" else "NOT READ",
      sprintf("run created %s, read %s: %s days of %s kept", run_day, date_read, num(age_days), num(retention)))
  add("max_parallel_default_text", "1", if (is.na(sentence)) "" else sentence, "text",
      sprintf("curl -L %s (text under the heading jobs.<job_id>.strategy.max-parallel, sector_maxparallel_sentence())", cfg$sector_docs_syntax_url),
      if (is.na(sentence)) "NOT READ" else "READ", "the only sentence the page gives under that heading as fetched")
  cache_cmd <- sprintf("gh cache list --repo %s --limit 100 --json id,key,ref,sizeInBytes,createdAt,lastAccessedAt; parsed by sector_cache_summary()", cfg$sector_gh_repo)
  add("actions_cache_entries", "7", num(cache$entries), "entries", cache_cmd, "READ", "")
  add("actions_cache_bytes", "7", num(cache$bytes), "bytes", cache_cmd, "READ", "")
  add("actions_cache_last_accessed", "7", if (is.na(cache$last_accessed)) "" else cache$last_accessed, "UTC time", cache_cmd,
      if (is.na(cache$last_accessed)) "NOT READ" else "READ", "an entry unused for 7 days is removed (plan 0049 item 7)")
  key <- sector_nix_cache_key("default.nix")
  add("nix_cache_key_hit", "7", as.character(sector_cache_has_key(slurp(paths[["cache"]]), key)), "TRUE or FALSE",
      "sector_nix_cache_key(default.nix), the key of the workflows (nix-Linux-<hashFiles>), against the keys of the cache list above", "READ",
      "an exact match of the primary key; the workflows also accept the newest entry with the prefix nix-Linux- when the key misses")
  add("hosted_bytes_production_detector", "4", num(hosted$production), "bytes", "plans/ccd_full_run.csv, column shard_bytes, summed", "DERIVED", "")
  add("hosted_bytes_pilot", "4", num(hosted$pilot), "bytes", "plans/actions_pilot_shards.csv, column bytes, summed", "DERIVED", "")
  add("hosted_bytes_floor", "4", num(hosted$total), "bytes", "the two rows above added, by sector_hosted_bytes()", "DERIVED",
      sprintf("a floor: %s; other datasets of the account are not read", if (length(ns) == 1L) "both datasets sit under one namespace" else "the two datasets sit under different namespaces"))
  add("storage_budget_bytes", "4", num(budget), "bytes", "CONFIG_SECTOR$sector_storage_budget_gb times PILOT_BYTES_PER_GB (decimal, 10^9 bytes per GB)", "DERIVED",
      "B counts the whole account (owner decision 2026-12-24)")
  add("storage_headroom_bytes", "4", num(budget - hosted$total), "bytes", "storage_budget_bytes minus hosted_bytes_floor", "DERIVED",
      "reported, not judged: B is judged at gates A, B and C against measured bytes")
  have_limit <- identical(inputs$state, "ok") && !is.na(inputs$limit)
  add("concurrent_job_limit", "1", "", "jobs",
      if (have_limit) "gh api user --jq .plan.name, mapped by sector_plan_job_cap() with the public table of CONFIG_SECTOR$sector_gh_plan_caps (scripts/read_sector_account_limit.R); the number is kept in the untracked inputs file, not here" else
        "not read: scripts/read_sector_account_limit.R has not written a number to the untracked inputs file",
      if (have_limit) "READ_KEPT_OUT" else "NOT READ",
      if (have_limit) "kept out of this public repository (owner decision 2026-12-24)" else "kept out of this public repository (owner decision 2026-12-24); scripts/read_sector_account_limit.R settles gate 0's first input")
  reads <- do.call(rbind, rows)

  s <- sector_scenarios(tabs$verdict, tabs$shards, tabs$full_run, CONFIG_CCD_FULL$shard_size)
  n_shards <- pilot_sector_shards(utils::read.csv(CONFIG_PILOT$pilot_selection_csv), CONFIG_CCD_FULL$shard_size)
  i1 <- sector_item1(inputs, cfg, n_shards, s$lower_s, s$higher_s)
  rc <- sector_reads_check(reads)
  gate <- sector_gate0(i1, rc)
  outcome <- sector_outcome_table(i1, rc, gate)
  written <- sector_write_tables(reads, outcome, out_dir)
  print(outcome, row.names = FALSE)
  cat("wrote", basename(written), "\nGATE 0:", gate$outcome, "\n")
  0L
}, error = function(e) {
  message("record_sector_step0.R: ", conditionMessage(e))
  1L
})
quit(save = "no", status = res)
