testthat::local_edition(3)

# plans/0042-b110-step2-actions.md: plan 0032 step 2 as a GitHub Actions job. Everything here is synthetic: no network, no
# Sector 110 file, no light curve of TIC 4206066 (the catalogue values of plans/exofop_rows.csv are read, as plan 0032 allows).

s2_stage <- function(s) stage_cfg(CONFIG, CONFIG_STAGES[[s]])
s2_cfgs <- function(n = 12L, ...) {
  b <- s2_stage("b110")
  b$b110_n <- n
  m <- list(...)
  b[names(m)] <- m
  list(cfg_b110 = b, cfg_fetch = s2_stage("fetch"), cfg_search = s2_stage("search"), cfg_calibrate = s2_stage("calibrate"),
       cfg_confirm = s2_stage("confirm"), cfg_confirm_fresh = s2_stage("confirm_fresh"), cfg_signal_b = s2_stage("signal_b"))
}
s2_ex <- function() b110_exofop_read(file.path(project_root, "plans", "exofop_rows.csv"), s2_stage("b110"))
s2_claims <- function() read_control_claims(file.path(project_root, CONFIG$control_claims_file))$tic_id
# A target list that holds TIC 4206066 and every claims-file star beside `n` invented stars.
s2_list <- function(dir, n = 20L) {
  ids <- unique(c(s2_ex()$tic_id, s2_claims(), 9e8 + seq_len(n)))
  path <- file.path(dir, "s0110.csv")
  writeLines(c("#TIC_ID,RA,DEC", sprintf("%.0f,1,2", ids)), path)
  path
}
# A stub of fetch_reduce_sector(): 27 days at 200 s of seeded noise. `log` collects the ids asked for.
s2_fetch <- function(log = new.env(), seconds = 1, fail = numeric()) {
  function(tic_id, sector, cfg, tmp_dir = tempdir()) {
    log$ids <- c(log$ids, tic_id)
    if (tic_id %in% fail) {
      return(list(manifest = manifest_row(tic_id, "download_failed", seconds = seconds, message = "stub"), cadences = NULL))
    }
    n <- 11000L
    time <- 4344.5 + (seq_len(n) - 1) * 200 / 86400
    flux <- withr::with_seed(tic_id %% 100000, 1 + stats::rnorm(n, 0, 1e-3))
    m <- manifest_row(tic_id, "ok", bytes = 1, seconds = seconds)
    m$tessmag <- 8 + (tic_id %% 7) / 2
    m$camera <- 1
    list(manifest = m, cadences = data.frame(tic_id = tic_id, time = time, flux = flux, flux_err = 1e-3))
  }
}
astropy_ok <- function() testthat::skip_if_not(reticulate::py_module_available("astropy"), "astropy is not available")
workflow_path <- function() file.path(project_root, ".github", "workflows", "b110-step2.yml")

test_that("the step-2 stars never include TIC 4206066 or a claims-file star, and a list that does is refused before any fetch", {
  dir <- withr::local_tempdir()
  cf <- s2_cfgs(n = 20L)
  stars <- b110_step2_stars(s2_list(dir), s2_claims(), s2_ex(), cf$cfg_b110, cf$cfg_confirm_fresh)
  expect_identical(nrow(stars), 20L)
  expect_false(any(c(4206066, s2_claims()) %in% stars$tic_id))
  log <- new.env()
  bad <- stars
  bad$tic_id[3] <- 4206066
  expect_error(b110_step2_fetch(bad, 20L, s2_ex(), s2_claims(), cf$cfg_fetch, cf, 1L, 5L, fetch_fn = s2_fetch(log)), "4206066")
  expect_null(log$ids)
})

test_that("the shards are a partition of the sample in its order", {
  stars <- tibble::tibble(sector = 110L, tic_id = as.numeric(1:8003))
  parts <- lapply(1:8, function(k) b110_step2_slice(stars, k, 8L))
  expect_identical(dplyr::bind_rows(parts), stars)
  expect_lte(diff(range(vapply(parts, nrow, integer(1)))), 1L)
  expect_error(b110_step2_slice(stars, 9L, 8L), "shard")
})

test_that("an unavailable target list is INDETERMINATE (exit 3) and nothing is fetched", {
  dir <- withr::local_tempdir()
  cf <- s2_cfgs()
  down <- function(url, dir) cli::cli_abort("Target list download failed with HTTP 404.")
  fetched <- FALSE
  st <- b110_step2_status({
    b110_step2_preflight(dir, s2_claims(), s2_ex(), cf, download_fn = down, free_bytes = 1e12, min_free_gib = 20,
                         plans_dir = dir)
    fetched <- TRUE
  })
  expect_identical(st, 3L)
  expect_false(fetched)
  expect_identical(b110_step2_status(1 + 1), 0L)
})

test_that("the preflight refuses a full disk, a switched-on step 3 and an existing pre-registration", {
  dir <- withr::local_tempdir()
  cf <- s2_cfgs()
  ok <- function(url, dir) s2_list(dir)
  go <- function(cfgs = cf, free = 1e12) {
    b110_step2_preflight(dir, s2_claims(), s2_ex(), cfgs, download_fn = ok, free_bytes = free, min_free_gib = 20, plans_dir = dir)
  }
  expect_identical(go()$n_sample, 12L)
  expect_error(go(free = 19 * 1024^3), "free")
  expect_error(go(free = NA_real_), "free")
  expect_error(go(s2_cfgs(b110_step3 = TRUE)), "b110_step3")
  writeLines("x", file.path(dir, "confirm_prereg_b_s110.csv"))
  expect_error(go(), "already")
})

test_that("the step-2 disk threshold is the footprint of one shard on a runner, not the laptop's 20 GB", {
  job <- CONFIG_B110_STEP2
  plans <- file.path(project_root, "plans")
  n <- s2_stage("b110")$b110_n
  rec <- utils::read.csv(file.path(plans, "ccd_slice_run.csv"))
  bytes <- rec$value[rec$quantity == "file_bytes_mean"]
  got <- b110_step2_min_free_gib(job, n, plans)
  expect_equal(got, ceiling(n / job$b110_step2_shards) * bytes * job$b110_step2_disk_copies / 1024^3)
  expect_lt(got, 14e9 / 1024^3) # the SSD GitHub documents for a standard hosted runner
  expect_null(job$b110_step2_min_free_gib) # derived, never typed
  job$b110_step2_size_quantity <- "no_such_quantity"
  expect_error(b110_step2_min_free_gib(job, n, plans), "no_such_quantity")
})

test_that("a fetch job checks free disk before anything else", {
  skip_on_os("windows")
  # a stand-in `df` sets the free space. No network: with enough space the job stops at the missing target list.
  run <- function(free_kib) {
    bin <- withr::local_tempdir()
    df <- file.path(bin, "df")
    writeLines(c("#!/bin/sh", "echo 'Filesystem 1024-blocks Used Available Capacity Mounted-on'",
                 sprintf("echo 'fake 99999999 1 %.0f 1%% /'", free_kib)), df)
    Sys.chmod(df, "755")
    res <- withr::with_envvar(
      c(PATH = paste(bin, Sys.getenv("PATH"), sep = .Platform$path.sep), B110_LIST_SHA256 = ""),
      processx::run(file.path(R.home("bin"), "Rscript"),
                    c("--vanilla", file.path(project_root, "scripts", "b110_step2.R"), "--phase=fetch", "--shard=1"),
                    error_on_status = FALSE, timeout = 300)
    )
    list(status = res$status, text = paste(res$stdout, res$stderr))
  }
  low <- run(1024) # 1 MiB
  expect_identical(low$status, 3L)
  expect_match(low$text, "Not enough free disk")
  enough <- run(50 * 1024^2) # 50 GiB
  expect_identical(enough$status, 3L)
  expect_match(enough$text, "target list")
  expect_no_match(enough$text, "Not enough free disk")
})

test_that("a slow or incomplete fetch stops the shard", {
  dir <- withr::local_tempdir()
  cf <- s2_cfgs(n = 8L)
  stars <- b110_step2_stars(s2_list(dir), s2_claims(), s2_ex(), cf$cfg_b110, cf$cfg_confirm_fresh)
  log <- new.env()
  slow <- s2_fetch(log, seconds = 3600)
  expect_error(b110_step2_fetch(stars, 8000L, s2_ex(), s2_claims(), cf$cfg_fetch, cf, 4L, 3L, fetch_fn = slow), "hours")
  expect_length(log$ids, 3L) # the probe only
  lost <- function(x, f, ...) lapply(x, function(i) if (i == 2L) NULL else f(i))
  expect_error(b110_step2_fetch(stars, 8L, s2_ex(), s2_claims(), cf$cfg_fetch, cf, 1L, 3L, fetch_fn = s2_fetch(), map_fn = lost),
               "no result")
})

test_that("a missing shard or star, or too many failed fetches, gives no cutoff and no pre-registration", {
  dir <- withr::local_tempdir()
  cf <- s2_cfgs(n = 8L)
  stars <- b110_step2_stars(s2_list(dir), s2_claims(), s2_ex(), cf$cfg_b110, cf$cfg_confirm_fresh)
  get <- function(s, fail = numeric()) {
    b110_step2_fetch(s, 8L, s2_ex(), s2_claims(), cf$cfg_fetch, cf, 1L, 3L, fetch_fn = s2_fetch(fail = fail))
  }
  prep <- b110_step2_prep(get(stars), cf)
  expect_error(b110_step2_complete(prep[-1L, ], stars), "missing")
  expect_error(b110_step2_complete(dplyr::bind_rows(prep, prep[1L, ]), stars), "repeated")
  expect_identical(b110_step2_complete(prep[8:1, ], stars)$tic_id, stars$tic_id)
  bad <- b110_step2_prep(get(stars, fail = stars$tic_id[1:4]), cf)
  expect_error(b110_step2_draws(bad, cf), "fetch failures")
  expect_error(b110_step2_combine(prep[1:4, ], tibble::tibble(), stars, s2_ex(), cf), "missing")
  draws <- b110_step2_draws(prep, cf)
  expect_error(b110_step2_combine(prep, tibble::tibble(tic_id = draws$draws$tic_id[-1L], kind = "real"), stars, s2_ex(), cf),
               "statistic")
})

test_that("the sharded phases write the tables of the step-2 targets, and step 3 accepts the pre-registration", {
  astropy_ok()
  skip_if_not(nzchar(Sys.which("shasum")) || nzchar(Sys.which("sha256sum")), "no sha256 tool")
  dir <- withr::local_tempdir()
  cf <- s2_cfgs(n = 12L)
  ex <- s2_ex()
  log <- new.env()
  list_path <- s2_list(dir)
  stars <- b110_step2_stars(list_path, s2_claims(), ex, cf$cfg_b110, cf$cfg_confirm_fresh)

  # the sharded phases, two shards
  items <- lapply(1:2, function(k) {
    b110_step2_fetch(b110_step2_slice(stars, k, 2L), nrow(stars), ex, s2_claims(), cf$cfg_fetch, cf, 1L, 3L,
                     fetch_fn = s2_fetch(log))
  })
  prep <- dplyr::bind_rows(lapply(items, b110_step2_prep, cfgs = cf))
  draws <- b110_step2_draws(b110_step2_complete(prep, stars), cf)$draws
  stats <- dplyr::bind_rows(lapply(items[2:1], b110_step2_stats, draws = draws, ex = ex, cfgs = cf))
  res <- b110_step2_combine(prep, stats, stars, ex, cf)
  expect_false(4206066 %in% log$ids)
  expect_identical(sort(log$ids), sort(stars$tic_id))

  # the commands of the _targets.R step-2 targets on the same stars
  man <- withr::with_dir(project_root, targets::tar_manifest(fields = c("name", "command", "pattern")))
  cmd <- function(name) str2lang(paste(man$command[man$name == name], collapse = "\n"))
  e <- list2env(c(cf, list(b110_ex = ex, b110_star_table = stars)), parent = globalenv())
  one <- s2_fetch()
  assign("confirm_fresh_fetch_one", function(row, cfg_fetch) {
    base::get("confirm_fresh_fetch_one", envir = globalenv())(row, cfg_fetch, fetch_fn = one)
  }, envir = e)
  run <- function(name, over = NULL, n = 0L) {
    if (is.null(over)) {
      return(eval(cmd(name), e))
    }
    lapply(seq_len(n), function(i) {
      b <- lapply(over, function(o) {
        v <- base::get(o, envir = e)
        if (is.data.frame(v)) v[i, ] else v[[i]]
      })
      eval(cmd(name), list2env(stats::setNames(b, over), parent = e))
    })
  }
  e$b110_fetched <- run("b110_fetched", "b110_star_table", nrow(stars))
  e$b110_prep <- dplyr::bind_rows(run("b110_prep", "b110_fetched", nrow(stars)))
  e$b110_status <- run("b110_status")
  e$b110_cand <- run("b110_cand")
  e$b110_draws <- run("b110_draws")
  e$b110_lcs <- run("b110_lcs")
  e$b110_stats <- dplyr::bind_rows(run("b110_stats", c("b110_draws", "b110_lcs"), nrow(e$b110_draws)))
  e$b110_cutres <- run("b110_cutres")
  want <- run("b110_tables")

  out <- file.path(dir, "evidence")
  files <- b110_step2_write(res, ex, cf$cfg_b110, "a test decision", out)
  expect_setequal(basename(files), c(paste0("b110_", c("stats", "cutoffs", "by_camera", "power", "report", "fetch"), ".csv"),
                                     "b110_cutoffs.sha256", "confirm_prereg_b_s110.csv", "confirm_prereg_b_s110.sha256"))
  # everything but the statistic's own run time (`seconds` of the stats table) is equal, byte for byte as read back
  read <- function(path) {
    x <- utils::read.csv(path, na.strings = "NA")
    if ("z" %in% names(x)) x$seconds <- NULL
    x
  }
  for (part in names(want)) {
    ref <- ev_csv(want[[part]], file.path(dir, paste0("ref_", part, ".csv")), na = "NA")
    expect_identical(read(file.path(out, paste0("b110_", part, ".csv"))), read(ref), label = part)
  }

  pre <- confirm_prereg_read(file.path(out, "confirm_prereg_b_s110.csv"), file.path(out, "confirm_prereg_b_s110.sha256"),
                             file.path(out, "b110_result.csv"))
  expect_identical(pre$cutoff_sha256, attr(confirm_cutoffs_read(file.path(out, "b110_cutoffs.csv")), "sha256"))
  expect_identical(forecast_read_hash(file.path(out, "b110_cutoffs.sha256")), pre$cutoff_sha256)
  # the record is one step 3 would accept (a stub stands in for the fetch: nothing is requested)
  expect_identical(b110_b_fetch(pre, ex, cf$cfg_fetch, cf$cfg_b110, fetch_fn = function(...) "stub"), "stub")
  expect_error(b110_step2_write(res, ex, cf$cfg_b110, "a test decision", out), "already")
})

test_that("the step-2 code calls nothing of step 3", {
  files <- file.path(project_root, c("R/b110_step2.R", "scripts/b110_step2.R"))
  calls <- unlist(lapply(files, function(f) {
    d <- utils::getParseData(parse(f, keep.source = TRUE))
    d$text[d$token %in% c("SYMBOL_FUNCTION_CALL", "SYMBOL")]
  }))
  expect_identical(intersect(calls, c("b110_b_fetch", "b110_b_prepare", "b110_b_stat", "b110_b_observe", "b110_mask_a",
                                      "b110_outcome", "b110_decide", "b110_step3_path", "b110_prereg_read", "confirm_gate")),
                   character())
  expect_false(CONFIG$b110_step3)
})

test_that("the workflow is started by hand only, can write nothing and fetches only after the preflight", {
  wf <- yaml::read_yaml(workflow_path())
  text <- paste(readLines(workflow_path()), collapse = "\n")
  code <- paste(grep("^\\s*#", readLines(workflow_path()), value = TRUE, invert = TRUE), collapse = "\n")
  expect_identical(ci_budget_trigger_block(wf)$names, "workflow_dispatch")
  expect_identical(wf$permissions, list(contents = "read"))
  # a second dispatch waits; it must not cancel a run hours into its shards
  expect_identical(wf$concurrency, list(group = "b110-step2", "cancel-in-progress" = FALSE))
  expect_false(any(vapply(wf$jobs, function(j) !is.null(j$permissions), logical(1))))
  expect_false(grepl("secrets\\.|GH_TOKEN|github\\.token|git (commit|push)|HF_TOKEN", code))
  expect_identical(names(wf$jobs), c("preflight", "fetch", "stats", "combine"))
  expect_identical(wf$jobs$fetch$needs, "preflight")
  expect_setequal(unlist(wf$jobs$stats$needs), c("preflight", "fetch"))
  expect_setequal(unlist(wf$jobs$combine$needs), c("preflight", "stats"))
  for (j in wf$jobs) {
    expect_identical(j[["timeout-minutes"]], CONFIG_B110_STEP2$b110_step2_job_timeout_minutes)
    expect_null(j[["if"]])
  }
  uses <- unlist(lapply(wf$jobs, function(j) lapply(j$steps, `[[`, "uses")))
  expect_true(all(grepl("@[0-9a-f]{40}$", uses)))
  expect_lt(CONFIG_B110_STEP2$b110_step2_job_timeout_minutes, 360L)
})
