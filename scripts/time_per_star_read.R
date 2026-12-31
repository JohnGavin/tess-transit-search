# The timing of the small test of a per-star file (plans/0054-stage-2-check.md, last fold; GitHub #85): five rounds of reading one made-up star's
# part of its made-up per-star file, each round in a NEW R process, written as one table (plans/sector_per_star_test_readings.csv, columns in
# R/sector_perstar.R). Run by hand, by the owner, on the laptop, after the made-up folder has been uploaded by the `star_index` choice of the
# sector workflow (input per_star_test_label); it reads the public dataset anonymously, with no token, and writes only that table.
#   Rscript --vanilla scripts/time_per_star_read.R --label=<per-star test label> [--out=<folder>]
#   Rscript --vanilla scripts/time_per_star_read.R --local=<folder>
#   Rscript --vanilla scripts/time_per_star_read.R --check=<table>
# Each round downloads the made-up index, finds the star's row, makes ONE range request for the star's part of its file and opens it. The five
# stars are drawn by CONFIG_SECTOR$sector_index_seed, in five different files, among the files the label's folder lists.
# --local=<folder> is the DRY RUN, with no network and no dataset name needed: if the folder holds no staged per-star test (no MANIFEST.csv) it
# first builds the made-up folder there, from the real selection, with the code the build phase uses; then it makes the five rounds on local
# files. Every row of its table says local_dry_run, it writes no file, and its times are NOT a reading: the verdict of such a table is
# INDETERMINATE. --check=<table> prints the verdict of a table written by a run on the Hub: PASS, FAIL or INDETERMINATE. --out is the folder of
# the table (default plans/); a table that is already there is never overwritten (exit 2).
# Exit codes: 0 the table was written (or the dry run finished) / --check says PASS, 1 --check says FAIL, 2 usage (a bad flag or label, a table
# that already exists), 3 could not decide (the dataset is empty, a made-up file missing, a child process that returned no reading, --check says
# INDETERMINATE or the file is not there). `--child=<spec>` is internal: it makes one reading in the new process and prints one line.
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

usage <- function(msg) {
  message("usage: time_per_star_read.R --label=<label> [--out=<folder>]   or   --local=<folder>   or   --check=<table>")
  if (nzchar(msg)) message(msg)
  quit(save = "no", status = 2L)
}
flag <- function(name) sub(paste0("^--", name, "="), "", grep(paste0("^--", name, "="), args, value = TRUE))
known <- c("label", "out", "local", "check", "child")
bad <- args[!vapply(args, function(a) any(startsWith(a, paste0("--", known, "="))), logical(1))]
if (length(bad) > 0L) usage("an argument is not one of the flags above")
if (any(vapply(known, function(k) length(flag(k)), integer(1)) > 1L)) usage("each flag is given once")
one <- function(name, default = "") if (length(flag(name)) == 1L) flag(name) else default
cfg <- CONFIG_SECTOR

if (length(flag("child")) > 0L) { # one reading, in this new process
  if (length(args) != 1L || !nzchar(flag("child"))) usage("--child stands alone")
  res <- sector_perstar_child_run(readRDS(flag("child")))
  cat(sector_index_child_line(res), "\n", sep = "")
  quit(save = "no", status = 0L)
}

if (length(flag("check")) > 0L) { # the verdict on a table
  if (length(args) != 1L || !nzchar(flag("check"))) usage("--check stands alone")
  path <- flag("check")
  if (!file.exists(path)) {
    cat("INDETERMINATE: the table of readings is not there\n")
    quit(save = "no", status = 3L)
  }
  v <- tryCatch(sector_perstar_verdict(sector_perstar_readings_read(path), cfg), error = function(e) sector_result(unsure = "per_star_table_unreadable"))
  cat(v$outcome, ": ", v$reason_class, "\n", sep = "")
  quit(save = "no", status = switch(v$outcome, PASS = 0L, FAIL = 1L, 3L))
}

local_dir <- one("local")
label <- one("label")
out_dir <- one("out", file.path(root, "plans"))
dry <- length(flag("local")) > 0L
if (dry && (length(flag("label")) > 0L || length(flag("out")) > 0L)) usage("--local stands alone")
if (dry && !nzchar(local_dir)) usage("--local is a folder")
if (!dry && !pilot_label_ok(label)) usage("--label is lower case letters, digits and hyphens (at most 24)")
if (!dry && !nzchar(out_dir)) usage("--out is not empty")
table_path <- file.path(out_dir, basename(cfg$sector_perstar_readings_csv))
if (!dry && file.exists(table_path)) usage(paste0("the table of readings already exists and is not overwritten: ", basename(table_path)))

# the child process of one round: a spec is written to a file, a new Rscript reads it and prints one line
spawn <- function(spec) {
  f <- tempfile("per-star-spec-", fileext = ".rds")
  on.exit(unlink(f), add = TRUE)
  saveRDS(spec, f)
  r <- processx::run(file.path(R.home("bin"), "Rscript"), c("--vanilla", file.path(root, "scripts", "time_per_star_read.R"), paste0("--child=", f)),
                     error_on_status = FALSE)
  sector_index_child_parse(strsplit(r$stdout, "\n", fixed = TRUE)[[1L]])
}

status <- tryCatch({
  if (dry) {
    if (!file.exists(file.path(local_dir, "MANIFEST.csv"))) {
      selection <- utils::read.csv(CONFIG_PILOT$pilot_selection_csv, stringsAsFactors = FALSE)
      b <- sector_perstar_stage(selection, CONFIG_CCD_FULL$shard_size, cfg$sector_index_seed, "dry-run", cfg$sector_perstar_unit_bytes,
                                cfg$sector_perstar_points_per_bin, cfg$sector_perstar_files, local_dir)
      cat("DRY RUN: built ", nrow(b$index), " made-up rows and ", nrow(b$man) - 1L, " made-up per-star files in ", local_dir, "\n", sep = "")
    }
    index_label <- "dry-run"
    mode <- "local_dry_run"
    index_get <- sector_perstar_local_get
    index_url <- file.path(local_dir, SECTOR_PERSTAR_INDEX_FILE)
    files <- list.files(file.path(local_dir, SECTOR_PERSTAR_DIR), recursive = TRUE)
    files <- if (length(files) > 0L) file.path(SECTOR_PERSTAR_DIR, files) else NULL
    base_spec <- list(mode = "local", local_dir = local_dir, index_label = index_label)
  } else {
    configs <- Filter(is.list, mget(grep("^CONFIG", ls(globalenv()), value = TRUE), envir = globalenv()))
    target <- sector_card_target_check(CONFIG_SECTOR, configs)
    if (!target$ok) {
      cat("REFUSE: ", target$reason, "\nnothing was read from the Hub or written\n", sep = "")
      quit(save = "no", status = 3L)
    }
    repo <- cfg[["sector_hf_repo"]]
    index_label <- label
    mode <- "hub"
    index_get <- sector_index_http_get
    index_url <- sector_hub_url(repo, paste0(sector_stage_prefix(cfg$sector_prefix_root, CONFIG_PILOT$sector, label), "/", SECTOR_PERSTAR_INDEX_FILE))
    listing <- sector_hub_listing(repo, paste0(sector_stage_prefix(cfg$sector_prefix_root, CONFIG_PILOT$sector, label), "/", SECTOR_PERSTAR_DIR))
    base_folder <- paste0(sector_stage_prefix(cfg$sector_prefix_root, CONFIG_PILOT$sector, label), "/")
    files <- if (is.null(listing)) NULL else substring(listing$path, nchar(base_folder) + 1L)
    base_spec <- list(mode = "hub", repo = repo, root = cfg$sector_prefix_root, sector = CONFIG_PILOT$sector, index_label = label)
  }
  # the made-up index, downloaded once and not timed: the five stars are drawn from it
  fetched <- sector_index_fetch(index_get, index_url, "not_built")
  real <- if (is.na(fetched$state)) {
    d <- sector_index_parse(fetched$content)
    if (is.null(d) || !all(SECTOR_PERSTAR_COLUMNS %in% names(d))) list(state = "read_error", data = NULL) else list(state = "read", data = d)
  } else {
    list(state = fetched$state, data = NULL)
  }
  res <- sector_perstar_time_rounds(real, files, cfg$sector_index_rounds, cfg$sector_index_seed, base_spec, spawn)
  tab <- sector_perstar_table(res, index_label, mode)
  utils::write.csv(tab, stdout(), row.names = FALSE, quote = FALSE, na = "")
  if (dry) {
    cat("DRY RUN: local files, no network. These times are NOT a reading; the verdict of this table is ", sector_perstar_verdict(tab, cfg)$outcome, ".\n", sep = "")
  } else {
    sector_perstar_readings_write(tab, table_path)
    v <- sector_perstar_verdict(tab, cfg)
    cat("VERDICT: ", v$outcome, " (", v$reason_class, "); table written to ", table_path, "\n", sep = "")
  }
  0L
}, error = function(e) {
  cat("INDETERMINATE: time_per_star_read.R could not run: ", gsub("\\s+", " ", conditionMessage(e)), "\n", sep = "")
  3L
})
quit(save = "no", status = status)
