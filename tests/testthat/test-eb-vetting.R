testthat::local_edition(3)

# The eclipsing-binary vetting stage (plans/0023-eb-vetting.md): plan 0014's
# checks as a targets stage, thresholds from config.R.

cfg_i <- function() stage_cfg(CONFIG, CONFIG_STAGES$inspect)
cfg_s <- function() stage_cfg(CONFIG, CONFIG_STAGES$search)

# ---- config: one home, own stage group --------------------------------------

test_that("the inspect thresholds are a config stage group of their own", {
  expect_true("inspect" %in% names(CONFIG_STAGES))
  keys <- CONFIG_STAGES$inspect
  expect_true(all(startsWith(keys, "inspect_")))
  # no other stage reads them: editing one outdates the inspect stage only
  others <- unlist(CONFIG_STAGES[setdiff(names(CONFIG_STAGES), "inspect")], use.names = FALSE)
  expect_length(intersect(keys, others), 0L)
  # the code names the thresholds it needs; the group holds exactly those
  expect_setequal(sub("^inspect_", "", keys), INSPECT_THRESHOLD_NAMES)
})

test_that("inspect_thresholds strips the prefix and inspect_star_checks refuses a short list", {
  th <- inspect_thresholds(cfg_i())
  expect_setequal(names(th), INSPECT_THRESHOLD_NAMES)
  expect_identical(th$v_ratio, CONFIG$inspect_v_ratio)
  short <- th[setdiff(names(th), "v_ratio")]
  expect_error(inspect_star_checks(list(), short), "v_ratio")
})

test_that("the shared constants used by the follow-up come from the same config", {
  expect_identical(INSPECT$rjup_max, CONFIG$inspect_rjup_max)
  expect_identical(INSPECT$duration_factor, CONFIG$inspect_duration_factor)
})

# ---- outcome words ------------------------------------------------------------

test_that("a check outcome is FLAG, PASS or INDETERMINATE and never an NA", {
  expect_identical(eb_check_outcome(c(TRUE, FALSE, NA), "S"), c("FLAG", "PASS", "INDETERMINATE"))
  expect_identical(eb_check_outcome(c(TRUE, FALSE, NA), "E"), c("FLAG", "PASS", "INDETERMINATE"))
  # a planet requirement that holds PASSES; one that fails is the concern
  expect_identical(eb_check_outcome(c(TRUE, FALSE, NA), "P"), c("PASS", "FLAG", "INDETERMINATE"))
  expect_error(eb_check_outcome(TRUE, "X"), "group")
})

test_that("the stage outcome never calls an unknown a pass", {
  expect_identical(eb_stage_outcome(c("PASS", "PASS", "PASS", "PASS")), "PASS")
  expect_identical(eb_stage_outcome(c("PASS", "FLAG", "PASS", "PASS")), "FLAG")
  expect_identical(eb_stage_outcome(c("PASS", "INDETERMINATE", "PASS", "PASS")), "INDETERMINATE")
  # a FLAG outranks an unknown
  expect_identical(eb_stage_outcome(c("INDETERMINATE", "FLAG", "PASS", "PASS")), "FLAG")
  expect_identical(eb_stage_outcome(character()), "INDETERMINATE")
})

# ---- synthetic stars --------------------------------------------------------------

# 27 d of 200 s cadences in one segment. "box": 2000 ppm box dips of 0.08 d every
# 3.18 d. "eb": V-shaped dips of 0.12 d, alternating depth (2% and 1%), and an
# equal-depth V at phase 0.5 (a secondary): an eclipsing binary.
eb_cadences <- function(kind = c("box", "eb", "ecc"), tic = 1, seed = 11) {
  kind <- match.arg(kind)
  P <- 3.18
  t_start <- 3990
  t0 <- t_start + 1.5
  time <- t_start + seq(0, 27, by = 200 / 86400)
  flux <- withr::with_seed(seed, 1 + stats::rnorm(length(time), 0, 1e-3))
  if (kind %in% c("box", "ecc")) {
    ph <- time - t0 - round((time - t0) / P) * P
    flux[abs(ph) < 0.04] <- flux[abs(ph) < 0.04] - 2e-3
    if (kind == "ecc") {
      # an eccentric binary: a 1000 ppm box secondary at phase 0.3, not 0.5
      ph3 <- time - t0 - 0.3 * P - round((time - t0 - 0.3 * P) / P) * P
      flux[abs(ph3) < 0.04] <- flux[abs(ph3) < 0.04] - 1e-3
    }
  } else {
    half <- 0.06
    k <- round((time - t0) / P)
    ph <- time - t0 - k * P
    dep <- ifelse(k %% 2 == 0, 0.02, 0.01)
    i <- abs(ph) < half
    flux[i] <- flux[i] - dep[i] * (1 - abs(ph[i]) / half)
    k2 <- round((time - t0 - P / 2) / P)
    ph2 <- time - t0 - P / 2 - k2 * P
    j <- abs(ph2) < half
    flux[j] <- flux[j] - 0.01 * (1 - abs(ph2[j]) / half)
  }
  data.frame(tic_id = tic, time = time, flux = flux, flux_err = 1e-3)
}

# The tables one star needs, as the pipeline stores them.
eb_tables <- function(kind, tic = 1, radius = 1, camera = 1L, duration = NULL) {
  cad <- eb_cadences(kind, tic)
  prep <- inspect_prepare(cad, cfg_s())
  D <- if (!is.null(duration)) duration else if (kind %in% c("box", "ecc")) 0.08 else 0.12
  P <- 3.18
  t0 <- 3991.5
  ev <- transit_events(prep$binned$time, prep$binned$flux, P, t0, D)
  ev <- dplyr::bind_cols(tibble::tibble(tic_id = tic, rank = 1L), ev)
  list(
    cad = cad,
    sel = tibble::tibble(tic_id = tic, rank = 1L),
    stars = tibble::tibble(tic_id = tic, camera = camera, ccd = 1L, tessmag = 10,
                           radius = radius, teff = 5800),
    signals = tibble::tibble(tic_id = tic, rank = 1L, period = P, t0 = t0, duration = D,
                             snr = 20, depth = if (kind %in% c("box", "ecc")) 2e-3 else 7.5e-3,
                             odd_even_sigma = NA_real_),
    events = ev,
    flipped = tibble::tibble(tic_id = numeric(), rank = integer(), period = numeric(),
                             snr = numeric())
  )
}
eb_ctx <- function(tb) {
  list(stars = tb$stars, signals = tb$signals[, c("tic_id", "rank", "period")],
       events_all = tb$events[tb$events$n_in > 0, c("tic_id", "rank", "time")])
}
eb_run <- function(tb, ...) {
  eb_vet_rows(tb$sel, tb$stars, tb$signals, tb$events, tb$flipped, tb$cad, eb_ctx(tb),
              cfg_i(), cfg_s(), ...)
}
outcome_of <- function(long, check) long$outcome[long$check == check]

test_that("a synthetic eclipsing binary FLAGs E1, E2 and E3; a box transit PASSES E1 to E4", {
  eb <- eb_run(eb_tables("eb"))
  expect_equal(nrow(eb), 1L)
  expect_identical(eb$prep_status, "ok")
  long <- eb_vet_long(eb, cfg_i())
  expect_identical(outcome_of(long, "E1_odd_even"), "FLAG")
  expect_identical(outcome_of(long, "E2_secondary"), "FLAG")
  expect_identical(outcome_of(long, "E3_v_shape"), "FLAG")
  expect_identical(eb$eb_outcome, "FLAG")
  expect_identical(eb$rule_verdict, "eclipsing-binary-like")

  box <- eb_run(eb_tables("box"))
  expect_identical(box$prep_status, "ok")
  bl <- eb_vet_long(box, cfg_i())
  expect_identical(bl$outcome[bl$check %in% paste0("E", 1:4, c("_odd_even", "_secondary", "_v_shape", "_too_large"))],
                   rep("PASS", 4L))
  expect_identical(box$eb_outcome, "PASS")
  expect_identical(box$rule_verdict, "planet-like")
  # a PASS with no value says why there is none
  expect_match(bl$reason[bl$check == "S4_flipped"], "no flipped peak")
})

test_that("a FLAG states its value and threshold; the threshold is the configured one", {
  long <- eb_vet_long(eb_run(eb_tables("eb")), cfg_i())
  e1 <- long[long$check == "E1_odd_even", ]
  expect_identical(e1$threshold, CONFIG$inspect_odd_even_sigma)
  expect_gte(abs(e1$value), e1$threshold)
  expect_match(e1$reason, "odd", ignore.case = TRUE)
  expect_match(e1$reason, format(e1$threshold))
})

test_that("the outcome follows the configured threshold: raising it turns a FLAG into a PASS", {
  tb <- eb_tables("eb")
  hi <- cfg_i()
  hi$inspect_odd_even_sigma <- 1e6
  long <- eb_vet_long(eb_vet_rows(tb$sel, tb$stars, tb$signals, tb$events, tb$flipped,
                                  tb$cad, eb_ctx(tb), hi, cfg_s()), hi)
  expect_identical(outcome_of(long, "E1_odd_even"), "PASS")
})

test_that("a check that cannot be computed is INDETERMINATE with its reason, not a PASS", {
  # no stellar radius: E4, P4, P5
  nr <- eb_vet_long(eb_run(eb_tables("box", radius = NA_real_)), cfg_i())
  for (ch in c("E4_too_large", "P4_duration", "P5_size")) {
    expect_identical(outcome_of(nr, ch), "INDETERMINATE")
    expect_match(nr$reason[nr$check == ch], "stellar radius")
  }
  # a box narrower than shape_min_duration_d: E3 (and P3)
  nar <- eb_vet_long(eb_run(eb_tables("box", duration = 0.05)), cfg_i())
  expect_identical(outcome_of(nar, "E3_v_shape"), "INDETERMINATE")
  expect_match(nar$reason[nar$check == "E3_v_shape"], "narrower")
  expect_identical(outcome_of(nar, "P3_not_v"), "INDETERMINATE")
  # the stage outcome of E1 to E4 is then an unknown, not a pass
  w <- eb_run(eb_tables("box", radius = NA_real_))
  expect_identical(w$eb_outcome, "INDETERMINATE")
})

test_that("too few bins at the secondary phase give INDETERMINATE for E2, with the count", {
  tb <- eb_tables("box")
  # demand more bins than a 27-day curve has at phase 0.5
  big <- cfg_i()
  big$inspect_secondary_min_bins <- 1e6L
  w <- eb_vet_rows(tb$sel, tb$stars, tb$signals, tb$events, tb$flipped, tb$cad,
                   eb_ctx(tb), big, cfg_s())
  long <- eb_vet_long(w, big)
  expect_identical(outcome_of(long, "E2_secondary"), "INDETERMINATE")
  expect_match(long$reason[long$check == "E2_secondary"], "bins at phase 0.5")
  expect_gt(w$secondary_n_bins, 0L)
  expect_identical(w$eb_outcome, "INDETERMINATE")
})

test_that("a rebuilt light curve that does not reproduce the stored events is INDETERMINATE, not an abort", {
  tb <- eb_tables("box")
  tb$events$n_in[2] <- tb$events$n_in[2] + 3L
  w <- eb_run(tb)
  expect_match(w$prep_status, "does not reproduce")
  long <- eb_vet_long(w, cfg_i())
  expect_true(all(long$outcome == "INDETERMINATE"))
  expect_true(all(grepl("does not reproduce", long$reason)))
  expect_identical(w$eb_outcome, "INDETERMINATE")
  # and a star with no cadences at all
  tb2 <- eb_tables("box")
  tb2$cad <- tb2$cad[0, ]
  w2 <- eb_run(tb2)
  expect_match(w2$prep_status, "no cadences")
  expect_true(all(eb_vet_long(w2, cfg_i())$outcome == "INDETERMINATE"))
})

# ---- the table of checks ---------------------------------------------------------------

test_that("the long table has one row per star and check, and the summary counts them", {
  a <- eb_run(eb_tables("eb", tic = 1))
  b <- eb_run(eb_tables("box", tic = 2))
  wide <- dplyr::bind_rows(a, b)
  long <- eb_vet_long(wide, cfg_i())
  expect_equal(nrow(long), 2L * nrow(EB_CHECKS))
  expect_true(all(long$outcome %in% c("PASS", "FLAG", "INDETERMINATE")))
  expect_false(anyNA(long$reason))
  expect_setequal(long$check, EB_CHECKS$check)
  s <- eb_vet_summary(long)
  expect_equal(s$n_stars, rep(2L, nrow(EB_CHECKS)))
  expect_equal(s$n_pass + s$n_flag + s$n_indeterminate, s$n_stars)
  e1 <- s[s$check == "E1_odd_even", ]
  expect_equal(c(e1$n_flag, e1$n_pass), c(1L, 1L))
})

test_that("a check with two conditions names both, so its reason cannot contradict its outcome (roborev 15321)", {
  th <- inspect_thresholds(cfg_i())
  w <- eb_run(eb_tables("eb"))
  # E2: the secondary is 5 sigma (>= secondary_sigma) but only 10% of the primary
  # (< secondary_frac): PASS, and the reason must say why, not just "5 vs 3".
  w$secondary_sigma <- 5
  w$secondary_over_primary <- 0.1
  w$E2_secondary <- FALSE
  # P2: the chi-squared p passes but one event holds 95% of the SNR (> top_share_max): FLAG.
  w$events_chisq_p <- 0.5
  w$top_event_snr_share <- 0.95
  w$P2_depths_agree <- FALSE
  # S3: 4 same-camera stars (>= same_camera_min) but the shifted-epoch null has 4 too: PASS.
  w$shared_same_camera <- 4L
  w$shared_null_same_camera <- 4L
  w$S3_other_stars <- FALSE
  # S1: p is below alpha but only one event is near the edge (< min_near): PASS.
  w$near_edge_p <- 0.001
  w$near_edge_n <- 1L
  w$S1_edge <- FALSE
  long <- eb_vet_long(w, cfg_i())
  reason_of <- function(ck) long$reason[long$check == ck]
  expect_identical(outcome_of(long, "E2_secondary"), "PASS")
  expect_match(reason_of("E2_secondary"), "also needs a secondary at least")
  expect_match(reason_of("E2_secondary"), "(here 0.1)", fixed = TRUE)
  expect_match(reason_of("E2_secondary"), eb_num(th$secondary_frac), fixed = TRUE)
  expect_identical(outcome_of(long, "P2_depths_agree"), "FLAG")
  expect_match(reason_of("P2_depths_agree"), "(here 0.95)", fixed = TRUE)
  expect_identical(outcome_of(long, "S3_other_stars"), "PASS")
  expect_match(reason_of("S3_other_stars"), "excess over the shifted-epoch null of at least")
  expect_match(reason_of("S3_other_stars"), "(here 0)", fixed = TRUE)
  expect_identical(outcome_of(long, "S1_edge"), "PASS")
  expect_match(reason_of("S1_edge"), sprintf("also needs at least %s near", eb_num(th$min_near)))
})

# ---- which stars --------------------------------------------------------------------------

test_that("eb_vet_list takes the passing signal of each star above the vetted cutoff", {
  vs <- tibble::tibble(
    tic_id = c(1, 1, 2, 3, 4), rank = c(1L, 2L, 1L, 1L, 1L),
    period = 1, t0 = 0, duration = 0.1,
    snr = c(40, 45, 60, 30, 50), n_events_data = c(1L, 5L, 9L, 9L, 1L)
  )
  vet <- vetting_star_table(
    tibble::tibble(tic_id = 1:4, search_status = "ok", best_snr = c(45, 60, 30, 50),
                   flipped_best_snr = c(1, 1, 1, 1)),
    vs, vs[0, ], 2L
  )
  summ <- tibble::tibble(metric = c("cutoff_vetted", "min_events"), value = c(44, 2))
  got <- eb_vet_list(vs, vet, summ, 2L)
  # star 1: the rank-2 signal passes (45 > 44); star 2: 60; star 3: 30 below; star 4: fails the rule
  expect_equal(got$tic_id, c(2, 1))
  expect_equal(got$rank, c(1L, 2L))
  # an absent or non-finite cutoff is an error, not an empty list
  expect_error(eb_vet_list(vs, vet, summ[1, ][0, ], 2L), "cutoff")
})

# ---- reproduction of plan 0014 -------------------------------------------------------------

test_that("the comparison with plan 0014's flags sees a changed value", {
  old <- data.frame(tic_id = 1:2, S1_edge = c(FALSE, TRUE), E1_odd_even = c(NA, FALSE),
                    rule_verdict = c("systematic", "inconclusive"))
  expect_true(all(eb_vet_compare_flags(old, old)$same))
  new <- old
  new$S1_edge[2] <- FALSE
  cmp <- eb_vet_compare_flags(new, old)
  expect_equal(sum(!cmp$same), 1L)
  expect_identical(cmp$column[!cmp$same], "S1_edge")
  # an NA is a value: NA against FALSE is a difference
  new2 <- old
  new2$E1_odd_even[1] <- FALSE
  expect_equal(sum(!eb_vet_compare_flags(new2, old)$same), 1L)
  # a star missing from the new table is a difference too
  expect_true(any(!eb_vet_compare_flags(old[1, ], old)$same))
})

test_that("the recorded reproduction of plan 0014 has no difference", {
  path <- file.path(project_root, "plans", "eb_vetting_reproduction.csv")
  expect_true(file.exists(path))
  r <- utils::read.csv(path, stringsAsFactors = FALSE)
  expect_equal(length(unique(r$tic_id)), 6L)
  expect_equal(nrow(r), 6L * 14L)
  expect_true(all(r$same))
})

# ---- the targets graph ------------------------------------------------------------------------

test_that("the stage is in the pipeline and nothing upstream depends on it", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  man <- withr::with_dir(project_root, targets::tar_manifest(
    fields = c("name", "command"), callr_function = callr::r
  ))
  eb <- man$name[startsWith(man$name, "eb_")]
  expect_true(all(c("eb_list", "eb_sample", "eb_control", "eb_stars", "eb_checks",
                    "eb_summary") %in% eb))
  # a target must not share its name with a function it calls
  fns <- ls(envir = globalenv())
  expect_identical(intersect(man$name, fns[vapply(fns, function(f) is.function(get(f, globalenv())), logical(1))]),
                   character(0))
  expect_true("cfg_inspect" %in% man$name)
  # no non-stage target mentions an eb_* target or cfg_inspect, except the plan renderers (plan_00NN, R/plan_render.R):
  # they only READ the stage's CSVs to fill the plan tables, and nothing reads them (checked next)
  plans <- man$name[startsWith(man$name, "plan_")]
  expect_true("plan_0023" %in% plans)
  mentions_plan <- vapply(man$command, function(cmd) any(plans %in% all.names(parse(text = cmd)[[1]])), logical(1))
  expect_identical(man$name[mentions_plan], character(0))
  other <- man[!(man$name %in% eb) & man$name != "cfg_inspect" & !(man$name %in% plans), ]
  mention <- vapply(other$command, function(cmd) {
    any(c(eb, "cfg_inspect") %in% all.names(parse(text = cmd)[[1]]))
  }, logical(1))
  expect_identical(other$name[mention], character(0))
})

test_that("editing an inspect threshold outdates the stage and nothing before it", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  scratch <- withr::local_tempdir()
  file.copy(file.path(project_root, "config.R"), scratch)
  dir.create(file.path(scratch, "R"))
  file.copy(file.path(project_root, "R", "config_stage.R"), file.path(scratch, "R"))
  writeLines(c(
    "library(targets)",
    'source("config.R")',
    'tar_source("R")',
    "list2env(stage_cfg_globals(CONFIG, CONFIG_STAGES), envir = globalenv())",
    "list(",
    "  tar_target(cfg_search, CFG_SEARCH),",
    "  tar_target(cfg_inspect, CFG_INSPECT),",
    "  tar_target(searched, cfg_search$bls_max_period),",
    "  tar_target(eb_vet_stage, list(searched, cfg_inspect$inspect_v_ratio))",
    ")"
  ), file.path(scratch, "_targets.R"))
  withr::with_dir(scratch, {
    targets::tar_make(callr_function = callr::r, reporter = "silent")
    expect_identical(targets::tar_outdated(callr_function = callr::r), character(0))
  })
  txt <- readLines(file.path(scratch, "config.R"))
  expect_true(any(grepl("inspect_v_ratio = 2,", txt, fixed = TRUE)))
  writeLines(sub("inspect_v_ratio = 2,", "inspect_v_ratio = 3,", txt, fixed = TRUE),
             file.path(scratch, "config.R"))
  out <- withr::with_dir(scratch, targets::tar_outdated(callr_function = callr::r))
  expect_setequal(out, c("cfg_inspect", "eb_vet_stage"))
})

# ---- the secondary-eclipse scan at all phases (plans/0023-eb-vetting.md, note 2027-01-01, issue #121) ----

# A binned light curve of 27 d (10 min bins), noise 5e-4. Box primary of depth
# `prim` and width D at t0 every P; an optional box secondary of depth `sec` at
# phase `sec_phase` (cycles from the primary).
scan_curve <- function(sec_phase = NULL, sec = 5e-3, prim = 1e-2, P = 3.18, D = 0.12,
                       t0 = 1.5, span = 27, seed = 5) {
  time <- seq(0, span, by = 600 / 86400)
  flux <- withr::with_seed(seed, 1 + stats::rnorm(length(time), 0, 5e-4))
  dist <- function(centre) abs(((time - centre + P / 2) %% P) - P / 2)
  flux[dist(t0) < D / 2] <- flux[dist(t0) < D / 2] - prim
  if (!is.null(sec_phase)) {
    i <- dist(t0 + sec_phase * P) < D / 2
    flux[i] <- flux[i] - sec
  }
  list(time = time, flux = flux, P = P, D = D, t0 = t0, prim = prim)
}
run_scan <- function(cv, th = inspect_thresholds(cfg_i())) {
  eb_secondary_scan(cv$time, cv$flux, cv$P, cv$t0, cv$D, cv$prim, th)
}
# The phase distance between two phases in cycles, modulo 1.
phase_gap <- function(a, b) abs(((a - b + 0.5) %% 1) - 0.5)

test_that("the scan's settings are inspect thresholds with their one home in config.R", {
  expect_true(all(c("secondary_scan_sigma", "secondary_scan_step", "secondary_scan_exclude") %in%
                    INSPECT_THRESHOLD_NAMES))
  expect_identical(inspect_thresholds(cfg_i())$secondary_scan_sigma, CONFIG$inspect_secondary_scan_sigma)
  expect_gt(CONFIG$inspect_secondary_scan_sigma, CONFIG$inspect_secondary_sigma)
})

test_that("an eccentric binary with its secondary at phase 0.3 is FLAGged by the scan and missed at 0.5 only", {
  cv <- scan_curve(sec_phase = 0.3)
  r <- run_scan(cv)
  expect_identical(r$verdict, "FLAG")
  expect_lt(phase_gap(r$phase, 0.3), 0.02)
  expect_gte(r$sigma, CONFIG$inspect_secondary_scan_sigma)
  expect_equal(r$depth, 5e-3, tolerance = 0.2)
  # E2 looks at phase 0.5 only and finds nothing there
  fd <- fold_depths(cv$time, cv$flux, cv$P, cv$t0, cv$D)
  expect_lt(fd$secondary$depth / fd$secondary$err, CONFIG$inspect_secondary_sigma)
})

test_that("a circular binary with its secondary at 0.5 is found by both the scan and E2", {
  cv <- scan_curve(sec_phase = 0.5)
  r <- run_scan(cv)
  expect_identical(r$verdict, "FLAG")
  expect_lt(phase_gap(r$phase, 0.5), 0.02)
  fd <- fold_depths(cv$time, cv$flux, cv$P, cv$t0, cv$D)
  expect_gte(fd$secondary$depth / fd$secondary$err, CONFIG$inspect_secondary_sigma)
})

test_that("a clean transit PASSes with a finite depth limit below the primary depth", {
  cv <- scan_curve(sec_phase = NULL)
  r <- run_scan(cv)
  expect_identical(r$verdict, "PASS")
  expect_true(is.finite(r$limit_depth))
  expect_gt(r$limit_depth, 0)
  expect_lt(r$limit_depth, cv$prim * CONFIG$inspect_secondary_frac)
  expect_equal(r$limit_over_primary, r$limit_depth / cv$prim)
  expect_lt(r$sigma, CONFIG$inspect_secondary_scan_sigma)
})

test_that("too little data is INDETERMINATE with no limit, and so is an unusable primary", {
  cv <- scan_curve(sec_phase = 0.3)
  few <- eb_secondary_scan(cv$time[1:3], cv$flux[1:3], cv$P, cv$t0, cv$D, cv$prim,
                           inspect_thresholds(cfg_i()))
  expect_identical(few$verdict, "INDETERMINATE")
  expect_true(is.na(few$limit_depth))
  expect_match(few$reason, "bins|window", ignore.case = TRUE)
  # a primary depth that is not positive cannot be compared with
  np <- eb_secondary_scan(cv$time, cv$flux, cv$P, cv$t0, cv$D, -1e-3, inspect_thresholds(cfg_i()))
  expect_identical(np$verdict, "INDETERMINATE")
  expect_match(np$reason, "primary")
  # a period too short to leave room outside the primary window
  short <- eb_secondary_scan(cv$time, cv$flux, 0.2, cv$t0, cv$D, cv$prim, inspect_thresholds(cfg_i()))
  expect_identical(short$verdict, "INDETERMINATE")
  expect_error(eb_secondary_scan(cv$time, cv$flux, cv$P, cv$t0, cv$D, cv$prim, list()), "secondary_scan")
})

test_that("with no valid window the reason names the real cause (roborev 19635)", {
  th <- inspect_thresholds(cfg_i())
  # too few bins in every window: the bins text stays
  cv <- scan_curve(sec_phase = 0.3)
  few <- eb_secondary_scan(cv$time[1:3], cv$flux[1:3], cv$P, cv$t0, cv$D, cv$prim, th)
  expect_identical(few$verdict, "INDETERMINATE")
  expect_match(few$reason, "fewer than 5 bins in every window")
  # constant flux outside a box primary: plenty of bins and reference, no scatter
  flat <- scan_curve()
  flat$flux <- rep(1, length(flat$time))
  flat$flux[abs(((flat$time - flat$t0 + flat$P / 2) %% flat$P) - flat$P / 2) < flat$D / 2] <- 1 - flat$prim
  r <- run_scan(flat, th)
  expect_identical(r$verdict, "INDETERMINATE")
  expect_match(r$reason, "scatter")
  expect_no_match(r$reason, "fewer than")
  # period about twice the duration: the one window fills the orbit outside the primary
  tight <- scan_curve(P = 0.24)
  r2 <- run_scan(tight, th)
  expect_identical(r2$verdict, "INDETERMINATE")
  expect_match(r2$reason, "reference points")
  expect_no_match(r2$reason, "fewer than 5 bins")
})

test_that("the stage reports the scan beside E2 and leaves E2 and the stage outcome as they were", {
  tb <- eb_tables("ecc")
  w <- eb_run(tb)
  expect_identical(w$prep_status, "ok")
  expect_identical(w$secondary_scan_verdict, "FLAG")
  expect_lt(phase_gap(w$secondary_scan_phase, 0.3), 0.03)
  long <- eb_vet_long(w, cfg_i())
  # E2 (phase 0.5) does not see it, and the committed per-check rows are unchanged
  expect_identical(outcome_of(long, "E2_secondary"), "PASS")
  expect_equal(nrow(long), nrow(EB_CHECKS))
  expect_identical(w$eb_outcome, "PASS")
  # a clean box transit: PASS with a finite limit
  b <- eb_run(eb_tables("box"))
  expect_identical(b$secondary_scan_verdict, "PASS")
  expect_true(is.finite(b$secondary_scan_limit_ppm))
  # a star whose checks could not run has an unknown scan, not a pass
  tb2 <- eb_tables("box")
  tb2$cad <- tb2$cad[0, ]
  expect_true(is.na(eb_run(tb2)$secondary_scan_verdict) ||
                eb_run(tb2)$secondary_scan_verdict == "INDETERMINATE")
})

# ---- roborev 19608 / 19609: the grid ends, the per-window reference, the coverage ----

# Add a box dip of `depth` and width `width` days centred `at` days after the
# primary centre (every orbit) to a scan_curve().
add_dip <- function(cv, at, width, depth) {
  i <- abs(fold_phase(cv$time, cv$P, cv$t0 + at)) < width / 2
  cv$flux[i] <- cv$flux[i] - depth
  cv
}
# Drop the points whose phase (cycles from the primary centre) is in [from, to).
drop_phases <- function(cv, from, to) {
  ph <- (fold_phase(cv$time, cv$P, cv$t0) / cv$P) %% 1
  keep <- !(ph >= from & ph < to)
  cv$time <- cv$time[keep]
  cv$flux <- cv$flux[keep]
  cv
}

test_that("the window centres reach both ends of the allowed range, so the strip before the next primary is scanned (19609 #1, 19608 #2)", {
  # period 0.5628 d, duration 0.201 d: allowed centres 0.201 to 0.3618 d; a stepped grid
  # of 0.1005 stops at 0.3015 and leaves phases 0.402 to 0.462 d in no window
  cv <- add_dip(scan_curve(P = 0.5628, D = 0.201, t0 = 0.3), at = 0.43, width = 0.04, depth = 0.03)
  r <- run_scan(cv)
  expect_identical(r$verdict, "FLAG")
  # the window that holds the dip is the one centred on the added last centre; the
  # centre before it (0.3015 d) ends at 0.402 d, before the dip starts (0.41 d)
  th <- inspect_thresholds(cfg_i())
  centre <- r$phase * cv$P
  expect_equal(centre, cv$P - th$secondary_scan_exclude * cv$D, tolerance = 1e-8)
  expect_lt(abs(centre - 0.43), cv$D / 2 - 0.02)
  expect_gte(r$n_total, 3L)
})

test_that("the scan's error includes the reference median's uncertainty, so sigma on pure noise has unit spread (19613 #2)", {
  # One window only (exclude = P / (2 D) puts first = last = P / 2): the window is 0.201 d
  # of the 0.5628 d orbit and, with the window and the primary left out, the reference
  # holds only 0.161 d. depth / err on pure noise should then have a standard deviation
  # of 1 (the old spread / sqrt(n) gives about 1.7). 300 curves: the standard error of a
  # standard deviation is about 1 / sqrt(2 x 300) = 4%, so 0.85 to 1.15 is about 3.5 of them.
  P <- 0.5628
  D <- 0.201
  th <- inspect_thresholds(cfg_i())
  th$secondary_scan_exclude <- P / (2 * D)
  sig <- vapply(seq_len(300L), function(s) {
    cv <- scan_curve(prim = 0, P = P, D = D, t0 = 0.3, span = 27, seed = 1000L + s)
    r <- eb_secondary_scan(cv$time, cv$flux, P, cv$t0, D, 1e-2, th)
    r$sigma
  }, numeric(1))
  expect_false(anyNA(sig))
  expect_gt(stats::sd(sig), 0.85)
  expect_lt(stats::sd(sig), 1.15)
})

test_that("the reference and the scatter leave the window out, so a wide secondary is still found (19609 #2)", {
  cv <- scan_curve(sec_phase = 0.5, P = 0.5628, D = 0.201)
  r <- run_scan(cv)
  expect_identical(r$verdict, "FLAG")
  fd <- fold_depths(cv$time, cv$flux, cv$P, cv$t0, cv$D)
  expect_gte(fd$secondary$depth / fd$secondary$err, CONFIG$inspect_secondary_sigma)
  expect_gt(r$depth, 0.5 * 5e-3)
  # a clean transit with the same period and duration still passes
  clean <- run_scan(scan_curve(P = 0.5628, D = 0.201))
  expect_identical(clean$verdict, "PASS")
})

test_that("the scan states how many windows were valid of how many, and low coverage is INDETERMINATE (19609 #3)", {
  full <- run_scan(scan_curve())
  expect_identical(full$n_valid, full$n_total)
  expect_match(full$reason, sprintf("%d of %d", full$n_valid, full$n_total))
  expect_true(CONFIG$inspect_secondary_scan_min_coverage > 0 && CONFIG$inspect_secondary_scan_min_coverage <= 1)
  # a gap over part of the folded orbit: fewer valid than total windows, still decided
  some <- run_scan(drop_phases(scan_curve(), 0.2, 0.3))
  expect_lt(some$n_valid, some$n_total)
  expect_gte(some$n_valid / some$n_total, CONFIG$inspect_secondary_scan_min_coverage)
  expect_identical(some$verdict, "PASS")
  expect_match(some$reason, sprintf("%d of %d", some$n_valid, some$n_total))
  # most of the orbit missing: coverage below the share, not a PASS
  low <- run_scan(drop_phases(scan_curve(), 0.15, 0.9))
  expect_lt(low$n_valid / low$n_total, CONFIG$inspect_secondary_scan_min_coverage)
  expect_identical(low$verdict, "INDETERMINATE")
  expect_true(is.na(low$flag))
  expect_match(low$reason, "coverage")
  # a FLAG stands whatever the coverage
  flagged <- run_scan(drop_phases(scan_curve(sec_phase = 0.3), 0.4, 0.95))
  expect_lt(flagged$n_valid / flagged$n_total, CONFIG$inspect_secondary_scan_min_coverage)
  expect_identical(flagged$verdict, "FLAG")
})

test_that("the counts are columns of the stage's star table (19609 #3)", {
  b <- eb_run(eb_tables("box"))
  expect_true(all(c("secondary_scan_n_valid", "secondary_scan_n_windows") %in% names(b)))
  expect_lte(b$secondary_scan_n_valid, b$secondary_scan_n_windows)
})
