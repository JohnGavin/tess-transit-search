testthat::local_edition(3)

# plans/0045-models-faq-asteroid-slice.md, tests 2, 3 and 4 (as revised by review rounds 1 and 2): values are read from their home and
# never typed; the worked example reproduces a stored limit (the box-limited branch only); the table of hits is checked against
# itself and against the conclusion table.

models <- function() models_fix_models()
config <- function() MODELS_FIX_CONFIG()
values_of <- function(cfg = config(), root = project_root, m = models()) models_values(m, cfg, CONFIG_MODELS, root = root)

test_that("2. every setting value is read through its config path: the scalar equals the config value, never a typed one", {
  v <- values_of()
  cfg <- config()
  expect_identical(v$scalars$v_minus_t$value, cfg$CONFIG_FLIPPED_TAIL$ft_service$v_minus_t)
  expect_identical(v$scalars$vmag_cap$value, cfg$CONFIG_FLIPPED_TAIL$ft_service$vmag_cap)
  expect_identical(v$scalars$margin_mag$value, cfg$CONFIG_FLIPPED_TAIL$ft_service$margin_mag)
  expect_identical(v$scalars$bin_minutes$value, cfg$CONFIG$bin_minutes)
  expect_identical(v$scalars$aperture_radius$value, ft_aperture_radius(cfg$CONFIG_FLIPPED_TAIL$ft_service)) # derived by the pipeline's own function
  thr <- utils::read.csv(file.path(project_root, cfg$CONFIG_FLIPPED_TAIL$ft_files$thr_main), stringsAsFactors = FALSE)
  expect_identical(v$scalars$s_main$value, thr$value[thr$metric == "flipped_q99"])
  # every scalar says where it came from
  expect_true(all(vapply(v$scalars, function(s) nzchar(s$source), logical(1))))
})

test_that("2. a changed setting changes the page in every place it appears, and the old value is left nowhere", {
  m <- models()
  base <- models_page_text(m, values_of(m = m))
  cfg <- config()
  cfg$CONFIG_FLIPPED_TAIL$ft_service$v_minus_t <- 0.8123
  new <- models_page_text(m, values_of(cfg, m = m))
  places <- lengths(regmatches(unlist(lapply(m$questions, function(q) q$answer)), gregexpr("\\{\\{setting:v_minus_t\\}\\}", unlist(lapply(m$questions, function(q) q$answer)))))
  expect_gt(sum(places), 1L) # the value is used in more than one place
  count <- function(txt, s) lengths(regmatches(txt, gregexpr(s, txt, fixed = TRUE)))
  expect_gte(count(new, "0.8123 mag"), sum(places))
  expect_identical(count(new, "0.7 mag"), 0L)
  expect_gt(count(base, "0.7 mag"), 0L)
  # a scalar that was not the one changed is unchanged
  expect_identical(count(new, " 20 mag"), count(base, " 20 mag"))
})

test_that("2. a typed 0.7 in the words fails the digit scan (the FAQ's test 9, applied)", {
  m <- models_as_faq(models())
  expect_identical(nrow(faq_typed_numbers(m)), 0L)
  bad <- m
  bad$questions[[1L]]$answer <- paste(bad$questions[[1L]]$answer, "The value 0.7 is typed.")
  t <- faq_typed_numbers(bad)
  expect_gt(nrow(t), 0L)
  expect_true("0.7" %in% t$text || "7" %in% t$text)
  spelled <- m
  spelled$questions[[1L]]$answer <- paste(spelled$questions[[1L]]$answer, "A hundred stars.")
  expect_gt(nrow(faq_typed_numbers(spelled)), 0L)
})

# ---- test 3: the worked example --------------------------------------------------------------------------------------------

test_that("3. the first TOP hit by rank whose stored limit equals the box-limited recompute is the example; a crossing-limited one is skipped", {
  w <- models_fix_windows(crossing = 1L)
  s <- models_example_pick(w, 50, 0.7, 20, 10, 42, 1e-6)
  expect_identical(s$status, "ok")
  expect_identical(s$row$tic_id, 12) # rank 1 is crossing-limited (its stored limit is brighter than the box recompute)
  expect_lt(abs(s$recomputed - s$row$best_v_lim), 1e-6)
  expect_identical(s$n_crossing_limited, 1L)
  expect_identical(s$n_box_limited, 4L) # hit windows of every condition, TOP, CTRL and SHIFT
  # the choice is by a rule, not by hand: with the first crossing-limited row made box-limited, it is the example
  expect_identical(models_example_pick(models_fix_windows(crossing = integer()), 50, 0.7, 20, 10, 42, 1e-6)$row$tic_id, 11)
})

test_that("3. a fixture with no box-limited TOP hit gives INDETERMINATE, not a pass", {
  w <- models_fix_windows(crossing = c(1L, 2L, 4L))
  s <- models_example_pick(w, 50, 0.7, 20, 10, 42, 1e-6)
  expect_identical(s$status, "INDETERMINATE")
  expect_null(s$row)
  expect_match(s$reason, "box-limited")
  expect_identical(models_example_pick(models_fix_windows(no_hits = TRUE), 50, 0.7, 20, 10, 42, 1e-6)$status, "INDETERMINATE")
})

test_that("3. the example computed without v_minus_t, or with S from the secondary threshold, does not reproduce the stored limit", {
  cfg <- config()
  v <- values_of()
  ex <- v$example
  expect_identical(ex$status, "ok")
  tol <- CONFIG_MODELS$limit_tol
  expect_lt(abs(ex$recomputed - ex$row$best_v_lim), tol)
  # the recompute as the model computes it, with the example's own window
  f <- function(S = v$scalars$s_main$value, vmt = cfg$CONFIG_FLIPPED_TAIL$ft_service$v_minus_t) {
    ab_limit_vmag(ex$row$tessmag, ex$row$sigma, ex$row$duration / (cfg$CONFIG$bin_minutes / 1440), S, vmt, cfg$CONFIG_FLIPPED_TAIL$ft_service$vmag_cap)
  }
  expect_lt(abs(f() - ex$row$best_v_lim), tol)
  expect_gt(abs(f(vmt = 0) - ex$row$best_v_lim), tol) # without the colour term
  expect_gt(abs(f(S = v$scalars$s_ccd$value) - ex$row$best_v_lim), tol) # with the secondary S
})

test_that("3. the real example is a TOP hit, the first by rank among the box-limited ones, and the page counts the crossing-limited hits by code", {
  v <- values_of()
  w <- utils::read.csv(file.path(project_root, CONFIG_MODELS$windows), stringsAsFactors = FALSE)
  ex <- v$example
  expect_identical(ex$row$condition, "TOP")
  expect_true(isTRUE(ex$row$hit))
  hits <- w[w$hit %in% TRUE & w$query_ok %in% TRUE, ]
  expect_identical(v$scalars$hits_all$value, nrow(hits))
  expect_identical(v$scalars$n_box_limited$value + v$scalars$n_crossing_limited$value, nrow(hits))
  expect_gt(v$scalars$n_crossing_limited$value, 0L)
  earlier <- hits[hits$condition == "TOP" & hits$rank < ex$row$rank, ]
  for (i in seq_len(nrow(earlier))) {
    r <- earlier[i, ]
    n_in <- ab_event_points(NA_real_, r$duration, config()$CONFIG$bin_minutes, ft_aperture_radius(config()$CONFIG_FLIPPED_TAIL$ft_service))
    rec <- ab_limit_vmag(r$tessmag, r$sigma, n_in, v$scalars$s_main$value, config()$CONFIG_FLIPPED_TAIL$ft_service$v_minus_t, config()$CONFIG_FLIPPED_TAIL$ft_service$vmag_cap)
    expect_gt(abs(rec - r$best_v_lim), CONFIG_MODELS$limit_tol) # every earlier TOP hit is crossing-limited
  }
})

# ---- test 4: the table of hits -----------------------------------------------------------------------------------------------

test_that("4. no hit is fainter than its limit: PASS on the real table, FAIL with one planted hit, INDETERMINATE for an empty table", {
  w <- models_fix_windows()
  r <- models_hit_integrity(w, models_fix_conclusion(explained = 3))
  expect_identical(r$faint$result, "PASS")
  expect_identical(r$count$result, "PASS")
  bad <- models_hit_integrity(models_fix_windows(faint = TRUE), models_fix_conclusion(explained = 3))
  expect_identical(bad$faint$result, "FAIL")
  expect_match(bad$faint$detail, "fainter")
  none <- models_hit_integrity(models_fix_windows(no_hits = TRUE), models_fix_conclusion(explained = 3))
  expect_identical(none$faint$result, "INDETERMINATE")
  expect_identical(none$count$result, "INDETERMINATE")
  expect_identical(models_hit_integrity(w[0, ], models_fix_conclusion())$faint$result, "INDETERMINATE")
  real <- values_of()
  expect_identical(real$scalars$integrity_faint$value, "PASS")
})

test_that("4. the TOP hits of the table equal the explained count of the conclusion: a fixture with one hit row removed FAILs", {
  w <- models_fix_windows()
  expect_identical(models_hit_integrity(w, models_fix_conclusion(explained = 3))$count$result, "PASS")
  fewer <- w[-1L, ] # a TOP hit removed
  r <- models_hit_integrity(fewer, models_fix_conclusion(explained = 3))
  expect_identical(r$count$result, "FAIL")
  expect_match(r$count$detail, "3")
  # a conclusion table without the item is INDETERMINATE
  expect_identical(models_hit_integrity(w, models_fix_conclusion()[0, ])$count$result, "INDETERMINATE")
  real <- values_of()
  expect_identical(real$scalars$integrity_count$value, "PASS")
  concl <- utils::read.csv(file.path(project_root, CONFIG_MODELS$conclusion), stringsAsFactors = FALSE)
  expect_identical(as.numeric(real$scalars$explained_top$value), as.numeric(concl$value[concl$item == CONFIG_MODELS$conclusion_items[["explained"]]]))
})

test_that("4. the statements of the room plot are computed: cap count, margin count, and the shift rule only when nothing is capped", {
  v <- values_of()
  w <- utils::read.csv(file.path(project_root, CONFIG_MODELS$windows), stringsAsFactors = FALSE)
  hits <- w[w$hit %in% TRUE & w$query_ok %in% TRUE, ]
  cap <- config()$CONFIG_FLIPPED_TAIL$ft_service$vmag_cap
  expect_identical(v$scalars$n_at_cap$value, sum(hits$best_v_lim >= cap - CONFIG_MODELS$limit_tol))
  expect_identical(v$scalars$n_below_vmt$value, sum(hits$best_v_lim - hits$best_vmag < config()$CONFIG_FLIPPED_TAIL$ft_service$v_minus_t))
  expect_identical(v$choices$s_shift, if (v$scalars$n_at_cap$value == 0L) "exact" else "capped")
  # the fixture with a hit at the cap takes the other statement
  w2 <- models_fix_windows(cap = 11)
  expect_identical(models_values_from_windows(w2, models_fix_conclusion(explained = 3), 50, 0.7, 11, 10, 42, CONFIG_MODELS)$choices$s_shift, "capped")
  w3 <- models_fix_windows(cap = 30)
  expect_identical(models_values_from_windows(w3, models_fix_conclusion(explained = 3), 50, 0.7, 30, 10, 42, CONFIG_MODELS)$choices$s_shift, "exact")
})
