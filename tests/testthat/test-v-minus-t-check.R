testthat::local_edition(3)

# plans/0044-v-minus-t-derived-check.md (GitHub #69): the typed colour correction CONFIG_FLIPPED_TAIL$ft_service$v_minus_t
# is compared, as a check only, with the value derived from the Gaia-colour relations of Stassun et al. 2019.
# The expected numbers (0.430, 0.570, 0.130) are typed here on purpose: this test RECORDS the comparison, so it
# fails if the typed value, a coefficient or the solar colour changes, and the recorded comparison cannot go stale.

cfg <- CONFIG_V_MINUS_T_CHECK
typed <- CONFIG_FLIPPED_TAIL$ft_service$v_minus_t

test_that("Eq. 1 at the solar colour reproduces the offset the paper prints as Eq. 2 (coefficients typed correctly)", {
  # T - G = -0.430 at G_BP - G_RP = 0.82; the paper prints three decimals, so the tolerance is 5e-4
  # (absolute difference: expect_equal()'s tolerance is relative)
  expect_lt(abs(vt_tess_minus_g(cfg$solar_colour, cfg) + cfg$t_offset_sun), 5e-4)
  expect_lt(abs(vt_tess_minus_g(0.82, cfg) - -0.430), 5e-4)
  # able to fail: a coefficient typed wrong by 0.01 is caught
  wrong <- cfg
  wrong$t_minus_g[2L] <- wrong$t_minus_g[2L] + 0.01
  expect_gt(abs(vt_tess_minus_g(0.82, wrong) - -0.430), 5e-4)
})

test_that("the derived V minus T of a Sun-coloured star is 0.570", {
  expect_equal(round(vt_derived_v_minus_t(0.82, cfg), 3), 0.570)
  # the V leg alone: V - G at 0.82 (Eq. 3)
  expect_equal(round(vt_v_minus_g(0.82, cfg), 3), 0.140)
})

test_that("the real config: the typed value is outside the reported scatter of the derived one (recorded, not asserted away)", {
  out <- vt_check(typed, cfg)
  expect_s3_class(out, "data.frame")
  expect_identical(nrow(out), 1L)
  expect_identical(names(out), c("typed", "derived", "difference", "scatter", "difference_in_scatter", "outcome"))
  expect_equal(out$typed, 0.7)
  expect_equal(round(out$derived, 3), 0.570)
  expect_equal(round(out$difference, 3), 0.130)
  expect_equal(out$scatter, 0.046)
  expect_equal(round(out$difference_in_scatter, 1), 2.8)
  expect_identical(out$outcome, "outside_reported_scatter")
})

test_that("the check can fail: agreement, and every way to be indeterminate", {
  derived <- vt_derived_v_minus_t(cfg$solar_colour, cfg)
  # typed equal to derived -> within
  expect_identical(vt_check(derived, cfg)$outcome, "within_reported_scatter")
  # just inside and just outside the scatter
  expect_identical(vt_check(derived + 0.9 * cfg$v_scatter, cfg)$outcome, "within_reported_scatter")
  expect_identical(vt_check(derived - 1.1 * cfg$v_scatter, cfg)$outcome, "outside_reported_scatter")
  # a colour outside Eq. 1's validity range (3.5 is the upper end; 3.6 is just outside, 9 far outside)
  expect_identical(vt_check(typed, cfg, colour = 9)$outcome, "indeterminate")
  expect_identical(vt_check(typed, cfg, colour = 3.6)$outcome, "indeterminate")
  expect_identical(vt_check(typed, cfg, colour = -0.3)$outcome, "indeterminate")
  # a missing or non-finite input
  expect_identical(vt_check(NA_real_, cfg)$outcome, "indeterminate")
  expect_identical(vt_check(Inf, cfg)$outcome, "indeterminate")
  expect_identical(vt_check(typed, cfg, colour = NA_real_)$outcome, "indeterminate")
  # an NA coefficient, and a missing config key
  bad <- cfg
  bad$v_minus_g[2L] <- NA_real_
  expect_identical(vt_check(typed, bad)$outcome, "indeterminate")
  gone <- cfg
  gone$v_scatter <- NULL
  expect_identical(vt_check(typed, gone)$outcome, "indeterminate")
  # an indeterminate row carries NA numbers, never a made-up comparison
  expect_true(is.na(vt_check(NA_real_, cfg)$difference))
})

test_that("a changed typed value or coefficient changes the recorded comparison", {
  # typed value moved to the derived one: no longer outside
  expect_false(identical(vt_check(0.57, cfg)$outcome, vt_check(typed, cfg)$outcome))
  # a coefficient changed by 0.01 moves the derived value
  moved <- cfg
  moved$t_minus_g[2L] <- moved$t_minus_g[2L] + 0.01
  expect_false(isTRUE(all.equal(vt_derived_v_minus_t(0.82, moved), vt_derived_v_minus_t(0.82, cfg))))
})

test_that("the check functions are pure: they take cfg and read no global setting", {
  for (fn in list(vt_tess_minus_g, vt_v_minus_g, vt_derived_v_minus_t, vt_check)) {
    expect_false(any(c("CONFIG", "CONFIG_STAGES", "CONFIG_V_MINUS_T_CHECK") %in%
                       codetools::findGlobals(fn, merge = FALSE)$variables))
  }
})
