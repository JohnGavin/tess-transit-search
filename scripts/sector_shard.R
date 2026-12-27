# The units of one runner job of the whole-sector run (plans/0049-sector-scale.md and plans/0053-sector-results-fewer-jobs.md, GitHub #85),
# as one job of the workflow matrix. A unit is one shard of a detector; its number is that of sector_job_list() (R/sector_jobs.R). A runner
# job gets up to CONFIG_SECTOR$sector_shards_per_job units.
#   Rscript --vanilla scripts/sector_shard.R --units=<n,n,...> --stage=<stage> --phase=setup|compute|upload|readback --label=<label>
#       [--batch=<n>] [--dry-run (upload only)]
#   Rscript --vanilla scripts/sector_shard.R --unit=<n> --stage=<stage> --phase=unit --label=<label>     (the child of the compute phase)
# <stage> is a key of CONFIG_SECTOR$sector_stage_keys, or one_detector_results, the fill of stage 1 (it stores only the status and search
# files of units whose cadences are already hosted).
# setup:    the guard, then ONE download of the target list and its classification, the live detector check of each unit's detector, and the
#           target list with a detector label on each star, written to a file. It prints one SECTOR_REPORT line with the units and the setup
#           seconds, and keeps the start time, from which the compute phase counts its stop time.
# compute:  the guard, then each unit in its own R process (--phase=unit) and its own folder: fetch and reduce the stars, write the shard's
#           files, search the usable stars, and stage the status and search files and the layers the stage stores. No token. A unit that
#           fails does not stop the others; no new unit starts after CONFIG_SECTOR$sector_unit_stop_minutes. The phase exits 1 if any
#           unit failed or was not run.
# upload:   the guard, then one commit per finished unit into the sector dataset and the Hub listing check. The only phase that gets HF_TOKEN.
# readback: the guard, then the read back of each uploaded unit's hosted file against the local one, and the results check of its status,
#           search and light-curve files (R/sector_results.R). Anonymous.
# Exit codes: 0 the phase finished and every check passed, 1 a check failed or a unit failed or was not run, 2 usage, 3 the guard refused
# or could not decide, or the token, the hf program or the Hub could not be used (INDETERMINATE).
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
dry <- "--dry-run" %in% args
valued <- c("units", "unit", "stage", "phase", "label", "batch")
bad <- args[!(args == "--dry-run" | vapply(args, function(a) any(startsWith(a, paste0("--", valued, "="))), logical(1)))]
cfg <- CONFIG_PILOT
phase <- flag("phase")
label <- flag("label")
stage <- flag("stage")
batch <- if (nzchar(flag("batch"))) pilot_whole_number(flag("batch")) else 1L
selection <- utils::read.csv(cfg$pilot_selection_csv)
stages <- CONFIG_SECTOR$sector_stage_keys
jobs <- sector_job_list(selection, CONFIG_CCD_FULL$shard_size, CONFIG_SECTOR$sector_chunk_units, stages)
units <- if (identical(phase, "unit")) pilot_whole_number(flag("unit")) else {
  if (!grepl("^[0-9]+(,[0-9]+)*$", flag("units"))) NA_integer_ else vapply(strsplit(flag("units"), ",", fixed = TRUE)[[1L]], pilot_whole_number, integer(1), USE.NAMES = FALSE)
}
unit_stage <- if (identical(stage, SECTOR_FILL_STAGE)) stages[1L] else stage
usage_bad <- length(bad) > 0L || !stage %in% c(stages, SECTOR_FILL_STAGE) || !phase %in% c("setup", "compute", "unit", "upload", "readback") ||
  anyNA(units) || anyDuplicated(units) > 0L || any(units < 1L) || any(units > nrow(jobs)) || is.na(batch) || batch < 1L ||
  (dry && phase != "upload") || !pilot_label_ok(label) || (identical(phase, "unit") && nzchar(flag("units"))) ||
  (!identical(phase, "unit") && nzchar(flag("unit")))
if (!usage_bad && !all(jobs$stage[match(units, jobs$job)] == unit_stage)) usage_bad <- TRUE
if (usage_bad) {
  message("usage: sector_shard.R --units=<n,n,...> --stage=<stage> --phase=setup|compute|upload|readback --label=<label> [--batch=<n>] ",
          "[--dry-run (upload only)]; the units must be units of the stage")
  quit(save = "no", status = 2L)
}

# the guard comes first: no request and no write before it passes
configs <- Filter(is.list, mget(grep("^CONFIG", ls(globalenv()), value = TRUE), envir = globalenv()))
guard <- sector_guard_check(CONFIG_SECTOR, cfg$sector, label, character(), configs, c("R", "scripts", "tests"), mode = "shard")
if (!identical(guard$state, "PASS")) {
  sector_guard_report(guard)
  quit(save = "no", status = 3L)
}
repo <- CONFIG_SECTOR$sector_hf_repo
fill <- identical(stage, SECTOR_FILL_STAGE)
stored <- sector_upload_layers(stage, stages, SECTOR_FILL_STAGE, CONFIG_SECTOR$sector_stored_layers)
rows <- jobs[match(units, jobs$job), , drop = FALSE]
prefix_of <- function(r) paste0(sector_stage_prefix(CONFIG_SECTOR$sector_prefix_root, cfg$sector, label), "/", sprintf("cam%d-ccd%d", r$camera, r$ccd))
targets_file <- file.path(cfg$data_dir, "sector_targets.csv")
start_file <- file.path(cfg$data_dir, "sector_batch_start.txt")
safe <- function(e) ccd_search_safe_message(gsub("\n", " ", conditionMessage(e)))
now_s <- function() as.numeric(Sys.time())

if (phase == "setup") {
  status <- tryCatch({
    dir.create(cfg$data_dir, showWarnings = FALSE, recursive = TRUE)
    t0 <- now_s()
    writeLines(format(t0, digits = 15), start_file)
    s_list <- stage_cfg(cfg, CONFIG_STAGES_PILOT$list_file)
    target_list <- read_target_list(download_target_list(s_list$target_list_url, s_list$data_dir))
    s_ccd <- stage_cfg(cfg, CONFIG_STAGES_PILOT$ccd_sample)
    classes <- ccd_classify(read_ccd_training(s_ccd$ccd_training_file), target_list$ra, target_list$dec, k = s_ccd$ccd_k)
    counts <- ccd_choose(classes)$counts
    for (d in unique(rows$detector)) sector_detector_check(counts, selection, d) # stops on a live count that differs from the committed one
    sector_write_targets(sector_setup_targets(target_list, classes, unique(rows$detector)), targets_file)
    cat(sector_setup_line(batch, units, now_s() - t0), "\n", sep = "")
    0L
  }, error = function(e) {
    cat("setup phase failed: ", safe(e), "\n", sep = "")
    1L
  })
  quit(save = "no", status = status)
}

if (phase == "unit") {
  status <- tryCatch({
    r <- rows[1L, , drop = FALSE]
    targets <- sector_read_targets(targets_file)
    picked <- sector_select_unit(targets, r$detector, CONFIG_CCD_FULL$shard_size, r$shard)
    dirs <- sector_unit_dirs(cfg$data_dir, units)
    s_fetch <- stage_cfg(cfg, CONFIG_STAGES_PILOT$fetch)
    s_shard <- stage_cfg(cfg, CONFIG_STAGES_PILOT$shard)
    s_source <- stage_cfg(cfg, CONFIG_STAGES_PILOT$source)
    cat("unit", units, "detector", r$detector, "shard", r$shard, ":", length(picked$job$tic_ids), "stars\n")
    if (fill) {
      committed <- utils::read.csv(file.path("plans", "sector_one_detector_jobs.csv"), stringsAsFactors = FALSE)
      src <- sector_fill_sources(committed, jobs)
      src <- src[src$job == units, , drop = FALSE]
      if (nrow(src) != 1L) cli::cli_abort("The unit {units} has no accepted hosted copy in the committed table.")
      from <- paste0(sector_stage_prefix(CONFIG_SECTOR$sector_prefix_root, cfg$sector, src$label), "/", sprintf("cam%d-ccd%d", r$camera, r$ccd))
      listing <- hf_tree_listing(repo, paste0(from, "/cadences"))
      hit <- listing[listing$path == paste0(from, "/", shard_file_path("cadences", r$shard)), , drop = FALSE]
      if (nrow(hit) != 1L) cli::cli_abort("The Hub does not list the cadences file of unit {units} once.")
      hosted <- list(bytes = hit$size, sha256 = hit$sha256, n_rows = src$n_rows, n_usable = src$n_usable)
      res <- sector_fill_unit(r$shard, picked$job$tic_ids, hosted, function(tic) fetch_reduce_sector(tic, s_fetch$sector, s_fetch),
                              stage_cfg(cfg, CONFIG_STAGES_PILOT$search), c(list(base = paste0("hf://datasets/", repo, "/", from)), s_source),
                              file.path(dirs$work, "search"))
      cat("fill", jsonlite::toJSON(res$counts, auto_unbox = TRUE), "\n")
      if (!identical(res$state, "ok")) {
        cat("the unit is INDETERMINATE: a star fetched again did not come back ok; nothing is staged, run it again\n")
        quit(save = "no", status = 3L)
      }
      sector_results_stage(dirs, r$shard, res$status, res$search, character(), s_shard$hf_row_group)
      sector_save_expect(dirs, r$shard, list(n_stars = res$counts$n_stars, n_usable = res$counts$n_usable,
                                             n_searched = res$counts$n_search_ok + res$counts$n_search_error))
      quit(save = "no", status = 0L)
    }
    out <- pilot_compute(picked$job, function(tic) fetch_reduce_sector(tic, s_fetch$sector, s_fetch), picked$positions, dirs,
                         row_group = s_shard$hf_row_group, star_columns = s_shard$hf_star_columns, cfg_search = stage_cfg(cfg, CONFIG_STAGES_PILOT$search),
                         source_opts = s_source, setup_seconds = 0, setup_rss_bytes = pilot_peak_rss_bytes(), search_rows = TRUE)
    stars <- attr(out, "search_stars")
    attr(out, "search_stars") <- NULL
    done <- shard_read_done(dirs, r$shard)
    sector_results_stage(dirs, r$shard, sector_status_table(done$manifest, r$shard), stars, stored, s_shard$hf_row_group)
    sector_save_expect(dirs, r$shard, list(n_stars = out$n_stars, n_usable = out$n_usable, n_searched = out$n_search_ok + out$n_search_error))
    cat(sector_unit_line(units, out), "\n", sep = "")
    cat(sector_report_line(c(list(phase = "http", job = units), as.list(sector_http_classes(done$manifest)))), "\n", sep = "")
    0L
  }, error = function(e) {
    cat("unit phase failed: ", safe(e), "\n", sep = "")
    1L
  })
  quit(save = "no", status = status)
}

if (phase == "compute") {
  status <- tryCatch({
    started <- as.numeric(readLines(start_file, warn = FALSE)[1L])
    if (is.na(started)) cli::cli_abort("The setup phase left no start time: run the setup phase first.")
    run_unit <- function(u) {
      cat("::group::unit ", u, "\n", sep = "")
      on.exit(cat("::endgroup::\n"))
      system2("Rscript", c("--vanilla", "scripts/sector_shard.R", paste0("--unit=", u), paste0("--stage=", stage), "--phase=unit", paste0("--label=", label)))
    }
    res <- sector_run_units(units, run_unit, started, CONFIG_SECTOR$sector_unit_stop_minutes * 60, now = now_s)
    for (i in seq_len(nrow(res))) cat("unit ", res$unit[i], ": ", res$state[i], if (!is.na(res$detail[i])) paste0(" (", res$detail[i], ")"), "\n", sep = "")
    sector_units_exit(res)
  }, error = function(e) {
    cat("compute phase failed: ", safe(e), "\n", sep = "")
    1L
  })
  quit(save = "no", status = status)
}

if (phase == "upload") {
  status <- tryCatch({
    script <- file.path(root, "scripts", "upload_hf.sh")
    worst <- 0L
    for (i in seq_len(nrow(rows))) {
      r <- rows[i, , drop = FALSE]
      dirs <- sector_unit_dirs(cfg$data_dir, r$job)
      if (!shard_is_done(dirs, r$shard)) {
        cat("unit ", r$job, ": not finished, nothing to upload\n", sep = "")
        next
      }
      prefix <- prefix_of(r)
      files <- utils::read.csv(shard_marker_paths(dirs, r$shard)$files, stringsAsFactors = FALSE)
      upload_fn <- pilot_make_upload_fn(script, repo, prefix, cfg$pilot_hf_nix, apply = !dry)
      list_fn <- function(path) hf_tree_listing(repo, path)
      out <- pilot_upload(dirs, r$shard, prefix, upload_fn, list_fn, tries = cfg$pilot_upload_tries, wait_s = cfg$pilot_upload_wait_s, apply = !dry,
                          readback_layer = sector_readback_layer(sector_load_expect(dirs, r$shard)$n_usable, files$layer))
      cat(sector_unit_line(r$job, c(out, list(layers = paste(files$layer, collapse = ",")))), "\n", sep = "")
      code <- if (out$upload_status %in% c("indeterminate")) 3L else if (out$upload_status %in% c("uploaded", "already_on_hub", "dry_run")) 0L else 1L
      worst <- if (worst == 1L || code == 1L) 1L else max(worst, code)
    }
    worst
  }, error = function(e) {
    cat("upload phase failed: ", safe(e), "\n", sep = "")
    1L
  })
  quit(save = "no", status = status)
}

# phase == "readback": no token; the hosted files are read anonymously
status <- tryCatch({
  worst <- 0L
  worse <- function(code) if (worst == 1L || code == 1L) 1L else max(worst, code)
  targets <- sector_read_targets(targets_file)
  for (i in seq_len(nrow(rows))) {
    r <- rows[i, , drop = FALSE]
    dirs <- sector_unit_dirs(cfg$data_dir, r$job)
    if (!shard_is_done(dirs, r$shard) || !file.exists(shard_marker_paths(dirs, r$shard)$uploaded)) {
      cat("unit ", r$job, ": not uploaded, nothing to read back\n", sep = "")
      next
    }
    base <- paste0("hf://datasets/", repo, "/", prefix_of(r))
    files <- utils::read.csv(shard_marker_paths(dirs, r$shard)$files, stringsAsFactors = FALSE)
    expect <- sector_load_expect(dirs, r$shard)
    layer <- sector_readback_layer(expect$n_usable, files$layer)
    out <- pilot_readback_phase(dirs, r$shard, readback_base = base, readback_layer = layer)
    cat(sector_unit_line(r$job, out), "\n", sep = "")
    worst <- worse(if (identical(out$readback_state, "PASS")) 0L else if (identical(out$readback_state, "INDETERMINATE")) 3L else 1L)
    picked <- sector_select_unit(targets, r$detector, CONFIG_CCD_FULL$shard_size, r$shard)
    lc_layer <- if (fill) "cadences" else layer
    light_base <- base
    if (fill) {
      src <- sector_fill_sources(utils::read.csv(file.path("plans", "sector_one_detector_jobs.csv"), stringsAsFactors = FALSE), jobs)
      src <- src[src$job == r$job, , drop = FALSE]
      light_base <- paste0("hf://datasets/", repo, "/", sector_stage_prefix(CONFIG_SECTOR$sector_prefix_root, cfg$sector, src$label), "/",
                           sprintf("cam%d-ccd%d", r$camera, r$ccd))
    }
    res <- sector_unit_results(picked$job$tic_ids, sector_hub_reader(base, r$shard, stage_cfg(cfg, CONFIG_STAGES_PILOT$source), light_base = light_base),
                               lc_layer, expect$n_usable, expect)
    if (!is.na(res$detail)) cat("results note: ", res$detail, "\n", sep = "")
    cat(sector_results_line(r$job, res), "\n", sep = "")
    worst <- worse(sector_exit_code(res$outcome))
  }
  worst
}, error = function(e) {
  cat("readback phase failed: ", safe(e), "\n", sep = "")
  1L
})
quit(save = "no", status = status)
