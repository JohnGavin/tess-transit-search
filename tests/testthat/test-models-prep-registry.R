testthat::local_edition(3)

# plans/0046-models-search-prep-slice.md, tests 1, 2 and 5 (as revised by F1 to F4, F9, F12 and F13): the registry of the second
# model (light-curve preparation and the noise cutoff) against the code. Every formal classed, every `cfg$<key>` read classed, every
# reader of a registered key in the whole code base classed, every setting in the stage list its function receives, and the 99%
# choice agreeing at every place that holds it. Each check is PASS, FAIL or INDETERMINATE and each is seen red below.

problems <- function(sub = prep_sub(), config = prep_fix_config(), root = project_root, fenv = globalenv()) {
  models_prep_registry_problems(sub, config, prep_cfg(), CONFIG_MODELS, root = root, fenv = fenv)
}

test_that("0. the committed registry of the second model and the code agree: no problem", {
  expect_identical(problems(), character(0))
  expect_identical(models_sub_ids(models_fix_models()), c("search_prep", "box_search")) # plan 0048 added the third model
})

test_that("1. every formal of the preparation functions is classed; a planted formal, a gone formal and a bad class are problems", {
  s <- prep_sub()
  expect_setequal(names(s$formals), c("segment_ids", "normalise_lc", "trim_edges", "prepare_lc", "bin_lightcurve", "prepare_binned",
                                      "search_one", "threshold_table"))
  fenv <- new.env(parent = globalenv())
  fenv$trim_edges <- function(time, segment, trim_days, planted) NULL
  expect_match(models_prep_formal_problems(s, fenv), "trim_edges.*planted.*not classed", all = FALSE)
  s2 <- s
  s2$formals$trim_edges$gone <- list(class = "data", reason = "a formal that is no longer there")
  expect_match(models_prep_formal_problems(s2, globalenv()), "gone.*no longer", all = FALSE)
  s3 <- s
  s3$formals$trim_edges$trim_days$class <- "knob"
  expect_match(models_prep_formal_problems(s3, globalenv()), "knob", all = FALSE)
  # a setting-class formal with no entry, and an entry that feeds a data formal
  s4 <- s
  s4$settings <- Filter(function(x) x$id != "seg_edge_trim_days", s4$settings)
  expect_match(models_prep_formal_problems(s4, globalenv()), "trim_edges.*trim_days.*no entry", all = FALSE)
  s5 <- s
  s5$settings[[1L]]$feeds[[1L]] <- list(fn = "trim_edges", arg = "time")
  expect_match(models_prep_formal_problems(s5, globalenv()), "time.*not setting", all = FALSE)
  # the list formals: search_one and threshold_table take a whole `cfg`; each needs an entry that says which keys it reads
  s6 <- s
  s6$settings <- Filter(function(x) x$id != "min_binned_points", s6$settings)
  expect_match(models_prep_cfg_problems(s6, project_root), "search_one.*min_binned_points.*not classed", all = FALSE)
  s7 <- s
  s7$settings <- Filter(function(x) !any(vapply(x$cfg_feeds, function(f) identical(f$fn, "threshold_table"), logical(1))), s7$settings)
  expect_match(models_prep_formal_problems(s7, globalenv()), "threshold_table.*cfg.*no entry", all = FALSE)
})

test_that("1. every `cfg$<key>` a function reads is a registered setting or has a reason; a planted read is a problem (the body scan)", {
  s <- prep_sub()
  r <- models_cfg_reads(file.path(project_root, "R/search.R"), "search_one", "cfg")
  expect_setequal(r$keys, c("bin_minutes", "seg_gap_days", "seg_min_points", "seg_edge_trim_days", "min_binned_points"))
  expect_identical(r$passed_on, "bls_search")
  expect_setequal(models_cfg_reads(file.path(project_root, "R/calibrate.R"), "threshold_table", "cfg")$keys, "threshold_probs")
  expect_identical(models_prep_cfg_problems(s, project_root), character(0))
  # red: a new key read in a scratch copy of the function
  root <- prep_fix_root()
  prep_fix_edit(root, "R/search.R", function(l) sub("if (nrow(b) < cfg$min_binned_points) {", "if (nrow(b) < cfg$min_binned_points + cfg$planted_key) {", l, fixed = TRUE))
  expect_match(models_prep_cfg_problems(s, root), "search_one.*planted_key.*not classed", all = FALSE)
  # red: the whole list handed on to a function the registry does not name
  root2 <- prep_fix_root()
  prep_fix_edit(root2, "R/search.R", function(l) sub("flip <- timed(bls_search(b$time, 2 - b$flux, b$err, cfg, top_n = 1L))", "flip <- timed(other_search(b$time, 2 - b$flux, b$err, cfg, top_n = 1L))", l, fixed = TRUE))
  expect_match(models_prep_cfg_problems(s, root2), "other_search.*passed on|passed on.*other_search|bls_search", all = FALSE)
  # the scan reads a function it is given: an absent function is INDETERMINATE
  expect_match(models_prep_cfg_problems(s, root2, files = c(search_one = "R/no_such_file.R")), "INDETERMINATE", all = FALSE)
})

test_that("1. every reader of a registered key in the whole code base is classed (F2, F13); a read under a new formal name fails", {
  s <- prep_sub()
  keys <- unlist(lapply(s$settings, function(x) vapply(x$homes, function(h) sub("^.*\\$", "", h$path), character(1))))
  rd <- models_readers(models_prep_reader_files(prep_cfg(), project_root), keys, project_root)
  expect_gt(nrow(rd$reads), 40L)
  expect_true(all(c("file", "line", "within", "key", "lhs") %in% names(rd$reads)))
  expect_true(any(rd$reads$file == "R/search.R" & rd$reads$within == "search_one" & rd$reads$key == "seg_gap_days"))
  expect_true(any(rd$reads$file == "R/flipped_tail.R"))
  expect_true(any(startsWith(rd$reads$file, "scripts/")))
  expect_false(any(startsWith(rd$reads$file, "scripts/archive")))
  res <- models_prep_reader_problems(s, project_root, prep_cfg())
  expect_identical(res$problems, character(0))
  expect_identical(res$indeterminate, character(0))
  # every class is one of the four and has a reason
  for (rule in s$readers) {
    expect_true(rule$class %in% c("this_model", "another_model", "duplicate_preparation", "not_a_read"))
    expect_true(nzchar(trimws(rule$reason)))
  }
  # red: a read of seg_gap_days under a new formal name, in a new file of a scratch copy
  root <- prep_fix_root()
  writeLines(c("planted_reader <- function(cfg_planted) {", "  cfg_planted$seg_gap_days * 2", "}"), file.path(root, "R", "zz_planted.R"))
  p <- models_prep_reader_problems(s, root, prep_cfg())$problems
  expect_match(p, "zz_planted.R.*planted_reader.*seg_gap_days.*not classed", all = FALSE)
  # red: a rule that matches no reader is stale
  s2 <- s
  s2$readers[[length(s2$readers) + 1L]] <- list(file = "R/no_such_file.R", class = "another_model", reason = "a stale rule")
  expect_match(models_prep_reader_problems(s2, project_root, prep_cfg())$problems, "no_such_file.R.*matches no reader", all = FALSE)
})

test_that("1. a read the scan cannot attribute is INDETERMINATE, not a pass: cfg[[k]] and with(cfg, ...)", {
  s <- prep_sub()
  root <- prep_fix_root()
  writeLines(c("planted_a <- function(cfg, k) {", "  cfg[[k]]", "}", "planted_b <- function(cfg) {", "  with(cfg, seg_gap_days)", "}"), file.path(root, "R", "zz_planted.R"))
  res <- models_prep_reader_problems(s, root, prep_cfg())
  expect_match(res$indeterminate, "zz_planted.R.*planted_a", all = FALSE)
  expect_match(res$indeterminate, "zz_planted.R.*planted_b", all = FALSE)
  expect_match(models_prep_registry_problems(s, prep_fix_config(), prep_cfg(), CONFIG_MODELS, root = root), "INDETERMINATE", all = FALSE)
})

test_that("2. each registered key is in the stage list its function receives; search_one gets cfg_search and threshold_table cfg_threshold", {
  s <- prep_sub()
  expect_identical(models_prep_stage_problems(s, CONFIG_STAGES, project_root, prep_cfg()), character(0))
  # red: seg_gap_days registered against the threshold stage
  s2 <- s
  at <- which(vapply(s2$settings, function(x) x$id, character(1)) == "seg_gap_days")
  s2$settings[[at]]$stage <- "threshold"
  expect_match(models_prep_stage_problems(s2, CONFIG_STAGES, project_root, prep_cfg()), "seg_gap_days.*threshold", all = FALSE)
  # red: a stage list that lost the key
  st <- CONFIG_STAGES
  st$search <- setdiff(st$search, "seg_edge_trim_days")
  expect_match(models_prep_stage_problems(s, st, project_root, prep_cfg()), "seg_edge_trim_days.*search", all = FALSE)
  # red: the targets file passes another settings list to search_one
  root <- prep_fix_root()
  prep_fix_edit(root, "_targets.R", function(l) sub("searched, search_one(fetched, cfg_search),", "searched, search_one(fetched, cfg_calibrate),", l, fixed = TRUE))
  expect_match(models_prep_stage_problems(s, CONFIG_STAGES, root, prep_cfg()), "search_one.*cfg_calibrate.*cfg_search", all = FALSE)
  root2 <- prep_fix_root()
  prep_fix_edit(root2, "_targets_ccd_search.R", function(l) sub("threshold_table(search_results, search_results, cfg_threshold)", "threshold_table(search_results, search_results, cfg_search)", l, fixed = TRUE))
  expect_match(models_prep_stage_problems(s, CONFIG_STAGES, root2, prep_cfg()), "threshold_table.*cfg_search.*cfg_threshold", all = FALSE)
  # red: the settings target is built from another stage list
  root3 <- prep_fix_root()
  prep_fix_edit(root3, "_targets.R", function(l) sub("tar_target(cfg_search, CFG_SEARCH),", "tar_target(cfg_search, CFG_CALIBRATE),", l, fixed = TRUE))
  expect_match(models_prep_stage_problems(s, CONFIG_STAGES, root3, prep_cfg()), "does not hold tar_target\\(cfg_search, CFG_SEARCH\\)", all = FALSE)
})

test_that("1. every setting is passed at a call site in the way written, and the walker can fail", {
  s <- prep_sub()
  sites <- models_call_sites(file.path(project_root, prep_cfg()$call_site_files), names(s$formals), globalenv())
  expect_true(all(c("prepare_binned", "prepare_lc", "normalise_lc", "segment_ids", "trim_edges", "bin_lightcurve") %in% sites$fn))
  root <- prep_fix_root()
  prep_fix_edit(root, "R/search.R", function(l) sub("cfg$seg_gap_days,", "cfg$seg_gap_days_renamed,", l, fixed = TRUE))
  expect_match(models_prep_registry_problems(s, prep_fix_config(), prep_cfg(), CONFIG_MODELS, root = root), "gap_days.*not passed", all = FALSE)
})

# ---- test 5: the 99% choice ---------------------------------------------------------------------------------------------------

test_that("5. the cutoff probability is the same literal at every place that holds it, and the places are the registered ones", {
  s <- prep_sub()
  res <- models_cutoff_literals(s, project_root)
  expect_identical(res$status, "PASS")
  expect_identical(res$cutoff, 0.99)
  expect_identical(res$upper, 0.999)
  expect_gte(nrow(res$places), 4L)
  expect_identical(models_cutoff_problems(s, prep_fix_config(), prep_cfg(), project_root), character(0))
  # red: one place changes without the others
  root <- prep_fix_root()
  prep_fix_edit(root, "R/vetting.R", function(l) sub("prob = 0.99", "prob = 0.95", l, fixed = TRUE))
  expect_match(models_cutoff_problems(s, prep_fix_config(), prep_cfg(), root), "vetting_cutoff.*0.95.*0.99|0.99.*vetting_cutoff", all = FALSE)
  # red: a literal place that is not registered (a new 0.99 in a function the registry does not list)
  root2 <- prep_fix_root()
  writeLines(c("planted_cut <- function(x) {", "  stats::quantile(x, 0.99)", "}"), file.path(root2, "R", "zz_planted.R"))
  expect_match(models_cutoff_problems(s, prep_fix_config(), prep_cfg(), root2), "zz_planted.R.*planted_cut.*0.99.*not registered", all = FALSE)
  # a place that cannot be read is INDETERMINATE
  root3 <- prep_fix_root()
  prep_fix_edit(root3, "R/vetting.R", function(l) sub("vetting_cutoff <- function(flipped_vetted, prob = 0.99)", "vetting_cutoff_renamed <- function(flipped_vetted, prob = 0.99)", l, fixed = TRUE))
  expect_match(models_cutoff_problems(s, prep_fix_config(), prep_cfg(), root3), "INDETERMINATE.*vetting_cutoff", all = FALSE)
})

test_that("5. 0.99 and 0.999 are both in threshold_probs, so match() cannot silently return NA (F1)", {
  s <- prep_sub()
  cfgs <- prep_fix_config()
  expect_identical(models_cutoff_problems(s, cfgs, prep_cfg(), project_root), character(0))
  cfgs$CONFIG$threshold_probs <- setdiff(cfgs$CONFIG$threshold_probs, 0.99)
  expect_match(models_cutoff_problems(s, cfgs, prep_cfg(), project_root), "threshold_probs.*0.99", all = FALSE)
  cfgs2 <- prep_fix_config()
  cfgs2$CONFIG$threshold_probs <- setdiff(cfgs2$CONFIG$threshold_probs, 0.999)
  expect_match(models_cutoff_problems(s, cfgs2, prep_cfg(), project_root), "threshold_probs.*0.999", all = FALSE)
})

test_that("5. every consumer selects the name built from quantile_label(0.99) (F1, F12): the same name everywhere, or a reason", {
  s <- prep_sub()
  lab <- models_cutoff_names(0.99, 0.999)
  expect_true(all(c("flipped_q99", "n_real_above_flipped_q99", "share_real_above_flipped_q99", "n_real_above_global_q99") %in% lab$cutoff))
  expect_true("flipped_q99_9" %in% lab$upper)
  expect_identical(lab$cutoff[1L], paste0("flipped_", quantile_label(0.99)))
  cons <- models_cutoff_consumers(s, prep_cfg(), project_root)
  expect_gt(nrow(cons$names), 20L)
  expect_true(all(c("R/vetting.R", "R/variable_flag.R", "R/flipped_evidence.R", "R/ccd_search.R", "scripts/record_ccd_search.R", "models/models.yml") %in% cons$names$file))
  expect_true(any(grepl("\\.js$", cons$names$file))) # the dashboard's JavaScript is searched as text
  expect_identical(cons$problems, character(0))
  # red: one consumer reads the q95 name, in a scratch copy
  root <- prep_fix_root()
  prep_fix_edit(root, "R/vetting.R", function(l) sub("\"flipped_q99\"", "\"flipped_q95\"", l, fixed = TRUE))
  expect_match(models_cutoff_consumers(s, prep_cfg(), root)$problems, "vetting.R.*flipped_q95", all = FALSE)
  # red: the same in the JavaScript
  root2 <- prep_fix_root()
  prep_fix_edit(root2, "dashboard/lib/charts-sector.js", function(l) sub("th.n_real_above_flipped_q99", "th.n_real_above_flipped_q95", l, fixed = TRUE))
  expect_match(models_cutoff_consumers(s, prep_cfg(), root2)$problems, "charts-sector.js.*n_real_above_flipped_q95", all = FALSE)
  # the names the consumers should select follow the literal: a scratch literal of 0.95 makes the q99 consumers the problem
  expect_true("flipped_q95" %in% models_cutoff_names(0.95, 0.999)$cutoff)
})
