# The timing of the star index (plans/0054-stage-2-check.md, GitHub #85): five rounds of reading one star through the real index and five of
# the size test, each round in a NEW R process, and the four structural checks of the sector's folder, written as ONE table:
# plans/sector_<stage key>_readings.csv (columns in R/sector_verdict.R, SECTOR_READING_COLUMNS). Run by hand, by the owner, after the star
# index has been uploaded; it reads the public dataset anonymously, with no token, and writes only that table.
#   Rscript --vanilla scripts/time_star_index.R --stage=<stage key> --index-label=<label> [--size-test-label=<label>] [--out=<folder>]
#   Rscript --vanilla scripts/time_star_index.R --check=<table>
# The ten stars (five for each reading) are drawn by CONFIG_SECTOR$sector_index_seed, in ten different units, among the stars with usable
# rows AND a byte range in the index (part_start, part_bytes): the stars of stage 1 have no per-star file and are never drawn; the run stops
# (exit 3) when the index has no range or fewer than ten units hold a star with one. Reading 1 downloads the real index, finds the star and
# makes ONE range request for its part of the unit's per-star file (by_star_10min), never the whole 10-minute file. Reading 2 downloads the
# made-up index (uploaded once under --size-test-label), finds a made-up row, then reads by range the part of a real star that reading 1
# did not use. Without --size-test-label reading 2 is `not_built`. --out is the folder of the table (default plans/); a table that is
# already there is never overwritten (exit 2). The output is the table and nothing else.
# --check confirms that a table is complete and well formed (5 + 5 + 4 rows, valid states): exit 0 well formed, 1 not, 3 the file is not
# there. Judging the readings is not done here. Exit codes: 0 the table was written, 1 --check found a malformed table, 2 usage (a bad flag
# or label, a table that already exists), 3 could not decide (the dataset is empty or malformed, a unit with no accepted copy, a child
# process that returned no reading, a table of readings that is not well formed). `--child=<spec>` is internal: it makes one reading in
# the new process and prints one line.
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

usage <- function(msg) {
  message("usage: time_star_index.R --stage=<stage key> --index-label=<label> [--size-test-label=<label>] [--out=<folder>]   or   --check=<table>")
  if (nzchar(msg)) message(msg)
  quit(save = "no", status = 2L)
}
flag <- function(name) sub(paste0("^--", name, "="), "", grep(paste0("^--", name, "="), args, value = TRUE))
known <- c("stage", "index-label", "size-test-label", "out", "check", "child")
bad <- args[!vapply(args, function(a) any(startsWith(a, paste0("--", known, "="))), logical(1))]
if (length(bad) > 0L) usage("an argument is not one of the flags above")
if (any(vapply(known, function(k) length(flag(k)), integer(1)) > 1L)) usage("each flag is given once")
one <- function(name, default = "") if (length(flag(name)) == 1L) flag(name) else default

if (length(flag("child")) > 0L) { # one reading, in this new process
  if (length(args) != 1L || !nzchar(flag("child"))) usage("--child stands alone")
  res <- sector_index_child_run(readRDS(flag("child")))
  cat(sector_index_child_line(res), "\n", sep = "")
  quit(save = "no", status = 0L)
}

if (length(flag("check")) > 0L) { # confirm a table
  if (length(args) != 1L || !nzchar(flag("check"))) usage("--check stands alone")
  path <- flag("check")
  if (!file.exists(path)) {
    cat("INDETERMINATE: the table of readings is not there\n")
    quit(save = "no", status = 3L)
  }
  chk <- tryCatch(sector_index_readings_check(sector_index_readings_read(path), CONFIG_SECTOR$sector_index_rounds),
                  error = function(e) list(outcome = "FAIL", reasons = "the file is not a table of readings"))
  cat(chk$outcome, if (length(chk$reasons) > 0L) paste0(": ", paste(chk$reasons, collapse = "; ")), "\n", sep = "")
  quit(save = "no", status = if (identical(chk$outcome, "PASS")) 0L else 1L)
}

stage <- one("stage")
index_label <- one("index-label")
size_label <- one("size-test-label")
out_dir <- one("out", file.path(root, "plans"))
if (!stage %in% CONFIG_SECTOR$sector_stage_keys) usage("--stage is one of the stage keys of CONFIG_SECTOR$sector_stage_keys")
if (!pilot_label_ok(index_label)) usage("--index-label is lower case letters, digits and hyphens (at most 24)")
if (nzchar(size_label) && !pilot_label_ok(size_label)) usage("--size-test-label is empty or lower case letters, digits and hyphens (at most 24)")
if (!nzchar(out_dir)) usage("--out is not empty")
table_path <- sector_index_readings_path(stage, out_dir)
if (file.exists(table_path)) usage(paste0("the table of readings already exists and is not overwritten: ", basename(table_path)))

status <- tryCatch({
  configs <- Filter(is.list, mget(grep("^CONFIG", ls(globalenv()), value = TRUE), envir = globalenv()))
  target <- sector_card_target_check(CONFIG_SECTOR, configs)
  if (!target$ok) {
    cat("REFUSE: ", target$reason, "\nnothing was read from the Hub or written\n", sep = "")
    quit(save = "no", status = 3L)
  }
  cfg <- CONFIG_SECTOR
  repo <- cfg[["sector_hf_repo"]]
  selection <- utils::read.csv(CONFIG_PILOT$pilot_selection_csv, stringsAsFactors = FALSE)
  jobs <- sector_job_list(selection, CONFIG_CCD_FULL$shard_size, cfg$sector_chunk_units, cfg$sector_stage_keys)
  tabs <- sector_index_tables_load(file.path(root, "plans"), cfg$sector_stage_keys, jobs)
  acc <- sector_index_accepted(tabs$lc, tabs$fill, jobs, cfg$sector_stage_keys, sector_index_required(jobs, cfg$sector_stage_keys, stage))
  # the real index, downloaded once and not timed: the stars of the ten rounds are drawn from it
  got <- sector_index_fetch(sector_index_http_get, sector_hub_url(repo, sector_index_whole_path(cfg$sector_prefix_root, CONFIG_PILOT$sector, index_label)), "not_built")
  real <- if (is.na(got$state)) {
    d <- sector_index_parse(got$content)
    if (is.null(d) || !all(SECTOR_INDEX_COLUMNS %in% names(d))) list(state = "read_error", data = NULL) else list(state = "read", data = d)
  } else {
    list(state = got$state, data = NULL)
  }
  spawn <- function(spec) {
    f <- tempfile("star-index-spec-", fileext = ".rds")
    on.exit(unlink(f), add = TRUE)
    saveRDS(spec, f)
    r <- processx::run(file.path(R.home("bin"), "Rscript"), c("--vanilla", file.path(root, "scripts", "time_star_index.R"), paste0("--child=", f)),
                       error_on_status = FALSE)
    sector_index_child_parse(strsplit(r$stdout, "\n", fixed = TRUE)[[1L]])
  }
  rounds <- sector_index_time_rounds(real, jobs, cfg$sector_index_rounds, cfg$sector_index_seed, sum(selection$n_stars), size_label, repo,
                                     cfg$sector_prefix_root, CONFIG_PILOT$sector, index_label, spawn)
  listing <- sector_hub_listing(repo, sector_prefix(cfg$sector_prefix_root, CONFIG_PILOT$sector))
  st <- sector_index_structure(acc, jobs, cfg$sector_prefix_root, CONFIG_PILOT$sector, c(index_label, size_label), listing, cfg)
  tab <- sector_index_readings_table(stage, index_label, if (nzchar(size_label)) size_label else NA_character_, rounds$index, rounds$size_test, st$checks)
  chk <- sector_index_readings_check(tab, cfg$sector_index_rounds)
  if (!identical(chk$outcome, "PASS")) {
    cat("INDETERMINATE: the table of readings is not well formed: ", paste(chk$reasons, collapse = "; "), "\n", sep = "")
    quit(save = "no", status = 3L)
  }
  sector_index_readings_write(tab, table_path)
  cat(readLines(table_path), sep = "\n")
  0L
}, error = function(e) {
  cat("INDETERMINATE: time_star_index.R could not run: ", gsub("\\s+", " ", conditionMessage(e)), "\n", sep = "")
  3L
})
quit(save = "no", status = status)
