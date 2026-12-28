# Plan 0053 (GitHub #85): the simulated hours of stages 2 and 3 of a sector run and the machine speeds of stage 1, from the committed
# table of stage 1 (R/sector_time.R, scripts/sector_time_estimate.R). Hand-computed values on made-up shards; the committed tables equal
# a recomputation; the script's --check says 0, 1, 2 or 3.
testthat::local_edition(3)

# One made-up shard table: the columns the functions read.
fake_jobs <- function(n_stars, search, setup, job, restore = 30, build = 20) {
  data.frame(n_stars = n_stars, search_seconds = search, setup_seconds = setup, job_seconds = job,
             restore_seconds = restore, build_seconds = build, stringsAsFactors = FALSE)
}

test_that("a shard is in a class by its search time: under the first limit fast, up to the second middle, over it slow", {
  j <- fake_jobs(n_stars = rep(250L, 6), search = c(699.99, 700, 1000, 1000.01, 100, 5000),
                 setup = rep(100, 6), job = rep(1100, 6))
  p <- sector_time_pool(j, 250L)
  expect_identical(nrow(p), 6L)
  expect_identical(as.character(sector_speed_class(p$search_seconds, c(700, 1000))),
                   c("fast", "middle", "middle", "slow", "fast", "slow"))
})

test_that("only full shards count: a shard with fewer stars than the shard size is left out", {
  j <- fake_jobs(n_stars = c(250L, 29L, 250L), search = c(600, 600, 800), setup = c(80, 5, 100), job = c(1000, 200, 1500))
  p <- sector_time_pool(j, 250L)
  expect_identical(nrow(p), 2L)
  expect_identical(p$setup_seconds, c(80, 100))
  expect_identical(p$rest_seconds, c(920, 1400)) # job_seconds - setup_seconds
})

test_that("per class: the number of shards, the median setup, the median rest and the hours of a job of 8 and of 10 units", {
  j <- fake_jobs(n_stars = rep(250L, 5), search = c(600, 650, 800, 1200, 1500),
                 setup = c(80, 100, 90, 70, 130), job = c(1180, 1300, 1490, 1770, 1930))
  # rest: 1100, 1200, 1400, 1700, 1800
  s <- sector_speed_classes(j, 250L, c(700, 1000), c(8L, 10L))
  expect_identical(s$class, c("fast", "middle", "slow"))
  expect_identical(s$n_shards, c(2L, 1L, 2L))
  expect_identical(s$setup_seconds, c(90, 90, 100))  # medians of c(80,100), 90, c(70,130)
  expect_identical(s$rest_seconds, c(1150, 1400, 1750)) # medians of c(1100,1200), 1400, c(1700,1800)
  expect_equal(s$hours_8_units, (c(90, 90, 100) + 8 * c(1150, 1400, 1750)) / 3600)
  expect_equal(s$hours_10_units, (c(90, 90, 100) + 10 * c(1150, 1400, 1750)) / 3600)
})

test_that("a class with no shard is listed with zero shards, not dropped", {
  j <- fake_jobs(n_stars = rep(250L, 2), search = c(600, 650), setup = c(80, 100), job = c(1180, 1300))
  s <- sector_speed_classes(j, 250L, c(700, 1000), c(8L, 10L))
  expect_identical(s$n_shards, c(2L, 0L, 0L))
  expect_true(all(is.na(s$rest_seconds[2:3])))
})

test_that("the start-up is the median of restore plus build, with no queue", {
  j <- fake_jobs(n_stars = rep(250L, 3), search = rep(600, 3), setup = rep(80, 3), job = rep(1180, 3), restore = c(30, 40, 50), build = c(10, 20, 20))
  j$queue_seconds <- c(9000, 1, 5000)
  expect_identical(sector_time_startup(j), 60) # 40, 60, 70
})

test_that("one stage on equal fast machines: no unit is left over, the starts are the ceiling and the hours are exact", {
  # setup 10 s, rest 100 s, start-up 5 s, no stop reached: 10 units, 3 units a job, 2 jobs: starts of 6 and 4 units
  p <- data.frame(setup_seconds = 10, rest_seconds = 100)
  r <- sector_time_stage(10L, 3L, 2L, p$setup_seconds, p$rest_seconds, 10000, 5)
  expect_identical(r[["starts"]], 2)
  expect_equal(r[["hours"]], (5 + 10 + 3 * 100 + 5 + 10 + 3 * 100) / 3600)
  expect_identical(r[["starts"]], ceiling(10 / (3 * 2)))
})

test_that("a slow machine leaves a unit over, so one more start is made", {
  # stop 3000 s: a unit starts at 100, 1100 and 2100 s, not at 3100 s; so 3 of 4 units run, the fourth in a second start
  r <- sector_time_stage(4L, 4L, 1L, 100, 1000, 3000, 20)
  expect_identical(r[["starts"]], 2)
  expect_equal(r[["hours"]], ((20 + 100 + 3 * 1000) + (20 + 100 + 1 * 1000)) / 3600)
  # the same machine with a later stop runs all four in one start
  r1 <- sector_time_stage(4L, 4L, 1L, 100, 1000, 10000, 20)
  expect_identical(r1[["starts"]], 1)
  expect_equal(r1[["hours"]], (20 + 100 + 4 * 1000) / 3600)
})

test_that("a start lasts as long as its slowest job: with a fast and a slow machine kind, a start is either all fast or as long as the slow one", {
  # two jobs a start, each job draws the fast (rest 100) or the slow (rest 400) machine; the start lasts as long as the slower of the two
  r <- withr::with_seed(7, replicate(20, sector_time_stage(6L, 3L, 2L, c(10, 10), c(100, 400), 10000, 0)[["hours"]]))
  expect_true(all(r %in% c((10 + 300) / 3600, (10 + 1200) / 3600)))
  expect_true(any(r == (10 + 1200) / 3600)) # the slow machine decides the start whenever it is drawn
})

test_that("the table: equal machines give exact quartiles whatever the seed, with the starts and the stage 2 hours", {
  pool <- data.frame(setup_seconds = 36, rest_seconds = 360)
  # stage 2 has 10 units, stage 3 has 4; 3 units a job, 2 jobs; start-up 36 s: every start lasts 36 + 36 + 3 * 360 = 1152 s;
  # stage 2 is 2 starts (2304 s), stage 3 is 1 start (1152 s)
  t1 <- sector_time_table(pool, c(10L, 4L), 2L, 3L, 10000, 36, seed = 1L, draws = 4L)
  t2 <- sector_time_table(pool, c(10L, 4L), 2L, 3L, 10000, 36, seed = 99L, draws = 4L)
  expect_identical(t1, t2)
  expect_identical(t1$jobs_at_a_time, 2L)
  expect_identical(t1$units_per_job, 3L)
  expect_equal(t1$hours_p05, 3456 / 3600)
  expect_equal(t1$hours_p50, 3456 / 3600)
  expect_equal(t1$hours_p95, 3456 / 3600)
  expect_equal(t1$stage2_hours_p50, 2304 / 3600)
  expect_equal(t1$starts_p50, 3)
})

test_that("the table has one row for each pair of jobs at a time and units per job, jobs first", {
  pool <- data.frame(setup_seconds = c(10, 20), rest_seconds = c(100, 400))
  t <- sector_time_table(pool, c(30L, 90L), c(2L, 3L), c(4L, 5L, 6L), 10000, 5, seed = 1L, draws = 10L)
  expect_identical(t$jobs_at_a_time, rep(c(2L, 3L), each = 3))
  expect_identical(t$units_per_job, rep(c(4L, 5L, 6L), 2))
  expect_true(all(t$hours_p05 <= t$hours_p50 & t$hours_p50 <= t$hours_p95))
  expect_true(all(t$stage2_hours_p50 <= t$hours_p50))
})

test_that("the same seed gives the same table, another seed another one, and the caller's random state is not changed", {
  pool <- data.frame(setup_seconds = c(10, 20, 30), rest_seconds = c(100, 400, 900))
  set.seed(123)
  before <- .Random.seed
  a <- sector_time_table(pool, c(40L, 100L), 3L, 4L, 5000, 5, seed = 53L, draws = 50L)
  expect_identical(.Random.seed, before)
  b <- sector_time_table(pool, c(40L, 100L), 3L, 4L, 5000, 5, seed = 53L, draws = 50L)
  expect_identical(a, b)
  d <- sector_time_table(pool, c(40L, 100L), 3L, 4L, 5000, 5, seed = 54L, draws = 50L)
  expect_false(identical(a, d))
})

test_that("bad inputs are refused with a message", {
  pool <- data.frame(setup_seconds = 10, rest_seconds = 100)
  expect_error(sector_time_table(pool, c(10L, 4L), 2L, 3L, 10000, 5, seed = 1L, draws = 0L), "draws")
  expect_error(sector_time_table(pool[0, ], c(10L, 4L), 2L, 3L, 10000, 5, seed = 1L, draws = 3L), "pool")
  expect_error(sector_time_table(pool, 10L, 2L, 3L, 10000, 5, seed = 1L, draws = 3L), "units_by_stage")
  expect_error(sector_speed_classes(fake_jobs(250L, 600, 80, 1000)[, c("n_stars", "search_seconds")], 250L, c(700, 1000), 8L), "setup_seconds")
  expect_error(sector_speed_classes(fake_jobs(250L, 600, 80, 1000), 250L, c(1000, 700), 8L), "limits")
})

# ---- the committed tables ------------------------------------------------------------------------------------------------------------------

# The tables the settings say, recomputed from the committed table of stage 1 and the committed selection (the job list gives the units).
recompute_sector_time <- function() {
  cfg <- CONFIG_SECTOR
  jobs <- utils::read.csv(file.path(project_root, cfg$sector_time_jobs_csv), stringsAsFactors = FALSE)
  selection <- utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv), stringsAsFactors = FALSE)
  sector_time_estimate(jobs, selection, CONFIG_CCD_FULL$shard_size, cfg)
}

test_that("the units of each stage come from the committed job list: 110, 436 and 1977 shards", {
  if (!expect_tracked(file.path(project_root, c(CONFIG_SECTOR$sector_time_jobs_csv, CONFIG_PILOT$pilot_selection_csv)))) return(invisible())
  selection <- utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv), stringsAsFactors = FALSE)
  list_ <- sector_job_list(selection, CONFIG_CCD_FULL$shard_size, CONFIG_SECTOR$sector_matrix_max_jobs, CONFIG_SECTOR$sector_stage_keys)
  expect_identical(sector_stage_units(list_, CONFIG_SECTOR$sector_stage_keys), c(110L, 436L, 1977L))
})

test_that("the committed tables equal the recomputation from the committed data", {
  paths <- file.path(project_root, c(CONFIG_SECTOR$sector_time_estimate_csv, CONFIG_SECTOR$sector_time_speeds_csv))
  if (!expect_tracked(paths)) return(invisible())
  now <- recompute_sector_time()
  expect_true(sector_time_same(utils::read.csv(paths[1L], stringsAsFactors = FALSE), now$estimate))
  expect_true(sector_time_same(utils::read.csv(paths[2L], stringsAsFactors = FALSE), now$speeds))
  # the machine speeds of plans/0053: 39, 44 and 26 full shards
  expect_identical(now$speeds$n_shards, c(39L, 44L, 26L))
})

test_that("the simulated medians are the ones plans/0053 reports: 120, 87, 112 and 83 hours, within 2 hours", {
  est <- recompute_sector_time()$estimate
  at <- function(p, s) est$hours_p50[est$jobs_at_a_time == p & est$units_per_job == s]
  expect_lt(abs(at(10L, 8L) - 120), 2)
  expect_lt(abs(at(14L, 8L) - 87), 2)
  expect_lt(abs(at(10L, 10L) - 112), 2)
  expect_lt(abs(at(14L, 10L) - 83), 2)
})

test_that("the comparison can fail: an altered number is a difference", {
  now <- recompute_sector_time()
  moved <- now$estimate
  moved$hours_p50[1L] <- moved$hours_p50[1L] + 0.5
  expect_false(sector_time_same(moved, now$estimate))
  dropped <- now$speeds[, -1L]
  expect_false(sector_time_same(dropped, now$speeds))
})

# ---- the script ----------------------------------------------------------------------------------------------------------------------------

run_time_script <- function(args = character()) {
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
                                  c("--vanilla", shQuote(file.path(project_root, "scripts", "sector_time_estimate.R")), args),
                                  stdout = TRUE, stderr = TRUE, timeout = 300))
  st <- attr(out, "status")
  list(status = if (is.null(st)) 0L else st, out = paste(out, collapse = "\n"))
}

# A folder holding copies of the three tables the script reads and writes.
time_plans_copy <- function() {
  d <- withr::local_tempdir(.local_envir = parent.frame())
  for (f in c(CONFIG_SECTOR$sector_time_jobs_csv, CONFIG_SECTOR$sector_time_estimate_csv, CONFIG_SECTOR$sector_time_speeds_csv)) {
    file.copy(file.path(project_root, f), file.path(d, basename(f)))
  }
  d
}

test_that("--check exits 0 on the committed tables", {
  d <- time_plans_copy()
  r <- run_time_script(c("--check", paste0("--plans-dir=", d)))
  expect_identical(r$status, 0L, info = r$out)
})

test_that("--check exits 1 on an altered copy and names the file", {
  d <- time_plans_copy()
  f <- file.path(d, basename(CONFIG_SECTOR$sector_time_estimate_csv))
  x <- utils::read.csv(f, stringsAsFactors = FALSE)
  x$hours_p50[1L] <- x$hours_p50[1L] + 1
  utils::write.csv(x, f, row.names = FALSE)
  r <- run_time_script(c("--check", paste0("--plans-dir=", d)))
  expect_identical(r$status, 1L, info = r$out)
  expect_match(r$out, basename(CONFIG_SECTOR$sector_time_estimate_csv), fixed = TRUE)
})

test_that("--check exits 3 when a file is missing, and 2 on a bad argument", {
  d <- time_plans_copy()
  unlink(file.path(d, basename(CONFIG_SECTOR$sector_time_speeds_csv)))
  expect_identical(run_time_script(c("--check", paste0("--plans-dir=", d)))$status, 3L)
  d2 <- time_plans_copy()
  unlink(file.path(d2, basename(CONFIG_SECTOR$sector_time_jobs_csv)))
  expect_identical(run_time_script(c("--check", paste0("--plans-dir=", d2)))$status, 3L)
  expect_identical(run_time_script("--nonsense")$status, 2L)
})

test_that("without --check the script writes the two tables, and they equal the committed ones", {
  d <- time_plans_copy()
  unlink(file.path(d, basename(c(CONFIG_SECTOR$sector_time_estimate_csv, CONFIG_SECTOR$sector_time_speeds_csv))))
  r <- run_time_script(paste0("--plans-dir=", d))
  expect_identical(r$status, 0L, info = r$out)
  for (f in c(CONFIG_SECTOR$sector_time_estimate_csv, CONFIG_SECTOR$sector_time_speeds_csv)) {
    expect_identical(readLines(file.path(d, basename(f))), readLines(file.path(project_root, f)))
  }
})
