testthat::local_edition(3)

# Plan 0052 (revised 2026-12-25, "Review round 1 and decisions"): the interval judge, the load and clean-tree guards, and the
# committed result table recomputed from the committed run log. Every test uses planted arrays, so a function that returns one
# fixed verdict (or ignores a guard) is red for the stated reason.

retime_node_ok <- function() nzchar(Sys.which("node"))
retime_rscript <- file.path(R.home("bin"), "Rscript")
retime_script <- function(name) file.path(project_root, "scripts", name)

# Two planted dashboard builds (a build is one source hash of the dashboard sources)
hash_a <- strrep("a", 64)
hash_b <- strrep("b", 64)
hash_c <- strrep("c", 64)
# one row of the batches that already count, with the build it belongs to
hash_row <- function(kind, page, verdict, hash) {
  data.frame(kind = kind, page = page, interval_verdict = verdict, source_hash = hash, stringsAsFactors = FALSE)
}
legacy_cols <- function(x) x[, setdiff(names(x), "source_hash"), drop = FALSE]   # a table as the file was before the source_hash column existed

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
})

test_that("the repeat boundary: x(6) exactly at the limit is not FAIL", {
  t_edge <- c(rep(500, 5), 2000, rep(2600, 15))   # x(6) = 2000, x(16) = 2600
  expect_identical(judge_retime_interval(t_edge, 2000, n = 21L, lo = 6L, hi = 16L)$verdict, "INDETERMINATE")
})

test_that("the repeat is decided by x(6) and x(16), not by x(3) and x(9): arrays where the two index pairs disagree", {
  # x(3) = 500 and x(9) = 2100 would give INDETERMINATE; x(6) = 2100 is over the limit, so the repeat gives FAIL
  over <- c(rep(500, 5), rep(2100, 16))
  expect_identical(judge_retime_interval(over, 2000, n = 21L, lo = 3L, hi = 9L)$verdict, "INDETERMINATE")
  expect_identical(judge_retime_interval(over, 2000, n = 21L, lo = 6L, hi = 16L)$verdict, "FAIL")
  # x(9) = 1500 would give PASS; x(16) = 2600 is over the limit, so the repeat gives INDETERMINATE
  under <- c(rep(1500, 10), rep(2600, 11))
  expect_identical(judge_retime_interval(under, 2000, n = 21L, lo = 3L, hi = 9L)$verdict, "PASS")
  expect_identical(judge_retime_interval(under, 2000, n = 21L, lo = 6L, hi = 16L)$verdict, "INDETERMINATE")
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
planted_log <- function(batch, page, ms, hash = hash_a) {
  data.frame(stage = "dashboard", run = sprintf("%s-r%d", batch, seq_along(ms)), step = paste0("page:", page),
             seconds_sum = ms / 1000, source_hash = hash, stringsAsFactors = FALSE)
}
# `source_hash` is the build the invocation started on (the column the attempts file gained on 2026-12-25, plan 0052 re-time revision)
planted_attempt <- function(kind, pages, attempt, decision, reason = "", batch = "", load1 = "2.5", cores = "12", tree_after = "",
                            source_hash = hash_a) {
  data.frame(utc = "2026-12-25T10:00:00Z", kind = kind, pages = pages, attempt = as.character(attempt), load1 = load1, cores = cores,
             per_core = "0.21", decision = decision, reason = reason, batch = batch,
             load_after = if (nzchar(batch)) "3.1" else "", tree_after = tree_after, source_hash = source_hash, stringsAsFactors = FALSE)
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

# ---- the rule of plan 0052: one first batch, one repeat, and the repeat only after an INDETERMINATE first verdict ---------------
prior_row <- function(kind, page, verdict) data.frame(kind = kind, page = page, interval_verdict = verdict, stringsAsFactors = FALSE)

test_that("retime_rule_allows: a first batch once per page; a repeat once, and only after an INDETERMINATE first verdict", {
  none <- prior_row("first", "star", "PASS")[0, ]
  expect_true(retime_rule_allows("first", "star", none)$allowed)
  no_first <- retime_rule_allows("repeat", "star", none)
  expect_false(no_first$allowed)
  expect_match(no_first$reason, "no first batch")
  indet <- prior_row("first", "star", "INDETERMINATE")
  expect_true(retime_rule_allows("repeat", "star", indet)$allowed)
  again <- retime_rule_allows("first", "star", indet)
  expect_false(again$allowed)
  expect_match(again$reason, "already")
  for (v in c("PASS", "FAIL")) {
    r <- retime_rule_allows("repeat", "star", prior_row("first", "star", v))
    expect_false(r$allowed, info = v)
    expect_match(r$reason, v, info = v)
    expect_match(r$reason, "never re-run", info = v)
  }
  used <- retime_rule_allows("repeat", "star", rbind(indet, prior_row("repeat", "star", "INDETERMINATE")))
  expect_false(used$allowed)
  expect_match(used$reason, "already used")
  # another page's batches say nothing about this page
  expect_false(retime_rule_allows("repeat", "star", prior_row("first", "sector", "INDETERMINATE"))$allowed)
  expect_true(retime_rule_allows("first", "star", prior_row("first", "sector", "INDETERMINATE"))$allowed)
  expect_error(retime_rule_allows("third", "star", none), "kind")
})

test_that("the table marks every batch beyond the allowed ones as not counting, and still shows its times", {
  p <- planted_inputs()   # first: sector PASS, star INDETERMINATE, signal FAIL; one repeat of star
  expect_identical(retime_table(p$log, p$attempts, planted_limits)$counts, rep("yes", 4))
  b3 <- "dashboard-timing-20261225T102000Z"   # a second repeat of star
  b4 <- "dashboard-timing-20261225T103000Z"   # a repeat of sector, whose first verdict was PASS
  b5 <- "dashboard-timing-20261225T104000Z"   # a second first batch
  log <- rbind(p$log, planted_log(b3, "star", rep(1500, 21)), planted_log(b4, "sector", rep(1500, 21)),
               planted_log(b5, "sector", rep(1500, 11)), planted_log(b5, "star", rep(1500, 11)), planted_log(b5, "signal", rep(1500, 11)))
  att <- rbind(p$attempts,
               planted_attempt("repeat", "star", 1, "START", batch = b3, tree_after = "clean"),
               planted_attempt("repeat", "sector", 1, "START", batch = b4, tree_after = "clean"),
               planted_attempt("first", "sector;star;signal", 1, "START", batch = b5, tree_after = "clean"))
  tab <- retime_table(log, att, planted_limits)
  expect_identical(nrow(tab), 4L + 1L + 1L + 3L)
  expect_identical(tab$counts[1:4], rep("yes", 4))
  expect_match(tab$counts[5], "^no: .*already used")                   # the second repeat of star
  expect_match(tab$counts[6], "^no: .*PASS.*never re-run")             # a repeat of a page whose first verdict was PASS
  expect_match(tab$counts[7:9], "^no: .*already")                      # a second first batch, for every page
  # the extra batches are listed with their own times, so nothing is hidden: they just do not count
  expect_identical(tab$interval_verdict[5:6], c("PASS", "PASS"))
  expect_identical(tab$n[5:6], c("21", "21"))
  # a repeat before any first batch does not count either, and does not spend the repeat that comes later
  early <- rbind(planted_attempt("repeat", "star", 1, "START", batch = "dashboard-timing-20261225T101000Z", tree_after = "clean"),
                 p$attempts[1, ])
  early_log <- rbind(planted_log("dashboard-timing-20261225T101000Z", "star", seq(1000, by = 100, length.out = 21)),
                     p$log[p$log$run %in% p$log$run[grepl("T100000Z", p$log$run)], ])
  te <- retime_table(early_log, early, planted_limits)
  expect_match(te$counts[1], "^no: .*no first batch")
  expect_identical(te$counts[2:4], rep("yes", 3))
})

test_that("the rule counts a gave-up or refused batch as begun: the 2026-12-25 pattern is within the rule, a further repeat is not", {
  refused <- function(kind, pages, reason) {
    do.call(rbind, lapply(1:3, function(k) planted_attempt(kind, pages, k, "REFUSED", reason = reason)))
  }
  bs <- "dashboard-timing-20261225T011400Z"
  bg <- "dashboard-timing-20261225T011456Z"
  att <- rbind(refused("first", "sector;star;signal", "the load average could not be read"),
               refused("repeat", "sector", "load per core 1.27 is above 1.00"),
               planted_attempt("repeat", "star", 1, "REFUSED", reason = "load per core 1.11 is above 1.00"),
               planted_attempt("repeat", "star", 2, "START", batch = bs, tree_after = "clean"),
               planted_attempt("repeat", "signal", 1, "START", batch = bg, tree_after = "clean"))
  log <- rbind(planted_log(bs, "star", seq(1149, by = 10, length.out = 21)), planted_log(bg, "signal", seq(1130, by = 10, length.out = 21)))
  tab <- retime_table(log, att, planted_limits)
  expect_identical(tab$page, c("sector", "star", "signal", "sector", "star", "signal"))
  expect_identical(tab$counts, rep("yes", 6))
  expect_identical(tab$interval_verdict, c("INDETERMINATE", "INDETERMINATE", "INDETERMINATE", "INDETERMINATE", "PASS", "PASS"))
  counting <- tab[tab$counts == "yes", ]
  expect_false(retime_rule_allows("repeat", "sector", counting)$allowed)   # Sector's one repeat is spent
  expect_false(retime_rule_allows("repeat", "star", counting)$allowed)
  expect_false(retime_rule_allows("first", "sector", counting)$allowed)    # the first batch was begun, though nothing was timed
})

test_that("a refusal by the rule is logged but is not a result and does not spend a batch", {
  p <- planted_inputs()
  disallowed <- planted_attempt("repeat", "signal", 0, "DISALLOWED", reason = "the first verdict was FAIL, which is never re-run")
  tab <- retime_table(p$log, rbind(p$attempts, disallowed), planted_limits)
  expect_identical(nrow(tab), 4L)
  expect_identical(tab$counts, rep("yes", 4))
  # a page whose first batch was INDETERMINATE can still repeat after a disallowed request for it
  att <- rbind(p$attempts[1, ], planted_attempt("repeat", "star", 0, "DISALLOWED", reason = "a made-up refusal"))
  expect_true(retime_rule_allows("repeat", "star", retime_table(p$log, att, planted_limits)[, c("kind", "page", "interval_verdict")])$allowed)
})

test_that("a listed batch whose runs are not in the run log is an INDETERMINATE row, not a missing one", {
  p <- planted_inputs()
  tab <- retime_table(p$log[!grepl("T100000Z", p$log$run) | p$log$step != "page:signal", ], p$attempts, planted_limits)
  expect_identical(tab$page[1:3], c("sector", "star", "signal"))
  expect_identical(tab$interval_verdict[3], "INDETERMINATE")
  expect_match(tab$reason[3], "not in the run log")
  expect_identical(tab$n[3], "0")
})

test_that("the committed result table equals the recomputation from the committed run log and attempts file", {
  skip_if(!retime_node_ok(), "node is not available")
  table_file <- file.path(project_root, "plans", "dashboard_retime_0052.csv")
  attempts_file <- file.path(project_root, "plans", "dashboard_retime_0052_attempts.csv")
  expect_true(file.exists(table_file))
  expect_true(file.exists(attempts_file))
  committed <- utils::read.csv(table_file, colClasses = "character", na.strings = character())
  fresh <- retime_table(read_run_log(file.path(project_root, "plans", "run_log.csv")),
                        retime_read_attempts(attempts_file), retime_limits(project_root),
                        retime_read_allowances(file.path(project_root, "plans", "dashboard_retime_0052_allowances.csv")))   # as the builder does
  expect_identical(committed, fresh)
  # two builds are recorded; the rule counts only the newest one, and no batch is left out for any other reason
  builds <- unique(committed$source_hash)
  expect_length(builds, 2L)
  first_build <- committed[committed$source_hash == builds[1], ]
  second_build <- committed[committed$source_hash == builds[2], ]
  expect_identical(first_build$counts, rep("no: earlier build", nrow(first_build)))
  expect_identical(second_build$counts, rep("yes", nrow(second_build)))
  # the first build (2026-12-25, early): Sector's first verdict is INDETERMINATE and its one repeat is spent, Star and Signal are PASS from
  # their repeat
  sector <- first_build[first_build$page == "sector", ]
  expect_identical(sector$kind, c("first", "repeat"))
  expect_identical(sector$interval_verdict, c("INDETERMINATE", "INDETERMINATE"))
  expect_false(retime_rule_allows("repeat", "sector", first_build[, c("kind", "page", "interval_verdict")])$allowed)
  expect_identical(first_build$interval_verdict[first_build$kind == "repeat" & first_build$page %in% c("star", "signal")], c("PASS", "PASS"))
  # the second build (2026-12-25, 22:57 local): one first batch, all three pages PASS, so no repeat was due or taken
  expect_identical(second_build$kind, rep("first", 3L))
  expect_identical(second_build$page, c("sector", "star", "signal"))
  expect_identical(second_build$interval_verdict, rep("PASS", 3L))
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
# Every child process gets a wall-clock limit (seconds); a run cut off by it is status 124.
RETIME_TEST_TIMEOUT_S <- 120

# The interval script only reads its arguments and writes nothing, so it runs from the project. The two scripts that write tracked
# files (the wrapper and the table builder) are refused here: they go only through run_retime_script() below.
run_script <- function(name, args) {
  if (name %in% c("retime_dashboard.R", "build_retime_table.R")) {
    stop("run ", name, " only through run_retime_script(): it runs a copy of the project in a throwaway folder", call. = FALSE)
  }
  out <- suppressWarnings(system2(retime_rscript, c("--vanilla", shQuote(retime_script(name)), args), stdout = TRUE, stderr = TRUE,
                                  timeout = RETIME_TEST_TIMEOUT_S))
  list(out = out, status = attr(out, "status") %||% 0L)
}

# The only way a test starts the wrapper or the table builder: in a throwaway copy of the project (config.R, R/, the one script and the
# limits file; NOT the harness, the recorder or the dashboard), with the attempts file, run log and table planted by the caller, under a
# timeout, and with git unable to see the real repository. A parser regression then gives a wrong exit code and writes nothing real.
run_retime_script <- function(script, args = character(), attempts = NULL, run_log = NULL, table = NULL, judge = NULL, allowances = NULL) {
  root <- tempfile("retime-safe-")
  dir.create(file.path(root, "plans"), recursive = TRUE)
  dir.create(file.path(root, "scripts"))
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  file.copy(file.path(project_root, "R"), root, recursive = TRUE)
  file.copy(file.path(project_root, "config.R"), root)
  file.copy(retime_script(script), file.path(root, "scripts"))
  if (is.null(judge)) {
    file.copy(retime_script("dashboard_timing_judge.mjs"), file.path(root, "scripts"))
  } else {
    writeLines(judge, file.path(root, "scripts", "dashboard_timing_judge.mjs"))
  }
  log_file <- file.path(root, "plans", "run_log.csv")
  full <- if (is.null(run_log)) {
    as.data.frame(stats::setNames(rep(list(character()), length(RUN_LOG_COLUMNS)), RUN_LOG_COLUMNS))
  } else {
    run_log
  }
  for (cn in setdiff(RUN_LOG_COLUMNS, names(full))) full[[cn]] <- NA
  utils::write.csv(full[, RUN_LOG_COLUMNS], log_file, row.names = FALSE, na = "")
  attempts_file <- file.path(root, "plans", "dashboard_retime_0052_attempts.csv")
  if (!is.null(attempts)) utils::write.csv(attempts[, RETIME_ATTEMPT_COLUMNS], attempts_file, row.names = FALSE, na = "")
  table_file <- file.path(root, "plans", "dashboard_retime_0052.csv")
  if (!is.null(table)) utils::write.csv(table, table_file, row.names = FALSE, na = "")
  if (!is.null(allowances)) {
    utils::write.csv(allowances, file.path(root, "plans", "dashboard_retime_0052_allowances.csv"), row.names = FALSE, na = "")
  }
  before <- unname(tools::md5sum(log_file))
  out <- suppressWarnings(system2(retime_rscript, c("--vanilla", shQuote(file.path(root, "scripts", script)), args),
                                  stdout = TRUE, stderr = TRUE, env = paste0("GIT_CEILING_DIRECTORIES=", dirname(root)),
                                  timeout = RETIME_TEST_TIMEOUT_S))
  list(out = paste(out, collapse = "\n"), status = attr(out, "status") %||% 0L,
       attempts = if (file.exists(attempts_file)) utils::read.csv(attempts_file, colClasses = "character", na.strings = character()) else NULL,
       log_unchanged = identical(before, unname(tools::md5sum(log_file))),
       table = if (file.exists(table_file)) utils::read.csv(table_file, colClasses = "character", na.strings = character()) else NULL)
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
  skip_if(!retime_node_ok(), "node is not available")
  r1 <- run_retime_script("retime_dashboard.R", c("--kind", "first", "--runs", "3"))
  expect_identical(r1$status, 2L, info = r1$out)
  r2 <- run_retime_script("retime_dashboard.R", c("--kind", "first", "--no-guard"))
  expect_identical(r2$status, 2L, info = r2$out)
  r3 <- run_retime_script("retime_dashboard.R", c("--kind", "repeat"))   # a repeat names its page
  expect_identical(r3$status, 2L, info = r3$out)
  r4 <- run_retime_script("retime_dashboard.R", c("--kind", "first", "--page", "star"))   # a first batch is all three pages
  expect_identical(r4$status, 2L, info = r4$out)
  for (r in list(r1, r2, r3, r4)) {
    expect_null(r$attempts)       # a usage error writes nothing
    expect_true(r$log_unchanged)
  }
  src <- readLines(retime_script("retime_dashboard.R"))
  expect_false(any(grepl("Sys.getenv|Sys.setenv", src)))
})

# ---- the wrapper enforces the rule it documents ----------------------------------------------------------------------------------
# The copy has no git repository and no harness: a request the rule allows goes on to the clean-tree check, finds the tree unreadable,
# and stops with exit 3 and one REFUSED row (nothing timed, nothing recorded). A request the rule refuses stops with exit 4 and one
# DISALLOWED row, before any guard.
only_first <- function() {
  p <- planted_inputs()
  list(log = p$log[grepl("T100000Z", p$log$run), ], attempts = p$attempts[1, ])   # first batch: sector PASS, star INDETERMINATE, signal FAIL
}

test_that("a repeat is refused (exit 4, logged, nothing timed) unless the page's first verdict is INDETERMINATE and no repeat was begun", {
  skip_if(!retime_node_ok(), "node is not available")
  f <- only_first()
  # no first batch at all
  none <- run_retime_script("retime_dashboard.R", c("--kind", "repeat", "--page", "star"))
  expect_identical(none$status, 4L, info = none$out)
  expect_match(none$out, "no first batch")
  expect_identical(none$attempts$decision, "DISALLOWED")
  expect_identical(none$attempts$kind, "repeat")
  expect_true(none$log_unchanged)
  # the first verdict was PASS or FAIL: it stands and is never re-run
  for (pg in c("sector", "signal")) {
    r <- run_retime_script("retime_dashboard.R", c("--kind", "repeat", "--page", pg), attempts = f$attempts, run_log = f$log)
    expect_identical(r$status, 4L, info = paste(pg, r$out))
    expect_match(r$out, "never re-run", info = pg)
    expect_identical(nrow(r$attempts), 2L, info = pg)
    expect_identical(r$attempts$decision, c("START", "DISALLOWED"), info = pg)
    expect_true(r$log_unchanged, info = pg)
  }
  # the one repeat was already begun
  p <- planted_inputs()
  used <- run_retime_script("retime_dashboard.R", c("--kind", "repeat", "--page", "star"), attempts = p$attempts, run_log = p$log)
  expect_identical(used$status, 4L, info = used$out)
  expect_match(used$out, "already used")
  expect_identical(used$attempts$decision, c("START", "START", "DISALLOWED"))
  expect_true(used$log_unchanged)
})

test_that("a second first batch is refused (exit 4); an allowed request goes on to the guards (here: the tree cannot be read, exit 3)", {
  skip_if(!retime_node_ok(), "node is not available")
  f <- only_first()
  again <- run_retime_script("retime_dashboard.R", c("--kind", "first"), attempts = f$attempts, run_log = f$log)
  expect_identical(again$status, 4L, info = again$out)
  expect_match(again$out, "already begun")
  expect_identical(again$attempts$decision, c("START", "DISALLOWED"))
  # allowed: the first batch of an empty history, and the one repeat of a page whose first verdict was INDETERMINATE
  fresh <- run_retime_script("retime_dashboard.R", c("--kind", "first"))
  expect_identical(fresh$status, 3L, info = fresh$out)
  expect_identical(fresh$attempts$decision, "REFUSED")
  expect_identical(fresh$attempts$attempt, "0")
  ok <- run_retime_script("retime_dashboard.R", c("--kind", "repeat", "--page", "star"), attempts = f$attempts, run_log = f$log)
  expect_identical(ok$status, 3L, info = ok$out)
  expect_identical(ok$attempts$decision, c("START", "REFUSED"))
  expect_true(ok$log_unchanged)
})

# ---- the owner-allowed further batch (plan 0052, "Owner decisions and one further Sector timing"): the allowance is a committed row ----
# `source_hash` is the build the allowance was given for; an allowance counts only at that hash
planted_allowance <- function(page = "sector", kind = "further", date = "2026-12-25",
                              authority = "owner decision 2026-12-25, plan 0052 revision", source_hash = hash_a) {
  data.frame(page = page, kind = kind, date = date, authority = authority, source_hash = source_hash, stringsAsFactors = FALSE)
}
# Sector as recorded on 2026-12-25: its first batch and its one repeat were each refused at every attempt, so both are begun and spent.
spent_sector <- function() {
  refused <- function(kind, pages) do.call(rbind, lapply(1:3, function(k) planted_attempt(kind, pages, k, "REFUSED", reason = "load per core 1.27 is above 1.00")))
  rbind(refused("first", "sector;star;signal"), refused("repeat", "sector"))
}
counting_of <- function(att, allowances = NULL) {
  tab <- retime_table(planted_log("x", "star", 1)[0, ], att, planted_limits, allowances)
  tab[startsWith(tab$counts, "yes"), c("kind", "page", "interval_verdict", "source_hash")]
}

test_that("a further batch is allowed once, only for the page named in a committed allowance row, and never without one", {
  counting <- counting_of(spent_sector())
  expect_false(retime_rule_allows("repeat", "sector", counting)$allowed)   # the written rule is spent: the control
  # without an allowance (none given, or an empty one) the further batch is refused, with its reason
  none <- retime_rule_allows("further", "sector", counting)
  expect_false(none$allowed)
  expect_match(none$reason, "no owner allowance")
  expect_false(retime_rule_allows("further", "sector", counting, planted_allowance()[0, ])$allowed)
  # with the row, exactly one
  one <- retime_rule_allows("further", "sector", counting, planted_allowance())
  expect_true(one$allowed)
  begun <- rbind(counting, hash_row("further", "sector", "INDETERMINATE", hash_a))
  second <- retime_rule_allows("further", "sector", begun, planted_allowance())
  expect_false(second$allowed)
  expect_match(second$reason, "already begun")
  # the same row twice does not widen it
  twice <- rbind(planted_allowance(), planted_allowance())
  expect_true(retime_rule_allows("further", "sector", counting, twice)$allowed)
  expect_false(retime_rule_allows("further", "sector", begun, twice)$allowed)
  # an allowance for another page, or of another kind, allows nothing for this page
  expect_false(retime_rule_allows("further", "sector", counting, planted_allowance(page = "star"))$allowed)
  expect_false(retime_rule_allows("further", "sector", counting, planted_allowance(kind = "repeat"))$allowed)
  # an allowance never reopens the written rule's own kinds
  expect_false(retime_rule_allows("repeat", "sector", counting, planted_allowance())$allowed)
  expect_false(retime_rule_allows("first", "sector", counting, planted_allowance())$allowed)
  # malformed allowances are an error, not a quiet allow
  expect_error(retime_rule_allows("further", "sector", counting, data.frame(page = "sector")), "allowance")
})

test_that("the further batch has the repeat's size and order statistics, judged by the same judge", {
  expect_identical(unlist(RETIME_BATCHES$further), unlist(RETIME_BATCHES$`repeat`))
  expect_identical(retime_page_verdict("further", rep(1500, 21), 5000, "clean")$verdict, "PASS")
  expect_identical(retime_page_verdict("further", rep(1500, 11), 5000, "clean")$verdict, "INDETERMINATE")
  expect_identical(retime_page_verdict("further", rep(6000, 21), 5000, "clean")$verdict, "FAIL")
})

test_that("the table marks the further batch as an owner-allowed attempt, lists an extra one as not counting, and takes the page's final verdict from it", {
  bf <- "dashboard-timing-20261225T120000Z"
  att <- rbind(spent_sector(), planted_attempt("further", "sector", 1, "START", batch = bf, tree_after = "clean"))
  log <- planted_log(bf, "sector", seq(1100, by = 50, length.out = 21))
  tab <- retime_table(log, att, planted_limits, planted_allowance())
  expect_identical(tab$kind, c("first", "first", "first", "repeat", "further"))
  expect_identical(tab$counts[1:4], rep("yes", 4))                       # the earlier rows classify exactly as before
  expect_identical(tab$counts[5], "yes: owner-allowed further attempt")  # not the plain "yes"
  expect_identical(tab$interval_verdict[5], "PASS")
  expect_identical(tab$n[5], "21")
  expect_identical(tab$lo_index[5], "6")
  expect_identical(tab$hi_index[5], "16")
  # the page's final verdict is the further batch's, the other pages keep the verdict of their last counting batch
  fv <- retime_final_verdicts(tab)
  expect_identical(fv$verdict[fv$page == "sector"], "PASS")
  expect_identical(fv$kind[fv$page == "sector"], "further")
  expect_identical(fv$verdict[fv$page == "star"], "INDETERMINATE")
  expect_identical(fv$kind[fv$page == "star"], "first")
  # without the allowance the same batch is listed with its own times but does not count, and the final verdict stays INDETERMINATE
  bare <- retime_table(log, att, planted_limits)
  expect_match(bare$counts[5], "^no: .*no owner allowance")
  expect_identical(bare$interval_verdict[5], "PASS")
  expect_identical(retime_final_verdicts(bare)$verdict[retime_final_verdicts(bare)$page == "sector"], "INDETERMINATE")
  # a second further batch is listed and does not count, and cannot improve the final verdict
  bg <- "dashboard-timing-20261225T121000Z"
  twice <- retime_table(rbind(log, planted_log(bg, "sector", rep(1000, 21))),
                        rbind(att, planted_attempt("further", "sector", 1, "START", batch = bg, tree_after = "clean")),
                        planted_limits, planted_allowance())
  expect_match(twice$counts[6], "^no: .*already begun")
  expect_identical(retime_final_verdicts(twice)$kind[retime_final_verdicts(twice)$page == "sector"], "further")
  # a further batch that was refused at every attempt is its own final verdict, recorded as such
  gave_up <- retime_table(log[0, ], rbind(spent_sector(), do.call(rbind, lapply(1:3, function(k)
    planted_attempt("further", "sector", k, "REFUSED", reason = "load per core 1.30 is above 1.00")))), planted_limits, planted_allowance())
  expect_identical(gave_up$reason[5], "machine busy")
  expect_identical(gave_up$counts[5], "yes: owner-allowed further attempt")
  expect_identical(retime_final_verdicts(gave_up)$verdict[retime_final_verdicts(gave_up)$page == "sector"], "INDETERMINATE")
})

test_that("the committed allowance is one dated row for the Sector page, read back exactly", {
  f <- file.path(project_root, "plans", "dashboard_retime_0052_allowances.csv")
  expect_true(file.exists(f))
  a <- retime_read_allowances(f)
  expect_identical(names(a), RETIME_ALLOWANCE_COLUMNS)
  expect_identical(nrow(a), 1L)
  expect_identical(a$page, "sector")
  expect_identical(a$kind, "further")
  expect_identical(a$date, "2026-12-25")
  expect_match(a$authority, "owner decision 2026-12-25")
  expect_identical(nrow(retime_read_allowances(file.path(tempdir(), "no-such-allowances.csv"))), 0L)   # absent file: no allowance
})

test_that("the wrapper refuses a further batch without the committed row (exit 4), and with it goes on to the guards; a second is refused", {
  skip_if(!retime_node_ok(), "node is not available")
  att <- spent_sector()
  no_row <- run_retime_script("retime_dashboard.R", c("--kind", "further", "--page", "sector"), attempts = att)
  expect_identical(no_row$status, 4L, info = no_row$out)
  expect_match(no_row$out, "no owner allowance")
  expect_identical(tail(no_row$attempts$decision, 1), "DISALLOWED")
  expect_true(no_row$log_unchanged)
  other <- run_retime_script("retime_dashboard.R", c("--kind", "further", "--page", "sector"), attempts = att, allowances = planted_allowance(page = "star"))
  expect_identical(other$status, 4L, info = other$out)
  # with the row: allowed, so it reaches the tree check, which cannot read a tree in the throwaway copy (exit 3, one REFUSED row, nothing timed)
  ok <- run_retime_script("retime_dashboard.R", c("--kind", "further", "--page", "sector"), attempts = att, allowances = planted_allowance())
  expect_identical(ok$status, 3L, info = ok$out)
  expect_identical(tail(ok$attempts$decision, 1), "REFUSED")
  expect_identical(tail(ok$attempts$attempt, 1), "0")
  expect_true(ok$log_unchanged)
  # the refused start of the further batch is the batch begun: a second request is refused
  again <- run_retime_script("retime_dashboard.R", c("--kind", "further", "--page", "sector"), attempts = ok$attempts, allowances = planted_allowance())
  expect_identical(again$status, 4L, info = again$out)
  expect_match(again$out, "already begun")
  # a further batch names its page, and has no way to be a first batch of all pages
  usage <- run_retime_script("retime_dashboard.R", c("--kind", "further"), allowances = planted_allowance())
  expect_identical(usage$status, 2L, info = usage$out)
})

# ---- code-review fixes on the further batch: one build for the three pages, every page judged, the builder, the precheck -----------
# Star and Signal timed at `hash` (both PASS), Sector's first batch INDETERMINATE and its one repeat refused at every attempt (spent), as on 2026-12-25
timed_others <- function(hash = hash_a) {
  b1 <- "dashboard-timing-20261225T010000Z"
  list(
    log = rbind(planted_log(b1, "sector", c(rep(1000, 5), rep(6000, 6)), hash), planted_log(b1, "star", rep(1500, 11), hash),
                planted_log(b1, "signal", rep(1500, 11), hash)),
    attempts = rbind(planted_attempt("first", "sector;star;signal", 1, "START", batch = b1, tree_after = "clean", source_hash = hash),
                     do.call(rbind, lapply(1:3, function(k) planted_attempt("repeat", "sector", k, "REFUSED", reason = "load per core 1.27 is above 1.00",
                                                                           source_hash = hash))))
  )
}
further_at <- function(hash, times = rep(1500, 21)) {
  bf <- "dashboard-timing-20261225T120000Z"
  list(log = planted_log(bf, "sector", times, hash),
       attempts = planted_attempt("further", "sector", 1, "START", batch = bf, tree_after = "clean", source_hash = hash))
}
table_with_further <- function(hash) {
  o <- timed_others(hash_a)
  f <- further_at(hash)
  retime_table(rbind(o$log, f$log), rbind(o$attempts, f$attempts), planted_limits, planted_allowance())
}

test_that("the three pages' verdicts are combined only at one source hash: the final verdicts carry it, the overall outcome checks it", {
  fv <- retime_final_verdicts(table_with_further(hash_a))
  expect_identical(fv$page, RETIME_PAGES)
  expect_identical(fv$verdict, rep("PASS", 3))
  expect_identical(fv$source_hash, rep(hash_a, 3))
  expect_identical(retime_overall_outcome(fv), "met for this build")
  # every verdict is PASS, but Sector was timed on other sources than Star and Signal. CHANGED 2026-12-25 (build-scoped rule): the table can no
  # longer produce this mix, because only batches of the current build count, so the mixed final verdicts are written out directly here
  fm <- fv
  fm$source_hash <- c(hash_b, hash_a, hash_a)
  expect_identical(fm$verdict, rep("PASS", 3))
  expect_identical(retime_overall_outcome(fm), "not met for this build: verdicts come from different builds")
  # one batch that recorded two hashes is two builds too (the table joins them with ";")
  two <- fv
  two$source_hash[2] <- paste(hash_a, hash_b, sep = ";")
  expect_match(retime_overall_outcome(two), "different builds")
  # the other outcomes, each at one hash
  fail <- fv
  fail$verdict[1] <- "FAIL"
  expect_identical(retime_overall_outcome(fail), "not met for this build: a page is FAIL")
  indet <- fv
  indet$verdict[1] <- "INDETERMINATE"
  expect_identical(retime_overall_outcome(indet), "not met for this build: a page is INDETERMINATE")
  unknown <- fv
  unknown$source_hash[2] <- ""
  expect_match(retime_overall_outcome(unknown), "^not met for this build: no source hash")
})

test_that("a page with no row in the table has the final verdict INDETERMINATE; an empty table gives one for each page", {
  empty <- retime_table(planted_log("x", "star", 1)[0, ], planted_attempt("first", "sector", 1, "START")[0, ], planted_limits)
  fe <- retime_final_verdicts(empty)
  expect_identical(fe$page, RETIME_PAGES)
  expect_identical(fe$verdict, rep("INDETERMINATE", 3))
  expect_identical(fe$kind, rep("", 3))
  # only Sector has a counting PASS: Star and Signal have no row, so an all-PASS test must not hold
  f <- further_at(hash_a)
  fs <- retime_final_verdicts(retime_table(f$log, f$attempts, planted_limits, planted_allowance()))
  expect_identical(fs$verdict, c("PASS", "INDETERMINATE", "INDETERMINATE"))
  expect_false(identical(retime_overall_outcome(fs), "met for this build"))
})

test_that("a second further batch that is fast cannot improve a first further batch that was INDETERMINATE", {
  b1 <- "dashboard-timing-20261225T120000Z"
  b2 <- "dashboard-timing-20261225T121000Z"
  straddle <- c(rep(1000, 10), rep(6000, 11))   # x(6) = 1000 is under the limit of 5000, x(16) = 6000 is over it
  log <- rbind(planted_log(b1, "sector", straddle), planted_log(b2, "sector", rep(1000, 21)))
  att <- rbind(spent_sector(), planted_attempt("further", "sector", 1, "START", batch = b1, tree_after = "clean"),
               planted_attempt("further", "sector", 1, "START", batch = b2, tree_after = "clean"))
  tab <- retime_table(log, att, planted_limits, planted_allowance())
  expect_identical(tab$interval_verdict[5:6], c("INDETERMINATE", "PASS"))
  expect_match(tab$counts[6], "^no: .*already begun")
  fv <- retime_final_verdicts(tab)
  expect_identical(fv$verdict[fv$page == "sector"], "INDETERMINATE")   # the extra batch's PASS does not replace the counting one
  expect_identical(fv$kind[fv$page == "sector"], "further")
})

test_that("the table builder reads the allowance file: with the row the further batch is an owner-allowed attempt, without it it does not count", {
  skip_if(!retime_node_ok(), "node is not available")
  bf <- "dashboard-timing-20261225T120000Z"
  att <- rbind(spent_sector(), planted_attempt("further", "sector", 1, "START", batch = bf, tree_after = "clean"))
  sector21 <- planted_log(bf, "sector", seq(1100, by = 50, length.out = 21))
  with <- run_retime_script("build_retime_table.R", attempts = att, run_log = sector21, allowances = planted_allowance())
  expect_identical(with$status, 0L, info = with$out)
  expect_identical(nrow(with$table), 5L)
  expect_identical(with$table$counts[5], "yes: owner-allowed further attempt")
  without <- run_retime_script("build_retime_table.R", attempts = att, run_log = sector21)
  expect_identical(without$status, 0L, info = without$out)
  expect_match(without$table$counts[5], "^no: .*no owner allowance")
})

test_that("a further batch is timed only on the build the other pages were timed on", {
  o <- timed_others(hash_a)
  tab <- retime_table(o$log, o$attempts, planted_limits, planted_allowance())
  expect_true(retime_same_build("sector", tab, hash_a)$same)
  moved <- retime_same_build("sector", tab, hash_b)
  expect_false(moved$same)
  expect_match(moved$reason, "not the sources")
  for (bad in list(NA_character_, "", NULL, 5)) {
    r <- retime_same_build("sector", tab, bad)
    expect_false(r$same, info = deparse(bad))
    expect_match(r$reason, "could not be read", info = deparse(bad))
  }
  # CHANGED 2026-12-25 (build-scoped rule): Signal's batch is of another build than the table's newest one, so it is listed as an earlier
  # build and does not count; the other pages' final verdicts are Star's alone, at hash_a. (Before, "Star and Signal on two builds" gave no
  # match for either hash; two counting builds can no longer exist in one table.)
  split <- o$log
  split$source_hash[split$step == "page:signal"] <- hash_b
  tab_split <- retime_table(split, o$attempts, planted_limits, planted_allowance())
  # CHANGED again 2026-12-25 (review 2, start-hash charging): the batch STARTED at hash_a, so Signal's row is charged at hash_a and counts
  # there; its run-log hash is another, so its cell lists both ("a;b") and reads as two builds: the three pages are never one build, and a
  # further batch is shown to be on no build the other pages were timed on.
  expect_identical(tab_split$source_hash[tab_split$page == "signal"], paste(hash_a, hash_b, sep = ";"))
  expect_identical(tab_split$counts[tab_split$page == "signal"], "yes")
  expect_false(retime_same_build("sector", tab_split, hash_a)$same)
  expect_false(retime_same_build("sector", tab_split, hash_b)$same)
  # nothing was ever timed for the other pages (only refusals): there is no build to mix with
  none <- retime_table(planted_log("x", "star", 1)[0, ], spent_sector(), planted_limits, planted_allowance())
  expect_true(retime_same_build("sector", none, NA_character_)$same)
})

test_that("a request refused because the sources moved is listed in the attempts file but is no batch, spends nothing and is in no result", {
  o <- timed_others(hash_a)
  moved <- planted_attempt("further", "sector", 0, "SOURCE_MOVED", reason = "the dashboard sources are not the sources the other pages were timed on")
  tab <- retime_table(o$log, rbind(o$attempts, moved), planted_limits, planted_allowance())
  expect_identical(nrow(tab), 4L)
  expect_identical(tab$counts, rep("yes", 4))
  counting <- tab[startsWith(tab$counts, "yes"), c("kind", "page", "interval_verdict")]
  expect_true(retime_rule_allows("further", "sector", counting, planted_allowance())$allowed)   # the one attempt is still unspent
})

test_that("the wrapper refuses a further batch on other sources than the other pages' (exit 5, one labelled row, nothing timed, the attempt unspent)", {
  skip_if(!retime_node_ok(), "node is not available")
  o <- timed_others(hash_a)
  args <- c("--kind", "further", "--page", "sector")
  # the throwaway copy has no dashboard sources, so their hash cannot be read: it cannot be shown to match the recorded one
  r <- run_retime_script("retime_dashboard.R", args, attempts = o$attempts, run_log = o$log, allowances = planted_allowance())
  expect_identical(r$status, 5L, info = r$out)
  expect_match(r$out, "unspent")
  expect_identical(nrow(r$attempts), nrow(o$attempts) + 1L)
  expect_identical(tail(r$attempts$decision, 1), "SOURCE_MOVED")
  expect_true(r$log_unchanged)
  # nothing was spent: a second request is refused for the same reason, not as "already begun" (exit 4)
  again <- run_retime_script("retime_dashboard.R", args, attempts = r$attempts, run_log = o$log, allowances = planted_allowance())
  expect_identical(again$status, 5L, info = again$out)
  # a repeat is not a further batch: the rule's own answer (exit 4) is unchanged by the build check
  rep_req <- run_retime_script("retime_dashboard.R", c("--kind", "repeat", "--page", "sector"), attempts = o$attempts, run_log = o$log)
  expect_identical(rep_req$status, 4L, info = rep_req$out)
})

test_that("the precheck reads the load once and says whether it is at or under the guard's limit: exit 0 quiet, 1 busy, 3 could not read", {
  limit <- RETIME_LOAD_MAX_PER_CORE
  quiet <- retime_precheck(function() 0.5 * limit * 12, function() 12L)
  expect_identical(quiet$status, 0L)
  expect_match(quiet$line, "at or under")
  edge <- retime_precheck(function() limit * 12, function() 12L)   # exactly at the limit starts, as the guard does
  expect_identical(edge$status, 0L)
  busy <- retime_precheck(function() 1.5 * limit * 12, function() 12L)
  expect_identical(busy$status, 1L)
  expect_match(busy$line, "above")
  for (bad in list(function() NA_real_, function() cli::cli_abort("no uptime here"), function() "9")) {
    r <- retime_precheck(bad, function() 12L)
    expect_identical(r$status, 3L)
    expect_match(r$line, "could not")
  }
  expect_identical(retime_precheck(function() 1, function() NA_integer_)$status, 3L)
})

test_that("the wrapper's precheck starts nothing and writes nothing, and takes no other option", {
  skip_if(!retime_node_ok(), "node is not available")
  o <- timed_others(hash_a)
  r <- run_retime_script("retime_dashboard.R", "--precheck", attempts = o$attempts, run_log = o$log, allowances = planted_allowance())
  expect_true(r$status %in% c(0L, 1L, 3L), info = r$out)   # the machine decides which; the reading itself is tested above
  # a working precheck is told from a crash: a crash exits 3 too, but prints the wrapper's "unexpected error" line, not the load line
  expect_false(grepl("unexpected error", r$out, fixed = TRUE), info = r$out)
  expect_match(r$out, "(^|\n)load ([0-9.]+ on [0-9]+ cores = [0-9.]+ per core, (at or under|above) the guard's limit of [0-9.]+ per core|could not be judged: )", info = r$out)
  if (r$status == 3L) expect_match(r$out, "load could not be judged", info = r$out)
  expect_identical(nrow(r$attempts), nrow(o$attempts))      # no attempt row
  expect_true(r$log_unchanged)
  expect_null(r$table)
  mixed <- run_retime_script("retime_dashboard.R", c("--precheck", "--kind", "first"))
  expect_identical(mixed$status, 2L, info = mixed$out)
  expect_null(mixed$attempts)
})

# ---- the re-time of all three pages on the current build (plan 0052, owner decision 2026-12-25) -----------------------------------
# A round is one build: batches of another source hash neither count for nor against the current build.
test_that("the rule counts only the current build's batches: a first batch at a new build is allowed, a second at the same build is not", {
  old <- hash_row("first", "star", "PASS", hash_a)
  expect_true(retime_rule_allows("first", "star", old, build = hash_b)$allowed)        # an older build has one: still allowed here
  expect_false(retime_rule_allows("first", "star", old, build = hash_a)$allowed)       # the same build: refused, as before
  both <- rbind(old, hash_row("first", "star", "PASS", hash_b))
  expect_false(retime_rule_allows("first", "star", both, build = hash_b)$allowed)      # a second first batch at the new hash
  expect_match(retime_rule_allows("first", "star", both, build = hash_b)$reason, "already begun")
  # a repeat: the old build's INDETERMINATE first verdict opens nothing at the new build, and its spent repeat spends nothing there
  ind_a <- hash_row("first", "star", "INDETERMINATE", hash_a)
  expect_true(retime_rule_allows("repeat", "star", ind_a, build = hash_a)$allowed)
  no_first <- retime_rule_allows("repeat", "star", ind_a, build = hash_b)
  expect_false(no_first$allowed)
  expect_match(no_first$reason, "no first batch")
  spent_a <- rbind(ind_a, hash_row("repeat", "star", "INDETERMINATE", hash_a))
  expect_false(retime_rule_allows("repeat", "star", spent_a, build = hash_a)$allowed)
  new_first <- rbind(spent_a, hash_row("first", "star", "INDETERMINATE", hash_b))
  expect_true(retime_rule_allows("repeat", "star", new_first, build = hash_b)$allowed)
  # a PASS at the old build never blocks the new one, and a PASS at the new one is never re-run
  expect_false(retime_rule_allows("repeat", "star", rbind(old, hash_row("first", "star", "PASS", hash_b)), build = hash_b)$allowed)
  # the named case: an older build's PASS first verdict, the current build's first INDETERMINATE: a repeat at the current build is allowed
  pass_then_ind <- rbind(hash_row("first", "star", "PASS", hash_a), hash_row("first", "star", "INDETERMINATE", hash_b))
  expect_true(retime_rule_allows("repeat", "star", pass_then_ind, build = hash_b)$allowed)
  # the mirror: an older build's INDETERMINATE, the current build's first PASS: a repeat at the current build is refused
  ind_then_pass <- rbind(hash_row("first", "star", "INDETERMINATE", hash_a), hash_row("first", "star", "PASS", hash_b))
  expect_false(retime_rule_allows("repeat", "star", ind_then_pass, build = hash_b)$allowed)
  # a batch whose build is unknown counts at every build (it can only spend, never grant)
  expect_false(retime_rule_allows("first", "star", hash_row("first", "star", "PASS", ""), build = hash_b)$allowed)
  # no build given: no scoping (the rule as before)
  expect_false(retime_rule_allows("first", "star", old)$allowed)
  # a build without a hash column in `prior`, and a build that is not one hash, are errors
  expect_error(retime_rule_allows("first", "star", prior_row("first", "star", "PASS"), build = hash_a), "source_hash")
  expect_error(retime_rule_allows("first", "star", old, build = NA_character_), "build")
})

test_that("an allowance counts only at the build it was given for; one for no build, or for another, grants nothing", {
  counting <- counting_of(spent_sector())
  al <- planted_allowance()   # given for hash_a
  expect_true(retime_rule_allows("further", "sector", counting, al, build = hash_a)$allowed)
  other <- retime_rule_allows("further", "sector", counting, al, build = hash_b)
  expect_false(other$allowed)
  expect_match(other$reason, "another build")
  expect_false(retime_rule_allows("further", "sector", counting, planted_allowance(source_hash = ""), build = hash_a)$allowed)
  # a file from before the column is malformed, not a quiet allow
  expect_error(retime_rule_allows("further", "sector", counting, legacy_cols(planted_allowance()), build = hash_a), "allowance")
  expect_true("source_hash" %in% RETIME_ALLOWANCE_COLUMNS)
})

test_that("the table shows the build of every batch, marks an earlier build 'no: earlier build', and a round at a new build counts afresh", {
  o <- timed_others(hash_a)   # sector first INDETERMINATE, star PASS, signal PASS, sector repeat refused at every attempt (spent)
  tab_old <- retime_table(o$log, o$attempts, planted_limits, planted_allowance())
  expect_identical(tab_old$source_hash, rep(hash_a, 4))   # the refused row too: it carries the build its invocation started on
  expect_identical(tab_old$counts, rep("yes", 4))
  bn <- "dashboard-timing-20261226T100000Z"
  br <- "dashboard-timing-20261226T101000Z"
  new_log <- rbind(planted_log(bn, "sector", c(rep(1000, 5), rep(6000, 6)), hash_b), planted_log(bn, "star", rep(1500, 11), hash_b),
                   planted_log(bn, "signal", rep(1500, 11), hash_b), planted_log(br, "sector", rep(1500, 21), hash_b))
  new_att <- rbind(planted_attempt("first", "sector;star;signal", 1, "START", batch = bn, tree_after = "clean", source_hash = hash_b),
                   planted_attempt("repeat", "sector", 1, "START", batch = br, tree_after = "clean", source_hash = hash_b))
  tab <- retime_table(rbind(o$log, new_log), rbind(o$attempts, new_att), planted_limits, planted_allowance())
  expect_identical(nrow(tab), 8L)
  expect_identical(tab$source_hash, c(rep(hash_a, 4), rep(hash_b, 4)))
  expect_identical(tab$counts[1:4], rep("no: earlier build", 4))
  expect_identical(tab$interval_verdict[1:4], c("INDETERMINATE", "PASS", "PASS", "INDETERMINATE"))   # listed with their own verdicts
  # the repeat of the new build is allowed although the earlier build's repeat of Sector was spent
  expect_identical(tab$counts[5:8], rep("yes", 4))
  fv <- retime_final_verdicts(tab)
  expect_identical(fv$verdict, rep("PASS", 3))
  expect_identical(fv$kind, c("repeat", "first", "first"))
  expect_identical(fv$source_hash, rep(hash_b, 3))
  expect_identical(retime_overall_outcome(fv), "met for this build")
  # the same build's second first batch and second repeat are listed and do not count
  bx <- "dashboard-timing-20261226T102000Z"
  by <- "dashboard-timing-20261226T103000Z"
  extra_log <- rbind(new_log, planted_log(bx, "sector", rep(1500, 11), hash_b), planted_log(by, "sector", rep(1500, 21), hash_b))
  extra_att <- rbind(new_att, planted_attempt("first", "sector;star;signal", 1, "START", batch = bx, tree_after = "clean", source_hash = hash_b),
                     planted_attempt("repeat", "sector", 1, "START", batch = by, tree_after = "clean", source_hash = hash_b))
  tx <- retime_table(rbind(o$log, extra_log), rbind(o$attempts, extra_att), planted_limits, planted_allowance())
  expect_match(tx$counts[9:11], "^no: .*already begun")
  expect_match(tx$counts[12], "^no: .*already used")
  # a round refused at every attempt is that build's final outcome: INDETERMINATE, and the earlier build's PASS is not a second chance
  busy <- do.call(rbind, lapply(1:3, function(k) planted_attempt("first", "sector;star;signal", k, "REFUSED",
                                                                reason = "load per core 1.30 is above 1.00", source_hash = hash_b)))
  tb <- retime_table(o$log, rbind(o$attempts, busy), planted_limits, planted_allowance())
  expect_identical(tb$counts, c(rep("no: earlier build", 4), rep("yes", 3)))
  fb <- retime_final_verdicts(tb)
  expect_identical(fb$verdict, rep("INDETERMINATE", 3))
  expect_identical(fb$source_hash, rep(hash_b, 3))
  expect_identical(retime_overall_outcome(fb), "not met for this build: a page is INDETERMINATE")
})

test_that("the final verdicts are those of the current build, or of the build passed in; a build with nothing counting gives INDETERMINATE", {
  o <- timed_others(hash_a)
  tab <- retime_table(o$log, o$attempts, planted_limits, planted_allowance())
  expect_identical(retime_final_verdicts(tab), retime_final_verdicts(tab, build = hash_a))
  none <- retime_final_verdicts(tab, build = hash_b)
  expect_identical(none$verdict, rep("INDETERMINATE", 3))
  expect_identical(none$kind, rep("", 3))
  expect_identical(none$source_hash, rep("", 3))
})

test_that("an attempts file from before the source_hash column: a batch that ran takes its run-log hash, a refused row the next batch's, else the previous", {
  bs <- "dashboard-timing-20261225T011400Z"
  bg <- "dashboard-timing-20261225T011456Z"
  refused <- function(kind, pages, k) planted_attempt(kind, pages, k, "REFUSED", reason = "load per core 1.27 is above 1.00", source_hash = "")
  full <- rbind(refused("first", "sector;star;signal", 1), refused("first", "sector;star;signal", 2), refused("first", "sector;star;signal", 3),
                refused("repeat", "sector", 1), refused("repeat", "sector", 2), refused("repeat", "sector", 3), refused("repeat", "star", 1),
                planted_attempt("repeat", "star", 2, "START", batch = bs, tree_after = "clean", source_hash = ""),
                planted_attempt("repeat", "signal", 1, "START", batch = bg, tree_after = "clean", source_hash = ""))
  legacy <- legacy_cols(full)
  log <- rbind(planted_log(bs, "star", seq(1149, by = 10, length.out = 21), hash_b), planted_log(bg, "signal", seq(1130, by = 10, length.out = 21), hash_b))
  m <- retime_migrate_attempts(legacy, log)
  expect_identical(names(m), RETIME_ATTEMPT_COLUMNS)
  expect_identical(m$source_hash, rep(hash_b, 9))
  expect_identical(as.list(legacy_cols(m)), as.list(legacy))   # no existing value is edited, only the column is added
  # a refused row takes the NEXT batch's build; after the last batch it takes the previous one's
  two <- rbind(full[7, ], full[8, ], full[7, ], full[9, ], full[7, ])
  two$batch[4] <- "b-second"
  lg <- rbind(planted_log(bs, "star", rep(1500, 21), hash_a), planted_log("b-second", "signal", rep(1500, 21), hash_b))
  two$batch[2] <- bs
  mm <- retime_migrate_attempts(legacy_cols(two), lg)
  expect_identical(mm$source_hash, c(hash_a, hash_a, hash_b, hash_b, hash_b))
  # a row that already carries a hash keeps it; nothing known anywhere gives an empty hash, not a guess
  kept <- two
  kept$source_hash[1] <- hash_c
  expect_identical(retime_migrate_attempts(kept, lg)$source_hash[1], hash_c)
  expect_identical(retime_migrate_attempts(legacy_cols(full[1:3, ]), log)$source_hash, rep("", 3))
})

test_that("appending to an attempts file from before the column adds the column first and keeps every existing value", {
  bs <- "dashboard-timing-20261225T011400Z"
  full <- rbind(planted_attempt("repeat", "star", 1, "REFUSED", reason = "load per core 1.11 is above 1.00", source_hash = ""),
                planted_attempt("repeat", "star", 2, "START", batch = bs, tree_after = "clean", source_hash = ""))
  legacy <- legacy_cols(full)
  log <- planted_log(bs, "star", seq(1149, by = 10, length.out = 21), hash_b)
  f <- tempfile(fileext = ".csv")
  on.exit(unlink(f), add = TRUE)
  utils::write.table(legacy, f, sep = ",", row.names = FALSE, quote = TRUE, qmethod = "double", na = "")
  att <- data.frame(attempt = 1L, load1 = 2.5, cores = 12, per_core = 0.21, decision = "REFUSED", reason = "x", stringsAsFactors = FALSE)
  new <- retime_attempt_rows("first", RETIME_PAGES, att, "2026-12-26T10:00:00Z", source_hash = hash_c)
  retime_append_attempts(f, new, log)
  back <- retime_read_attempts(f)
  expect_identical(names(back), RETIME_ATTEMPT_COLUMNS)
  expect_identical(back$source_hash, c(hash_b, hash_b, hash_c))
  expect_identical(as.list(legacy_cols(back)[1:2, ]), as.list(legacy_cols(retime_migrate_attempts(legacy, log))[1:2, ]))
  # a file that already has the column is appended to as it is: an empty hash stays empty (the hash could not be read), nothing is inferred
  new_empty <- retime_attempt_rows("first", RETIME_PAGES, att, "2026-12-26T11:00:00Z", source_hash = NA_character_)
  retime_append_attempts(f, new_empty, log)
  expect_identical(retime_read_attempts(f)$source_hash, c(hash_b, hash_b, hash_c, ""))
  # no file yet: it is created with the header
  g <- tempfile(fileext = ".csv")
  on.exit(unlink(g), add = TRUE)
  retime_append_attempts(g, new, log)
  expect_identical(names(retime_read_attempts(g)), RETIME_ATTEMPT_COLUMNS)
})

test_that("each row of the attempts file carries the build its invocation started on; an unreadable hash is an empty string", {
  a <- data.frame(attempt = 1:2, load1 = c(15, 3), cores = 12, per_core = c(1.25, 0.25), decision = c("REFUSED", "START"),
                  reason = c("load per core 1.25 is above 1.00", ""), stringsAsFactors = FALSE)
  rows <- retime_attempt_rows("repeat", "star", a, "2026-12-26T10:00:00Z", batch = "b", load_after = 4, tree_after = "clean", source_hash = hash_b)
  expect_identical(names(rows), RETIME_ATTEMPT_COLUMNS)
  expect_identical(rows$source_hash, rep(hash_b, 2))
  expect_identical(retime_attempt_rows("repeat", "star", a, "2026-12-26T10:00:00Z", source_hash = NA_character_)$source_hash, rep("", 2))
  expect_identical(retime_attempt_rows("repeat", "star", a, "2026-12-26T10:00:00Z")$source_hash, rep("", 2))
})

test_that("a request is judged against the current build's batches: the round's batches are allowed afresh, the old allowance grants nothing", {
  o <- timed_others(hash_a)
  tab <- retime_table(o$log, o$attempts, planted_limits, planted_allowance())
  al <- planted_allowance()   # given for hash_a
  fresh <- retime_request_check("first", RETIME_PAGES, tab, al, hash_b)
  expect_identical(fresh$code, 0L)
  same <- retime_request_check("first", RETIME_PAGES, tab, al, hash_a)   # a second first batch at the same build
  expect_identical(same$code, 4L)
  expect_identical(same$decision, "DISALLOWED")
  expect_match(same$reason, "already begun")
  # a repeat at the new build needs a first batch there
  expect_identical(retime_request_check("repeat", "sector", tab, al, hash_b)$code, 4L)
  # the further batch: on the build the allowance was given for, allowed; on any other, nothing is timed and the allowance stays unspent
  expect_identical(retime_request_check("further", "sector", tab, al, hash_a)$code, 0L)
  moved <- retime_request_check("further", "sector", tab, al, hash_b)
  expect_identical(moved$code, 4L)
  expect_identical(moved$decision, "DISALLOWED")
  expect_match(moved$reason, "another build")
  # nothing was spent: after that refusal the allowance still works at its own build
  expect_true(retime_rule_allows("further", "sector", counting_of(o$attempts, al), al, build = hash_a)$allowed)
  # and a refused (DISALLOWED, n = 0) row carrying another build's hash, once it is in the attempts file, changes none of that
  refusal <- planted_attempt("further", "sector", 0, "DISALLOWED", reason = moved$reason, source_hash = hash_b)
  tab_after <- retime_table(o$log, rbind(o$attempts, refusal), planted_limits, al)
  expect_identical(tab_after[, names(tab)], tab)   # the counting rows and the final verdicts are the table as it was
  expect_identical(counting_of(rbind(o$attempts, refusal), al), counting_of(o$attempts, al))
  expect_true(retime_rule_allows("further", "sector", counting_of(rbind(o$attempts, refusal), al), al, build = hash_a)$allowed)
  expect_identical(retime_request_check("further", "sector", tab_after, al, hash_a)$code, 0L)
  # a current hash that cannot be read cannot be shown to be the other pages' build: refused with exit 5, as before
  unreadable <- retime_request_check("further", "sector", tab, al, NA_character_)
  expect_identical(unreadable$code, 5L)
  expect_identical(unreadable$decision, "SOURCE_MOVED")
  # no allowance row at all
  expect_identical(retime_request_check("further", "sector", tab, NULL, hash_a)$code, 4L)
})

test_that("the committed attempts file has a build on every row (derived for the 2026-12-25 rows), and the allowance names the build it was given for", {
  att <- retime_read_attempts(file.path(project_root, "plans", "dashboard_retime_0052_attempts.csv"))
  log <- read_run_log(file.path(project_root, "plans", "run_log.csv"))
  expect_true("source_hash" %in% names(att))
  expect_true(all(grepl("^[0-9a-f]{64}$", att$source_hash)))
  legacy_rows <- att$utc <= "2026-12-25T01:14:56Z"   # the nine rows written before the column existed
  expect_identical(sum(legacy_rows), 9L)
  # the committed values are what the migration rule derives from the file without the column and the run log (nothing typed)
  blank <- att[legacy_rows, ]
  blank$source_hash <- ""
  expect_identical(as.list(retime_migrate_attempts(legacy_cols(blank), log)), as.list(att[legacy_rows, ]))
  timed <- log[log$stage %in% "dashboard" & grepl("^dashboard-timing-20261225T0114", log$run) & startsWith(as.character(log$step), "page:"), ]
  expect_identical(unique(att$source_hash[legacy_rows]), unique(as.character(timed$source_hash)))
  al <- retime_read_allowances(file.path(project_root, "plans", "dashboard_retime_0052_allowances.csv"))
  expect_identical(al$source_hash, unique(att$source_hash[legacy_rows]))   # the build the allowance was given for, read from the committed rows
})

test_that("the six recorded 2026-12-25 rows read 'yes' while theirs is the newest build, and 'no: earlier build' once a batch of another build is listed", {
  att <- retime_read_attempts(file.path(project_root, "plans", "dashboard_retime_0052_attempts.csv"))
  log <- read_run_log(file.path(project_root, "plans", "run_log.csv"))
  att <- att[att$utc <= "2026-12-25T01:14:56Z", ]
  al <- retime_read_allowances(file.path(project_root, "plans", "dashboard_retime_0052_allowances.csv"))
  before <- retime_table(log, att, planted_limits, al)
  expect_identical(nrow(before), 6L)
  expect_identical(before$counts, rep("yes", 6))
  expect_length(unique(before$source_hash), 1L)
  expect_true(nzchar(before$source_hash[1]))
  bn <- "dashboard-timing-20261230T100000Z"
  new_log <- rbind(planted_log(bn, "sector", rep(1500, 11), hash_c), planted_log(bn, "star", rep(1500, 11), hash_c),
                   planted_log(bn, "signal", rep(1500, 11), hash_c))
  new_att <- planted_attempt("first", "sector;star;signal", 1, "START", batch = bn, tree_after = "clean", source_hash = hash_c)
  new_att$utc <- "2026-12-30T10:00:00Z"
  after <- retime_table(rbind(log[, intersect(names(log), names(new_log))], new_log[, intersect(names(log), names(new_log))]),
                        rbind(att, new_att), planted_limits, al)
  expect_identical(after$counts, c(rep("no: earlier build", 6), rep("yes", 3)))
  # the six rows keep their own times and verdicts
  expect_identical(after$interval_verdict[1:6], before$interval_verdict)
  expect_identical(after$times_ms[1:6], before$times_ms)
})

# ---- review fix (2), 2026-12-25: a request is judged against the batches of ITS OWN build, whichever build the table lists last ----
# Batches listed at build A, then a later batch listed at build B: the table marks A's batches "no: earlier build", but a request at A must
# still be judged against them (a second first batch, or a second repeat, at A is refused).
listed_a_then_b <- function(b_kind = "first") {
  o <- timed_others(hash_a)   # at A: sector first INDETERMINATE, star PASS, signal PASS, sector repeat refused at every attempt (spent)
  bn <- "dashboard-timing-20261226T100000Z"
  new_log <- rbind(planted_log(bn, "sector", rep(1500, 11), hash_b), planted_log(bn, "star", rep(1500, 11), hash_b),
                   planted_log(bn, "signal", rep(1500, 11), hash_b))
  new_att <- planted_attempt(b_kind, "sector;star;signal", 1, "START", batch = bn, tree_after = "clean", source_hash = hash_b)
  list(log = rbind(o$log, new_log), attempts = rbind(o$attempts, new_att))
}

test_that("a second first batch at a build is refused although a batch of another build was listed after the first one", {
  l <- listed_a_then_b()
  al <- planted_allowance()
  tab <- retime_table(l$log, l$attempts, planted_limits, al)
  expect_identical(tab$counts[1:4], rep("no: earlier build", 4))   # the table's own marks: A is the earlier build
  at_a <- retime_request_check("first", RETIME_PAGES, tab, al, hash_a)
  expect_identical(at_a$code, 4L)
  expect_identical(at_a$decision, "DISALLOWED")
  expect_match(at_a$reason, "already begun")
  expect_identical(retime_request_check("first", RETIME_PAGES, tab, al, hash_b)$code, 4L)   # the newest build: refused, as before
  expect_identical(retime_request_check("first", RETIME_PAGES, tab, al, hash_c)$code, 0L)   # a build with no listed batch: allowed
  # a build that cannot be read is not scoped: the rule of section 2 sees every listed batch, so it refuses too
  expect_identical(retime_request_check("first", RETIME_PAGES, tab, al, NA_character_)$code, 4L)
})

test_that("a second repeat at a build is refused although a batch of another build was listed after the first repeat", {
  l <- listed_a_then_b()
  al <- planted_allowance()
  tab <- retime_table(l$log, l$attempts, planted_limits, al)
  # at A, Sector's first verdict was INDETERMINATE and its one repeat is spent (refused at every attempt); B's batch is listed later
  at_a <- retime_request_check("repeat", "sector", tab, al, hash_a)
  expect_identical(at_a$code, 4L)
  expect_match(at_a$reason, "already used")
  # control: with B's batch not listed, the same request is refused for the same reason; and a repeat at A is allowed while it is unspent
  o <- timed_others(hash_a)
  unspent <- retime_table(o$log, o$attempts[1, ], planted_limits, al)
  expect_identical(retime_request_check("repeat", "sector", unspent, al, hash_a)$code, 0L)
  expect_identical(retime_request_check("repeat", "sector", retime_table(o$log, o$attempts, planted_limits, al), al, hash_a)$code, 4L)
  # a repeat at B needs its own first batch there: B has one, whose Sector verdict is PASS, which is never re-run
  expect_match(retime_request_check("repeat", "sector", tab, al, hash_b)$reason, "never re-run")
})

test_that("a batch is charged at the hash its invocation started on, even when the run log recorded another", {
  b1 <- "dashboard-timing-20261226T100000Z"
  b2 <- "dashboard-timing-20261226T101000Z"
  log <- rbind(planted_log(b1, "sector", rep(1500, 11), hash_b), planted_log(b1, "star", rep(1500, 11), hash_b),
               planted_log(b1, "signal", rep(1500, 11), hash_b), planted_log(b2, "sector", rep(1500, 11), hash_c),
               planted_log(b2, "star", rep(1500, 11), hash_c), planted_log(b2, "signal", rep(1500, 11), hash_c))
  # the first batch STARTED at A and the run log says B (a hashed source changed while it ran); a later batch is listed at C
  att <- rbind(planted_attempt("first", "sector;star;signal", 1, "START", batch = b1, tree_after = "clean", source_hash = hash_a),
               planted_attempt("first", "sector;star;signal", 1, "START", batch = b2, tree_after = "clean", source_hash = hash_c))
  tab <- retime_table(log, att, planted_limits)
  expect_identical(tab$source_hash[1:3], rep(paste(hash_a, hash_b, sep = ";"), 3))   # start hash first, then the run-log hash
  expect_identical(tab$source_hash[4:6], rep(hash_c, 3))
  expect_identical(retime_request_check("first", RETIME_PAGES, tab, NULL, hash_a)$code, 4L)   # spent at the build it began on
  expect_identical(retime_request_check("first", RETIME_PAGES, tab, NULL, hash_b)$code, 0L)   # not charged where it ended
  # two hashes on one batch are never one build for the overall outcome
  alone <- retime_table(log[log$run %in% log$run[grepl("T100000Z", log$run)], ], att[1, ], planted_limits)
  expect_identical(alone$counts, rep("yes", 3))
  expect_match(retime_overall_outcome(retime_final_verdicts(alone)), "different builds")
})

test_that("a batch the table does not count can never make an invocation PASS (exit 0)", {
  ok <- c("yes", "yes", "yes")
  expect_identical(retime_batch_status(c("PASS", "PASS", "PASS"), ok), 0L)
  expect_identical(retime_batch_status(c("PASS", "FAIL", "PASS"), ok), 1L)
  expect_identical(retime_batch_status(c("PASS", "INDETERMINATE", "PASS"), ok), 3L)
  expect_identical(retime_batch_status(character(), character()), 3L)
  not <- c("no: a first batch of this page was already begun", "yes", "yes")
  expect_identical(retime_batch_status(c("PASS", "PASS", "PASS"), not), 3L)    # shown, but it does not count
  expect_identical(retime_batch_status(c("FAIL", "PASS", "PASS"), not), 3L)    # nor does a FAIL that does not count make a FAIL
  expect_identical(retime_batch_status(c("PASS"), "yes: owner-allowed further attempt"), 0L)
})

# ---- an unexpected error is exit 3, never the 1 that means "a page FAIL" or "the table differs" ---------------------------------
test_that("an unexpected error in the wrapper prints its message and exits 3, not 1", {
  skip_if(!retime_node_ok(), "node is not available")
  r <- run_retime_script("retime_dashboard.R", c("--kind", "first"), judge = "export const LIMITS = ;   // not valid JavaScript")
  expect_identical(r$status, 3L, info = r$out)
  expect_match(r$out, "unexpected error")
  expect_match(r$out, "page limits")
})

test_that("the table builder: an unexpected error exits 3, a real difference exits 1, a match exits 0", {
  skip_if(!retime_node_ok(), "node is not available")
  p <- planted_inputs()
  broken <- run_retime_script("build_retime_table.R", c("--check"), attempts = p$attempts, run_log = p$log,
                              judge = "export const LIMITS = ;   // not valid JavaScript")
  expect_identical(broken$status, 3L, info = broken$out)
  expect_match(broken$out, "unexpected error")
  written <- run_retime_script("build_retime_table.R", attempts = p$attempts, run_log = p$log)
  expect_identical(written$status, 0L, info = written$out)
  expect_identical(nrow(written$table), 4L)
  same <- run_retime_script("build_retime_table.R", "--check", attempts = p$attempts, run_log = p$log, table = written$table)
  expect_identical(same$status, 0L, info = same$out)
  changed <- written$table
  changed$interval_verdict[1] <- "FAIL"
  differs <- run_retime_script("build_retime_table.R", "--check", attempts = p$attempts, run_log = p$log, table = changed)
  expect_identical(differs$status, 1L, info = differs$out)
})

test_that("the wrapper lists a started batch before it writes anything else about it (source order)", {
  # A weak check on purpose: the full path needs the real harness and a quiet machine, which a test must not start. It pins the order of the
  # two writes, so an error in the extra run-log row cannot leave a recorded batch out of the attempts file.
  src <- readLines(retime_script("retime_dashboard.R"), warn = FALSE)
  src <- src[!grepl("^\\s*#", src)]
  listed <- grep("append_attempts\\(retime_attempt_rows\\(kind, pages, decision\\$attempts, utc, batch", src)
  extra <- grep("append_run_log\\(", src)
  expect_length(listed, 1L)
  expect_length(extra, 1L)
  expect_lt(listed, extra)
})

# ---- no test starts a script that writes tracked files except through the one safe helper ---------------------------------------
test_that("no test starts the wrapper or the table builder outside run_retime_script, and every child process has a timeout", {
  files <- list.files(file.path(project_root, "tests", "testthat"), pattern = "\\.R$", full.names = TRUE)
  body <- unlist(lapply(files, function(f) {
    x <- readLines(f, warn = FALSE)
    x <- x[!grepl("^\\s*#", x)]
    paste0(basename(f), ": ", x)
  }))
  # the names are spelt in two parts so this test does not match itself
  w <- paste0("retime_dash", "board")
  b <- paste0("build_retime", "_table")
  named <- grep(paste0(w, "|", b), body, value = TRUE)
  expect_true(all(startsWith(named, "test-dashboard-retime.R: ")), info = paste(named, collapse = "\n"))   # no other test file names them
  # inside this file a script is named only as the argument of run_retime_script(), as a file to READ, or in the helper's refusal list
  allowed <- grepl("run_retime_script\\(|readLines\\(retime_script\\(|name %in% c\\(", named)
  expect_true(all(allowed), info = paste(named[!allowed], collapse = "\n"))
  expect_identical(grep(paste0("run_script\\(\\s*\"(", w, "|", b, ")"), named, value = TRUE), character())
  # the only ways to start a child process in this file: the two system2() calls, each with a timeout
  mine <- body[startsWith(body, "test-dashboard-retime.R: ")]
  expect_length(grep("system2\\(", mine), 2L)
  expect_length(grep(paste0("timeout = RETIME_TEST_", "TIMEOUT_S"), mine, fixed = TRUE), 2L)
  expect_identical(grep(paste0("process", "x::|call", "r::|\\bsystem\\(|fut", "ure::"), mine, value = TRUE), character())
  for (nm in c(paste0(w, ".R"), paste0(b, ".R"))) {
    expect_error(run_script(nm, character()), "run_retime_script", info = nm)
  }
})
