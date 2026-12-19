# Fixtures of the Models page tests (plans/0045-models-faq-asteroid-slice.md). The real inputs are the committed tables and
# config.R; a fixture with a planted fault is a copy with one change.

MODELS_FIX_CONFIG <- function() list(CONFIG = CONFIG, CONFIG_FLIPPED_TAIL = CONFIG_FLIPPED_TAIL)

models_fix_models <- function() models_read_yml(file.path(project_root, CONFIG_MODELS$yml))

# A scratch project folder: the files the page reads, copied from the project, so a test may change one of them.
models_fix_root <- function(env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  files <- c(CONFIG_MODELS$yml, CONFIG_MODELS$windows, CONFIG_MODELS$conclusion, CONFIG_MODELS$limit_file, CONFIG_MODELS$params_file,
             CONFIG_MODELS$call_site_files, CONFIG_MODELS$code_files, CONFIG_MODELS$config_file, CONFIG_FLIPPED_TAIL$ft_files$thr_main, CONFIG_FLIPPED_TAIL$ft_files$thr_ccd,
             # slice 2: the page now also builds the further models, which read the evidence tables and scan the code
             if (exists("models_prep_scan_inputs")) models_prep_scan_inputs(CONFIG_MODELS, project_root))
  for (f in unique(files)) {
    dir.create(file.path(root, dirname(f)), recursive = TRUE, showWarnings = FALSE)
    file.copy(file.path(project_root, f), file.path(root, f))
  }
  root
}

# Windows of a fixture: each hit's stored limit is the box-limited recompute, except the rows named in `crossing`, whose stored
# limit is brighter (an object that crossed the aperture before the search box ended).
models_fix_windows <- function(S = 50, vmt = 0.7, cap = 20, bin = 10, radius = 42, crossing = 1L, faint = FALSE, no_hits = FALSE) {
  w <- data.frame(
    condition = c("TOP", "TOP", "TOP", "TOP", "CTRL", "SHIFT"), tic_id = c(11, 12, 13, 14, 21, 31), rank = c(1, 2, 3, 4, NA, 1),
    tessmag = c(11.5, 11.0, 12.0, 10.5, 11.2, 11.3), sigma = c(0.002, 0.0015, 0.003, 0.001, 0.002, 0.002),
    duration = c(0.20, 0.12, 0.30, 0.15, 0.2, 0.2), usable = TRUE, query_ok = TRUE,
    hit = c(TRUE, TRUE, FALSE, TRUE, TRUE, TRUE), best_name = c("A", "B", NA, "D", "E", "F"),
    stringsAsFactors = FALSE)
  n_in <- ab_event_points(rep(NA_real_, nrow(w)), w$duration, bin, radius)
  lim <- ab_limit_vmag(w$tessmag, w$sigma, n_in, S, vmt, cap)
  lim[crossing] <- lim[crossing] - 0.3
  w$best_v_lim <- ifelse(w$hit, lim, NA_real_)
  w$best_vmag <- ifelse(w$hit, w$best_v_lim - c(0.5, 1.2, 0, 2.0, 0.1, 3.0), NA_real_)
  if (faint) w$best_vmag[4] <- w$best_v_lim[4] + 0.4
  if (no_hits) {
    w$hit <- FALSE
    w$best_v_lim <- NA_real_
    w$best_vmag <- NA_real_
  }
  w
}

models_fix_conclusion <- function(answered = 99, explained = 3) {
  data.frame(item = unname(CONFIG_MODELS$conclusion_items), value = c(answered, explained), source = "fixture", stringsAsFactors = FALSE)
}
