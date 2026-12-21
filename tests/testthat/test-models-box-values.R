testthat::local_edition(3)

# plans/0048-models-box-search-slice.md, tests 10 to 13 (as revised): the worked examples of the box model are recomputed from the committed
# tables and the code, never read from the plan or typed in the words; each check is seen red below.

rd <- function(f) utils::read.csv(file.path(project_root, f), stringsAsFactors = FALSE)

test_that("10. the values are recomputed from the committed tables (an independent recomputation agrees)", {
  v <- box_values_of()
  sp <- rd("plans/twopass_speed.csv")
  expect_equal(v$scalars$speed_median$value, stats::median(sp$time_ratio))
  expect_equal(v$scalars$speed_n$value, nrow(sp))
  expect_equal(v$scalars$speed_n_under$value, sum(sp$time_ratio < PERIOD_GRID_RULE$min_time_ratio))
  expect_identical(v$scalars$speed_check$value, "PASS")
  rc <- rd("plans/twopass_recovery.csv")
  rc <- rc[rc$set == "fresh" & !is.na(rc$depth), ]
  a <- rc$recovered[rc$arm == "autoperiod"][order(rc$depth[rc$arm == "autoperiod"])]
  b <- rc$recovered[rc$arm == "twopass"][order(rc$depth[rc$arm == "twopass"])]
  expect_equal(v$scalars$rec_loss_smallest$value, a[1L] - b[1L])
  expect_equal(v$scalars$rec_loss_total$value, sum(a - b))
  expect_identical(v$scalars$rec_state$value, "PASS")
  expect_identical(v$scalars$recovery_check$value, "PASS")
  expect_identical(v$scalars$rec_outcome$value, "ADOPT")
  ce <- rd("plans/ceiling_comparison.csv")
  expect_equal(v$scalars$ceil_n_stars$value, nrow(ce))
  expect_identical(v$scalars$ceiling_check$value, "PASS")
  expect_identical(v$scalars$sizes_check$value, "PASS")
  expect_identical(v$scalars$mask_check$value, "PASS")
  expect_identical(v$scalars$forward_check$value, "PASS")
  expect_identical(v$scalars$topn_check$value, "PASS")
  expect_identical(v$scalars$constants_check$value, "PASS")
  expect_identical(v$scalars$frozen_check$value, "PASS")
  expect_identical(v$choices$recovery_limit, "at") # the loss at the smallest depth is the loss the rule allows
})

test_that("11. the Ofir count is the formula's, within one period, for every curve of the table; a changed table is a FAIL", {
  sz <- rd("plans/period_grid_sizes.csv")
  szc <- models_box_sizes(sz, CONFIG, box_cfg())
  expect_true(all(szc$ok))
  expect_true(all(abs(szc$ofir - sz$n_periods_ofir) <= 1))
  root <- box_fix_root()
  prep_fix_edit(root, "plans/period_grid_sizes.csv", function(l) sub(",6368,", ",6400,", l, fixed = TRUE))
  v <- box_values_of(root = root)
  expect_identical(v$scalars$sizes_check$value, "FAIL")
})

test_that("12. the rule against the table: a table that changes the state of the rule is a FAIL, a missing arm is INDETERMINATE", {
  root <- box_fix_root()
  prep_fix_edit(root, "plans/twopass_recovery.csv", function(l) sub('"fresh","twopass",0.003,100,75', '"fresh","twopass",0.003,100,60', l, fixed = TRUE))
  v <- box_values_of(root = root)
  expect_identical(v$scalars$rec_state$value, "FAIL")
  expect_identical(v$scalars$recovery_check$value, "FAIL")
  root2 <- box_fix_root()
  prep_fix_edit(root2, "plans/twopass_recovery.csv", function(l) l[!grepl('"fresh","twopass"', l)])
  expect_identical(box_values_of(root = root2)$scalars$rec_state$value, "INDETERMINATE")
})

test_that("13. the ceiling counts reproduce the columns of the table; a changed column is a FAIL; the mask check is red when the mask is not applied", {
  root <- box_fix_root()
  prep_fix_edit(root, "plans/ceiling_comparison.csv", function(l) {
    l[2L] <- sub("FALSE,FALSE,FALSE,FALSE,TRUE,TRUE,TRUE$", "FALSE,FALSE,TRUE,FALSE,TRUE,TRUE,TRUE", l[2L])
    l
  })
  expect_identical(box_values_of(root = root)$scalars$ceiling_check$value, "FAIL")
  expect_identical(models_box_mask_check(3.18, 0.05, c(1, 2, 0.5, 3, 1 / 3)), "PASS")
  expect_identical(models_box_mask_check(3.18, 0.05, c(1, 2, 0.5, 3, 1 / 3), applied = 0.001), "FAIL") # a mask narrower than the windows drawn
  expect_identical(models_box_mask_check(NA_real_, 0.05, c(1, 2)), "INDETERMINATE")
})
