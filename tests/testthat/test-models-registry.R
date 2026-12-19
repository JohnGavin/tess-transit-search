testthat::local_edition(3)

# plans/0045-models-faq-asteroid-slice.md, tests 1 and 6 (as revised by review rounds 1 and 2): the registry of settings in
# models/models.yml against the code it describes (every formal of the model's functions classed, every setting-class formal has an
# entry, every registered path exists and is passed at a call site), and the code links of the page (F4, F12).

models <- function() models_fix_models()
config <- function() MODELS_FIX_CONFIG()
check_registry <- function(m = models(), cfg = config(), root = project_root, fenv = globalenv(), files = NULL) {
  models_registry_problems(m, cfg, CONFIG_MODELS, root = root, fenv = fenv, files = files)
}

test_that("1. the committed registry and the code agree: no problem", {
  expect_tracked(file.path(project_root, CONFIG_MODELS$yml))
  expect_identical(check_registry(), character(0))
})

test_that("1. every formal of the model's functions is classed, the classes are the four named, and each has a reason", {
  m <- models()
  expect_setequal(names(m$formals), c("ab_crossing_days", "ab_event_points", "ab_limit_vmag", "ab_object_limits", "ab_window_match",
                                      "fu_faint_flag", "jpl_window_match"))
  for (fn in names(m$formals)) {
    expect_setequal(names(m$formals[[fn]]), setdiff(names(formals(get(fn))), "..."))
    for (a in m$formals[[fn]]) {
      expect_true(a$class %in% c("setting", "data", "derived", "tolerance"))
      expect_true(nzchar(trimws(a$reason)))
    }
  }
  # red: a formal planted in a scratch copy of one function
  fenv <- new.env(parent = globalenv())
  fenv$ab_limit_vmag <- function(tessmag, sigma, n_in, snr, v_minus_t, cap, planted) NULL
  p <- models_formal_problems(m, fenv)
  expect_match(p, "ab_limit_vmag.*planted.*not classed", all = FALSE)
  # red: a classed name the function no longer has, and a class that is not one of the four
  m2 <- m
  m2$formals$ab_limit_vmag$gone <- list(class = "data", reason = "a formal that is no longer there")
  expect_match(models_formal_problems(m2, globalenv()), "gone.*no longer", all = FALSE)
  m3 <- m
  m3$formals$ab_limit_vmag$snr$class <- "knob"
  expect_match(models_formal_problems(m3, globalenv()), "knob", all = FALSE)
  m4 <- m
  m4$formals$ab_limit_vmag$snr$reason <- ""
  expect_match(models_formal_problems(m4, globalenv()), "no reason", all = FALSE)
})

test_that("1. every setting-class formal has an entry, and an entry feeds only a setting-class formal", {
  m <- models()
  # red: the margin_mag entry deleted -> fu_faint_flag's `band` has no entry
  m1 <- m
  m1$settings <- Filter(function(s) s$id != "margin_mag", m1$settings)
  expect_match(models_formal_problems(m1, globalenv()), "fu_faint_flag.*band.*no entry", all = FALSE)
  # red: an entry for a setting no function takes: a made-up setting with a made-up feed
  m2 <- m
  m2$settings[[length(m2$settings) + 1L]] <- list(id = "made_up", entry = "setting-snr", homes = list(list(key = "made_up", root = "CONFIG_FLIPPED_TAIL",
                                                  path = "ft_service$made_up", kind = "config")), feeds = list(list(fn = "ab_limit_vmag", arg = "made_up")), passed_as = "svc$made_up")
  p <- models_formal_problems(m2, globalenv())
  expect_match(p, "made_up", all = FALSE)
  expect_match(models_path_problems(m2, config(), project_root), "ft_service\\$made_up.*does not exist", all = FALSE)
  # red: a feed to a formal that is classed as data
  m3 <- m
  m3$settings[[1L]]$feeds[[1L]] <- list(fn = "ab_limit_vmag", arg = "tessmag")
  expect_match(models_formal_problems(m3, globalenv()), "tessmag.*not setting", all = FALSE)
})

test_that("1. every registered home exists: a config path resolves, a file home holds its metric, an inherited key is the one the model reads", {
  m <- models()
  expect_identical(models_path_problems(m, config(), project_root), character(0))
  # red: a path that does not exist
  m1 <- m
  m1$settings[[2L]]$homes[[1L]]$path <- "ft_service$no_such_setting"
  expect_match(models_path_problems(m1, config(), project_root), "no_such_setting.*does not exist", all = FALSE)
  # red: a file home whose metric is missing from the file
  m2 <- m
  m2$settings[[1L]]$homes[[1L]]$metric <- "no_such_metric"
  expect_match(models_path_problems(m2, config(), project_root), "no_such_metric", all = FALSE)
  # F12: bin_minutes lives in CONFIG and is inherited by CONFIG_FLIPPED_TAIL; a different value there is a problem
  cfg <- config()
  cfg$CONFIG_FLIPPED_TAIL$bin_minutes <- cfg$CONFIG$bin_minutes + 1
  expect_match(models_path_problems(m, cfg, project_root), "bin_minutes.*differs", all = FALSE)
})

test_that("1. every registered setting is passed at a call site (including through ft_aperture_radius), and the check can fail", {
  m <- models()
  sites <- models_call_sites(file.path(project_root, CONFIG_MODELS$call_site_files), names(m$formals), globalenv())
  expect_gt(nrow(sites), 20L)
  expect_true(all(c("file", "fn", "arg", "expr", "line", "within") %in% names(sites)))
  expect_true(all(c("ab_window_match", "ab_object_limits", "ab_limit_vmag", "jpl_window_match", "fu_faint_flag") %in% sites$fn))
  # positional arguments are matched to their formal names, as R matches them
  expect_true("svc$margin_mag" %in% sites$expr[sites$fn == "fu_faint_flag" & sites$arg == "band"])
  # red: the same code with one setting renamed in a scratch copy of the evidence code
  root <- models_fix_root()
  ev <- file.path(root, "R", "flipped_evidence.R")
  writeLines(gsub("svc$vmag_cap", "svc$vmag_cap_renamed", readLines(ev, warn = FALSE), fixed = TRUE), ev)
  p <- check_registry(root = root)
  expect_match(p, "vmag_cap.*not passed", all = FALSE)
  # red: the radius no longer comes through ft_aperture_radius()
  root2 <- models_fix_root()
  pr <- file.path(root2, "R", "flipped_params.R")
  writeLines(gsub("aperture_pixels", "aperture_px", readLines(pr, warn = FALSE), fixed = TRUE), pr)
  expect_match(check_registry(root = root2), "ft_aperture_radius.*aperture_pixels", all = FALSE)
  # the walker reads the files it is given: a file without the calls has no sites
  empty <- withr::local_tempfile(fileext = ".R")
  writeLines("x <- 1", empty)
  expect_identical(nrow(models_call_sites(empty, names(m$formals), globalenv())), 0L)
})

test_that("1. a derived list of call sites is not a stub: a call planted in a scratch file is found", {
  m <- models()
  f <- withr::local_tempfile(fileext = ".R")
  writeLines(c("g <- function(svc) {", "  ab_limit_vmag(1, 2, 3, 4, svc$planted_setting, 6)", "}"), f)
  s <- models_call_sites(f, names(m$formals), globalenv())
  expect_identical(s$expr[s$arg == "v_minus_t"], "svc$planted_setting")
  expect_identical(unique(s$within), "g")
})

# ---- test 6: the code links -----------------------------------------------------------------------------------------------

test_that("6. every generated link has #L<n> within the file's length and lands on a line holding the name", {
  m <- models()
  links <- models_code_links(m, CONFIG_MODELS, project_root, config())
  expect_gt(nrow(links), 10L)
  expect_true(all(grepl("#L[0-9]+$", links$url)))
  expect_identical(models_link_problems(links, project_root), character(0))
  # every name of the page's {{code:...}} placeholders has a link
  used <- unique(unlist(regmatches(unlist(lapply(m$questions, function(q) q$answer)), gregexpr("\\{\\{code:[A-Za-z0-9_]+\\}\\}", unlist(lapply(m$questions, function(q) q$answer))))))
  expect_setequal(sub("\\}\\}$", "", sub("^\\{\\{code:", "", used)), links$name)
})

test_that("6. a link past the end of the file, and a link whose line no longer holds the name after an edit, are problems", {
  m <- models()
  links <- models_code_links(m, CONFIG_MODELS, project_root, config())
  past <- links
  past$line[1L] <- 100000L
  expect_match(models_link_problems(past, project_root), "past the end", all = FALSE)
  # a line inserted above the function in a scratch copy, the link not rebuilt
  root <- models_fix_root()
  lim <- file.path(root, CONFIG_MODELS$limit_file)
  writeLines(c("# a planted line", readLines(lim, warn = FALSE)), lim)
  expect_match(models_link_problems(links, root), "ab_limit_vmag.*does not hold", all = FALSE)
  # the same edit with the links rebuilt is fine
  rebuilt <- models_code_links(m, CONFIG_MODELS, root, config())
  expect_identical(models_link_problems(rebuilt, root), character(0))
  expect_identical(rebuilt$line[rebuilt$name == "ab_limit_vmag"], links$line[links$name == "ab_limit_vmag"] + 1L)
  # a line inserted above a config key
  cfgf <- file.path(root, CONFIG_MODELS$config_file)
  writeLines(c("# a planted line", readLines(cfgf, warn = FALSE)), cfgf)
  expect_match(models_link_problems(rebuilt, root), "v_minus_t.*does not hold", all = FALSE)
})

test_that("6. a config line is found through the nesting, and a key that exists only by inheritance resolves to its written home", {
  txt <- c("BASE <- list(", "  alpha = 1,", "  inner = list(beta = 2)", ")",
           "MIDDLE <- utils::modifyList(BASE, list(", "  gamma = 3,", "  inner = list(beta2 = 4)", "))",
           "TOP <- utils::modifyList(MIDDLE, list(", "  delta = 5,", "  box = list(gamma = 6, alpha = 7)", "))")
  f <- withr::local_tempfile(fileext = ".R")
  writeLines(txt, f)
  one <- function(root, path) models_config_home(f, root, path)
  expect_identical(one("BASE", "alpha")$line, 2L)
  expect_identical(one("BASE", "inner$beta")$line, 3L)
  # the same name at another depth is not mistaken for the key
  expect_identical(one("TOP", "box$alpha")$line, 11L)
  expect_identical(one("TOP", "box$gamma")$line, 11L)
  # inherited: TOP does not write `alpha` at its top level, MIDDLE does not either, BASE does
  r <- one("TOP", "alpha")
  expect_identical(r$line, 2L)
  expect_identical(r$root, "BASE")
  expect_identical(one("TOP", "gamma")$root, "MIDDLE")
  expect_null(one("TOP", "no_such_key"))
  expect_null(one("TOP", "box$no_such_key"))
  # the real config: bin_minutes of the model resolves to CONFIG (the written home) and the line holds the key
  real <- models_config_home(file.path(project_root, CONFIG_MODELS$config_file), "CONFIG_FLIPPED_TAIL", "bin_minutes")
  expect_identical(real$root, "CONFIG")
  expect_match(readLines(file.path(project_root, CONFIG_MODELS$config_file), warn = FALSE)[real$line], "^\\s*bin_minutes\\s*=")
})
