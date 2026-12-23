testthat::local_edition(3)

# plans/0048-models-box-search-slice.md, tests 1 to 9 (as revised by F1 to F9): the registry of the third model (the box search and its period
# grid) against the code. Each check is PASS, FAIL or INDETERMINATE and each is seen red below.

test_that("0. the committed registry of the box model and the code agree: no problem, and both further models are on the page", {
  expect_identical(box_problems(), character(0))
  expect_identical(models_sub_ids(models_fix_models()), c("search_prep", "box_search"))
})

test_that("1. every formal of the search and grid functions is classed; a planted formal and a gone formal are problems", {
  s <- box_sub()
  fenv <- new.env(parent = globalenv())
  fenv$search_periods <- function(bls, time, cfg, planted) NULL
  expect_match(models_prep_formal_problems(s, fenv), "search_periods.*planted.*not classed", all = FALSE)
  s2 <- s
  s2$formals$pick_peaks$gone <- list(class = "data", reason = "a formal that is no longer there")
  expect_match(models_prep_formal_problems(s2, globalenv()), "gone.*no longer", all = FALSE)
})

test_that("2. F6: the walker finds a key read in the default of a formal, and bls_search's top_n is registered", {
  f <- withr::local_tempfile(fileext = ".R")
  writeLines("f <- function(cfg, n = cfg$k) 1", f)
  r <- models_cfg_reads(f, "f", "cfg")
  expect_identical(r$keys, "k")
  r2 <- models_cfg_reads(file.path(project_root, "R/bls.R"), "bls_search", "cfg")
  expect_true("bls_top_n" %in% r2$keys)
  s <- box_sub()
  s$settings <- Filter(function(x) x$id != "bls_top_n", s$settings)
  s$formals$pick_peaks$top_n$class <- "data"
  expect_match(models_prep_cfg_problems(s, project_root), "bls_top_n.*not classed", all = FALSE)
})

test_that("3. F5: what is handed to astropy is read from the code, by name or position; a swapped key, a do.call and a missing call are problems", {
  s <- box_sub()
  r <- models_box_forward_check(s, project_root)
  expect_true(all(r$state == "PASS"))
  expect_gt(nrow(r), 0L)
  root <- box_fix_root()
  prep_fix_edit(root, "R/bls.R", function(l) sub("objective <- cfg\\$bls_objective", "objective <- cfg$bls_top_n", l))
  bad <- models_box_forward_check(s, root)
  expect_identical(bad$state[bad$key == "bls_objective" & bad$fn == "bls_search"], "FAIL")
  root2 <- box_fix_root()
  prep_fix_edit(root2, "R/period_grid.R", function(l) sub("bls\\$autoperiod\\(cfg\\$bls_durations,", "do.call(bls$autoperiod, list(cfg$bls_durations),", l))
  expect_true(any(models_box_forward_check(s, root2)$state == "INDETERMINATE"))
  root3 <- box_fix_root()
  prep_fix_edit(root3, "R/bls.R", function(l) sub("res <- bls\\$power\\(", "res <- bls$other(", l))
  expect_true(any(models_box_forward_check(s, root3)$state == "INDETERMINATE"))
})

test_that("4. F5: what is read back from astropy is registered; a planted read and a gone read are problems", {
  s <- box_sub()
  expect_identical(models_box_result_problems(s, project_root), character(0))
  root <- box_fix_root()
  prep_fix_edit(root, "R/bls.R", function(l) sub("depth_err = as.numeric\\(res\\$depth_err\\)", "depth_err = as.numeric(res$planted_field)", l))
  expect_match(models_box_result_problems(s, root), "planted_field.*not registered", all = FALSE)
  expect_match(models_box_result_problems(s, root), "depth_err.*no longer", all = FALSE)
})

test_that("5. the grids the code accepts are the registry's, and the configured grid is one of them", {
  s <- box_sub()
  expect_setequal(models_box_grid_names(s, project_root), c("autoperiod", "ofir", "twopass"))
  expect_identical(models_box_grid_problems(s, box_fix_config(), project_root), character(0))
  root <- box_fix_root()
  prep_fix_edit(root, "R/period_grid.R", function(l) sub('identical\\(grid, "ofir"\\)', 'identical(grid, "planted")', l))
  expect_match(models_box_grid_problems(s, box_fix_config(), root), "planted", all = FALSE)
  cfg <- box_fix_config()
  cfg$CONFIG$bls_period_grid <- "nonesuch"
  expect_match(models_box_grid_problems(s, cfg, project_root), "nonesuch.*not one the code accepts", all = FALSE)
})

test_that("6. F8: each constant is found where it is written; a changed copy, a changed home and a missing place are problems", {
  s <- box_sub()
  cc <- models_box_constant_check(s, project_root)
  expect_identical(cc$problems, character(0))
  expect_true(all(cc$rows$same %in% TRUE))
  # the three typed copies of the window equal the home; the separate tolerance is reported and may differ
  expect_equal(sum(cc$rows$id == "twopass_window" & cc$rows$role == "copy"), 2L)
  root <- box_fix_root()
  prep_fix_edit(root, "R/grid_loss.R", function(l) sub("window = 0.05\\) \\{", "window = 0.06) {", l, fixed = FALSE))
  expect_match(models_box_constant_check(s, root)$problems, "twopass_window.*copy.*0.06", all = FALSE)
  root2 <- box_fix_root()
  prep_fix_edit(root2, "R/period_grid.R", function(l) sub("^TWOPASS_WINDOW <- 0.05", "TWOPASS_WINDOW <- 0.07", l))
  expect_match(models_box_constant_check(s, root2)$problems, "twopass_window.*copy", all = FALSE)
  root3 <- box_fix_root()
  prep_fix_edit(root3, "R/period_grid.R", function(l) sub("^TWOPASS_WINDOW <- 0.05", "TWOPASS_LIMIT <- 0.05", l))
  expect_match(models_box_constant_check(s, root3)$problems, "INDETERMINATE.*cannot be found", all = FALSE)
})

test_that("7. F4: every call that passes top_n is classed; a new call and a use of the name other than a call are problems", {
  s <- box_sub()
  fenv <- globalenv()
  files <- models_prep_reader_files(box_cfg(), project_root)
  expect_identical(models_box_topn_check(s, files, project_root, fenv)$problems, character(0))
  root <- box_fix_root()
  writeLines("planted <- function(b, cfg) bls_search(b$time, b$flux, b$err, cfg, top_n = 5L)", file.path(root, "scripts", "planted_topn.R"))
  files2 <- models_prep_reader_files(box_cfg(), root)
  expect_match(models_box_topn_check(s, files2, root, fenv)$problems, "planted.*top_n = 5L.*does not class", all = FALSE)
  writeLines("planted <- function(b, cfg) lapply(list(b), bls_search, cfg = cfg)", file.path(root, "scripts", "planted_topn.R"))
  expect_match(models_box_topn_check(s, files2, root, fenv)$problems, "INDETERMINATE.*other than by calling", all = FALSE)
})

test_that("8. every reader of a registered key is classed: a planted reader is a problem, and the reader class of a duplicate search exists", {
  expect_true("duplicate_search" %in% MODELS_READER_CLASSES)
  root <- box_fix_root()
  writeLines("planted <- function(cfg) cfg$bls_top_n", file.path(root, "R", "planted_reader.R"))
  expect_match(models_box_registry_problems(box_sub(), box_fix_config(), box_cfg(), CONFIG_MODELS, root = root), "planted_reader.R.*bls_top_n.*not classed", all = FALSE)
})

test_that("9. every registered key is in the stage lists the search and the injection runs receive", {
  cfg <- box_fix_config()
  cfg$CONFIG_STAGES$calibrate <- setdiff(cfg$CONFIG_STAGES$calibrate, "bls_top_n")
  expect_match(models_box_stage_problems(box_sub(), cfg$CONFIG_STAGES), "bls_top_n.*not in CONFIG_STAGES\\$calibrate", all = FALSE)
  cfg2 <- box_fix_config()
  cfg2$CONFIG_STAGES$search <- setdiff(cfg2$CONFIG_STAGES$search, "bls_objective")
  expect_match(models_box_stage_problems(box_sub(), cfg2$CONFIG_STAGES), "bls_objective.*not in CONFIG_STAGES\\$search", all = FALSE)
})

test_that("10. #87: every value with no recorded reason is accepted by the owner; a new one that is not, or an acceptance without a date, is a problem", {
  s <- box_sub()
  sc <- box_cfg()
  expect_identical(models_box_rationale_problems(s, sc), character(0))
  # the owner accepted exactly the seven settings and two constants that have no recorded reason
  none <- c(vapply(Filter(function(x) isFALSE(x$recorded), s$settings), function(x) x$id, character(1)),
            vapply(Filter(function(x) isFALSE(x$recorded), s$constants), function(x) x$id, character(1)))
  expect_length(none, 9L)
  # a planted setting with no reason and no acceptance is a problem (the check can fail)
  s2 <- s
  s2$settings[[length(s2$settings) + 1L]] <- list(id = "planted_setting", recorded = FALSE)
  expect_match(models_box_rationale_problems(s2, sc), "setting 'planted_setting'.*no recorded reason and not accepted", all = FALSE)
  # an acceptance taken away from a constant is a problem
  s3 <- s
  s3$constants[[which(vapply(s3$constants, function(x) identical(x$id, "astropy_method"), logical(1)))]]$accepted <- NULL
  expect_match(models_box_rationale_problems(s3, sc), "constant 'astropy_method'.*not accepted", all = FALSE)
  # an acceptance of a value that has a recorded reason is a problem
  s4 <- s
  s4$settings[[which(vapply(s4$settings, function(x) identical(x$id, "bls_period_grid"), logical(1)))]]$accepted <- TRUE
  expect_match(models_box_rationale_problems(s4, sc), "bls_period_grid.*recorded reason", all = FALSE)
  # no date, or a date that is not one
  sc2 <- sc
  sc2$accepted_on <- NULL
  expect_match(models_box_rationale_problems(s, sc2), "accepted_on", all = FALSE)
  sc3 <- sc
  sc3$accepted_on <- "yesterday"
  expect_match(models_box_rationale_problems(s, sc3), "accepted_on", all = FALSE)
  # and the registry check as a whole reports it
  expect_identical(models_box_registry_problems(s, box_fix_config(), sc, CONFIG_MODELS, root = project_root), character(0))
  s5 <- s
  s5$settings[[which(vapply(s5$settings, function(x) identical(x$id, "bls_top_n"), logical(1)))]]$accepted <- NULL
  expect_match(models_box_registry_problems(s5, box_fix_config(), sc, CONFIG_MODELS, root = project_root), "setting 'bls_top_n'.*not accepted", all = FALSE)
})
