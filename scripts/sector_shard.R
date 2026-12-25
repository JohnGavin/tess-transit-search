# One shard of the whole-sector run (plans/0049-sector-scale.md, GitHub #85), as one job of the workflow matrix. Job numbers are those
# of sector_job_list() (R/sector_jobs.R); the job names its detector and shard.
#   Rscript --vanilla scripts/sector_shard.R --job=<n> --phase=compute|upload|readback --label=<label> [--dry-run (upload only)]
# compute:  the guard, then the target list, the live detector check, fetch and reduce of the shard's stars, the shard's files and the
#           search of its usable stars (the functions of plans 0020 and 0021, unchanged, as in the pilot). No token. It prints the
#           PILOT_TIMING compute line and one SECTOR_REPORT line with the MAST failures by HTTP class.
# upload:   the guard, then one commit into the sector dataset and the Hub listing check. The only phase that gets HF_TOKEN.
# readback: the guard, then the read back of the hosted cadences file against the local one. Anonymous.
# Exit codes: 0 the phase finished and every check passed, 1 a check failed or the phase raised an error, 2 usage, 3 the guard refused
# or could not decide, or the token, the hf program or the Hub could not be used, or the shard has no usable star (INDETERMINATE).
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
valued <- c("job", "phase", "label")
bad <- args[!(args == "--dry-run" | vapply(args, function(a) any(startsWith(a, paste0("--", valued, "="))), logical(1)))]
cfg <- CONFIG_PILOT
job <- pilot_whole_number(flag("job"))
phase <- flag("phase")
label <- flag("label")
selection <- utils::read.csv(cfg$pilot_selection_csv)
jobs <- sector_job_list(selection, CONFIG_CCD_FULL$shard_size, CONFIG_SECTOR$sector_matrix_max_jobs, CONFIG_SECTOR$sector_stage_keys)
if (length(bad) > 0L || is.na(job) || job < 1L || job > nrow(jobs) || !phase %in% c("compute", "upload", "readback") ||
      (dry && phase != "upload") || !pilot_label_ok(label)) {
  message("usage: sector_shard.R --job=<n> --phase=compute|upload|readback --label=<label> [--dry-run (upload only)]")
  quit(save = "no", status = 2L)
}
row <- sector_job_row(jobs, job)

# the guard comes first: no request and no write before it passes
configs <- Filter(is.list, mget(grep("^CONFIG", ls(globalenv()), value = TRUE), envir = globalenv()))
guard <- sector_guard_check(CONFIG_SECTOR, cfg$sector, label, character(), configs, c("R", "scripts", "tests"), mode = "shard")
if (!identical(guard$state, "PASS")) {
  sector_guard_report(guard)
  quit(save = "no", status = 3L)
}
repo <- CONFIG_SECTOR$sector_hf_repo
prefix <- paste0(sector_stage_prefix(CONFIG_SECTOR$sector_prefix_root, cfg$sector, label), "/", sprintf("cam%d-ccd%d", row$camera, row$ccd))
dirs <- shard_dirs(cfg$data_dir)
shard <- row$shard

if (phase == "compute") {
  status <- tryCatch({
    t0 <- proc.time()[["elapsed"]]
    s_list <- stage_cfg(cfg, CONFIG_STAGES_PILOT$list_file)
    path <- download_target_list(s_list$target_list_url, s_list$data_dir)
    target_list <- read_target_list(path)
    s_ccd <- stage_cfg(cfg, CONFIG_STAGES_PILOT$ccd_sample)
    classes <- ccd_classify(read_ccd_training(s_ccd$ccd_training_file), target_list$ra, target_list$dec, k = s_ccd$ccd_k)
    detector <- sector_detector_check(ccd_choose(classes)$counts, selection, row$detector)
    picked <- pilot_select_job(target_list, classes, detector, CONFIG_CCD_FULL$shard_size, shard)
    setup_seconds <- proc.time()[["elapsed"]] - t0
    setup_rss_bytes <- pilot_peak_rss_bytes()
    cat("detector", detector$label, "shard", shard, "of", picked$n_shards, ":", length(picked$job$tic_ids), "stars\n")
    s_fetch <- stage_cfg(cfg, CONFIG_STAGES_PILOT$fetch)
    s_shard <- stage_cfg(cfg, CONFIG_STAGES_PILOT$shard)
    out <- pilot_compute(
      picked$job, function(tic) fetch_reduce_sector(tic, s_fetch$sector, s_fetch), picked$positions, dirs,
      row_group = s_shard$hf_row_group, star_columns = s_shard$hf_star_columns,
      cfg_search = stage_cfg(cfg, CONFIG_STAGES_PILOT$search), source_opts = stage_cfg(cfg, CONFIG_STAGES_PILOT$source),
      setup_seconds = setup_seconds, setup_rss_bytes = setup_rss_bytes
    )
    cat(pilot_json_line(out), "\n", sep = "")
    done <- shard_read_done(dirs, shard)
    k <- sector_http_classes(done$manifest)
    cat(sector_report_line(c(list(phase = "http", job = job), as.list(k))), "\n", sep = "")
    0L
  }, error = function(e) {
    cat("compute phase failed: ", ccd_search_safe_message(gsub("\n", " ", conditionMessage(e))), "\n", sep = "")
    1L
  })
  quit(save = "no", status = status)
}

if (phase == "upload") {
  status <- tryCatch({
    script <- file.path(root, "scripts", "upload_hf.sh")
    upload_fn <- pilot_make_upload_fn(script, repo, prefix, cfg$pilot_hf_nix, apply = !dry)
    list_fn <- function(path) hf_tree_listing(repo, path)
    out <- pilot_upload(dirs, shard, prefix, upload_fn, list_fn, tries = cfg$pilot_upload_tries,
                        wait_s = cfg$pilot_upload_wait_s, apply = !dry)
    cat(pilot_json_line(out), "\n", sep = "")
    if (out$upload_status %in% c("indeterminate", "no_usable_star")) {
      3L
    } else if (out$upload_status %in% c("uploaded", "already_on_hub", "dry_run")) {
      0L
    } else {
      1L
    }
  }, error = function(e) {
    cat("upload phase failed: ", ccd_search_safe_message(gsub("\n", " ", conditionMessage(e))), "\n", sep = "")
    1L
  })
  quit(save = "no", status = status)
}

# phase == "readback": no token; the hosted file is read anonymously
status <- tryCatch({
  out <- pilot_readback_phase(dirs, shard, readback_base = paste0("hf://datasets/", repo, "/", prefix))
  cat(pilot_json_line(out), "\n", sep = "")
  if (identical(out$readback_state, "PASS")) {
    0L
  } else if (identical(out$readback_state, "INDETERMINATE")) {
    3L
  } else {
    1L
  }
}, error = function(e) {
  cat("readback phase failed: ", ccd_search_safe_message(gsub("\n", " ", conditionMessage(e))), "\n", sep = "")
  1L
})
quit(save = "no", status = status)
