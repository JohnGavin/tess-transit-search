testthat::local_edition(3)

# plans/0055-neighbour-census.md (GitHub #115): the census of neighbouring stars. Every catalogue reply below is made up
# (19-digit ids included) and the network is never touched: the request code is given a fetch function, and the real one
# (followup_http) is replaced by a function that fails the test if it is called. The expected numbers are typed here on
# purpose: each test RECORDS what the rule gives, so a changed rule or setting fails it.

ncfg <- utils::modifyList(CONFIG_NEIGHBOURS, list(cone_radius_arcsec = 60)) # a scratch copy: the fixture's stars are at 10, 30, 40 and 100 arcsec
fit <- FOLLOWUP

TARGET <- "1000000000000000001"
BRIGHT <- "1000000000000000002"
FAINT <- "1000000000000000003"
NO_MAG <- "1000000000000000004"
FAR <- "1000000000000000005"

fixture_text <- function() {
  paste(readLines(test_path("fixtures", "neighbour_cone.csv"), warn = FALSE), collapse = "\n")
}
fixture_cone <- function() neighbour_read_cone(fixture_text())

# the cone of the fixture without the listed source ids
cone_without <- function(ids) {
  cone <- fixture_cone()
  cone$data <- cone$data[!cone$data$source_id %in% ids, , drop = FALSE]
  cone
}

ok_row <- function(...) {
  base <- list(tic_status = "ok", tic_message = NA_character_, tic_gaia_dr2_id = "2000000000000000001",
               tic_ra = 150, tic_dec = 20, tic_tmag = 9.5, tic_contratio = NA_real_, tic_version = "20190415")
  base[names(list(...))] <- list(...)
  tibble::as_tibble(base)
}
ids_row <- function(status = "ok", dr3 = TARGET) {
  tibble::tibble(ids_status = status, ids_message = NA_character_, dr3_source_id = dr3, n_candidates = 1L)
}
star_row <- function(depth = 0.01, tic_id = 111, role = "above_vetted") {
  tibble::tibble(tic_id = tic_id, role = role, depth = depth)
}

verdict_of <- function(depth = 0.01, cone = fixture_cone(), tic = ok_row(), ids = ids_row(), cfg = ncfg) {
  neighbour_star_row(star_row(depth), tic, ids, cone, cfg, fit)
}

# ---- the magnitude limit ------------------------------------------------------------------------------------------------

test_that("the magnitude limit is -2.5 log10(depth): a 1 per cent dip reaches 5 magnitudes, a 0.01 per cent dip 10", {
  expect_equal(neighbour_mag_limit(0.01), 5)
  expect_equal(neighbour_mag_limit(1e-4), 10)
  expect_equal(neighbour_mag_limit(0.1), 2.5)
  expect_equal(neighbour_mag_limit(1), 0)
  # a shallower dip is reachable from a fainter neighbour (the sign, not only the size)
  expect_gt(neighbour_mag_limit(1e-4), neighbour_mag_limit(1e-2))
  # the limit is the magnitude at which a neighbour's share of the light equals the depth
  d <- c(0.0003894845, 0.007946939, 0.249237631)
  expect_equal(10^(-0.4 * neighbour_mag_limit(d)), d)
})

test_that("no depth, a zero, negative or infinite depth has no limit (NA), never a made-up one", {
  expect_identical(neighbour_mag_limit(c(NA, 0, -0.01, Inf, NaN)), rep(NA_real_, 5))
  expect_length(neighbour_mag_limit(numeric()), 0L)
})

test_that("the cone radius is the number of pixels times the pixel scale, derived in config.R", {
  expect_equal(CONFIG_NEIGHBOURS$cone_radius_arcsec, CONFIG_NEIGHBOURS$cone_pixels * CONFIG_NEIGHBOURS$pixel_scale_arcsec)
  expect_gt(neighbour_cone_radius_arcsec(CONFIG_NEIGHBOURS), 0)
  expect_error(neighbour_cone_radius_arcsec(list(cone_radius_arcsec = NA_real_)), "cone_radius_arcsec")
  expect_error(neighbour_cone_radius_arcsec(list()), "cone_radius_arcsec")
})

# ---- separations and the neighbours of a cone ---------------------------------------------------------------------------

test_that("the pixel scale has one home: changing ft_service$pixel_arcsec moves the census scale, and a retyped copy would not follow", {
  src <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  scale_after <- function(lines) {
    env <- new.env(parent = globalenv())
    f <- withr::local_tempfile(fileext = ".R")
    writeLines(lines, f)
    sys.source(f, envir = env, keep.source = FALSE)
    env$CONFIG_NEIGHBOURS$pixel_scale_arcsec
  }
  home <- grep("^\\s*pixel_arcsec = [0-9.]+,", src)
  expect_length(home, 1L) # the one home, in CONFIG_FLIPPED_TAIL's ft_service
  expect_equal(CONFIG_NEIGHBOURS$pixel_scale_arcsec, CONFIG_FLIPPED_TAIL$ft_service$pixel_arcsec)
  moved <- src
  moved[home] <- sub("pixel_arcsec = [0-9.]+,", "pixel_arcsec = 37,", moved[home])
  expect_equal(scale_after(moved), 37) # the census scale follows its home
  retyped <- sub("^CONFIG_NEIGHBOURS\\$pixel_scale_arcsec <- .*$", "CONFIG_NEIGHBOURS$pixel_scale_arcsec <- 21",
                 moved)
  expect_false(identical(retyped, moved)) # the mutation did change a line
  expect_false(isTRUE(all.equal(scale_after(retyped), 37))) # a retyped copy stays at 21: the check above would be red
})

test_that("angular separation: along a meridian, along a parallel, across RA zero and for one point", {
  expect_equal(angular_sep_arcsec(150, 20, 150, 20 + 10 / 3600, 3600), 10, tolerance = 1e-6)
  # one degree of RA at dec 60 is half a degree on the sky
  expect_equal(angular_sep_arcsec(10, 60, 11, 60, 3600), 1800, tolerance = 1e-3)
  expect_equal(angular_sep_arcsec(359.9999, 0, 0.0001, 0, 3600), 0.0002 * 3600, tolerance = 1e-6)
  expect_equal(angular_sep_arcsec(33, -10, 33, -10, 3600), 0)
})

test_that("neighbour selection: the target is left out, a star beyond the radius is not a neighbour, separations are right", {
  cone <- fixture_cone()
  expect_identical(cone$status, "ok")
  nb <- neighbour_table(cone, TARGET, ncfg)
  expect_identical(nb$status, "ok")
  expect_identical(nb$target$source_id, TARGET)
  expect_setequal(nb$neighbours$source_id, c(BRIGHT, FAINT, NO_MAG))
  expect_false(FAR %in% nb$neighbours$source_id)
  expect_false(TARGET %in% nb$neighbours$source_id)
  sep <- stats::setNames(nb$neighbours$sep_arcsec, nb$neighbours$source_id)
  expect_equal(unname(sep[BRIGHT]), 10, tolerance = 1e-3)
  expect_equal(unname(sep[FAINT]), 30, tolerance = 1e-3)
  expect_equal(unname(sep[NO_MAG]), 40, tolerance = 1e-3)
  # sorted by separation
  expect_identical(nb$neighbours$source_id, c(BRIGHT, FAINT, NO_MAG))
  # a wider radius brings the far star in
  wide <- neighbour_table(cone, TARGET, utils::modifyList(ncfg, list(cone_radius_arcsec = 120)))
  expect_true(FAR %in% wide$neighbours$source_id)
})

test_that("the target missing from its own cone, and an empty cone, are told apart from a cone with no neighbours", {
  missing <- neighbour_table(fixture_cone(), "1000000000000000099", ncfg)
  expect_identical(missing$status, "target_missing")
  expect_identical(nrow(missing$neighbours), 0L)
  only <- neighbour_table(cone_without(c(BRIGHT, FAINT, NO_MAG, FAR)), TARGET, ncfg)
  expect_identical(only$status, "ok")
  expect_identical(nrow(only$neighbours), 0L)
  expect_identical(neighbour_table(NULL, TARGET, ncfg)$status, "no_cone")
})

test_that("a neighbour can cause the dip when its magnitude difference is at or under the limit; one without a magnitude is unknown", {
  nb <- neighbour_table(fixture_cone(), TARGET, ncfg)$neighbours
  out <- neighbour_flag(nb, g_target = 10, limit = 5)
  by_id <- function(col) stats::setNames(out[[col]], out$source_id)
  expect_equal(unname(by_id("delta_mag")[BRIGHT]), 1.5)
  expect_equal(unname(by_id("delta_mag")[FAINT]), 9)
  expect_true(unname(by_id("can_cause_dip")[BRIGHT]))
  expect_false(unname(by_id("can_cause_dip")[FAINT]))
  expect_true(is.na(unname(by_id("can_cause_dip")[NO_MAG])))
  # the limit is inclusive: at exactly 9 the faint star can cause the dip, just under it cannot
  expect_true(unname(stats::setNames(neighbour_flag(nb, 10, 9)$can_cause_dip, nb$source_id)[FAINT]))
  expect_false(unname(stats::setNames(neighbour_flag(nb, 10, 8.99)$can_cause_dip, nb$source_id)[FAINT]))
  # a deeper dip (1 per cent, limit 5) cannot come from the 9-magnitude-fainter star, a shallower one (0.01 per cent, limit 10) can
  expect_false(unname(stats::setNames(neighbour_flag(nb, 10, neighbour_mag_limit(0.01))$can_cause_dip, nb$source_id)[FAINT]))
  expect_true(unname(stats::setNames(neighbour_flag(nb, 10, neighbour_mag_limit(1e-4))$can_cause_dip, nb$source_id)[FAINT]))
  # an unknown target magnitude decides nothing
  expect_true(all(is.na(neighbour_flag(nb, NA_real_, 5)$can_cause_dip)))
})

# ---- the verdict per star -----------------------------------------------------------------------------------------------

test_that("an injected bright neighbour gives FLAG, the same cone without it does not", {
  flagged <- verdict_of()
  expect_identical(flagged$row$verdict, "FLAG")
  expect_match(flagged$row$reason, BRIGHT, fixed = TRUE)
  expect_identical(flagged$row$n_can_cause, 1L)
  # without the bright neighbour (and without the star of unknown magnitude) the star passes
  clean <- verdict_of(cone = cone_without(c(BRIGHT, NO_MAG)))
  expect_identical(clean$row$verdict, "PASS")
  expect_identical(clean$row$n_can_cause, 0L)
  expect_identical(clean$row$n_neighbours, 1L)
})

test_that("a neighbour brighter than the target is called brighter in the reason, with no negative number, and the signed value is kept", {
  cone <- cone_without(NO_MAG)
  g_target <- cone$data$phot_g_mean_mag[cone$data$source_id == TARGET]
  cone$data$phot_g_mean_mag[cone$data$source_id == BRIGHT] <- g_target - 1.2
  out <- verdict_of(cone = cone)
  expect_identical(out$row$verdict, "FLAG")
  expect_equal(out$row$brightest_cause_delta_mag, -1.2)
  expect_match(out$row$reason, "1.20 mag brighter than the target", fixed = TRUE)
  expect_no_match(out$row$reason, "-1.20", fixed = TRUE)
  expect_no_match(out$row$reason, "fainter than the target", fixed = TRUE)
  # a fainter neighbour keeps the old wording
  expect_match(verdict_of()$row$reason, "1.50 mag fainter than the target", fixed = TRUE)
})

test_that("a neighbour that is too faint to cause the dip does not flag", {
  out <- verdict_of(cone = cone_without(c(BRIGHT, NO_MAG)))
  expect_identical(out$row$verdict, "PASS")
  # the same faint neighbour flags when the dip is shallow enough for it (0.01 per cent: limit 10, difference 9)
  shallow <- verdict_of(depth = 1e-4, cone = cone_without(c(BRIGHT, NO_MAG)))
  expect_identical(shallow$row$verdict, "FLAG")
  expect_match(shallow$row$reason, FAINT, fixed = TRUE)
})

test_that("a neighbour with no magnitude cannot be excluded: INDETERMINATE, and FLAG still wins when another neighbour flags", {
  unknown <- verdict_of(cone = cone_without(BRIGHT))
  expect_identical(unknown$row$verdict, "INDETERMINATE")
  expect_identical(unknown$row$n_unknown_mag, 1L)
  expect_match(unknown$row$reason, "no G magnitude")
  expect_identical(verdict_of()$row$verdict, "FLAG")
})

test_that("a failed request, a missing target, a missing depth or G magnitude give INDETERMINATE and say why, never PASS", {
  clean <- cone_without(c(BRIGHT, NO_MAG))
  failed_cone <- list(status = "request_failed", message = "HTTP 503", data = NULL)
  a <- verdict_of(cone = failed_cone)
  expect_identical(a$row$verdict, "INDETERMINATE")
  expect_match(a$row$reason, "request_failed")
  expect_identical(a$row$n_neighbours, NA_integer_) # not 0: nothing was read
  b <- verdict_of(cone = clean, ids = ids_row(dr3 = "1000000000000000099"))
  expect_identical(b$row$verdict, "INDETERMINATE")
  expect_match(b$row$reason, "not in its own cone")
  expect_identical(verdict_of(depth = NA_real_, cone = clean)$row$verdict, "INDETERMINATE")
  expect_match(verdict_of(depth = NA_real_, cone = clean)$row$reason, "depth")
  nog <- clean
  nog$data$phot_g_mean_mag[nog$data$source_id == TARGET] <- NA_real_
  expect_identical(verdict_of(cone = nog)$row$verdict, "INDETERMINATE")
  expect_match(verdict_of(cone = nog)$row$reason, "G magnitude of the target")
  c2 <- verdict_of(cone = clean, ids = ids_row("request_failed"))
  expect_identical(c2$row$verdict, "INDETERMINATE")
  expect_match(c2$row$reason, "request_failed")
  empty <- verdict_of(cone = list(status = "not_found", message = "the reply has no rows", data = NULL))
  expect_identical(empty$row$verdict, "INDETERMINATE")
})

test_that("a failed TIC request alone does not hide a neighbour that can cause the dip", {
  out <- verdict_of(tic = ok_row(tic_status = "request_failed", tic_gaia_dr2_id = NA_character_, tic_ra = NA_real_, tic_dec = NA_real_))
  expect_identical(out$row$verdict, "FLAG")
  # with nothing fired, the failed request is the reason it is undecided
  none <- verdict_of(tic = ok_row(tic_status = "request_failed"), cone = cone_without(c(BRIGHT, NO_MAG)))
  expect_identical(none$row$verdict, "INDETERMINATE")
  expect_match(none$row$reason, "request_failed")
})

test_that("the fit-quality checks fire: high RUWE and an eclipsing-binary flag give FLAG, an empty RUWE is INDETERMINATE", {
  clean <- cone_without(c(BRIGHT, NO_MAG))
  high <- clean
  high$data$ruwe[high$data$source_id == TARGET] <- 1.63
  a <- verdict_of(cone = high)
  expect_identical(a$row$verdict, "FLAG")
  expect_true(a$row$ruwe_high)
  expect_match(a$row$reason, "RUWE")
  eb <- clean
  eb$data$non_single_star[eb$data$source_id == TARGET] <- 4
  b <- verdict_of(cone = eb)
  expect_identical(b$row$verdict, "FLAG")
  expect_true(b$row$nss_eclipsing)
  # another bit of the flag is not an eclipsing binary
  other <- clean
  other$data$non_single_star[other$data$source_id == TARGET] <- 1
  expect_identical(verdict_of(cone = other)$row$verdict, "PASS")
  noruwe <- clean
  noruwe$data$ruwe[noruwe$data$source_id == TARGET] <- NA_real_
  expect_identical(verdict_of(cone = noruwe)$row$verdict, "INDETERMINATE")
  expect_match(verdict_of(cone = noruwe)$row$reason, "RUWE")
})

test_that("contamination is recorded with its dilution and does not change the verdict", {
  clean <- cone_without(c(BRIGHT, NO_MAG))
  a <- verdict_of(cone = clean, tic = ok_row(tic_contratio = 0.25))
  expect_identical(a$row$verdict, "PASS")
  expect_true(a$row$dilution_applied)
  expect_equal(a$row$dilution_scale, 1.25)
  b <- verdict_of(cone = clean)
  expect_false(b$row$dilution_applied)
  expect_equal(b$row$dilution_scale, 1)
})

test_that("the verdict words are the three of the plan and nothing else", {
  rows <- list(verdict_of(), verdict_of(cone = cone_without(c(BRIGHT, NO_MAG))), verdict_of(cone = cone_without(BRIGHT)))
  expect_setequal(vapply(rows, function(r) r$row$verdict, ""), c("FLAG", "PASS", "INDETERMINATE"))
  for (r in rows) expect_true(nzchar(r$row$reason))
})

# ---- the stars, derived by code -----------------------------------------------------------------------------------------

test_that("the stars are the control and the above-cutoff stars, each with its smallest depth", {
  stars <- neighbour_stars(project_root, CONFIG_NEIGHBOURS)
  expect_identical(nrow(stars), 15L)
  expect_identical(anyDuplicated(stars$tic_id), 0L)
  expect_identical(sum(stars$role == "control"), 1L)
  expect_identical(stars$tic_id[stars$role == "control"], 4206066)
  expect_true(713222452 %in% stars$tic_id)
  # the star that left the list when the variable-star flag was applied is not in it
  expect_false(199754469 %in% stars$tic_id)
  depth_of <- function(id) stars$depth[stars$tic_id == id]
  # the control's smallest depth is its rank-2 signal (plans/control_signals.csv), a fraction; the others are in ppm
  expect_equal(depth_of(4206066), 0.000389484541005063)
  expect_equal(depth_of(271642504), 7946.939 / 1e6, tolerance = 1e-6)
  expect_equal(depth_of(32829837), 25829.7902295856 / 1e6, tolerance = 1e-9)
  expect_true(all(is.finite(stars$depth) & stars$depth > 0))
})

test_that("the smallest depth over every file that lists the star is used; a star in none has no depth", {
  tmp <- withr::local_tempdir()
  dir.create(file.path(tmp, "plans"))
  dir.create(file.path(tmp, "controls"))
  writeLines(c("# MANUAL: no source (fixture)", "tic_id,claimed_period_days",
               "11,3.18"), file.path(tmp, "controls", "claims.csv"))
  utils::write.csv(data.frame(tic_id = c(11, 21, 22, 23), above_vetted = c(FALSE, TRUE, TRUE, FALSE)),
                   file.path(tmp, "plans", "above.csv"), row.names = FALSE)
  utils::write.csv(data.frame(tic_id = c(21, 22), depth_ppm = c(5000, 2000)), file.path(tmp, "plans", "a.csv"), row.names = FALSE)
  utils::write.csv(data.frame(tic_id = c(21, 11, 11), depth = c(0.002, 0.004, 0.001), rank = c(1, 1, 2)),
                   file.path(tmp, "plans", "b.csv"), row.names = FALSE)
  cfg <- CONFIG_NEIGHBOURS # assigned, not modifyList()ed: modifyList() would merge the lists of sources by position
  cfg$control_claims_file <- "controls/claims.csv"
  cfg$above_csv <- "plans/above.csv"
  cfg$depth_sources <- list(list(csv = "plans/a.csv", tic = "tic_id", depth = "depth_ppm", unit = "ppm"),
                            list(csv = "plans/b.csv", tic = "tic_id", depth = "depth", unit = "fraction"))
  # the scratch sources really replaced the three production ones (else this test reads the wrong files)
  expect_length(cfg$depth_sources, 2L)
  expect_identical(cfg$depth_sources[[1]]$csv, "plans/a.csv")
  local_override("read_control_claims", function(path) tibble::tibble(tic_id = 11))
  st <- neighbour_stars(tmp, cfg)
  expect_setequal(st$tic_id, c(11, 21, 22))
  expect_equal(st$depth[st$tic_id == 21], 0.002) # 5000 ppm = 0.005 in a.csv, 0.002 in b.csv: the smaller
  expect_equal(st$depth[st$tic_id == 22], 0.002) # 2000 ppm
  expect_equal(st$depth[st$tic_id == 11], 0.001) # the control's smaller row
  # a listed star found in none of the files has an NA depth, and a missing file is an error, not an empty result
  utils::write.csv(data.frame(tic_id = c(11, 21, 22, 23), above_vetted = c(FALSE, TRUE, TRUE, TRUE)),
                   file.path(tmp, "plans", "above.csv"), row.names = FALSE)
  st2 <- neighbour_stars(tmp, cfg)
  expect_true(is.na(st2$depth[st2$tic_id == 23]))
  cfg$above_csv <- "plans/absent.csv"
  expect_error(neighbour_stars(tmp, cfg), "absent.csv")
})

test_that("a depth in ppm and the equal fraction give the same magnitude limit (units are converted before the minimum)", {
  tmp <- withr::local_tempdir()
  dir.create(file.path(tmp, "plans"))
  dir.create(file.path(tmp, "controls"))
  utils::write.csv(data.frame(tic_id = c(31, 32), above_vetted = TRUE), file.path(tmp, "plans", "above.csv"), row.names = FALSE)
  utils::write.csv(data.frame(tic_id = 31, depth_ppm = 2500), file.path(tmp, "plans", "p.csv"), row.names = FALSE)
  utils::write.csv(data.frame(tic_id = 32, depth = 0.0025), file.path(tmp, "plans", "f.csv"), row.names = FALSE)
  cfg <- CONFIG_NEIGHBOURS
  cfg$above_csv <- "plans/above.csv"
  cfg$depth_sources <- list(list(csv = "plans/p.csv", tic = "tic_id", depth = "depth_ppm", unit = "ppm"),
                            list(csv = "plans/f.csv", tic = "tic_id", depth = "depth", unit = "fraction"))
  local_override("read_control_claims", function(path) tibble::tibble(tic_id = integer()))
  st <- neighbour_stars(tmp, cfg)
  lim <- neighbour_mag_limit(st$depth)
  expect_equal(st$depth[st$tic_id == 31], st$depth[st$tic_id == 32])
  expect_equal(lim[st$tic_id == 31], lim[st$tic_id == 32])
  expect_equal(lim[st$tic_id == 31], -2.5 * log10(0.0025)) # about 6.5 mag, not the -11 of an unconverted ppm value
})

# ---- the requests and their parsers -------------------------------------------------------------------------------------

test_that("the request budget is one TIC request, then one id request and one cone per star", {
  expect_identical(neighbour_request_budget(15L), 31L)
  expect_identical(neighbour_request_budget(1L), 3L)
  expect_error(neighbour_request_budget(0L), "at least one")
})

test_that("the TIC request names every id once; the id and cone queries refuse a value that is not safe", {
  id_cfg <- list(gaia_adql_dr3_id = CONFIG$gaia_adql_dr3_id) # the follow-up stage's own template
  post <- neighbour_tic_post(c(111, 222), ncfg)
  expect_named(post, "request")
  j <- jsonlite::fromJSON(post$request, simplifyVector = FALSE)
  expect_identical(unlist(j$params$filters[[1]]$values), c("111", "222"))
  expect_match(j$params$columns, "GAIA")
  expect_match(neighbour_dr3_adql("2000000000000000001", id_cfg), "dr2_source_id = 2000000000000000001", fixed = TRUE)
  expect_error(neighbour_dr3_adql("1); DROP TABLE x; --", id_cfg), "not safe")
  expect_error(neighbour_dr3_adql(NA_character_, id_cfg), "not safe")
  q <- neighbour_cone_adql(150, 20, ncfg)
  expect_match(q, "CIRCLE('ICRS', 150.00000000, 20.00000000, 0.01666667)", fixed = TRUE) # 60 arcsec in degrees
  expect_error(neighbour_cone_adql(NA_real_, 20, ncfg), "not safe")
  expect_error(neighbour_cone_adql(150, 95, ncfg), "not safe")
  expect_error(neighbour_cone_adql(400, 20, ncfg), "not safe")
})

test_that("the TIC reply parser keeps the 19-digit id as text and tells a missing star from a failed reply", {
  reply <- jsonlite::toJSON(list(status = "COMPLETE", data = list(
    list(ID = 111, version = "20190415", GAIA = "2000000000000000001", ra = 150.5, dec = 20.25, Tmag = 9.5, contratio = NULL),
    list(ID = 333, version = "20190415", GAIA = NULL, ra = 10, dec = -5, Tmag = 12, contratio = 0.3))), auto_unbox = TRUE)
  out <- parse_tic_batch(as.character(reply), c(111, 222, 333))
  expect_identical(out$tic_id, c(111, 222, 333))
  expect_identical(out$tic_status, c("ok", "not_found", "ok"))
  expect_identical(out$tic_gaia_dr2_id, c("2000000000000000001", NA, NA))
  expect_equal(out$tic_ra[1], 150.5)
  expect_true(is.na(out$tic_contratio[1]))
  expect_equal(out$tic_contratio[3], 0.3)
  bad <- parse_tic_batch("<html>busy</html>", c(111, 222))
  expect_identical(bad$tic_status, c("bad_reply", "bad_reply"))
  incomplete <- parse_tic_batch('{"status":"ERROR","msg":"x"}', 111)
  expect_identical(incomplete$tic_status, "bad_reply")
  # a reply without a position column is not the expected table
  nopos <- jsonlite::toJSON(list(status = "COMPLETE", data = list(list(ID = 111, GAIA = "2000000000000000001"))), auto_unbox = TRUE)
  expect_identical(parse_tic_batch(as.character(nopos), 111)$tic_status, "bad_reply")
})

test_that("the id reply parser takes the closest DR3 match and keeps the candidate count", {
  text <- paste("dr3_source_id,dr2_source_id,angular_distance,magnitude_difference",
                "1000000000000000001,2000000000000000001,12.5,0.1",
                "1000000000000000009,2000000000000000001,3.5,0.2", sep = "\n")
  out <- parse_dr3_id(text)
  expect_identical(out$ids_status, "ok")
  expect_identical(out$dr3_source_id, "1000000000000000009") # the closer one, and kept as text
  expect_identical(out$n_candidates, 2L)
  none <- parse_dr3_id("dr3_source_id,dr2_source_id,angular_distance,magnitude_difference")
  expect_identical(none$ids_status, "not_found")
  expect_identical(none$n_candidates, 0L)
  expect_identical(parse_dr3_id("<html>busy</html>")$ids_status, "bad_reply")
  bad <- parse_dr3_id(paste("dr3_source_id,angular_distance", "12abc,1.0", sep = "\n"))
  expect_identical(bad$ids_status, "bad_reply")
})

test_that("the cone reader converts numbers, keeps ids as text, and tells an empty table from an error page", {
  cone <- fixture_cone()
  expect_identical(cone$status, "ok")
  expect_type(cone$data$source_id, "character")
  expect_identical(cone$data$source_id[1], TARGET)
  expect_type(cone$data$phot_g_mean_mag, "double")
  expect_true(is.na(cone$data$phot_g_mean_mag[cone$data$source_id == NO_MAG]))
  expect_identical(neighbour_read_cone("source_id,ra,dec,phot_g_mean_mag,ruwe,non_single_star")$status, "not_found")
  expect_identical(neighbour_read_cone("<html>error</html>")$status, "bad_reply")
})

# ---- running the requests with a fetch function that is not the network --------------------------------------------------

RUN_CFG <- list(tic_api_url = "https://tic.invalid/api", gaia_tap_url = "https://tap.invalid/sync",
                gaia_adql_dr3_id = CONFIG$gaia_adql_dr3_id, followup_tries = 1L, followup_retry_wait_s = 0,
                download_timeout_s = 1)

run_stars <- function() {
  tibble::tibble(tic_id = c(111, 222), role = c("above_vetted", "above_vetted"), depth = c(0.01, 0.01))
}

made_up_tic <- function() {
  as.character(jsonlite::toJSON(list(status = "COMPLETE", data = list(
    list(ID = 111, version = "20190415", GAIA = "2000000000000000001", ra = 150, dec = 20, Tmag = 9.5, contratio = NULL),
    list(ID = 222, version = "20190415", GAIA = "2000000000000000002", ra = 160, dec = -10, Tmag = 12, contratio = 0.1))),
    auto_unbox = TRUE))
}
made_up_ids <- function(dr2, dr3) {
  paste("dr3_source_id,dr2_source_id,angular_distance,magnitude_difference",
        paste(dr3, dr2, "1.0", "0.1", sep = ","), sep = "\n")
}
made_up_cone_222 <- function() {
  paste("source_id,ra,dec,phot_g_mean_mag,ruwe,non_single_star",
        "3000000000000000001,160.00000000,-10.00000000,12.0,1.0,0", sep = "\n")
}

# A fetch function that answers from the made-up replies above and records every call.
recording_fetch <- function(fail_cone_for = NULL) {
  env <- new.env()
  env$calls <- list()
  env$fn <- function(url, post = NULL, cfg) {
    env$calls[[length(env$calls) + 1L]] <- list(url = url, post = post)
    ok <- function(text) list(ok = TRUE, http_status = 200L, text = text, message = NA_character_)
    if (identical(url, RUN_CFG$tic_api_url)) return(ok(made_up_tic()))
    q <- post$QUERY
    if (grepl("dr2_source_id = 2000000000000000001", q, fixed = TRUE)) return(ok(made_up_ids("2000000000000000001", TARGET)))
    if (grepl("dr2_source_id = 2000000000000000002", q, fixed = TRUE)) return(ok(made_up_ids("2000000000000000002", "3000000000000000001")))
    if (grepl("CIRCLE('ICRS', 150.", q, fixed = TRUE)) {
      if (!is.null(fail_cone_for) && fail_cone_for == 111) {
        return(list(ok = FALSE, http_status = 503L, text = NA_character_, message = "HTTP 503"))
      }
      return(ok(fixture_text()))
    }
    if (grepl("CIRCLE('ICRS', 160.", q, fixed = TRUE)) return(ok(made_up_cone_222()))
    list(ok = FALSE, http_status = 404L, text = NA_character_, message = "HTTP 404")
  }
  env
}

# Replaces the real fetch function for the calling test by one that fails the test: the census code must not reach it.
forbid_real_fetch <- function(frame = parent.frame()) {
  local_override("followup_http", function(...) stop("the real network function was called"), frame = frame)
}

test_that("a run makes exactly the planned requests through the fetch function it is given, none through the real one", {
  forbid_real_fetch()
  rec <- recording_fetch()
  cache <- withr::local_tempdir()
  slept <- numeric()
  out <- neighbour_run(run_stars(), rec$fn, RUN_CFG, ncfg, cache, sleep = function(s) slept <<- c(slept, s))
  expect_identical(length(rec$calls), neighbour_request_budget(2L))
  expect_identical(out$requests_made, 5L) # the TIC rows, two ids, two cones
  expect_identical(nrow(out$queries), 5L)
  expect_identical(out$verdicts$verdict, c("FLAG", "PASS"))
  expect_identical(out$verdicts$tic_id, c(111, 222))
  expect_true(BRIGHT %in% out$neighbours$source_id[out$neighbours$tic_id == 111])
  # one pause between two requests, none before the first
  expect_identical(slept, rep(ncfg$request_gap_s, 4L))
  # the addresses are the two of the settings, nothing else
  expect_setequal(unique(vapply(rec$calls, `[[`, "", "url")), c(RUN_CFG$tic_api_url, RUN_CFG$gaia_tap_url))
})

test_that("the attempts a request took are recorded in its query row, and a retried request still counts once", {
  forbid_real_fetch()
  rec <- recording_fetch()
  fetch <- function(url, post = NULL, cfg) {
    r <- rec$fn(url, post, cfg)
    r$attempts <- 3L
    r
  }
  out <- neighbour_run(run_stars(), fetch, RUN_CFG, ncfg, withr::local_tempdir(), sleep = function(s) NULL)
  expect_true("attempts" %in% names(out$queries))
  expect_identical(out$queries$attempts, rep(3L, 5L))
  expect_identical(out$requests_made, 5L)
})

test_that("a cached reply has no attempts, and the record file and the printed line carry them", {
  forbid_real_fetch()
  cache <- withr::local_tempdir()
  fetch <- function(url, post = NULL, cfg) {
    r <- recording_fetch()$fn(url, post, cfg)
    r$attempts <- 2L
    r
  }
  neighbour_run(run_stars(), fetch, RUN_CFG, ncfg, cache, sleep = function(s) NULL)
  second <- neighbour_run(run_stars(), fetch, RUN_CFG, ncfg, cache, sleep = function(s) NULL)
  expect_true(all(is.na(second$queries$attempts)))
  path <- withr::local_tempfile(fileext = ".csv")
  first <- neighbour_run(run_stars(), fetch, RUN_CFG, ncfg, withr::local_tempdir(), sleep = function(s) NULL)
  neighbour_append_queries(first$queries, "20270101T000000", path)
  rec <- utils::read.csv(path)
  expect_identical(rec$attempts, rep(2L, 5L))
  expect_match(neighbour_requests_line(first, 31L), "5 of at most 31", fixed = TRUE)
  expect_match(neighbour_requests_line(first, 31L), "10 HTTP attempts", fixed = TRUE)
})

test_that("a second run reads the cache and makes no request", {
  forbid_real_fetch()
  cache <- withr::local_tempdir()
  first <- recording_fetch()
  neighbour_run(run_stars(), first$fn, RUN_CFG, ncfg, cache, sleep = function(s) NULL)
  second <- recording_fetch()
  out <- neighbour_run(run_stars(), second$fn, RUN_CFG, ncfg, cache, sleep = function(s) stop("slept with nothing to wait for"))
  expect_length(second$calls, 0L)
  expect_identical(out$requests_made, 0L)
  expect_identical(out$verdicts$verdict, c("FLAG", "PASS"))
  expect_true(all(out$queries$status == "cached"))
})

test_that("a request beyond the budget is refused before it is made", {
  forbid_real_fetch()
  rec <- recording_fetch()
  expect_error(neighbour_run(run_stars(), rec$fn, RUN_CFG, ncfg, withr::local_tempdir(), sleep = function(s) NULL, budget = 4L),
               "budget")
  expect_length(rec$calls, 4L) # the TIC rows, two ids and the first cone; the second cone is refused before it is made
})

test_that("a failed cone request is its own row and gives INDETERMINATE, and a failed reply is not cached", {
  forbid_real_fetch()
  rec <- recording_fetch(fail_cone_for = 111)
  cache <- withr::local_tempdir()
  out <- neighbour_run(run_stars(), rec$fn, RUN_CFG, ncfg, cache, sleep = function(s) NULL)
  expect_identical(out$verdicts$verdict, c("INDETERMINATE", "PASS"))
  expect_match(out$verdicts$reason[1], "request_failed")
  expect_true("request_failed" %in% out$queries$status)
  expect_identical(out$verdicts$n_neighbours[1], NA_integer_)
  # a later run asks for that one cone again and only that one
  again <- recording_fetch()
  out2 <- neighbour_run(run_stars(), again$fn, RUN_CFG, ncfg, cache, sleep = function(s) NULL)
  expect_length(again$calls, 1L)
  expect_identical(out2$verdicts$verdict, c("FLAG", "PASS"))
})

test_that("when the TIC request fails no later request is made and every star is INDETERMINATE", {
  forbid_real_fetch()
  calls <- 0L
  fetch <- function(url, post = NULL, cfg) {
    calls <<- calls + 1L
    list(ok = FALSE, http_status = 503L, text = NA_character_, message = "HTTP 503")
  }
  out <- neighbour_run(run_stars(), fetch, RUN_CFG, ncfg, withr::local_tempdir(), sleep = function(s) NULL)
  expect_identical(calls, 1L)
  expect_identical(out$verdicts$verdict, c("INDETERMINATE", "INDETERMINATE"))
  expect_match(out$verdicts$reason[1], "request_failed")
})

test_that("the plan is printed and the run is refused without --go: the script makes no request", {
  skip_if(Sys.which("Rscript") == "", "no Rscript")
  script <- file.path(project_root, "scripts", "neighbour_census.R")
  expect_true(file.exists(script))
  outs <- file.path(project_root, c(CONFIG_NEIGHBOURS$out_neighbours_csv, CONFIG_NEIGHBOURS$out_verdicts_csv,
                                    CONFIG_NEIGHBOURS$out_queries_csv))
  before <- unname(tools::md5sum(outs))
  out <- suppressWarnings(system2("Rscript", shQuote(script), stdout = TRUE, stderr = TRUE,
                                  env = c("R_PROFILE_USER=/dev/null")))
  expect_null(attr(out, "status"))
  expect_true(any(grepl("no request made", out, fixed = TRUE)))
  expect_true(any(grepl("31 requests", out, fixed = TRUE)))
  expect_identical(unname(tools::md5sum(outs)), before) # an absent file stays absent (NA), an existing one stays identical
  bad <- suppressWarnings(system2("Rscript", c(shQuote(script), "--nonsense"), stdout = TRUE, stderr = TRUE,
                                  env = c("R_PROFILE_USER=/dev/null")))
  expect_identical(attr(bad, "status"), 2L)
})

# ---- the --go run: its run-log label and its record of requests (roborev 19561, plan 0055 note of 2027-01-01) -------------

# A scratch project root with the folders the --go run writes to; nothing of the real project is touched.
scratch_root <- function(frame = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = frame)
  dir.create(file.path(root, "plans"))
  root
}

go_run <- function(root, fail_cone_for = NULL, now) {
  forbid_real_fetch()
  rec <- recording_fetch(fail_cone_for = fail_cone_for)
  res <- NULL
  utils::capture.output(
    res <- neighbour_census_go(root, run_stars(), rec$fn, RUN_CFG, ncfg, CONFIG, git_sha = "abc123abc123",
                               now = now, sleep = function(s) NULL))
  res$calls <- length(rec$calls)
  res
}

test_that("two --go runs in a row each add a run-log row, write the tables and give the documented exit status", {
  root <- scratch_root()
  first <- go_run(root, fail_cone_for = 111, now = as.POSIXct("2027-01-01 10:00:00", tz = "UTC"))
  expect_identical(first$status, 3L) # one star has no decided verdict
  second <- go_run(root, now = as.POSIXct("2027-01-01 10:05:00", tz = "UTC")) # the same day, the retry
  expect_identical(second$status, 0L)
  expect_identical(second$calls, 1L) # only the failed cone is asked for again
  log <- utils::read.csv(file.path(root, CONFIG$run_log_csv), colClasses = "character")
  expect_identical(nrow(log), 2L)
  expect_identical(length(unique(log$run)), 2L)
  expect_true(all(log$stage == "neighbours"))
  expect_true(all(file.exists(file.path(root, c(ncfg$out_neighbours_csv, ncfg$out_verdicts_csv, ncfg$out_queries_csv)))))
  verdicts <- utils::read.csv(file.path(root, ncfg$out_verdicts_csv))
  expect_identical(verdicts$verdict, c("FLAG", "PASS"))
})

test_that("a fail-then-retry leaves every real request in the record, the failed one included, and no 'cached' rows", {
  root <- scratch_root()
  go_run(root, fail_cone_for = 111, now = as.POSIXct("2027-01-01 10:00:00", tz = "UTC"))
  go_run(root, now = as.POSIXct("2027-01-01 10:05:00", tz = "UTC"))
  q <- utils::read.csv(file.path(root, ncfg$out_queries_csv), colClasses = c(run = "character"))
  expect_identical(nrow(q), 6L) # five requests of the first run (one failed) and the one retried
  expect_false("cached" %in% q$status)
  expect_identical(sum(q$status == "request_failed"), 1L)
  expect_identical(q$http_status[q$status == "request_failed"], 503L)
  expect_identical(sum(q$status == "ok"), 5L)
  expect_true(all(!is.na(q$http_status)))
  expect_identical(length(unique(q$run)), 2L)
  expect_identical(q$run[q$status == "request_failed"], q$run[1L]) # the failed row keeps the stamp of its own run
})

test_that("a --go run that makes no request appends nothing to the record and still logs itself", {
  root <- scratch_root()
  go_run(root, now = as.POSIXct("2027-01-01 10:00:00", tz = "UTC"))
  before <- utils::read.csv(file.path(root, ncfg$out_queries_csv))
  again <- go_run(root, now = as.POSIXct("2027-01-01 10:05:00", tz = "UTC"))
  expect_identical(again$calls, 0L)
  expect_identical(utils::read.csv(file.path(root, ncfg$out_queries_csv)), before)
  expect_identical(nrow(utils::read.csv(file.path(root, CONFIG$run_log_csv))), 2L)
})
