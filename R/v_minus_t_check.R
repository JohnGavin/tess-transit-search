# A derived check of the typed colour correction `v_minus_t` (plans/0044-v-minus-t-derived-check.md, GitHub #69).
#
# `v_minus_t` is the V magnitude minus the TESS magnitude of a Sun-coloured object. Stassun et al. 2019 give both
# magnitudes as a function of the Gaia G magnitude and the Gaia colour c = G_BP - G_RP (T - G: Eq. 1, V - G: Eq. 3),
# so V - T at the solar colour is their difference (G cancels). This file only computes and compares; no target
# reads it, and it never changes the typed value. Every setting arrives as `cfg`, a list shaped like
# CONFIG_V_MINUS_T_CHECK (config.R): this file reads no global setting and holds no number of that list.

# A polynomial with coefficients `coef` from the constant term up, at `colour` (Horner's rule; vectorised).
vt_poly <- function(colour, coef) {
  Reduce(function(acc, k) acc * colour + k, rev(coef), 0)
}

# The setting `key` of `cfg` when it is a numeric vector of finite values, else NULL.
vt_setting <- function(cfg, key) {
  x <- cfg[[key]]
  if (is.numeric(x) && length(x) >= 1L && all(is.finite(x))) x else NULL
}

vt_require <- function(cfg, key) {
  x <- vt_setting(cfg, key)
  if (is.null(x)) {
    cli::cli_abort(c("x" = "The setting {.field {key}} is missing or not finite in {.arg cfg}.",
                     "i" = "see CONFIG_V_MINUS_T_CHECK in config.R"))
  }
  x
}

# T - G at Gaia colour `colour` (Eq. 1).
vt_tess_minus_g <- function(colour, cfg) vt_poly(colour, vt_require(cfg, "t_minus_g"))

# V - G at Gaia colour `colour` (Eq. 3).
vt_v_minus_g <- function(colour, cfg) vt_poly(colour, vt_require(cfg, "v_minus_g"))

# V - T at Gaia colour `colour`: Eq. 3 minus Eq. 1.
vt_derived_v_minus_t <- function(colour, cfg) vt_v_minus_g(colour, cfg) - vt_tess_minus_g(colour, cfg)

# Compare the typed value with the derived one at `colour` (default: the solar colour of `cfg`). One row:
# typed, derived, difference (typed - derived), scatter (the reported scatter of the V relation alone: the true error of
# the T relation is not known), difference_in_scatter, and an outcome:
#   within_reported_scatter   |difference| <= scatter
#   outside_reported_scatter  otherwise
#   indeterminate             an input is missing or not finite, a setting is missing, or the colour is outside the
#                             range where Eq. 1 is valid; the numbers are then NA, never a made-up comparison.
vt_check <- function(typed, cfg, colour = NULL) {
  if (!is.list(cfg)) cli::cli_abort(c("x" = "{.arg cfg} must be a list.", "i" = "see CONFIG_V_MINUS_T_CHECK in config.R"))
  if (is.null(colour)) colour <- vt_setting(cfg, "solar_colour")
  keys <- c("t_minus_g", "v_minus_g", "v_scatter", "colour_range")
  have <- all(vapply(keys, function(k) !is.null(vt_setting(cfg, k)), logical(1)))
  one <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x)
  range <- if (have) cfg$colour_range else NULL
  ok <- have && length(range) == 2L && one(typed) && one(colour) && colour > range[1L] && colour < range[2L]
  if (!ok) {
    return(data.frame(typed = if (one(typed)) typed else NA_real_, derived = NA_real_, difference = NA_real_,
                      scatter = NA_real_, difference_in_scatter = NA_real_, outcome = "indeterminate"))
  }
  derived <- vt_derived_v_minus_t(colour, cfg)
  diff <- typed - derived
  scatter <- cfg$v_scatter
  data.frame(typed = typed, derived = derived, difference = diff, scatter = scatter,
             difference_in_scatter = abs(diff) / scatter,
             outcome = if (abs(diff) <= scatter) "within_reported_scatter" else "outside_reported_scatter")
}
