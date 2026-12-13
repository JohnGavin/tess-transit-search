# One job of plan 0032 step 2 (plans/0042-b110-step2-actions.md; .github/workflows/b110-step2.yml).
#   Rscript --vanilla scripts/b110_step2.R --phase=preflight
#   Rscript --vanilla scripts/b110_step2.R --phase=fetch|stats --shard=<k>
#   Rscript --vanilla scripts/b110_step2.R --phase=combine
# Exit codes: 0 done; 3 INDETERMINATE (a check failed, a stop rule fired or any error: no cutoff is made from it); 2 usage.
# Files go under CONFIG_B110_STEP2$b110_step2_dir. Nothing is committed, pushed or uploaded by this script.
suppressPackageStartupMessages({
  library(tibble)
  library(dplyr)
})
args <- commandArgs(trailingOnly = TRUE)
opt <- function(name) sub(paste0("^--", name, "="), "", grep(paste0("^--", name, "="), args, value = TRUE))
phase <- opt("phase")
shard <- suppressWarnings(as.integer(opt("shard")))
needs_shard <- identical(phase, "fetch") || identical(phase, "stats")
if (length(phase) != 1L || !phase %in% c("preflight", "fetch", "stats", "combine") ||
    (needs_shard && (length(shard) != 1L || is.na(shard)))) {
  message("usage: b110_step2.R --phase=preflight|fetch|stats|combine [--shard=<k>]")
  quit(status = 2L)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
setwd(dirname(dirname(normalizePath(this_file))))

status <- tryCatch({
  source("config.R")
  for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
  b110_step2_status({
    job <- CONFIG_B110_STEP2
    st <- function(s) stage_cfg(CONFIG, CONFIG_STAGES[[s]])
    cfgs <- list(cfg_b110 = st("b110"), cfg_fetch = st("fetch"), cfg_search = st("search"), cfg_calibrate = st("calibrate"),
                 cfg_confirm = st("confirm"), cfg_confirm_fresh = st("confirm_fresh"), cfg_signal_b = st("signal_b"))
    ex <- b110_exofop_read(rec_path(CONFIG$plans_dir, "exofop_rows"), cfgs$cfg_b110)
    claims <- read_control_claims(CONFIG$control_claims_file)$tic_id
    dir <- job$b110_step2_dir
    sub_dir <- function(x) {
      d <- file.path(dir, x)
      dir.create(d, recursive = TRUE, showWarnings = FALSE)
      d
    }
    list_path <- function() {
      url <- sprintf(cfgs$cfg_confirm_fresh$confirm_target_list_pattern, cfgs$cfg_b110$b110_sector)
      path <- file.path(dir, "list", basename(url))
      if (!file.exists(path)) cli::cli_abort(c("x" = "The preflight's target list is missing."))
      if (!identical(file_sha256(path), Sys.getenv("B110_LIST_SHA256"))) {
        cli::cli_abort(c("x" = "The target list is not the one the preflight checked."))
      }
      path
    }
    stars <- function() b110_step2_stars(list_path(), claims, ex, cfgs$cfg_b110, cfgs$cfg_confirm_fresh)
    # forked workers; a worker that dies leaves a value b110_step2_all() refuses
    pmap <- function(x, f) parallel::mclapply(x, f, mc.cores = job$b110_step2_workers)
    shard_file <- function(folder, stem) file.path(sub_dir(folder), sprintf("%s_%02d.rds", stem, shard))
    read_all <- function(folder, stem) {
      paths <- file.path(dir, folder, sprintf("%s_%02d.rds", stem, seq_len(job$b110_step2_shards)))
      if (!all(file.exists(paths))) {
        cli::cli_abort(c("x" = "{sum(!file.exists(paths))} shard file{?s} of {folder} are missing."))
      }
      bind_rows(lapply(paths, readRDS))
    }

    # the two phases that fetch check this runner's disk before they download anything
    if (phase %in% c("preflight", "fetch")) {
      free <- free_disk_bytes(".")
      need <- b110_step2_min_free_gib(job, cfgs$cfg_b110$b110_n, CONFIG$plans_dir)
      message(sprintf("free disk: %.1f GiB; needed: %.2f GiB", free / 1024^3, need))
    }

    if (phase == "preflight") {
      pre <- b110_step2_preflight(sub_dir("list"), claims, ex, cfgs, free_bytes = free, min_free_gib = need,
                                  plans_dir = CONFIG$plans_dir)
      message(sprintf("target list: %d stars, sha256 %s; sample %d", pre$n_list, pre$sha256, pre$n_sample))
      out <- Sys.getenv("GITHUB_OUTPUT")
      if (nzchar(out)) {
        cat(sprintf("shards=[%s]\n", paste(seq_len(job$b110_step2_shards), collapse = ",")),
            sprintf("list_sha256=%s\n", pre$sha256), file = out, sep = "", append = TRUE)
      }
    } else if (phase == "fetch") {
      b110_step2_disk(free, need)
      all_stars <- stars()
      mine <- b110_step2_slice(all_stars, shard, job$b110_step2_shards)
      items <- b110_step2_fetch(mine, nrow(all_stars), ex, claims, cfgs$cfg_fetch, cfgs, job$b110_step2_workers,
                                job$b110_step2_probe_n, map_fn = pmap)
      prep <- b110_step2_prep(items, cfgs)
      saveRDS(items, shard_file("items", "items"))
      saveRDS(prep, shard_file("prep", "prep"))
      message(sprintf("shard %d: %d stars, %d fetched, %d eligible", shard, nrow(prep), sum(prep$status == "ok"),
                      sum(prep$eligible)))
    } else if (phase == "stats") {
      prep <- b110_step2_complete(read_all("prep", "prep"), stars())
      draws <- b110_step2_draws(prep, cfgs)$draws
      stats <- b110_step2_stats(readRDS(shard_file("items", "items")), draws, ex, cfgs, map_fn = pmap)
      saveRDS(stats, shard_file("stats", "stats"))
      message(sprintf("shard %d: %d statistic rows", shard, nrow(stats)))
    } else {
      res <- b110_step2_combine(read_all("prep", "prep"), read_all("stats", "stats"), stars(), ex, cfgs)
      paths <- b110_step2_write(res, ex, cfgs$cfg_b110, job$b110_step2_owner_decision, sub_dir("evidence"))
      ov <- res$cutoffs[res$cutoffs$scope == CONFIRM_ALL, ]
      message(paste(sprintf("%s: verdict %s, cutoff z %s", ov$stratum, ov$verdict, ov$cutoff_z), collapse = "\n"))
      message(paste("wrote", paths, collapse = "\n"))
    }
  })
}, error = function(e) {
  message("INDETERMINATE: the job could not start: ", conditionMessage(e))
  3L
})
quit(status = status)
