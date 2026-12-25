testthat::local_edition(3)

# Plan 0052 (revised 2026-12-25, "Review round 1 and decisions"): the interval judge, the load and clean-tree guards, and the
# committed result table recomputed from the committed run log. Every test uses planted arrays, so a function that returns one
# fixed verdict (or ignores a guard) is red for the stated reason.

retime_node_ok <- function() nzchar(Sys.which("node"))
retime_rscript <- file.path(R.home("bin"), "Rscript")
retime_script <- function(name) file.path(project_root, "scripts", name)

# 11 times with x(3) and x(9) chosen; the other values are filler that cannot change those two order statistics.
eleven <- function(x3, x9) c(1000, 1100, x3, seq(x3, x9, length.out = 7)[2:6], x9, x9 + 500, x9 + 900)

test_that("the interval judge gives FAIL, PASS and INDETERMINATE on planted arrays (first batch, limit 2000)", {
  over <- judge_retime_interval(rep(2500, 11), 2000, n = 11L, lo = 3L, hi = 9L)
  expect_identical(over$verdict, "FAIL")
  under <- judge_retime_interval(rep(1500, 11), 2000, n = 11L, lo = 3L, hi = 9L)
  expect_identical(under$verdict, "PASS")
  straddle <- judge_retime_interval(c(1500, 1600, 1700, 1800, 1900, 2000, 2100, 2200, 2300, 2400, 2500), 2000, n = 11L, lo = 3L, hi = 9L)
  expect_identical(straddle$verdict, "INDETERMINATE")
  expect_match(straddle$reason, "holds the limit")
  # the verdict does not depend on the order the times were measured in
  shuffled <- withr::with_seed(7, sample(c(1500, 1600, 1700, 1800, 1900, 2000, 2100, 2200, 2300, 2400, 2500)))
  expect_identical(judge_retime_interval(shuffled, 2000, n = 11L, lo = 3L, hi = 9L)$verdict, "INDETERMINATE")
  # the interval it reports is x(3) and x(9)
  expect_identical(c(straddle$x_lo, straddle$x_hi), c(1700, 2300))
})

test_that("the boundaries: x(3) exactly at the limit is not FAIL, x(9) exactly at the limit is PASS", {
  at3 <- judge_retime_interval(eleven(x3 = 2000, x9 = 2300), 2000, n = 11L, lo = 3L, hi = 9L)
  expect_identical(at3$x_lo, 2000)
  expect_identical(at3$verdict, "INDETERMINATE")
  over3 <- judge_retime_interval(eleven(x3 = 2001, x9 = 2300), 2000, n = 11L, lo = 3L, hi = 9L)
  expect_identical(over3$verdict, "FAIL")
  at9 <- judge_retime_interval(eleven(x3 = 1200, x9 = 2000), 2000, n = 11L, lo = 3L, hi = 9L)
  expect_identical(at9$x_hi, 2000)
  expect_identical(at9$verdict, "PASS")
  over9 <- judge_retime_interval(eleven(x3 = 1200, x9 = 2001), 2000, n = 11L, lo = 3L, hi = 9L)
  expect_identical(over9$verdict, "INDETERMINATE")
})

test_that("the repeat batch uses x(6) and x(16) of 21 times", {
  t21 <- seq(1000, by = 100, length.out = 21)   # x(6) = 1500, x(16) = 2500
  r <- judge_retime_interval(t21, 2000, n = 21L, lo = 6L, hi = 16L)
  expect_identical(c(r$x_lo, r$x_hi), c(1500, 2500))
  expect_identical(r$verdict, "INDETERMINATE")
  expect_identical(judge_retime_interval(t21 + 2000, 2000, n = 21L, lo = 6L, hi = 16L)$verdict, "FAIL")
  expect_identical(judge_retime_interval(t21 - 1000, 2000, n = 21L, lo = 6L, hi = 16L)$verdict, "PASS")
  # x(3) of the same 21 times is not what decides the repeat: x(6) = 2000 is not FAIL
  t_edge <- c(rep(500, 5), 2000, rep(2600, 15))
  expect_identical(judge_retime_interval(t_edge, 2000, n = 21L, lo = 6L, hi = 16L)$verdict, "INDETERMINATE")
})

test_that("a wrong length, a missing or non-finite time, or too few runs is INDETERMINATE with a reason, never PASS or FAIL", {
  ok <- rep(1500, 11)
  bad <- list(
    "a missing run" = replace(ok, 4, NA_real_),
    "an infinite run" = replace(ok, 4, Inf),
    "a not-a-number run" = replace(ok, 4, NaN),
    "ten runs of eleven" = ok[1:10],
    "twelve runs of eleven" = c(ok, 1500),
    "no runs" = numeric(),
    "text instead of numbers" = as.character(ok)
  )
  for (nm in names(bad)) {
    r <- judge_retime_interval(bad[[nm]], 2000, n = 11L, lo = 3L, hi = 9L)
    expect_identical(r$verdict, "INDETERMINATE", info = nm)
    expect_true(is.character(r$reason) && nzchar(r$reason), info = nm)
  }
  # a decisive-looking array with one missing run is still not decided
  expect_identical(judge_retime_interval(replace(rep(2500, 11), 1, NA_real_), 2000, n = 11L, lo = 3L, hi = 9L)$verdict, "INDETERMINATE")
  # the indices need more runs than exist
  few <- judge_retime_interval(rep(1500, 5), 2000, n = 5L, lo = 3L, hi = 9L)
  expect_identical(few$verdict, "INDETERMINATE")
  expect_match(few$reason, "needs 9")
})

test_that("a malformed call (not a verdict question) is an error, not an INDETERMINATE", {
  expect_error(judge_retime_interval(rep(1, 11), "2000", n = 11L, lo = 3L, hi = 9L), "limit")
  expect_error(judge_retime_interval(rep(1, 11), 2000, n = 11L, lo = 9L, hi = 3L), "lo")
})

test_that("the batches are 11 runs with x(3), x(9) and 21 runs with x(6), x(16), and their probabilities are computed", {
  expect_identical(unlist(RETIME_BATCHES$first), c(n = 11L, lo = 3L, hi = 9L))
  expect_identical(unlist(RETIME_BATCHES$`repeat`), c(n = 21L, lo = 6L, hi = 16L))
  expect_equal(retime_interval_probability(11L, 3L), 0.9346, tolerance = 1e-4)
  expect_equal(retime_interval_probability(21L, 6L), 0.9734, tolerance = 1e-4)
  expect_equal(retime_interval_probability(11L, 3L), 1 - 2 * 67 / 2048)
  expect_equal(retime_interval_probability(21L, 6L), 1 - 2 * 27896 / 2097152)
})

test_that("the load guard refuses above 1.0 per core, starts at 1.0, and refuses a reading it cannot read", {
  expect_identical(retime_load_guard(12.01, 12L)$decision, "REFUSED")
  expect_identical(retime_load_guard(12, 12L)$decision, "START")
  expect_identical(retime_load_guard(2, 12L)$decision, "START")
  expect_match(retime_load_guard(17, 8L)$reason, "above")
  for (bad in list(NA_real_, NaN, Inf, -1, "9", NULL, c(1, 2))) {
    expect_identical(retime_load_guard(bad, 12L)$decision, "REFUSED", info = deparse(bad))
  }
  expect_identical(retime_load_guard(1, NA_integer_)$decision, "REFUSED")
  expect_identical(retime_load_guard(1, 0L)$decision, "REFUSED")
})

test_that("the start decision makes at most 3 attempts, 60 s apart, and gives up with 'machine busy'", {
  waits <- numeric()
  sleeper <- function(s) waits <<- c(waits, s)
  busy <- retime_start_decision(read_load = function() 40, read_cores = function() 12L, sleep = sleeper)
  expect_false(busy$start)
  expect_identical(busy$outcome, "machine busy")
  expect_identical(nrow(busy$attempts), 3L)
  expect_identical(busy$attempts$decision, rep("REFUSED", 3))
  expect_identical(waits, c(60, 60))

  waits <- numeric()
  readings <- c(40, 3)
  k <- 0L
  later <- retime_start_decision(read_load = function() { k <<- k + 1L; readings[k] }, read_cores = function() 12L, sleep = sleeper)
  expect_true(later$start)
  expect_identical(later$attempts$decision, c("REFUSED", "START"))
  expect_identical(later$attempts$attempt, 1:2)
  expect_identical(waits, 60)

  # a reader that fails is a refusal with its message kept, not a start and not a crash
  waits <- numeric()
  broken <- retime_start_decision(read_load = function() cli::cli_abort("no uptime here"), read_cores = function() 12L, sleep = sleeper)
  expect_false(broken$start)
  expect_match(broken$attempts$reason[1], "no uptime here")
})

test_that("the load average is read from the text of the machine's own report, in both forms it comes in", {
  # found when the wrapper first ran: it called a function R does not have, so every start was refused as "unreadable"
  expect_equal(retime_parse_load("{ 9.84 13.33 21.36 }"), 9.84)      # macOS: sysctl -n vm.loadavg
  expect_equal(retime_parse_load("0.52 0.58 0.59 1/467 12345"), 0.52)   # Linux: /proc/loadavg
  expect_equal(retime_parse_load("{ 17 18.75 20.21 }"), 17)
  expect_true(is.na(retime_parse_load("")))
  expect_true(is.na(retime_parse_load("no numbers here")))
  expect_true(is.na(retime_parse_load(NA_character_)))
  expect_true(is.na(retime_parse_load(character())))
})

test_that("the real reader returns one finite, non-negative number on this machine", {
  x <- retime_read_load()
  expect_true(is.numeric(x) && length(x) == 1L && is.finite(x) && x >= 0, info = format(x))
})

test_that("the clean-tree check: nothing printed is clean, anything printed is dirty, unreadable is unknown", {
  expect_identical(retime_tree_state(character()), "clean")
  expect_identical(retime_tree_state(""), "clean")
  expect_identical(retime_tree_state(" M dashboard/lib/dash.js"), "dirty")
  expect_identical(retime_tree_state("?? dashboard/new.qmd"), "dirty")
  expect_identical(retime_tree_state(NULL), "unknown")
  expect_identical(retime_tree_state(NA_character_), "unknown")
})

test_that("a dirty or unknown tree after the timing makes every page INDETERMINATE 'source changed during timing'", {
  clean <- retime_page_verdict("first", rep(1500, 11), 2000, "clean")
  expect_identical(clean$verdict, "PASS")
  dirty <- retime_page_verdict("first", rep(1500, 11), 2000, "dirty")
  expect_identical(dirty$verdict, "INDETERMINATE")
  expect_match(dirty$reason, "source changed during timing")
  unknown <- retime_page_verdict("first", rep(2500, 11), 2000, "unknown")
  expect_identical(unknown$verdict, "INDETERMINATE")
  expect_error(retime_page_verdict("third", rep(1500, 11), 2000, "clean"), "kind")
})

test_that("the median verdict (kept from plan 0041) is PASS at or under the limit, FAIL over, INDETERMINATE when bounds disagree", {
  expect_identical(retime_median_verdict(c(1900, 2000, 2000), 2000), "PASS")
  expect_identical(retime_median_verdict(c(1900, 2001, 2002), 2000), "FAIL")
  expect_identical(retime_median_verdict(c(1900, NA, 2500), 2000), "INDETERMINATE")
  expect_identical(retime_median_verdict(c(1000, 1100, NA), 2000), "PASS")   # the median is at most 1100 whatever the missing run took
})

# ---- the result table, recomputed from the run log ----------------------------------------------------------------------------
planted_log <- function(batch, page, ms, hash = strrep("a", 64)) {
  data.frame(stage = "dashboard", run = sprintf("%s-r%d", batch, seq_along(ms)), step = paste0("page:", page),
             seconds_sum = ms / 1000, source_hash = hash, stringsAsFactors = FALSE)
}
planted_attempt <- function(kind, pages, attempt, decision, reason = "", batch = "", load1 = "2.5", cores = "12", tree_after = "") {
  data.frame(utc = "2026-12-25T10:00:00Z", kind = kind, pages = pages, attempt = as.character(attempt), load1 = load1, cores = cores,
             per_core = "0.21", decision = decision, reason = reason, batch = batch,
             load_after = if (nzchar(batch)) "3.1" else "", tree_after = tree_after, stringsAsFactors = FALSE)
}
planted_limits <- c(sector = 5000, star = 2000, signal = 2000)
planted_inputs <- function() {
  b1 <- "dashboard-timing-20261225T100000Z"
  b2 <- "dashboard-timing-20261225T101000Z"
  log <- rbind(
    planted_log(b1, "sector", rep(1500, 11)),
    planted_log(b1, "star", c(1500, 1600, 1700, 1800, 1900, 2000, 2100, 2200, 2300, 2400, 2500)),
    planted_log(b1, "signal", rep(2500, 11)),
    planted_log(b2, "star", seq(1000, by = 100, length.out = 21))
  )
  attempts <- rbind(
    planted_attempt("first", "sector;star;signal", 1, "START", batch = b1, tree_after = "clean"),
    planted_attempt("repeat", "star", 1, "START", batch = b2, tree_after = "clean")
  )
  list(log = log, attempts = attempts)
}

test_that("the table has one row per page and batch, with the verdict the judge gives for that page's planted times", {
  p <- planted_inputs()
  tab <- retime_table(p$log, p$attempts, planted_limits)
  expect_identical(names(tab), RETIME_TABLE_COLUMNS)
  expect_identical(nrow(tab), 4L)
  expect_identical(tab$page, c("sector", "star", "signal", "star"))
  expect_identical(tab$kind, c("first", "first", "first", "repeat"))
  expect_identical(tab$interval_verdict, c("PASS", "INDETERMINATE", "FAIL", "INDETERMINATE"))
  expect_identical(tab$n, c("11", "11", "11", "21"))
  expect_identical(tab$x_lo_ms[2], "1700")
  expect_identical(tab$x_hi_ms[2], "2300")
  expect_identical(tab$x_lo_ms[4], "1500")
  expect_identical(tab$x_hi_ms[4], "2500")
  expect_identical(tab$median_ms[2], "2000")
  expect_identical(tab$median_verdict, c("PASS", "PASS", "FAIL", "PASS"))   # the old median rule beside the interval rule
  expect_identical(tab$slowest_ms[2], "2500")
  expect_identical(tab$n_over_limit[2], "5")
  expect_identical(tab$interval_probability, c("0.9346", "0.9346", "0.9346", "0.9734"))
  expect_identical(tab$load_before[1], "2.5")
  expect_identical(tab$load_after[1], "3.1")
})

test_that("a refused start, a give-up, a dirty tree and a missing time each reach the table as INDETERMINATE with their reason", {
  p <- planted_inputs()
  busy <- rbind(
    planted_attempt("first", "sector;star;signal", 1, "REFUSED", reason = "load per core 3.33 is above 1.00"),
    planted_attempt("first", "sector;star;signal", 2, "REFUSED", reason = "load per core 3.10 is above 1.00"),
    planted_attempt("first", "sector;star;signal", 3, "REFUSED", reason = "load per core 3.00 is above 1.00"))
  tab <- retime_table(p$log[0, ], busy, planted_limits)
  expect_identical(tab$page, c("sector", "star", "signal"))
  expect_identical(tab$interval_verdict, rep("INDETERMINATE", 3))
  expect_identical(tab$reason, rep("machine busy", 3))
  expect_identical(tab$n, rep("0", 3))
  # a refusal that is not the last attempt is only a row of the attempts file, not a result
  expect_identical(nrow(retime_table(p$log[0, ], busy[1:2, ], planted_limits)), 0L)
  # a dirty tree after the timing voids the batch even though the times would give PASS
  d <- p
  d$attempts$tree_after[1] <- "dirty"
  td <- retime_table(d$log, d$attempts, planted_limits)
  expect_identical(td$interval_verdict[1:3], rep("INDETERMINATE", 3))
  expect_match(td$reason[1], "source changed during timing")
  # a missing time
  m <- p
  m$log$seconds_sum[m$log$step == "page:sector"][2] <- NA
  tm <- retime_table(m$log, m$attempts, planted_limits)
  expect_identical(tm$interval_verdict[1], "INDETERMINATE")
  expect_match(tm$times_ms[1], "none")
  # the harness wrote nothing
  none <- planted_attempt("repeat", "star", 1, "START", batch = "", tree_after = "clean")
  tn <- retime_table(p$log[0, ], none, planted_limits)
  expect_identical(tn$interval_verdict, "INDETERMINATE")
  expect_match(tn$reason, "no timing")
})

test_that("a dirty tree before the start is a refusal that reaches the table", {
  p <- planted_inputs()
  before <- planted_attempt("first", "sector;star;signal", 0, "REFUSED", reason = "the dashboard tree was not clean before timing")
  tb <- retime_table(p$log[0, ], before, planted_limits)
  expect_identical(tb$interval_verdict, rep("INDETERMINATE", 3))
  expect_match(tb$reason[1], "source changed before timing")
})

test_that("older page timings in the run log (3 runs, other batches) never enter the table", {
  p <- planted_inputs()
  old <- planted_log("dashboard-timing-20261213T133530Z", "star", c(2154, 1900, 1480))
  tab <- retime_table(rbind(old, p$log), p$attempts, planted_limits)
  expect_identical(nrow(tab), 4L)
  expect_false(any(grepl("20261213", tab$batch)))
})

test_that("a page without a limit is an error, not a verdict", {
  p <- planted_inputs()
  expect_error(retime_table(p$log, p$attempts, c(sector = 5000)), "limit")
})

test_that("the committed result table equals the recomputation from the committed run log and attempts file", {
  skip_if(!retime_node_ok(), "node is not available")
  table_file <- file.path(project_root, "plans", "dashboard_retime_0052.csv")
  attempts_file <- file.path(project_root, "plans", "dashboard_retime_0052_attempts.csv")
  expect_true(file.exists(table_file))
  expect_true(file.exists(attempts_file))
  committed <- utils::read.csv(table_file, colClasses = "character", na.strings = character())
  fresh <- retime_table(read_run_log(file.path(project_root, "plans", "run_log.csv")),
                        retime_read_attempts(attempts_file), retime_limits(project_root))
  expect_identical(committed, fresh)
  # make it fail once: a changed committed value is caught
  if (nrow(committed) > 0L) {
    tampered <- committed
    tampered$interval_verdict[1] <- if (tampered$interval_verdict[1] == "PASS") "FAIL" else "PASS"
    expect_false(identical(tampered, fresh))
  }
})

test_that("the limits come from the one home, dashboard_timing_judge.mjs", {
  skip_if(!retime_node_ok(), "node is not available")
  lim <- retime_limits(project_root)
  expect_identical(lim[["star"]], 2000)
  expect_identical(lim[["signal"]], 2000)
  expect_identical(lim[["sector"]], 5000)
})

# ---- the scripts --------------------------------------------------------------------------------------------------------------
run_script <- function(name, args) {
  out <- suppressWarnings(system2(retime_rscript, c("--vanilla", shQuote(retime_script(name)), args), stdout = TRUE, stderr = TRUE))
  list(out = out, status = attr(out, "status") %||% 0L)
}

test_that("the interval script exits 0 PASS, 1 FAIL, 3 INDETERMINATE, 2 usage", {
  base <- c("--limit", "2000", "--n", "11", "--lo", "3", "--hi", "9")
  pass <- run_script("judge_retime_interval.R", c(base, rep("1500", 11)))
  expect_identical(pass$status, 0L, info = paste(pass$out, collapse = "\n"))
  expect_true(any(grepl("^PASS", pass$out)))
  fail <- run_script("judge_retime_interval.R", c(base, rep("2500", 11)))
  expect_identical(fail$status, 1L, info = paste(fail$out, collapse = "\n"))
  expect_true(any(grepl("^FAIL", fail$out)))
  indet <- run_script("judge_retime_interval.R", c(base, c("1500", "1600", "1700", "1800", "1900", "2000", "2100", "2200", "2300", "2400", "2500")))
  expect_identical(indet$status, 3L, info = paste(indet$out, collapse = "\n"))
  missing <- run_script("judge_retime_interval.R", c(base, rep("2500", 10), "none"))
  expect_identical(missing$status, 3L, info = paste(missing$out, collapse = "\n"))
  short <- run_script("judge_retime_interval.R", c(base, rep("1500", 8)))
  expect_identical(short$status, 3L, info = paste(short$out, collapse = "\n"))
  usage <- run_script("judge_retime_interval.R", c("--limit", "2000"))
  expect_identical(usage$status, 2L, info = paste(usage$out, collapse = "\n"))
  nonsense <- run_script("judge_retime_interval.R", c("--limit", "abc", "--n", "11", "--lo", "3", "--hi", "9", "1"))
  expect_identical(nonsense$status, 2L, info = paste(nonsense$out, collapse = "\n"))
})

test_that("the wrapper has no way to skip or loosen a guard: unknown options and a run count are usage errors, and it reads no environment variable", {
  r1 <- run_script("retime_dashboard.R", c("--kind", "first", "--runs", "3"))
  expect_identical(r1$status, 2L, info = paste(r1$out, collapse = "\n"))
  r2 <- run_script("retime_dashboard.R", c("--kind", "first", "--no-guard"))
  expect_identical(r2$status, 2L, info = paste(r2$out, collapse = "\n"))
  r3 <- run_script("retime_dashboard.R", c("--kind", "repeat"))   # a repeat names its page
  expect_identical(r3$status, 2L, info = paste(r3$out, collapse = "\n"))
  r4 <- run_script("retime_dashboard.R", c("--kind", "first", "--page", "star"))   # a first batch is all three pages
  expect_identical(r4$status, 2L, info = paste(r4$out, collapse = "\n"))
  src <- readLines(retime_script("retime_dashboard.R"))
  expect_false(any(grepl("Sys.getenv|Sys.setenv", src)))
})
