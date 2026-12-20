testthat::local_edition(3)

# plans/0047-min-binned-points.md, test 3 (as revised by F1, F3, F6 and F8): the entry "What is the fewest points a star needs?" reads every number
# from the committed table or from config; changing the configured value changes the page and flips the sentence; each check has three outcomes.

mbp_table <- function() utils::read.csv(file.path(project_root, prep_cfg()$tables$min_binned), stringsAsFactors = FALSE)
mbp_entry <- function(values, models = models_fix_models()) {
  s <- models_sub(models, "search_prep")
  q <- s$questions[[which(vapply(s$questions, function(x) identical(x$id, "setting-min-binned-points"), logical(1)))]]
  paste(vapply(models_answer_blocks(q$answer, values, s), function(b) if (b$type == "p") b$text else paste(unlist(b$items), collapse = " "), character(1)), collapse = "\n")
}
mbp_entry_all <- function(values) {
  s <- models_sub(models_fix_models(), "search_prep")
  q <- s$questions[[which(vapply(s$questions, function(x) identical(x$id, "setting-min-binned-points"), logical(1)))]]
  b <- models_answer_blocks(q$answer, values, s)
  paste(vapply(b, function(x) if (x$type == "p") x$text else if (!is.null(x$html)) x$html else paste(unlist(x$items), collapse = " "), character(1)), collapse = "\n")
}

test_that("3a. the claim's check is PASS on the committed table at the configured value, with the fewest count and the time meaning read from the table", {
  d <- mbp_table()
  p <- min_binned_page(d, CONFIG$min_binned_points, CONFIG$bin_minutes * 60)
  expect_identical(p$check, "PASS")
  expect_identical(p$same, "same")
  expect_identical(p$fewest_all, min(d$fewest[d$range_status == "ok" & is.na(d$cause)]))
  expect_equal(p$days_bin, CONFIG$min_binned_points * CONFIG$bin_minutes / 1440)
  expect_equal(p$days_long, CONFIG$min_binned_points * max(d$cadence_s, na.rm = TRUE) / 86400)
  expect_identical(p$control, "segment") # measured by code in the table: the segment rule left no cadence
  expect_identical(p$ctl_cadences, 0L)
  expect_match(p$ctl_label, "^[0-9]+ \\([0-9]{4}\\)$")
})

test_that("3b. the entry's numbers come from the table and config: no typed digit, no problem, every scalar has a source", {
  m <- models_fix_models()
  expect_identical(nrow(models_typed_numbers(m)), 0L)
  v <- prep_values_of()
  expect_identical(models_problems(prep_sub(), v), character(0))
  for (k in c("mb_check", "mb_fewest_all", "mb_days_bin", "mb_days_long", "mb_cadence_long", "mb_ctl_label", "mb_ctl_cadences", "mb_ctl_binned", "mb_ctl_scaled")) {
    expect_identical(v$scalars[[k]]$source, prep_cfg()$tables$min_binned, info = k)
  }
  txt <- mbp_entry_all(v)
  expect_match(txt, as.character(CONFIG$min_binned_points))
  expect_match(txt, paste0("\\b", faq_fmt(v$scalars$mb_fewest_all$value)))
  expect_match(txt, "not rescaled by cadence")
  expect_match(txt, "the owner accepted the value as it is") # owner decision 2026-12-20 (#77)
  expect_false(grepl("has been asked to record a reason", txt, fixed = TRUE))
  expect_false(grepl("no reason is recorded", txt))
})

test_that("3c. propagation: a configured value above the fewest searched count flips the 'same search' sentence to 'would exclude', and back", {
  base <- prep_values_of()
  expect_identical(base$choices$min_binned_same, "same")
  expect_match(mbp_entry_all(base), "would have searched exactly the stars that were searched")
  hi <- prep_fix_config()
  hi$CONFIG$min_binned_points <- as.integer(base$scalars$mb_fewest_all$value + 1L)
  v <- prep_values_of(hi)
  expect_identical(v$scalars$mb_check$value, "FAIL")
  expect_identical(v$choices$min_binned_same, "exclude")
  txt <- mbp_entry_all(v)
  expect_match(txt, "would exclude stars that the runs searched")
  expect_false(grepl("would have searched exactly the stars that were searched", txt, fixed = TRUE))
  # a value inside the range keeps the sentence
  mid <- prep_fix_config()
  mid$CONFIG$min_binned_points <- as.integer(base$scalars$mb_fewest_all$value)
  expect_identical(prep_values_of(mid)$choices$min_binned_same, "same")
  # the number on the page follows the config too
  expect_match(txt, as.character(hi$CONFIG$min_binned_points))
})

test_that("3d. a run that cannot show the range, or an excluded star in a run of many, is INDETERMINATE and the sentence says so; never a pass", {
  d <- mbp_table()
  m1 <- which(is.na(d$cause) & d$range_status == "ok")[1L]
  ex <- d
  ex$n_excluded[m1] <- 1L
  ex$range_status[m1] <- "lower_end_indeterminate"
  ex$range_lo[m1] <- NA
  p <- min_binned_page(ex, CONFIG$min_binned_points, CONFIG$bin_minutes * 60)
  expect_identical(p$check, "INDETERMINATE")
  expect_identical(p$same, "indeterminate")
  bad <- d
  bad$range_status[m1] <- "INDETERMINATE"
  expect_identical(min_binned_page(bad, CONFIG$min_binned_points, CONFIG$bin_minutes * 60)$check, "INDETERMINATE")
  expect_identical(min_binned_page(d[0, ], CONFIG$min_binned_points, CONFIG$bin_minutes * 60)$check, "INDETERMINATE")
  expect_identical(min_binned_page(d[, 1:5], CONFIG$min_binned_points, CONFIG$bin_minutes * 60)$check, "INDETERMINATE")
  expect_identical(min_binned_page(NULL, CONFIG$min_binned_points, CONFIG$bin_minutes * 60)$control, "indeterminate")
})

test_that("3e. the control star's cause follows the table: the segment rule, the minimum, or not measured", {
  d <- mbp_table()
  at <- which(d$cause == "segment_rule")
  expect_length(at, 1L)
  ch <- function(x) min_binned_page(x, CONFIG$min_binned_points, CONFIG$bin_minutes * 60)
  one <- d
  one$cause[at] <- "minimum"
  one$measured_cadences[at] <- 30L
  one$measured_binned[at] <- 12L
  expect_identical(ch(one)$control, "minimum")
  none <- d
  none$cause[at] <- "INDETERMINATE"
  expect_identical(ch(none)$control, "indeterminate")
  # the sentence of each choice is on the page
  v <- prep_values_of()
  v$choices$min_binned_control <- "minimum"
  expect_match(mbp_entry_all(v), "so this setting is what excluded it")
  v$choices$min_binned_control <- "indeterminate"
  expect_match(mbp_entry_all(v), "does not say whether the minimum or the segment minimum removed it")
})

test_that("3f. F8: the stage of each run is in the table's rows and the page's stages are those rows; the basis table says 'per row' and names the plan", {
  d <- mbp_table()
  v <- prep_values_of()
  items <- unlist(v$lists$min_binned_runs$items)
  expect_length(items, nrow(d))
  expect_identical(sub("^.*\\(stage ([^)]*)\\):.*$", "\\1", items), d$stage)
  b <- v$tables$basis$rows
  row <- b[b$table == prep_cfg()$tables$min_binned, ]
  expect_identical(nrow(row), 1L)
  expect_identical(row$stage, "per row")
  expect_match(row$plan, "0047-min-binned-points")
})

test_that("3g. a missing table stops the build with INDETERMINATE", {
  root <- prep_fix_root()
  unlink(file.path(root, prep_cfg()$tables$min_binned))
  expect_error(prep_values_of(root = root), "INDETERMINATE")
})

test_that("3h. the page and the frozen list: the table is listed as frozen evidence on the page, and the frozen check is PASS", {
  v <- prep_values_of()
  expect_true(prep_cfg()$tables$min_binned %in% unlist(v$lists$frozen_tables$items))
  expect_identical(v$scalars$frozen_check$value, "PASS")
})
