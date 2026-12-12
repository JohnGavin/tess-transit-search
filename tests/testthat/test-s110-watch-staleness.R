testthat::local_edition(3)

# Plan 0037, the staleness check of the weekly Sector 110 release watch (R/s110_watch_staleness.R, scripts/s110_watch_staleness.R,
# .github/workflows/s110-watch-staleness.yml). Tests use data frames and a fake `gh`, never the network.

now_t <- as.POSIXct("2026-12-10 12:00:00", tz = "UTC")
stale_max <- 8
stale_limit <- 50L
stale_runs <- function(status = "completed", conclusion = "success", created = "2026-12-08T15:54:32Z") {
  data.frame(status = status, conclusion = conclusion, created_utc = created, stringsAsFactors = FALSE)
}
decide_s <- function(runs, created = "2026-01-01T00:00:00Z", limit = stale_limit, max_age = stale_max, now = now_t) {
  s110_staleness_decide(runs, created, now, max_age, limit)
}

test_that("decide: a counted run at most max_age_days old is fresh (exit 0), an older one is stale (exit 1)", {
  fresh <- decide_s(stale_runs(created = "2026-12-05T07:47:48Z"))
  expect_identical(fresh$outcome, "fresh")
  expect_identical(s110_staleness_exit_status(fresh$outcome), 0L)
  old <- decide_s(stale_runs(created = "2026-11-20T07:47:48Z"))
  expect_identical(old$outcome, "stale")
  expect_identical(s110_staleness_exit_status(old$outcome), 1L)
  # the boundary: exactly max_age_days is still fresh, a little over is stale
  expect_identical(decide_s(stale_runs(created = "2026-12-02T12:00:00Z"))$outcome, "fresh")
  expect_identical(decide_s(stale_runs(created = "2026-12-02T11:59:00Z"))$outcome, "stale")
  # the newest counted run decides, whatever the order of the list
  two <- rbind(stale_runs(created = "2026-11-01T00:00:00Z"), stale_runs(created = "2026-12-09T00:00:00Z"))
  expect_identical(decide_s(two)$outcome, "fresh")
})

test_that("time: the createdAt form and the REST +00:00 form are read, any other shape (an offset that is not zero) is NA", {
  a <- s110_staleness_time(c("2026-12-08T15:54:32Z", "2026-12-05T07:47:48.000+00:00", "2026-12-05T07:47:48+02:00", "yesterday", NA))
  expect_identical(format(a[1:2], "%Y-%m-%d %H:%M:%S", tz = "UTC"), c("2026-12-08 15:54:32", "2026-12-05 07:47:48"))
  expect_true(all(is.na(a[3:5])))
})

test_that("decide: a failed run still counts as a run that happened", {
  expect_identical(decide_s(stale_runs(conclusion = "failure", created = "2026-12-09T00:00:00Z"))$outcome, "fresh")
})

test_that("decide: cancelled, timed_out, startup_failure and skipped runs are NOT real runs (the 2026-12-08 run was cancelled)", {
  for (cc in c("cancelled", "timed_out", "startup_failure", "skipped")) {
    # a recent run of that kind alone does not make the watch fresh: the workflow is old, so there is no counted run: stale
    r <- decide_s(stale_runs(conclusion = cc, created = "2026-12-08T15:54:32Z"))
    expect_identical(r$outcome, "stale", info = cc)
    # and it does not hide an older real run
    mixed <- rbind(stale_runs(conclusion = cc, created = "2026-12-09T00:00:00Z"), stale_runs(created = "2026-11-01T00:00:00Z"))
    expect_identical(decide_s(mixed)$outcome, "stale", info = cc)
  }
  # an in-progress run is not counted either
  expect_identical(decide_s(stale_runs(status = "in_progress", conclusion = ""))$outcome, "stale")
})

test_that("decide: INDETERMINATE (exit 3) when the watch is too young, the list is as long as its limit, or an input cannot be read", {
  young <- decide_s(stale_runs(conclusion = "cancelled"), created = "2026-12-05T00:00:00Z")
  expect_identical(young$outcome, "INDETERMINATE")
  expect_match(young$reason, "too young", fixed = TRUE)
  expect_identical(s110_staleness_exit_status(young$outcome), 3L)
  # no run at all and an unknown creation date
  unknown <- decide_s(stale_runs()[0, ], created = NA_character_)
  expect_identical(unknown$outcome, "INDETERMINATE")
  # a list as long as its limit with no counted run: one may lie beyond it
  many <- stale_runs(conclusion = rep("cancelled", 3L), status = "completed", created = rep("2026-12-08T00:00:00Z", 3L))
  expect_identical(decide_s(many, limit = 3L)$outcome, "INDETERMINATE")
  # a completed run with no conclusion, an unreadable time, a run dated after now, a bad age limit, a bad clock, a bad table
  expect_identical(decide_s(stale_runs(conclusion = ""))$outcome, "INDETERMINATE")
  expect_identical(decide_s(stale_runs(created = "last Tuesday"))$outcome, "INDETERMINATE")
  expect_identical(decide_s(stale_runs(created = "2026-12-11T00:00:00Z"))$outcome, "INDETERMINATE")
  expect_identical(decide_s(stale_runs(), max_age = -1)$outcome, "INDETERMINATE")
  expect_identical(decide_s(stale_runs(), now = NA)$outcome, "INDETERMINATE")
  expect_identical(decide_s(data.frame(status = "completed"))$outcome, "INDETERMINATE")
  # any outcome that is not fresh or stale exits 3, never 0
  expect_identical(s110_staleness_exit_status("anything else"), 3L)
  expect_identical(s110_staleness_exit_status(NULL), 3L)
})

# A fake `gh`: a function taking the argument vector. `list_lines` are the tab-separated run lines, `created` the workflow's date.
fake_gh <- function(list_lines = character(), list_code = 0L, created = "2026-01-01T00:00:00Z", api_code = 0L) {
  force(list_lines)
  function(args) {
    if (args[1] == "run") {
      list(code = list_code, out = list_lines, err = if (list_code != 0L) "boom" else character())
    } else {
      list(code = api_code, out = if (api_code == 0L) created else character(), err = if (api_code != 0L) "nope" else character())
    }
  }
}

test_that("run: a fresh list is exit 0, a stale one is exit 1, and the message names the outcome", {
  fresh <- fake_gh("completed\tsuccess\t2026-12-09T06:00:00Z")
  expect_message(code <- s110_staleness_run("s110-watch.yml", stale_max, stale_limit, gh = fresh, now = now_t), "fresh")
  expect_identical(code, 0L)
  stale <- fake_gh("completed\tsuccess\t2026-11-01T06:00:00Z")
  suppressMessages(code2 <- s110_staleness_run("s110-watch.yml", stale_max, stale_limit, gh = stale, now = now_t))
  expect_identical(code2, 1L)
})

test_that("run: a failing `gh` (the list or a bad line) is INDETERMINATE (exit 3), never fresh", {
  suppressMessages(c1 <- s110_staleness_run("s110-watch.yml", stale_max, stale_limit, gh = fake_gh(list_code = 1L), now = now_t))
  expect_identical(c1, 3L)
  suppressMessages(c2 <- s110_staleness_run("s110-watch.yml", stale_max, stale_limit, gh = fake_gh("only\ttwo"), now = now_t))
  expect_identical(c2, 3L)
  # a failed `gh run list` message says so
  expect_message(s110_staleness_run("s110-watch.yml", stale_max, stale_limit, gh = fake_gh(list_code = 1L), now = now_t),
                 "INDETERMINATE", fixed = TRUE)
  # a `gh` that raises an error is caught
  boom <- function(args) stop("no gh here")
  suppressMessages(c3 <- s110_staleness_run("s110-watch.yml", stale_max, stale_limit, gh = boom, now = now_t))
  expect_identical(c3, 3L)
  # a failed creation date matters only when no run counts: with a counted run the answer stands
  suppressMessages(c4 <- s110_staleness_run("s110-watch.yml", stale_max, stale_limit,
                                            gh = fake_gh("completed\tsuccess\t2026-12-09T06:00:00Z", api_code = 1L), now = now_t))
  expect_identical(c4, 0L)
  suppressMessages(c5 <- s110_staleness_run("s110-watch.yml", stale_max, stale_limit,
                                            gh = fake_gh("completed\tcancelled\t2026-12-08T06:00:00Z", api_code = 1L), now = now_t))
  expect_identical(c5, 3L)
})

test_that("the staleness setting has one home, config.R, and the workflow does not repeat it", {
  cfg <- CONFIG_S110_STALENESS
  expect_identical(cfg$workflow, "s110-watch.yml")
  expect_true(is.numeric(cfg$max_age_days) && cfg$max_age_days > 0)
  wf <- readLines(file.path(project_root, ".github", "workflows", "s110-watch-staleness.yml"))
  code <- wf[!grepl("^\\s*#", wf)]
  # no literal 8 (the number of days) outside a comment, as a word of its own
  expect_false(any(grepl("(^|[^0-9.A-Za-z_-])8([^0-9A-Za-z_]|$)", code)))
  expect_true(any(grepl("scripts/s110_watch_staleness.R", code, fixed = TRUE)))
  # and the script takes the setting from config.R
  sc <- paste(readLines(file.path(project_root, "scripts", "s110_watch_staleness.R")), collapse = "\n")
  expect_match(sc, "CONFIG_S110_STALENESS$max_age_days", fixed = TRUE)
})

test_that("the staleness workflow: daily cron, dispatch, read-only, the token only on the check step, no issue opened", {
  wf <- yaml::read_yaml(file.path(project_root, ".github", "workflows", "s110-watch-staleness.yml"))
  trig <- ci_budget_trigger_block(wf)
  expect_setequal(trig$names, c("schedule", "workflow_dispatch"))
  expect_identical(wf$permissions$contents, "read")
  job <- wf$jobs[[1]]
  expect_identical(job$permissions$actions, "read")
  expect_null(job$permissions$issues)
  expect_lte(job[["timeout-minutes"]], 30)
  has_token <- vapply(job$steps, function(s) !is.null(s$env$GH_TOKEN), logical(1))
  expect_identical(sum(has_token), 1L)
  expect_match(job$steps[[which(has_token)]]$run, "s110_watch_staleness.R", fixed = TRUE)
  txt <- paste(readLines(file.path(project_root, ".github", "workflows", "s110-watch-staleness.yml")), collapse = "\n")
  expect_false(grepl("gh issue", txt, fixed = TRUE))
})
