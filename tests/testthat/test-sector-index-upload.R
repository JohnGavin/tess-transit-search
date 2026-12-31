# Plan 0054 (GitHub #85), part A: the three phases of the star index upload (build, upload, read back) that the `star_index` choice of the sector
# workflow runs. The logic is in R/sector_index_upload.R with the Hub read, the Hub listing guard and the upload injected, so every test here is
# offline: no network, no token, no child process, no sleep. A fake Hub serves made-up status files and the staged index; a recorder counts the
# upload calls. The script's own usage tests are in test-sector-workflow.R.
testthat::local_edition(3)

up_repo <- "someone/new-sector-dataset"
up_jobs <- function() sector_job_list(si_selection(), 4, 100, si_stages())

up_bytes <- function(df) {
  p <- withr::local_tempfile(fileext = ".parquet")
  nanoparquet::write_parquet(df, p)
  readBin(p, "raw", file.size(p))
}
up_status_url <- function(job, label, jobs = up_jobs()) {
  r <- jobs[jobs$job == job, ]
  sector_hub_url(up_repo, unname(sector_shard_paths(CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, label, r$camera, r$ccd, r$shard, layers = "status")))
}
# the hosted status files of stage 1 under the fill's label (the light-curve copy has the other label)
up_hosted <- function(jobs = up_jobs()) {
  s <- si_world_status()
  files <- list()
  for (j in 1:2) files[[up_status_url(j, "one-detector-fill-1", jobs)]] <- up_bytes(s[[as.character(j)]])
  files
}
up_tables <- function() list(lc = list(si_stage1()), fill = list(si_fill()))

# a recorder of everything the phases do to the outside: the URLs read, the sleeps, the uploads
up_fakes <- function(hosted = up_hosted(), upload_status = 0L, hub_prefix = 404L, hub_repo = 200L, tables = up_tables(), get_override = NULL) {
  rec <- new.env()
  rec$urls <- character()
  rec$sleeps <- numeric()
  rec$uploads <- list()
  rec$hub <- character()
  list(rec = rec,
       tables = function() tables,
       get_fn = function(url) {
         rec$urls <- c(rec$urls, url)
         if (!is.null(get_override)) return(get_override(url, hosted))
         hit <- hosted[[url]]
         if (is.null(hit)) list(status = 404L, content = raw()) else list(status = 200L, content = hit)
       },
       hub_fn = function(path) {
         rec$hub <- c(rec$hub, path)
         if (grepl("/tree/main/", path, fixed = TRUE)) (if (is.function(hub_prefix)) hub_prefix(path) else hub_prefix) else hub_repo
       },
       upload_fn_of = function(prefix) {
         function(dir, message, append) {
           rec$uploads[[length(rec$uploads) + 1L]] <- list(prefix = prefix, dir = dir, message = message, append = append,
                                                          files = sort(list.files(dir, recursive = TRUE)))
           list(status = upload_status, stdout = "", stderr = "")
         }
       },
       sleep_fn = function(s) rec$sleeps <- c(rec$sleeps, s))
}
# the staging folder lives until the test file ends, so a test can look at it after the phase has returned
up_dir <- function() {
  d <- tempfile("star-index-")
  dir.create(d)
  withr::defer(unlink(d, recursive = TRUE), envir = testthat::teardown_env())
  d
}
# the made-up per-star files of the small test are cut small here (two files of 4 stars, 5,000 bytes a star), so a build takes a moment
up_ctx <- function(dir = up_dir(), label = "index-a", size_label = "", scope = "one_detector", repo = up_repo, per_star_label = "", per_star_files = 2L) {
  list(cfg = utils::modifyList(CONFIG_SECTOR, list(sector_hf_repo = repo, sector_perstar_unit_bytes = 20000, sector_perstar_files = per_star_files)),
       sector = CONFIG_PILOT$sector, label = label, size_label = size_label, per_star_label = per_star_label,
       scope = scope, stages = si_stages(), job_list = up_jobs(), selection = si_selection(), shard_size = 4, configs = s1_all_configs(),
       code_paths = character(), dir = dir, tries = 3L, wait_s = 7, seed = 7L, rounds = 5L)
}
up_run <- function(phase, ctx = up_ctx(), fk = up_fakes()) {
  out <- utils::capture.output(res <- sector_index_run(phase, ctx, fk))
  list(exit = res$exit, out = paste(out, collapse = "\n"), lines = out, rec = fk$rec, ctx = ctx)
}
up_sha <- function(p) digest::digest(readBin(p, "raw", n = file.size(p)), algo = "sha256", serialize = FALSE)

# ---- the Hub read with retries ------------------------------------------------------------------------------------------------------------------
test_that("a read is tried again after an error, HTTP 429 or a 5xx, waiting between the tries, and not after a 404; the last answer is the result", {
  sleeps <- numeric()
  sleep <- function(s) sleeps <<- c(sleeps, s)
  seq_get <- function(answers) {
    i <- 0L
    function(url) {
      i <<- i + 1L
      a <- answers[[min(i, length(answers))]]
      if (inherits(a, "error")) stop(a)
      a
    }
  }
  a <- sector_index_get_retry(seq_get(list(simpleError("reset"), list(status = 503L, content = raw()), list(status = 200L, content = as.raw(1)))), "u", 5L, 4, sleep)
  expect_identical(a$status, 200L)
  expect_equal(sleeps, c(4, 4))
  sleeps <- numeric()
  b <- sector_index_get_retry(seq_get(list(list(status = 429L, content = raw()))), "u", 3L, 4, sleep)
  expect_identical(b$status, 429L) # every try failed: the last answer
  expect_equal(sleeps, c(4, 4)) # no wait after the last try
  sleeps <- numeric()
  d <- sector_index_get_retry(seq_get(list(list(status = 404L, content = raw()))), "u", 3L, 4, sleep)
  expect_identical(d$status, 404L)
  expect_length(sleeps, 0L)
  e <- sector_index_get_retry(seq_get(list(simpleError("reset"))), "u", 2L, 4, sleep)
  expect_true(is.na(e$status))
  expect_match(e$detail, "reset")
})

test_that("the status reader of a unit reads the hosted status file of the unit's status label and stops on a file it cannot read", {
  fk <- up_fakes()
  rd <- sector_index_status_reader(up_repo, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, fk$get_fn, 3L, 7, fk$sleep_fn)
  units <- si_accept()$units
  st <- rd(units[1L, ])
  expect_equal(nrow(st), 4L)
  expect_true(all(c("tic_id", "shard", "status", "rows_kept", "camera", "ccd") %in% names(st)))
  expect_identical(fk$rec$urls, up_status_url(1L, "one-detector-fill-1"))
  gone <- up_fakes(hosted = list())
  rd2 <- sector_index_status_reader(up_repo, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, gone$get_fn, 3L, 7, gone$sleep_fn)
  expect_error(rd2(units[1L, ]), "HTTP 404")
  junk <- up_fakes(hosted = stats::setNames(list(as.raw(1:9)), up_status_url(1L, "one-detector-fill-1")))
  rd3 <- sector_index_status_reader(up_repo, CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector, junk$get_fn, 3L, 7, junk$sleep_fn)
  expect_error(rd3(units[1L, ]), "status file")
})

# ---- build --------------------------------------------------------------------------------------------------------------------------------------
test_that("build: reads each unit's status file once, writes the index, per-detector files and a manifest into the staging folder, and no token is involved", {
  r <- up_run("build")
  expect_identical(r$exit, 0L, info = r$out)
  expect_identical(r$rec$urls, c(up_status_url(1L, "one-detector-fill-1"), up_status_url(2L, "one-detector-fill-1")))
  d <- file.path(r$ctx$dir, "index")
  man <- utils::read.csv(file.path(d, "MANIFEST.csv"), stringsAsFactors = FALSE)
  expect_true(all(c("file", "sha256") %in% names(man))) # the columns scripts/upload_hf.sh checks
  expect_setequal(man$file, c("star_index.parquet", "cam1-ccd1/star_index.parquet"))
  expect_equal(unname(vapply(file.path(d, man$file), up_sha, character(1))), man$sha256)
  idx <- as.data.frame(nanoparquet::read_parquet(file.path(d, "star_index.parquet")))
  expect_equal(nrow(idx), 5L)
  expect_true(all(idx$label == "one-detector-1")) # the light-curve label, not the fill's
  expect_false(dir.exists(file.path(r$ctx$dir, "size_test"))) # no size-test label: the made-up index is not built
  expect_match(r$out, "INDEX BUILT", fixed = TRUE)
  expect_match(r$out, "5 stars", fixed = TRUE)
  expect_false(grepl("token", r$out, ignore.case = TRUE))
  expect_length(r$rec$uploads, 0L) # build uploads nothing
  expect_identical(r$rec$hub[grepl("/tree/main/", r$rec$hub, fixed = TRUE)], paste0(up_repo, "/tree/main/sector/s0098/index-a")) # the new folder was asked for
})

test_that("build with a size-test label also stages the made-up index, in a folder of its own, with its own manifest", {
  r <- up_run("build", up_ctx(size_label = "size-test-a"))
  expect_identical(r$exit, 0L, info = r$out)
  d <- file.path(r$ctx$dir, "size_test")
  man <- utils::read.csv(file.path(d, "MANIFEST.csv"), stringsAsFactors = FALSE)
  expect_identical(man$file, SECTOR_INDEX_SYNTHETIC_FILE)
  syn <- as.data.frame(nanoparquet::read_parquet(file.path(d, SECTOR_INDEX_SYNTHETIC_FILE)))
  expect_equal(nrow(syn), sum(si_selection()$n_stars))
  expect_true(all(syn$tic_id < 0L))
  expect_true(all(syn$label == "size-test-a"))
  expect_match(r$out, "SIZE TEST BUILT", fixed = TRUE)
  expect_true(all(syn$n_rows %in% c(101, 102, 103, 104, 201))) # the made-up row counts are drawn from the real index
})

test_that("build refuses (exit 3, before any read) a used label, a label equal to the size-test label, a dataset that is not set, and a folder already on the Hub", {
  # a label a stage already used
  r <- up_run("build", up_ctx(label = "one-detector-1"))
  expect_identical(r$exit, 3L)
  expect_match(r$out, "used already", fixed = TRUE)
  expect_length(r$rec$urls, 0L)
  r2 <- up_run("build", up_ctx(label = "one-detector-fill-1"))
  expect_identical(r2$exit, 3L)
  expect_match(r2$out, "used already", fixed = TRUE)
  r3 <- up_run("build", up_ctx(size_label = "one-detector-1"))
  expect_identical(r3$exit, 3L)
  expect_match(r3$out, "used already", fixed = TRUE)
  r4 <- up_run("build", up_ctx(size_label = "index-a"))
  expect_identical(r4$exit, 3L)
  expect_match(r4$out, "must differ", fixed = TRUE)
  # the dataset name is empty
  r5 <- up_run("build", up_ctx(repo = ""))
  expect_identical(r5$exit, 3L)
  expect_match(r5$out, "the sector dataset is not set", fixed = TRUE)
  expect_length(r5$rec$urls, 0L)
  # the folder of the label is already on the Hub, or the Hub cannot say
  r6 <- up_run("build", fk = up_fakes(hub_prefix = 200L))
  expect_identical(r6$exit, 3L)
  expect_match(r6$out, "already exists on the Hub", fixed = TRUE)
  expect_length(r6$rec$urls, 0L)
  r7 <- up_run("build", fk = up_fakes(hub_prefix = 503L))
  expect_identical(r7$exit, 3L)
  expect_match(r7$out, "INDETERMINATE", fixed = TRUE)
  r8 <- up_run("build", up_ctx(size_label = "size-test-a"), up_fakes(hub_prefix = function(path) if (grepl("size-test-a", path, fixed = TRUE)) 200L else 404L))
  expect_identical(r8$exit, 3L)
  # a label the run-label rule does not allow
  expect_identical(up_run("build", up_ctx(label = "Bad_Label"))$exit, 3L)
})

test_that("build stops (exit 3, nothing staged) when the index cannot be built: a status file missing, a star count that differs, a unit with no accepted copy", {
  gone <- up_run("build", fk = up_fakes(hosted = up_hosted()[1L]))
  expect_identical(gone$exit, 3L)
  expect_match(gone$out, "INDETERMINATE", fixed = TRUE)
  expect_match(gone$out, "not built", fixed = TRUE)
  expect_false(dir.exists(file.path(gone$ctx$dir, "index")))
  hosted <- up_hosted()
  s <- si_world_status()
  s[["1"]] <- s[["1"]][-1L, ]
  hosted[[up_status_url(1L, "one-detector-fill-1")]] <- up_bytes(s[["1"]])
  few <- up_run("build", fk = up_fakes(hosted = hosted))
  expect_identical(few$exit, 3L)
  expect_match(few$out, "3 stars", fixed = TRUE)
  expect_false(dir.exists(file.path(few$ctx$dir, "index")))
  none <- up_run("build", fk = up_fakes(tables = list(lc = list(si_stage1()[1L, ]), fill = list(si_fill()))))
  expect_identical(none$exit, 3L)
  expect_match(none$out, "no accepted copy", fixed = TRUE)
  # a scope whose later stage was never recorded
  later <- up_run("build", up_ctx(scope = "one_camera"))
  expect_identical(later$exit, 3L)
  expect_match(later$out, "no accepted copy", fixed = TRUE)
})

test_that("build waits out a Hub that is busy (429 or 5xx) with the settings' tries and wait, and stops with exit 3 when every try fails", {
  hosted <- up_hosted()
  calls <- new.env()
  calls$n <- 0L
  busy <- function(url, hosted) {
    calls$n <- calls$n + 1L
    if (calls$n <= 2L) list(status = c(429L, 503L)[calls$n], content = raw()) else list(status = 200L, content = hosted[[url]])
  }
  fk <- up_fakes(hosted = hosted, get_override = busy)
  r <- up_run("build", fk = fk)
  expect_identical(r$exit, 0L, info = r$out)
  expect_equal(fk$rec$sleeps, c(7, 7))
  always <- up_fakes(hosted = hosted, get_override = function(url, hosted) list(status = 429L, content = raw()))
  r2 <- up_run("build", fk = always)
  expect_identical(r2$exit, 3L)
  expect_equal(always$rec$sleeps, c(7, 7)) # three tries, two waits, then it stops on the first unit
  expect_match(r2$out, "429", fixed = TRUE)
})

test_that("build does not write into a staging folder that already holds an index", {
  ctx <- up_ctx()
  expect_identical(up_run("build", ctx)$exit, 0L)
  again <- up_run("build", ctx)
  expect_identical(again$exit, 3L)
  expect_match(again$out, "staging", fixed = TRUE)
})

# ---- upload -------------------------------------------------------------------------------------------------------------------------------------
test_that("upload: sends the staged folder of the index to the new folder of its label, only once the manifest still matches the files, and never with append", {
  ctx <- up_ctx(size_label = "size-test-a")
  expect_identical(up_run("build", ctx)$exit, 0L)
  fk <- up_fakes()
  r <- up_run("upload", ctx, fk)
  expect_identical(r$exit, 0L, info = r$out)
  expect_length(fk$rec$uploads, 2L)
  u1 <- fk$rec$uploads[[1L]]
  expect_identical(u1$prefix, "sector/s0098/index-a")
  expect_identical(u1$dir, file.path(ctx$dir, "index"))
  expect_identical(u1$append, FALSE)
  expect_setequal(u1$files, c("MANIFEST.csv", "cam1-ccd1/star_index.parquet", "star_index.parquet"))
  u2 <- fk$rec$uploads[[2L]]
  expect_identical(u2$prefix, "sector/s0098/size-test-a")
  expect_identical(u2$dir, file.path(ctx$dir, "size_test"))
  expect_setequal(u2$files, c("MANIFEST.csv", SECTOR_INDEX_SYNTHETIC_FILE))
  expect_match(r$out, "UPLOADED", fixed = TRUE)
  expect_length(fk$rec$urls, 0L) # the upload phase reads nothing from the Hub itself: the upload program checks the folder
  # without a size-test label only the index goes
  ctx2 <- up_ctx()
  up_run("build", ctx2)
  fk2 <- up_fakes()
  expect_identical(up_run("upload", ctx2, fk2)$exit, 0L)
  expect_length(fk2$rec$uploads, 1L)
})

test_that("upload refuses a used label, an empty dataset name, nothing staged, and a staged file that changed after the build", {
  ctx <- up_ctx()
  # nothing staged: the build was not run
  none <- up_run("upload", ctx, up_fakes())
  expect_identical(none$exit, 3L)
  expect_match(none$out, "nothing is staged", fixed = TRUE)
  expect_length(none$rec$uploads, 0L)
  up_run("build", ctx)
  used <- up_ctx(dir = ctx$dir, label = "one-detector-1")
  r <- up_run("upload", used, up_fakes())
  expect_identical(r$exit, 3L)
  expect_match(r$out, "used already", fixed = TRUE)
  expect_length(r$rec$uploads, 0L)
  empty <- up_ctx(dir = ctx$dir, repo = "")
  r2 <- up_run("upload", empty, up_fakes())
  expect_identical(r2$exit, 3L)
  expect_length(r2$rec$uploads, 0L)
  # a file of the staged folder is changed after the build: its SHA-256 is no longer the manifest's
  p <- file.path(ctx$dir, "index", "star_index.parquet")
  writeBin(c(readBin(p, "raw", file.size(p)), as.raw(0)), p)
  tam <- up_run("upload", ctx, up_fakes())
  expect_identical(tam$exit, 1L)
  expect_match(tam$out, "changed after the build", fixed = TRUE)
  expect_length(tam$rec$uploads, 0L)
  # a file in the staged folder that the manifest does not list
  ctx3 <- up_ctx()
  up_run("build", ctx3)
  writeLines("x", file.path(ctx3$dir, "index", "extra.txt"))
  extra <- up_run("upload", ctx3, up_fakes())
  expect_identical(extra$exit, 1L)
  expect_length(extra$rec$uploads, 0L)
})

test_that("upload: a failed upload is exit 1, an upload that could not be tried (no token, no program, the Hub unreadable) is exit 3, and the second upload is not tried after a failure", {
  ctx <- up_ctx(size_label = "size-test-a")
  up_run("build", ctx)
  fk <- up_fakes(upload_status = 1L)
  r <- up_run("upload", ctx, fk)
  expect_identical(r$exit, 1L)
  expect_match(r$out, "FAIL", fixed = TRUE)
  expect_length(fk$rec$uploads, 1L) # the made-up index is not sent after the real one failed
  fk3 <- up_fakes(upload_status = 3L)
  r3 <- up_run("upload", ctx, fk3)
  expect_identical(r3$exit, 3L)
  expect_match(r3$out, "INDETERMINATE", fixed = TRUE)
  expect_length(fk3$rec$uploads, 1L)
  boom <- up_fakes()
  boom$upload_fn_of <- function(prefix) function(dir, message, append) stop("hf not found")
  rb <- up_run("upload", ctx, boom)
  expect_identical(rb$exit, 1L)
})

# ---- read back ----------------------------------------------------------------------------------------------------------------------------------
# the hosted copy of a staged folder: the URL of each file under its prefix, with the staged bytes
up_hosted_copy <- function(ctx, size = FALSE, per_star = FALSE) {
  out <- list()
  for (kind in c("index", if (size) "size_test", if (per_star) "per_star_test")) {
    prefix <- sector_stage_prefix(ctx$cfg$sector_prefix_root, ctx$sector, switch(kind, index = ctx$label, size_test = ctx$size_label, per_star_test = ctx$per_star_label))
    man <- utils::read.csv(file.path(ctx$dir, kind, "MANIFEST.csv"), stringsAsFactors = FALSE)
    for (f in man$file) out[[sector_hub_url(up_repo, paste0(prefix, "/", f))]] <- readBin(file.path(ctx$dir, kind, f), "raw", file.size(file.path(ctx$dir, kind, f)))
  }
  out
}

test_that("read back: every staged file read anonymously from its hosted address, size and SHA-256 equal to the manifest: exit 0", {
  ctx <- up_ctx(size_label = "size-test-a")
  up_run("build", ctx)
  fk <- up_fakes(hosted = up_hosted_copy(ctx, TRUE))
  r <- up_run("readback", ctx, fk)
  expect_identical(r$exit, 0L, info = r$out)
  expect_length(fk$rec$urls, 3L)
  expect_true(all(startsWith(fk$rec$urls, "https://huggingface.co/datasets/someone/new-sector-dataset/resolve/main/sector/s0098/")))
  expect_match(r$out, "READBACK", fixed = TRUE)
  expect_length(fk$rec$uploads, 0L)
})

test_that("an upload with no accepted read back ends non-zero: a hosted file that differs, is absent, is the old copy, or cannot be read", {
  ctx <- up_ctx()
  up_run("build", ctx)
  good <- up_hosted_copy(ctx)
  url <- names(good)[1L]
  # a different file of another size
  bad <- good
  bad[[url]] <- c(good[[url]], as.raw(0))
  r <- up_run("readback", ctx, up_fakes(hosted = bad))
  expect_identical(r$exit, 1L)
  expect_match(r$out, "FAIL", fixed = TRUE)
  expect_match(r$out, "differs", fixed = TRUE)
  # the same size, other bytes
  same <- good
  b <- good[[url]]
  b[length(b)] <- as.raw((as.integer(b[length(b)]) + 1L) %% 256L)
  same[[url]] <- b
  expect_identical(up_run("readback", ctx, up_fakes(hosted = same))$exit, 1L)
  # absent: the Hub answers 404 for a file that was uploaded
  r2 <- up_run("readback", ctx, up_fakes(hosted = good[-1L]))
  expect_identical(r2$exit, 1L)
  expect_match(r2$out, "absent", fixed = TRUE)
  # the Hub cannot be read after every try: not decided, still non-zero
  fk <- up_fakes(hosted = good, get_override = function(url, hosted) list(status = 503L, content = raw()))
  r3 <- up_run("readback", ctx, fk)
  expect_identical(r3$exit, 3L)
  expect_match(r3$out, "INDETERMINATE", fixed = TRUE)
  expect_equal(fk$rec$sleeps, rep(7, 2L * 2L)) # two files, three tries each, two waits between the tries
  # the old copy is served first and the new one on the next try: accepted after one wait
  n <- new.env()
  n$k <- 0L
  late <- function(u, hosted) {
    if (identical(u, url)) {
      n$k <- n$k + 1L
      if (n$k == 1L) return(list(status = 200L, content = bad[[url]]))
    }
    list(status = 200L, content = hosted[[u]])
  }
  fk4 <- up_fakes(hosted = good, get_override = late)
  expect_identical(up_run("readback", ctx, fk4)$exit, 0L)
  expect_equal(fk4$rec$sleeps, 7)
  # nothing staged: no manifest to compare with
  none <- up_run("readback", up_ctx(), up_fakes())
  expect_identical(none$exit, 3L)
  expect_match(none$out, "nothing is staged", fixed = TRUE)
  # a dataset name that is empty
  expect_identical(up_run("readback", up_ctx(dir = ctx$dir, repo = ""), up_fakes(hosted = good))$exit, 3L)
})

test_that("read back needs both staged folders when a size-test label is given, and the size-test file is compared too", {
  ctx <- up_ctx(size_label = "size-test-a")
  up_run("build", ctx)
  good <- up_hosted_copy(ctx, TRUE)
  url <- grep("synthetic", names(good), value = TRUE)
  expect_length(url, 1L)
  bad <- good
  bad[[url]] <- as.raw(1:5)
  expect_identical(up_run("readback", ctx, up_fakes(hosted = bad))$exit, 1L)
  unlink(file.path(ctx$dir, "size_test"), recursive = TRUE)
  expect_identical(up_run("readback", ctx, up_fakes(hosted = good))$exit, 3L)
})

test_that("an unknown phase is a usage error (exit 2) and touches nothing", {
  fk <- up_fakes()
  r <- up_run("other", up_ctx(), fk)
  expect_identical(r$exit, 2L)
  expect_length(fk$rec$urls, 0L)
  expect_identical(up_run(c("build", "upload"), up_ctx(), up_fakes())$exit, 2L)
  expect_identical(SECTOR_INDEX_PHASES, c("build", "upload", "readback"))
})

# ---- the small test of a per-star file (plans/0054, last fold): a third optional folder ------------------------------------------------------------
test_that("build with a per-star test label also stages the made-up index with its two columns and the made-up per-star files, in a folder of its own, with its own manifest", {
  r <- up_run("build", up_ctx(per_star_label = "per-star-a"))
  expect_identical(r$exit, 0L, info = r$out)
  d <- file.path(r$ctx$dir, "per_star_test")
  man <- utils::read.csv(file.path(d, "MANIFEST.csv"), stringsAsFactors = FALSE)
  expect_true(all(c("file", "sha256") %in% names(man)))
  expect_length(man$file, 3L) # the made-up index and two made-up files
  expect_identical(man$file[1L], SECTOR_PERSTAR_INDEX_FILE)
  expect_true(all(startsWith(man$file, "synthetic")))
  expect_equal(unname(vapply(file.path(d, man$file), up_sha, character(1))), man$sha256)
  idx <- as.data.frame(nanoparquet::read_parquet(file.path(d, SECTOR_PERSTAR_INDEX_FILE)))
  expect_identical(names(idx), SECTOR_PERSTAR_COLUMNS)
  expect_equal(nrow(idx), sum(si_selection()$n_stars))
  expect_true(all(idx$tic_id < 0L) && all(idx$label == "per-star-a"))
  expect_match(r$out, "PER-STAR TEST BUILT", fixed = TRUE)
  expect_true(dir.exists(file.path(r$ctx$dir, "index")))
  expect_false(dir.exists(file.path(r$ctx$dir, "size_test"))) # not asked for
  expect_length(r$rec$uploads, 0L)
  expect_true(any(grepl("per-star-a", r$rec$hub, fixed = TRUE))) # the new folder was asked for, like the others
  # no label: no folder, and the build is as before
  expect_false(dir.exists(file.path(up_run("build")$ctx$dir, "per_star_test")))
})

test_that("build refuses (exit 3, before any read) a per-star label equal to the index label or the size-test label, a used label, a folder already on the Hub; and stops, with the index staged and nothing uploaded, when there are too few full units", {
  r <- up_run("build", up_ctx(per_star_label = "index-a"))
  expect_identical(r$exit, 3L)
  expect_match(r$out, "must differ", fixed = TRUE)
  expect_length(r$rec$urls, 0L)
  r2 <- up_run("build", up_ctx(size_label = "size-test-a", per_star_label = "size-test-a"))
  expect_identical(r2$exit, 3L)
  expect_match(r2$out, "must differ", fixed = TRUE)
  r3 <- up_run("build", up_ctx(per_star_label = "one-detector-1"))
  expect_identical(r3$exit, 3L)
  expect_match(r3$out, "used already", fixed = TRUE)
  expect_length(r3$rec$urls, 0L)
  expect_identical(up_run("build", up_ctx(per_star_label = "Bad_Label"))$exit, 3L)
  r4 <- up_run("build", up_ctx(per_star_label = "per-star-a"), up_fakes(hub_prefix = function(path) if (grepl("per-star-a", path, fixed = TRUE)) 200L else 404L))
  expect_identical(r4$exit, 3L)
  expect_match(r4$out, "already exists on the Hub", fixed = TRUE)
  expect_length(r4$rec$urls, 0L)
  r5 <- up_run("build", up_ctx(per_star_label = "per-star-a", per_star_files = 9L))
  expect_identical(r5$exit, 3L)
  expect_match(r5$out, "INDETERMINATE: the per-star test was not built", fixed = TRUE)
  expect_match(r5$out, "only 4 units hold a full shard", fixed = TRUE)
  expect_length(r5$rec$uploads, 0L)
  # the staging folder is not reused: a second build in it is refused
  expect_identical(up_run("build", up_ctx(dir = r5$ctx$dir, per_star_label = "per-star-b"))$exit, 3L)
})

test_that("upload sends the per-star folder last, to the new folder of its label, with the made-up index and files and the manifest, and not after an earlier upload failed", {
  ctx <- up_ctx(size_label = "size-test-a", per_star_label = "per-star-a")
  expect_identical(up_run("build", ctx)$exit, 0L)
  fk <- up_fakes()
  r <- up_run("upload", ctx, fk)
  expect_identical(r$exit, 0L, info = r$out)
  expect_length(fk$rec$uploads, 3L)
  expect_identical(vapply(fk$rec$uploads, function(u) u$prefix, character(1)), c("sector/s0098/index-a", "sector/s0098/size-test-a", "sector/s0098/per-star-a"))
  u3 <- fk$rec$uploads[[3L]]
  expect_identical(u3$dir, file.path(ctx$dir, "per_star_test"))
  expect_identical(u3$append, FALSE)
  expect_equal(length(u3$files), 4L) # the manifest, the made-up index and two made-up files
  expect_true(all(c("MANIFEST.csv", SECTOR_PERSTAR_INDEX_FILE) %in% u3$files))
  expect_match(u3$message, "per-star", fixed = TRUE)
  ctx2 <- up_ctx(per_star_label = "per-star-a")
  up_run("build", ctx2)
  fk2 <- up_fakes(upload_status = 1L)
  expect_identical(up_run("upload", ctx2, fk2)$exit, 1L)
  expect_length(fk2$rec$uploads, 1L) # the per-star folder is not sent after the index failed
  # a made-up file changed after the build: nothing is uploaded
  ctx3 <- up_ctx(per_star_label = "per-star-a")
  up_run("build", ctx3)
  bin <- list.files(file.path(ctx3$dir, "per_star_test"), pattern = "[.]bin$", recursive = TRUE, full.names = TRUE)[1L]
  writeBin(as.raw(1:9), bin)
  fk3 <- up_fakes()
  r3 <- up_run("upload", ctx3, fk3)
  expect_identical(r3$exit, 1L)
  expect_match(r3$out, "a staged file changed after the build", fixed = TRUE)
  expect_length(fk3$rec$uploads, 0L)
})

test_that("read back needs the per-star folder when a label is given and compares the made-up files too: a file that differs is exit 1, a folder not staged is exit 3", {
  ctx <- up_ctx(per_star_label = "per-star-a")
  up_run("build", ctx)
  good <- up_hosted_copy(ctx, per_star = TRUE)
  fk <- up_fakes(hosted = good)
  r <- up_run("readback", ctx, fk)
  expect_identical(r$exit, 0L, info = r$out)
  expect_length(fk$rec$urls, 5L) # the index folder's two files, the made-up index and two made-up files
  bins <- grep("[.]bin$", names(good), value = TRUE)
  expect_length(bins, 2L)
  bad <- good
  bad[[bins[1L]]] <- bad[[bins[1L]]][-1L]
  expect_identical(up_run("readback", ctx, up_fakes(hosted = bad))$exit, 1L)
  bad2 <- good
  bad2[[bins[2L]]][1L] <- as.raw(0xFF)
  expect_identical(up_run("readback", ctx, up_fakes(hosted = bad2))$exit, 1L) # same size, other bytes: the SHA-256 differs
  unlink(file.path(ctx$dir, "per_star_test"), recursive = TRUE)
  expect_identical(up_run("readback", ctx, up_fakes(hosted = good))$exit, 3L)
})
