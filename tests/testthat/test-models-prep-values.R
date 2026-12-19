testthat::local_edition(3)

# plans/0046-models-search-prep-slice.md, tests 3, 4 and 6 (as revised by F5, F7, F8 and F11): every value of the second model is read
# from its home; the worked examples are computed by code from the committed tables; each check is PASS, FAIL or INDETERMINATE.

tbl <- function(f) utils::read.csv(file.path(project_root, f), stringsAsFactors = FALSE)
cover_fix <- function(all_at = 0.35, above_at = 0.35) {
  m <- c(0.05, 0.1, 0.15, 0.2, 0.25, 0.3, 0.35, 0.4, 0.5)
  data.frame(margin_d = m, single_event_edge_signals = 17, single_event_edge_removed = ifelse(m >= all_at, 17, 5),
             other_signals = 23, other_removed = 0, above_single_event_edge_signals = 7,
             above_single_event_edge_removed = ifelse(m >= above_at, 7, 2), above_other_signals = 3, above_other_removed = 0)
}
drops_fix <- function(dropped = 599, kept = 952) {
  data.frame(quantity = c("segments", "segments dropped", "cadences", "cadences dropped", "stars", "stars with a dropped segment",
                          "longest dropped segment (cadences)", "shortest kept segment (cadences)"),
             value = c(3257, 103, 9908365, 6664, 821, 87, dropped, kept), stringsAsFactors = FALSE)
}

test_that("3. the edge-trim worked example: the first margin that removes every single-event edge signal equals the configured value", {
  r <- models_edge_trim_check(tbl(prep_cfg()$tables$edge_cover), CONFIG$seg_edge_trim_days, prep_cfg()$margin_tol)
  expect_identical(r$result, "PASS")
  expect_identical(r$all_margin, CONFIG$seg_edge_trim_days)
  expect_identical(r$above_margin, CONFIG$seg_edge_trim_days)
  # red: a fixture in which the full cover is first reached at another margin
  late <- models_edge_trim_check(cover_fix(all_at = 0.4), 0.35, prep_cfg()$margin_tol)
  expect_identical(late$result, "FAIL")
  expect_match(late$detail, "first")
  expect_identical(models_edge_trim_check(cover_fix(above_at = 0.3), 0.35, prep_cfg()$margin_tol)$result, "FAIL")
  # a fixture where it is never reached is INDETERMINATE, not a pass
  never <- cover_fix()
  never$single_event_edge_removed <- 16
  expect_identical(models_edge_trim_check(never, 0.35, prep_cfg()$margin_tol)$result, "INDETERMINATE")
  expect_identical(models_edge_trim_check(cover_fix()[0, ], 0.35, prep_cfg()$margin_tol)$result, "INDETERMINATE")
  expect_identical(models_edge_trim_check(cover_fix()[, 1:3], 0.35, prep_cfg()$margin_tol)$result, "INDETERMINATE")
})

test_that("4. seg_min_points lies in the range the dropped and kept segments allow (F5: longest dropped plus one to shortest kept, inclusive)", {
  d <- tbl(prep_cfg()$tables$seg_drops)
  rg <- models_segment_range(d)
  expect_identical(rg$status, "ok")
  expect_identical(rg$lo, d$value[d$quantity == "longest dropped segment (cadences)"] + 1)
  expect_identical(rg$hi, d$value[d$quantity == "shortest kept segment (cadences)"])
  expect_identical(models_segment_check(d, CONFIG$seg_min_points)$result, "PASS")
  # the code's rule is seg_n >= min_points: the bounds themselves drop and keep the same segments
  expect_identical(models_segment_check(d, rg$lo)$result, "PASS")
  expect_identical(models_segment_check(d, rg$hi)$result, "PASS")
  expect_identical(models_segment_check(d, rg$lo - 1)$result, "FAIL")
  expect_identical(models_segment_check(d, rg$hi + 1)$result, "FAIL")
  # red: a fixture with the range moved
  moved <- drops_fix(dropped = 800, kept = 900)
  expect_identical(models_segment_check(moved, 720L)$result, "FAIL")
  expect_identical(models_segment_check(drops_fix(), 720L)$result, "PASS")
  # a table without the quantities is INDETERMINATE
  expect_identical(models_segment_check(drops_fix()[1:3, ], 720L)$result, "INDETERMINATE")
  expect_identical(models_segment_range(drops_fix(dropped = 900, kept = 800))$status, "INDETERMINATE") # dropped longer than kept: no range
  # the rule is applied by the code as the page says: normalise_lc keeps a segment with min_points cadences
  t <- c(seq(0, 1, length.out = 4), seq(10, 11, length.out = 5))
  keep <- normalise_lc(t, rep(1, 9), rep(0.1, 9), gap_days = 0.5, min_points = 5L)
  expect_identical(length(keep$time), 5L)
})

test_that("7. the gap classes are read by a tested parser; the configured gap is marked between the classes that bracket it (F7)", {
  b <- models_gap_class_bounds(c("[0,0.1]", "(0.1,0.2]", "(0.4,0.5]", "(0.5,1]", "(4,Inf]"))
  expect_identical(b$lo, c(0, 0.1, 0.4, 0.5, 4))
  expect_identical(b$hi, c(0.1, 0.2, 0.5, 1, Inf))
  expect_true(all(b$ok))
  m <- models_gap_mark(b, 0.5, 1e-9)
  expect_identical(m$status, "ok")
  expect_identical(m$after, 3L) # between the third and the fourth class
  # a label the parser cannot read is INDETERMINATE, and so is a gap that falls inside a class
  bad <- models_gap_class_bounds(c("[0,0.1]", "garbage", "(0.5,1]"))
  expect_identical(bad$ok, c(TRUE, FALSE, TRUE))
  expect_identical(models_gap_mark(bad, 0.5, 1e-9)$status, "INDETERMINATE")
  expect_identical(models_gap_mark(b, 0.45, 1e-9)$status, "INDETERMINATE")
  real <- models_gap_class_bounds(tbl(prep_cfg()$tables$gap_classes)$gap_days)
  expect_true(all(real$ok))
  expect_identical(models_gap_mark(real, CONFIG$seg_gap_days, prep_cfg()$margin_tol)$status, "ok")
})

test_that("11. the quantile names of the main threshold table are the ones quantile_label() builds from threshold_probs (F11)", {
  thr <- tbl(CONFIG_FLIPPED_TAIL$ft_files$thr_main)
  r <- models_threshold_names_check(thr, CONFIG$threshold_probs)
  expect_identical(r$result, "PASS")
  expect_identical(models_threshold_names_check(thr, c(CONFIG$threshold_probs, 0.75))$result, "FAIL") # red: a probability added in a scratch config
  expect_identical(models_threshold_names_check(thr[0, ], CONFIG$threshold_probs)$result, "INDETERMINATE")
  expect_identical(models_threshold_names_check(thr[, c("metric", "source_sha256")], CONFIG$threshold_probs)$result, "INDETERMINATE")
})

test_that("6. every value of the page is read from its home: the scalar equals the config value, the table value or the code's own result", {
  v <- prep_values_of()
  expect_identical(v$scalars$seg_gap_days$value, CONFIG$seg_gap_days)
  expect_identical(v$scalars$seg_min_points$value, CONFIG$seg_min_points)
  expect_identical(v$scalars$seg_edge_trim_days$value, CONFIG$seg_edge_trim_days)
  expect_identical(v$scalars$bin_minutes$value, CONFIG$bin_minutes)
  expect_identical(v$scalars$min_binned_points$value, CONFIG$min_binned_points)
  thr <- tbl(CONFIG_FLIPPED_TAIL$ft_files$thr_main)
  expect_identical(v$scalars$cutoff_value$value, thr$value[thr$metric == "flipped_q99"])
  expect_identical(v$scalars$cutoff_n$value, thr$value[thr$metric == "n_flipped"])
  ce <- v$tables$cutoff_example$rows
  expect_identical(ce$value[ce$quantity == "The checksum of the run's record"], unique(thr$source_sha256))
  expect_identical(v$scalars$cutoff_prob$value, 0.99) # found in threshold_table() by the parse data, not typed
  loss <- tbl(prep_cfg()$tables$edge_loss)
  at <- which(abs(loss$margin_d - CONFIG$seg_edge_trim_days) < prep_cfg()$margin_tol)
  expect_identical(v$scalars$edge_loss_dropped$value, loss$cadences_dropped[at])
  expect_identical(v$scalars$edge_loss_before$value, loss$cadences_before[at])
  cov <- tbl(prep_cfg()$tables$edge_cover)
  expect_identical(v$scalars$edge_n_signals$value, cov$single_event_edge_signals[1L])
  expect_identical(v$scalars$edge_n_above$value, cov$above_single_event_edge_signals[1L])
  d <- tbl(prep_cfg()$tables$seg_drops)
  expect_identical(v$scalars$seg_n_dropped$value, d$value[d$quantity == "segments dropped"])
  expect_identical(v$scalars$seg_n_stars$value, d$value[d$quantity == "stars"])
  expect_identical(v$scalars$edge_check$value, "PASS")
  expect_identical(v$scalars$seg_check$value, "PASS")
  expect_identical(v$scalars$names_check$value, "PASS")
  expect_identical(v$scalars$frozen_check$value, "PASS")
  expect_true(all(vapply(v$scalars, function(s) nzchar(s$source), logical(1))))
})

test_that("6. a changed setting changes the page in every place it appears and the worked example's check fails, as it must (propagation)", {
  m <- models_fix_models()
  sub <- models_sub(m, "search_prep")
  base_cfg <- prep_fix_config()
  cfg2 <- base_cfg
  cfg2$CONFIG$seg_edge_trim_days <- 0.4
  a <- prep_values_of(base_cfg, m = m)
  b <- prep_values_of(cfg2, m = m)
  expect_identical(a$scalars$edge_check$value, "PASS")
  expect_identical(b$scalars$edge_check$value, "FAIL")
  expect_identical(b$scalars$seg_edge_trim_days$shown, "0.4")
  html_a <- models_sub_html(m, "search_prep", a)
  html_b <- models_sub_html(m, "search_prep", b)
  count <- function(txt, s) lengths(regmatches(txt, gregexpr(s, txt, fixed = TRUE)))
  places <- sum(lengths(regmatches(unlist(lapply(sub$questions, function(q) q$answer)),
                                   gregexpr("\\{\\{(setting:)?seg_edge_trim_days\\}\\}", unlist(lapply(sub$questions, function(q) q$answer))))))
  expect_gt(places, 1L)
  expect_gte(count(html_b, "0.4 days"), places)
  # the 0.35 that remains is the evidence (the first margin that removes every signal, from the cover table), not the configured value
  expect_lt(count(html_b, "0.35 days"), count(html_a, "0.35 days"))
  expect_gt(count(html_a, "0.35 days"), 0L)
  # a setting that was not changed reads the same
  expect_identical(a$scalars$seg_gap_days$shown, b$scalars$seg_gap_days$shown)
  # a table that is missing is INDETERMINATE: the build stops and says which
  root <- prep_fix_root()
  unlink(file.path(root, prep_cfg()$tables$edge_cover))
  expect_error(models_prep_values(m, "search_prep", base_cfg, CONFIG_MODELS, root = root), "INDETERMINATE")
})

test_that("8. the tables are frozen evidence: every one is in FROZEN_EVIDENCE and no code names its path (F8, F15)", {
  paths <- unlist(prep_cfg()$tables)
  expect_true(all(paths %in% FROZEN_EVIDENCE))
  expect_identical(models_frozen_problems(paths, FROZEN_EVIDENCE, project_root), character(0))
  expect_match(models_frozen_problems(paths, setdiff(FROZEN_EVIDENCE, paths[1L]), project_root), "not in FROZEN_EVIDENCE", all = FALSE)
  root <- prep_fix_root()
  writeLines(c("planted_writer <- function(x) {", paste0("  utils::write.csv(x, \"", paths[2L], "\")"), "}"), file.path(root, "R", "zz_planted.R"))
  expect_match(models_frozen_problems(paths, FROZEN_EVIDENCE, root), "zz_planted.R.*names", all = FALSE)
  # the basis of each table (the stage and the plan) has one home in the config, with a reason
  b <- prep_cfg()$basis
  expect_setequal(names(b), names(prep_cfg()$tables))
  for (x in b) {
    expect_true(nzchar(x$stage))
    expect_true(file.exists(file.path(project_root, x$plan)))
    expect_true(nzchar(trimws(x$reason)))
  }
})
