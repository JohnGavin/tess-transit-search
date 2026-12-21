testthat::local_edition(3)

# plans/0048-models-box-search-slice.md, Q3: the checks that need astropy (CI has it). The position-to-name mapping of the registry's `forwards`
# is read from the installed astropy, and the page's statement that the score is the signal-to-noise ratio of the depth is a numeric identity.

skip_if_not(reticulate::py_module_available("astropy"), "astropy is not installed in this environment")

test_that("the positions the registry assumes are the names astropy declares", {
  reticulate::py_run_string("import inspect\nfrom astropy.timeseries import BoxLeastSquares as B\nP = list(inspect.signature(B.power).parameters)\nA = list(inspect.signature(B.autoperiod).parameters)")
  power <- unlist(reticulate::py$P)
  autop <- unlist(reticulate::py$A)
  for (f in box_sub()$forwards) {
    if (is.null(f$position)) next
    declared <- if (identical(f$method, "power")) setdiff(power, "self") else setdiff(autop, "self")
    expect_identical(declared[f$position], f$arg, info = paste(f$fn, f$method, f$arg))
  }
})

test_that("with the configured objective the power is the depth over its uncertainty; with another objective it is not (red control)", {
  ap <- reticulate::import("astropy.timeseries", convert = TRUE)
  set.seed(1)
  time <- sort(stats::runif(400, 0, 20))
  flux <- 1 + stats::rnorm(400, 0, 1e-3)
  flux[abs(((time - 1) %% 3.2) - 1.6) < 0.08] <- flux[abs(((time - 1) %% 3.2) - 1.6) < 0.08] - 0.01
  bls <- ap$BoxLeastSquares(time, flux, dy = rep(1e-3, 400))
  periods <- seq(1, 8, length.out = 300)
  snr <- bls$power(periods, CONFIG$bls_durations[CONFIG$bls_durations < 1], objective = CONFIG$bls_objective, method = "fast")
  expect_identical(CONFIG$bls_objective, "snr")
  expect_equal(as.numeric(snr$power), as.numeric(snr$depth_snr), tolerance = 1e-9)
  expect_equal(as.numeric(snr$depth_snr), as.numeric(snr$depth) / as.numeric(snr$depth_err), tolerance = 1e-9)
  lik <- bls$power(periods, CONFIG$bls_durations[CONFIG$bls_durations < 1], objective = "likelihood", method = "fast")
  expect_gt(max(abs(as.numeric(lik$power) - as.numeric(lik$depth_snr))), 1e-3)
})
