testthat::local_edition(3)

# Plan 0041 Step 2 (revised 2026-12-12): is the last dashboard timing still true of the current sources?
# The timing rows record a SHA-256 hash of the dashboard sources; the check compares it with the hash of the sources now.
# Three outcomes: FRESH (same hash), STALE (different hash), INDETERMINATE (nothing usable recorded, or nothing to compare).

git_in <- function(root, ...) stopifnot(system2("git", c("-C", shQuote(root), ...)) == 0L)

# A small fake project (a git work tree, nothing committed): dashboard/lib, dashboard/css, a page, a tests folder that
# must not count, and the ignore rule for Quarto's per-page render folders.
fake_dashboard <- function(env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  for (d in c("dashboard/lib", "dashboard/css", "dashboard/tests")) dir.create(file.path(root, d), recursive = TRUE)
  writeLines("export const a = 1;", file.path(root, "dashboard/lib/a.js"))
  writeLines("body { color: black; }", file.path(root, "dashboard/css/dashboard.css"))
  writeLines("# Star", file.path(root, "dashboard/star.qmd"))
  writeLines("test('x')", file.path(root, "dashboard/tests/a.test.mjs"))
  writeLines("dashboard/*_files/", file.path(root, ".gitignore"))
  git_in(root, "init", "-q")
  root
}

HASH_A <- strrep("a", 64)
HASH_B <- strrep("b", 64)

# A run log as read from the CSV: dashboard timing rows (one batch) plus an unrelated row.
log_with <- function(hash, ts = "2026-12-12T10:00:00Z", n = 3L) {
  rows <- data.frame(
    stage = "dashboard", run = sprintf("dashboard-timing-x-r%d", seq_len(n)), step = "page:star",
    seconds_sum = 2.4, timestamp_utc = ts, git_sha = "abc", stringsAsFactors = FALSE
  )
  if (!is.null(hash)) rows$source_hash <- hash
  rows
}

test_that("the source hash is a SHA-256, covers lib, css and pages, and ignores the tests folder", {
  root <- fake_dashboard()
  h0 <- dashboard_source_hash(root)
  expect_match(h0, "^[0-9a-f]{64}$")
  expect_identical(dashboard_source_hash(root), h0)                        # deterministic
  writeLines("test('y')", file.path(root, "dashboard/tests/a.test.mjs"))   # a test file is not a source
  expect_identical(dashboard_source_hash(root), h0)
  writeLines("body { color: white; }", file.path(root, "dashboard/css/dashboard.css"))   # css is a source (F5)
  h_css <- dashboard_source_hash(root)
  expect_false(identical(h_css, h0))
  writeLines("export const a = 2;", file.path(root, "dashboard/lib/a.js"))
  expect_false(identical(dashboard_source_hash(root), h_css))
  writeLines("# Star 2", file.path(root, "dashboard/star.qmd"))
  expect_false(identical(dashboard_source_hash(root), h_css))
  h_before <- dashboard_source_hash(root)
  file.rename(file.path(root, "dashboard/star.qmd"), file.path(root, "dashboard/signal.qmd"))   # a rename changes it too
  h_rename <- dashboard_source_hash(root)
  expect_match(h_rename, "^[0-9a-f]{64}$")
  expect_false(identical(h_rename, h_before))
})

test_that("gitignored render output and OS clutter do not change the hash; a new, uncommitted source does", {
  root <- fake_dashboard()
  h0 <- dashboard_source_hash(root)
  dir.create(file.path(root, "dashboard/star_files"))
  writeLines("rendered", file.path(root, "dashboard/star_files/x.js"))
  expect_identical(dashboard_source_hash(root), h0)
  writeLines("finder", file.path(root, "dashboard/.DS_Store"))
  writeLines("finder", file.path(root, "dashboard/lib/.DS_Store"))
  expect_identical(dashboard_source_hash(root), h0)
  writeLines("export const b = 1;", file.path(root, "dashboard/lib/b.js"))   # untracked, not ignored: a source
  expect_false(identical(dashboard_source_hash(root), h0))
})

test_that("a tracked source deleted on disk is dropped from the list", {
  root <- fake_dashboard()
  git_in(root, "add", "-A")
  h0 <- dashboard_source_hash(root)
  unlink(file.path(root, "dashboard/lib/a.js"))
  expect_false("lib/a.js" %in% dashboard_source_files(root))
  h1 <- dashboard_source_hash(root)
  expect_match(h1, "^[0-9a-f]{64}$")
  expect_false(identical(h1, h0))
})

test_that("when git cannot list the sources the check is INDETERMINATE, never FRESH or STALE", {
  root <- fake_dashboard()
  h <- dashboard_source_hash(root)
  unlink(file.path(root, ".git"), recursive = TRUE)   # the same files, no longer a git work tree
  expect_true(is.na(dashboard_source_hash(root)))
  expect_identical(dashboard_timing_staleness(log_with(h), dashboard_source_hash(root))$status, "INDETERMINATE")
})

test_that("a project with no dashboard sources has no hash (NA), never a hash of nothing", {
  expect_true(is.na(dashboard_source_hash(withr::local_tempdir())))
})

test_that("the staleness check: same hash is FRESH, a changed source is STALE", {
  root <- fake_dashboard()
  h <- dashboard_source_hash(root)
  expect_identical(dashboard_timing_staleness(log_with(h), h)$status, "FRESH")
  writeLines("body { color: red; }", file.path(root, "dashboard/css/dashboard.css"))   # the deliberate break
  h2 <- dashboard_source_hash(root)
  r <- dashboard_timing_staleness(log_with(h), h2)
  expect_identical(r$status, "STALE")
  expect_identical(r$recorded, h)
  expect_identical(r$current, h2)
})

test_that("an unknown or unparseable recorded value is INDETERMINATE, not a pass and not a fail", {
  for (bad in list(NA_character_, "", "80759ada0bad", "not-a-hash", strrep("A", 64), strrep("a", 63))) {
    r <- dashboard_timing_staleness(log_with(bad), HASH_A)
    expect_identical(r$status, "INDETERMINATE", info = paste0("recorded value: '", bad, "'"))
    expect_true(nzchar(r$reason))
  }
  # a log from before the column existed
  expect_identical(dashboard_timing_staleness(log_with(NULL), HASH_A)$status, "INDETERMINATE")
  # no timing rows at all
  empty <- log_with(HASH_A)[0, ]
  expect_identical(dashboard_timing_staleness(empty, HASH_A)$status, "INDETERMINATE")
  # rows of other stages or steps are not timing rows
  other <- log_with(HASH_A)
  other$stage <- "1b"
  expect_identical(dashboard_timing_staleness(other, HASH_A)$status, "INDETERMINATE")
  # nothing to compare with
  expect_identical(dashboard_timing_staleness(log_with(HASH_A), NA_character_)$status, "INDETERMINATE")
  expect_identical(dashboard_timing_staleness(log_with(HASH_A), "zzz")$status, "INDETERMINATE")
  # a malformed timestamp: the newest batch cannot be told
  expect_identical(dashboard_timing_staleness(log_with(HASH_A, ts = "yesterday"), HASH_A)$status, "INDETERMINATE")
})

test_that("only the newest timing batch counts, and a batch with two hashes is INDETERMINATE", {
  old <- log_with(HASH_A, ts = "2026-10-29T15:59:15Z")
  new <- log_with(HASH_B, ts = "2026-12-12T10:00:00Z")
  new$run <- paste0(new$run, "-new")
  both <- rbind(old, new)
  expect_identical(dashboard_timing_staleness(both, HASH_B)$status, "FRESH")
  expect_identical(dashboard_timing_staleness(both, HASH_A)$status, "STALE")
  # the newest batch has no hash although an older one does: the newest governs
  new_none <- new
  new_none$source_hash <- NA_character_
  expect_identical(dashboard_timing_staleness(rbind(old, new_none), HASH_A)$status, "INDETERMINATE")
  # one batch, two different hashes
  mixed <- log_with(c(HASH_A, HASH_B, HASH_A))
  expect_identical(dashboard_timing_staleness(mixed, HASH_A)$status, "INDETERMINATE")
})

test_that("the number of successful runs does not change the verdict (the judge keeps its own rule)", {
  # one run, and runs with no time, still give FRESH: the judge decides the timing verdict, this check only dates it
  one <- log_with(HASH_A, n = 1L)
  expect_identical(dashboard_timing_staleness(one, HASH_A)$status, "FRESH")
  none <- log_with(HASH_A, n = 3L)
  none$seconds_sum <- NA_real_
  expect_identical(dashboard_timing_staleness(none, HASH_A)$status, "FRESH")
})

test_that("the exit code follows the repo convention: 0 fresh, 1 stale, 3 indeterminate", {
  expect_identical(dashboard_staleness_exit("FRESH"), 0L)
  expect_identical(dashboard_staleness_exit("STALE"), 1L)
  expect_identical(dashboard_staleness_exit("INDETERMINATE"), 3L)
  expect_error(dashboard_staleness_exit("PASS"), "FRESH, STALE or INDETERMINATE")
})

test_that("timing rows carry the source hash, it survives the CSV, and the other columns are unchanged", {
  f <- withr::local_tempfile(fileext = ".json")
  writeLines(jsonlite::toJSON(list(
    started_utc = "2026-12-12T10:00:00Z", verdict = "PASS",
    pages = list(list(page = "star", status = "PASS", runs = list(list(run = 1, ms = 1500, bytes = 1000))))
  ), auto_unbox = TRUE), f)
  res <- read_dashboard_timing(f)
  rows <- dashboard_timing_rows(res, git_sha = "abc", timestamp_utc = "2026-12-12T10:05:00Z", source_hash = HASH_A)
  expect_identical(names(rows), RUN_LOG_COLUMNS)
  expect_identical(rows$source_hash, HASH_A)
  d <- withr::local_tempdir()
  csv <- file.path(d, "run_log.csv")
  append_run_log(rows, csv, d)
  back <- read_run_log(csv)
  expect_identical(dashboard_timing_staleness(back, HASH_A)$status, "FRESH")
  expect_identical(dashboard_timing_staleness(back, HASH_B)$status, "STALE")
  # without a hash the row is still written, and the check then cannot decide
  rows2 <- dashboard_timing_rows(res, git_sha = "abc", timestamp_utc = "2026-12-12T11:05:00Z")
  expect_true(is.na(rows2$source_hash))
})

test_that("appending to a log written before the column existed keeps the old rows and adds the column", {
  d <- withr::local_tempdir()
  csv <- file.path(d, "run_log.csv")
  old <- c(paste(shQuote(RUN_LOG_COLUMNS[-length(RUN_LOG_COLUMNS)], type = "cmd"), collapse = ","),
           '"1b","r","download",100,8,1,0.01,10,,"2026-10-24T11:04:09Z","6abcba2ff045"')
  writeLines(old, csv)
  rows <- run_log_row("dashboard", "r1", "page:star", NA, NA, 1.5, 10, NA, "2026-12-12T10:05:00Z", "abc", source_hash = HASH_A)
  all <- append_run_log(rows, csv, d)
  expect_identical(names(all), RUN_LOG_COLUMNS)
  expect_true(is.na(all$source_hash[1]))
  expect_identical(all$source_hash[2], HASH_A)
})

test_that("the committed run log gives INDETERMINATE for its last timing: no hash was recorded in 2026-10", {
  expect_true(file.exists(file.path(project_root, CONFIG$run_log_csv)))
  log <- read_run_log(file.path(project_root, CONFIG$run_log_csv))
  r <- dashboard_timing_staleness(log[log$timestamp_utc <= "2026-10-29T23:59:59Z", ], HASH_A)
  expect_identical(r$status, "INDETERMINATE")
})
