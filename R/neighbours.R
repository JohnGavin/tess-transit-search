# The census of neighbouring stars (plans/0055-neighbour-census.md, GitHub #115).
#
# A blend is the main impostor for a shallow dip: a TESS pixel is wide, so a star next door that is bright enough can
# produce the dip on the target. For each star this file lists the stars of a Gaia cone around it, says which of them are
# bright enough to cause a dip of the star's depth, runs the fit-quality checks of R/followup.R on the star, and gives a
# verdict: PASS, FLAG or INDETERMINATE, each with its reason.
#
# Nothing here reaches the network unless it is handed a fetch function: neighbour_run() takes `fetch(url, post, cfg)`
# (the shape of followup_http(), which scripts/neighbour_census.R passes after `--go`), so the tests pass a made-up one.
# Every reply is untrusted data read only by the parsers below. Settings arrive as `ncfg`, a list shaped like
# CONFIG_NEIGHBOURS (config.R), and the fit-quality limits as `fit`, shaped like FOLLOWUP (R/followup.R).
#
# Status words, as in R/followup.R: ok, not_found (read, no such row), request_failed, bad_reply, skipped (an earlier
# request failed or there was nothing to ask). A failed request is never read as "no neighbours".

# Pogson ratio: the magnitude scale is defined so that a factor of 100 in flux is 5 magnitudes, so 2.5 magnitudes per
# factor of 10. The definition of the scale, not a measurement.
MAG_PER_DEX <- 2.5

# ---- the limit and the geometry -------------------------------------------------------------------------------------------

# The faintest a neighbour can be, relative to the target in magnitudes, and still cause a dip of depth `depth` (a fraction
# of the flux): a neighbour with the fraction f of the target's light, fully blocked, gives a dip of depth f, so it can cause
# a dip of depth d only when f >= d, that is delta_m <= -2.5 log10(d). NA for a depth that is missing, zero, negative or
# infinite, never a made-up limit. Vectorised.
neighbour_mag_limit <- function(depth) {
  out <- rep(NA_real_, length(depth))
  ok <- is.finite(depth) & depth > 0
  out[ok] <- -MAG_PER_DEX * log10(depth[ok])
  out
}

# The cone radius in arcseconds, from the settings (derived in config.R: pixels times the pixel scale).
neighbour_cone_radius_arcsec <- function(ncfg) {
  r <- ncfg$cone_radius_arcsec
  if (!is.numeric(r) || length(r) != 1L || !is.finite(r) || r <= 0) {
    cli::cli_abort(c("x" = "The setting {.field cone_radius_arcsec} is missing or not a positive number in {.arg ncfg}.",
                     "i" = "see CONFIG_NEIGHBOURS in config.R"))
  }
  r
}

# Angular separation in arcseconds between (ra1, dec1) and (ra2, dec2), all in degrees (haversine; vectorised).
# `arcsec_per_degree` is the unit conversion of the settings.
angular_sep_arcsec <- function(ra1, dec1, ra2, dec2, arcsec_per_degree) {
  rad <- pi / 180
  dlat <- (dec2 - dec1) * rad
  dlon <- (ra2 - ra1) * rad
  a <- sin(dlat / 2)^2 + cos(dec1 * rad) * cos(dec2 * rad) * sin(dlon / 2)^2
  2 * asin(pmin(1, sqrt(a))) / rad * arcsec_per_degree
}

# ---- the neighbours of one target -----------------------------------------------------------------------------------------

empty_neighbours <- function() {
  tibble::tibble(source_id = character(), ra = numeric(), dec = numeric(), sep_arcsec = numeric(), g_mag = numeric())
}

# The cone of one target as a table. `cone`: list(status, message, data) as neighbour_read_cone() gives it, or NULL;
# `target_id`: the target's DR3 source id. Returns list(status, target, neighbours):
#   ok              `target`: its row of the cone; `neighbours`: every other source within the cone radius of the target,
#                   nearest first (separation from the target's own Gaia position), with its G magnitude
#   no_target       the target's DR3 id is not known, so it cannot be told from its neighbours
#   no_cone         there is no usable cone
#   target_missing  the cone has no row for the target
neighbour_table <- function(cone, target_id, ncfg) {
  none <- function(status) list(status = status, target = NULL, neighbours = empty_neighbours())
  if (!is_source_id(target_id)) {
    return(none("no_target"))
  }
  if (is.null(cone) || !identical(cone$status, "ok") || is.null(cone$data) || nrow(cone$data) == 0L) {
    return(none("no_cone"))
  }
  d <- cone$data
  tgt <- d[d$source_id == target_id, , drop = FALSE]
  if (nrow(tgt) != 1L) {
    return(none("target_missing"))
  }
  others <- d[d$source_id != target_id, , drop = FALSE]
  sep <- angular_sep_arcsec(tgt$ra, tgt$dec, others$ra, others$dec, ncfg$arcsec_per_degree)
  keep <- which(sep <= neighbour_cone_radius_arcsec(ncfg))
  keep <- keep[order(sep[keep])]
  nb <- tibble::tibble(source_id = others$source_id[keep], ra = others$ra[keep], dec = others$dec[keep],
                       sep_arcsec = sep[keep], g_mag = others$phot_g_mean_mag[keep])
  list(status = "ok", target = tgt, neighbours = nb)
}

# Adds to a table of neighbours: delta_mag (the neighbour's G minus the target's), flux_ratio (its light as a fraction of the
# target's) and can_cause_dip: delta_mag <= limit (inclusive), NA when the neighbour has no magnitude, the target has none or
# there is no limit. Only a neighbour at or under the limit can cause the dip.
neighbour_flag <- function(neighbours, g_target, limit) {
  delta <- neighbours$g_mag - g_target
  neighbours$delta_mag <- delta
  neighbours$flux_ratio <- 10^(-delta / MAG_PER_DEX)
  neighbours$can_cause_dip <- delta <= limit
  neighbours
}

# ---- the verdict of one star ----------------------------------------------------------------------------------------------

plural_s <- function(n) if (identical(as.integer(n), 1L)) "" else "s"

# FLAG when a check fired, else INDETERMINATE when something could not be decided, else PASS. `x`: the one-row list built by
# neighbour_star_row(). Returns list(verdict, reason).
neighbour_verdict <- function(x, ncfg, fit) {
  fired <- character()
  undecided <- character()
  labels <- c("TIC row", "Gaia DR3 id", "neighbour cone")
  status <- c(x$tic_status, x$ids_status, x$cone_status)
  message <- c(x$tic_message, x$ids_message, x$cone_message)
  for (i in seq_along(status)) {
    if (!identical(status[i], "ok")) {
      undecided <- c(undecided, sprintf("%s (%s)", labels[i],
                                        paste(c(status[i], if (!is.na(message[i])) message[i]), collapse = ": ")))
    }
  }
  if (!is.finite(x$mag_limit)) {
    undecided <- c(undecided, "no depth for the star, so no magnitude limit")
  }
  if (identical(x$nb_status, "target_missing")) {
    undecided <- c(undecided, sprintf("the target (DR3 source %s) is not in its own cone", x$dr3_source_id))
  }
  if (identical(x$nb_status, "ok")) {
    if (!is.finite(x$g_target)) {
      undecided <- c(undecided, "no G magnitude of the target, so no neighbour can be compared with it")
    }
    if (isTRUE(x$n_unknown_mag > 0L)) {
      undecided <- c(undecided, sprintf("%d neighbour%s with no G magnitude cannot be excluded",
                                        x$n_unknown_mag, plural_s(x$n_unknown_mag)))
    }
    if (is.na(x$ruwe_high)) undecided <- c(undecided, "RUWE is empty for the target")
    if (is.na(x$nss_eclipsing)) undecided <- c(undecided, "non_single_star is empty for the target")
    if (isTRUE(x$n_can_cause > 0L)) {
      # the sign of delta_mag says which way: a negative value is a neighbour brighter than the target
      fired <- c(fired, sprintf(
        "%d neighbour%s can cause a dip of this depth; the brightest is DR3 %s, %.1f arcsec away and %.2f mag %s than the target (limit %.2f mag)",
        x$n_can_cause, plural_s(x$n_can_cause), x$brightest_cause_id, x$brightest_cause_sep_arcsec,
        abs(x$brightest_cause_delta_mag), if (x$brightest_cause_delta_mag < 0) "brighter" else "fainter", x$mag_limit))
    }
    if (isTRUE(x$ruwe_high)) {
      fired <- c(fired, sprintf("RUWE %.2f is above %s (the single-star fit is poor)", x$ruwe, format(fit$ruwe_max)))
    }
    if (isTRUE(x$nss_eclipsing)) {
      fired <- c(fired, sprintf("Gaia flags the target as an eclipsing binary (non_single_star bit %d)", fit$eb_bit))
    }
  }
  if (length(fired) > 0L) {
    reason <- paste(fired, collapse = "; ")
    if (length(undecided) > 0L) reason <- paste0(reason, ". Also undecided: ", paste(undecided, collapse = "; "))
    return(list(verdict = "FLAG", reason = reason))
  }
  if (length(undecided) > 0L) {
    return(list(verdict = "INDETERMINATE", reason = paste(undecided, collapse = "; ")))
  }
  list(verdict = "PASS",
       reason = sprintf("no neighbour within %s arcsec can cause a dip of this depth (%d neighbour%s, limit %.2f mag); RUWE and the eclipsing-binary flag are clear",
                        format(neighbour_cone_radius_arcsec(ncfg)), x$n_neighbours, plural_s(x$n_neighbours), x$mag_limit))
}

# One star: its row of the verdict table and its table of neighbours.
#   star: one-row table (tic_id, role, depth, a fraction of the flux)
#   tic:  one-row table of parse_tic_batch(); ids: one-row table of parse_dr3_ids() (ids_status, ids_message, dr3_source_id)
#   cone: list(status, message, data) of neighbour_read_cone(), or NULL when no cone was asked for
#   fit:  FOLLOWUP (ruwe_max, eb_bit)
neighbour_star_row <- function(star, tic, ids, cone, ncfg, fit) {
  limit <- neighbour_mag_limit(star$depth)
  nb <- neighbour_table(cone, ids$dr3_source_id, ncfg)
  read <- identical(nb$status, "ok")
  tgt <- nb$target
  g_target <- if (read) tgt$phot_g_mean_mag else NA_real_
  ruwe <- if (read) tgt$ruwe else NA_real_
  nss <- if (read) tgt$non_single_star else NA_real_
  fq <- fit_quality_checks(ruwe, nss, tic$tic_contratio, fit)
  flagged <- neighbour_flag(nb$neighbours, g_target, limit)
  causers <- flagged[flagged$can_cause_dip %in% TRUE, , drop = FALSE]
  top <- if (nrow(causers) > 0L) causers[which.min(causers$delta_mag), , drop = FALSE] else NULL
  cone_status <- if (is.null(cone)) "skipped" else cone$status
  cone_message <- if (is.null(cone)) "no cone was asked for" else cone$message
  row <- tibble::tibble(
    tic_id = star$tic_id, role = star$role, depth = star$depth, mag_limit = limit,
    tic_status = tic$tic_status, tic_message = tic$tic_message,
    ids_status = ids$ids_status, ids_message = ids$ids_message, dr3_source_id = ids$dr3_source_id,
    cone_status = cone_status, cone_message = cone_message, nb_status = nb$status,
    g_target = g_target,
    n_neighbours = if (read) nrow(flagged) else NA_integer_,
    n_can_cause = if (read) nrow(causers) else NA_integer_,
    n_unknown_mag = if (read) sum(is.na(flagged$g_mag)) else NA_integer_,
    brightest_cause_id = if (is.null(top)) NA_character_ else top$source_id,
    brightest_cause_sep_arcsec = if (is.null(top)) NA_real_ else top$sep_arcsec,
    brightest_cause_delta_mag = if (is.null(top)) NA_real_ else top$delta_mag,
    ruwe = ruwe, non_single_star = nss, ruwe_high = fq$ruwe_high, nss_eclipsing = fq$nss_eclipsing,
    tic_contratio = tic$tic_contratio, dilution_applied = fq$dilution_applied, dilution_scale = fq$dilution_scale
  )
  v <- neighbour_verdict(as.list(row), ncfg, fit)
  row$verdict <- v$verdict
  row$reason <- v$reason
  row$nb_status <- NULL
  nbs <- flagged
  nbs$tic_id <- rep(star$tic_id, nrow(nbs))
  list(row = row, neighbours = nbs[, c("tic_id", "source_id", "ra", "dec", "sep_arcsec", "g_mag", "delta_mag",
                                       "flux_ratio", "can_cause_dip")])
}

# ---- the stars, derived by code -------------------------------------------------------------------------------------------

# The control and every star above the cutoff, each with its smallest depth over the files that list it (the widest test: a
# shallower dip is reachable from a fainter neighbour). `root`: the project folder. Returns tic_id, role, depth (a fraction),
# depth_file (where the smallest depth is); depth is NA for a star no file lists. A file or column that is missing is an
# error, not an empty result.
neighbour_stars <- function(root, ncfg) {
  read_csv <- function(rel, need) {
    path <- file.path(root, rel)
    if (!file.exists(path)) {
      cli::cli_abort(c("x" = "The file {.path {rel}} does not exist in {.path {root}}.",
                       "i" = "the stars and their depths are read from the committed tables; nothing is typed"))
    }
    x <- utils::read.csv(path, stringsAsFactors = FALSE, check.names = FALSE)
    absent <- setdiff(need, names(x))
    if (length(absent) > 0L) {
      cli::cli_abort("{.path {rel}} lacks column{?s} {.val {absent}}.")
    }
    x
  }
  control <- as.numeric(read_control_claims(file.path(root, ncfg$control_claims_file))$tic_id)
  above <- read_csv(ncfg$above_csv, c(ncfg$above_tic_col, ncfg$above_flag_col))
  in_above <- as.logical(above[[ncfg$above_flag_col]]) %in% TRUE
  ids <- unique(c(control, as.numeric(above[[ncfg$above_tic_col]][in_above])))
  role <- ifelse(ids %in% control, "control", "above_vetted")
  best <- rep(NA_real_, length(ids))
  best_file <- rep(NA_character_, length(ids))
  for (src in ncfg$depth_sources) {
    x <- read_csv(src$csv, c(src$tic, src$depth))
    scale <- switch(src$unit, ppm = 1 / ncfg$ppm_per_unit, fraction = 1,
                    cli::cli_abort("The unit {.val {src$unit}} of {.path {src$csv}} is not ppm or fraction."))
    d <- as.numeric(x[[src$depth]]) * scale
    for (i in seq_along(ids)) {
      mine <- d[as.numeric(x[[src$tic]]) == ids[i] & is.finite(d) & d > 0]
      if (length(mine) > 0L && (is.na(best[i]) || min(mine) < best[i])) {
        best[i] <- min(mine)
        best_file[i] <- src$csv
      }
    }
  }
  tibble::tibble(tic_id = ids, role = role, depth = best, depth_file = best_file)
}

# ---- the requests and their parsers ---------------------------------------------------------------------------------------

# One TIC request for all the stars, then for each star one request for its DR3 id and one for its cone.
neighbour_request_budget <- function(n_stars) {
  if (!is.numeric(n_stars) || length(n_stars) != 1L || is.na(n_stars) || n_stars < 1) {
    cli::cli_abort(c("x" = "A census needs at least one star.", "i" = "got: {.val {n_stars}}"))
  }
  2L * as.integer(n_stars) + 1L
}

# The form fields of the one MAST request for the TIC rows of all the stars.
neighbour_tic_post <- function(tic_ids, ncfg) {
  if (length(tic_ids) < 1L || !all(is.finite(tic_ids))) {
    cli::cli_abort("The TIC request needs at least one finite TIC id.")
  }
  list(request = as.character(jsonlite::toJSON(list(
    service = "Mast.Catalogs.Filtered.Tic", format = "json",
    params = list(columns = ncfg$tic_columns,
                  filters = list(list(paramName = "ID", values = as.list(sprintf("%.0f", tic_ids)))))
  ), auto_unbox = TRUE)))
}

# The ADQL text of the request for the DR3 id of one DR2 id: the follow-up stage's own template (cfg$gaia_adql_dr3_id), filled
# by adql_fill(), which refuses an id that is not digits only.
neighbour_dr3_adql <- function(dr2_id, cfg) {
  adql_fill(cfg$gaia_adql_dr3_id, id = dr2_id)
}

# The ADQL text of the cone request of one star, centred on (ra, dec) degrees with the cone radius of the settings.
neighbour_cone_adql <- function(ra, dec, ncfg) {
  one <- function(x) is.numeric(x) && length(x) == 1L && is.finite(x)
  if (!one(ra) || !one(dec) || ra < 0 || ra >= 360 || dec < -90 || dec > 90) {
    cli::cli_abort(c("x" = "The cone centre is not safe to insert into a query: ra {.val {ra}}, dec {.val {dec}}."))
  }
  out <- ncfg$adql_cone
  fill <- function(text, key, value) sub(paste0("{", key, "}"), value, text, fixed = TRUE)
  out <- fill(out, "ra", sprintf("%.8f", ra))
  out <- fill(out, "dec", sprintf("%.8f", dec))
  fill(out, "radius_deg", sprintf("%.8f", neighbour_cone_radius_arcsec(ncfg) / ncfg$arcsec_per_degree))
}

tic_table_failed <- function(tic_ids, status, message) {
  tibble::tibble(tic_id = tic_ids, tic_status = status, tic_message = message, tic_gaia_dr2_id = NA_character_,
                 tic_ra = NA_real_, tic_dec = NA_real_, tic_tmag = NA_real_, tic_contratio = NA_real_,
                 tic_version = NA_character_)
}

# The reply of the one TIC request, as one row per id asked for, in the order asked. A reply that is not the expected JSON, or
# has no position columns, is bad_reply for every star; an id with no row is not_found.
parse_tic_batch <- function(text, tic_ids) {
  j <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) e)
  if (inherits(j, "error") || !is.list(j) || is.null(j$status)) {
    msg <- if (inherits(j, "error")) conditionMessage(j) else "no status field"
    return(tic_table_failed(tic_ids, "bad_reply", substr(msg, 1, 200)))
  }
  if (!identical(j$status, "COMPLETE")) {
    return(tic_table_failed(tic_ids, "bad_reply", paste("status", paste(as.character(j$status), collapse = " "))))
  }
  rows <- j$data
  if (length(rows) > 0L && !all(vapply(rows, function(r) all(c("ra", "dec") %in% names(r)), logical(1)))) {
    return(tic_table_failed(tic_ids, "bad_reply", "the reply has no position columns (ra, dec)"))
  }
  num <- function(v) if (is.atomic(v) && length(v) == 1L) to_num(as.character(v)) else NA_real_
  chr <- function(v) if (is.atomic(v) && length(v) == 1L && !is.na(v)) as.character(v) else NA_character_
  row_ids <- vapply(rows, function(r) if (is.atomic(r$ID) && length(r$ID) == 1L) sprintf("%.0f", num(r$ID)) else NA_character_, "")
  out <- lapply(seq_along(tic_ids), function(i) {
    hit <- which(row_ids == sprintf("%.0f", tic_ids[i]))
    if (length(hit) == 0L) {
      return(tic_table_failed(tic_ids[i], "not_found", "the catalogue has no row for this id"))
    }
    r <- rows[[hit[1L]]]
    tibble::tibble(tic_id = tic_ids[i], tic_status = "ok", tic_message = NA_character_,
                   # 19 digits: kept as text, a number would lose the last digits
                   tic_gaia_dr2_id = chr(r$GAIA), tic_ra = num(r$ra), tic_dec = num(r$dec), tic_tmag = num(r$Tmag),
                   tic_contratio = num(r$contratio), tic_version = chr(r$version))
  })
  dplyr::bind_rows(out)
}

# The reply of the id request of one star: one row with ids_status, ids_message, dr3_source_id (text) and n_candidates. The
# closest match by angular distance is taken, as fetch_gaia_ids() does; a reply with no row is not_found, one that is not the
# table, or whose id is not a whole-number string, is bad_reply.
parse_dr3_id <- function(text) {
  row <- function(status, message = NA_character_, id = NA_character_, n = 0L) {
    tibble::tibble(ids_status = status, ids_message = message, dr3_source_id = id, n_candidates = as.integer(n))
  }
  p <- parse_csv_reply(text, c("dr3_source_id", "angular_distance"))
  if (identical(p$status, "bad_reply")) {
    return(row("bad_reply", p$message))
  }
  if (identical(p$status, "not_found")) {
    return(row("not_found", "Gaia DR3 has no match for this DR2 id"))
  }
  d <- p$data[order(to_num(p$data$angular_distance)), , drop = FALSE]
  if (!is_source_id(d$dr3_source_id[1L])) {
    return(row("bad_reply", "the DR3 source id in the reply is not a whole-number string", n = nrow(d)))
  }
  row("ok", id = d$dr3_source_id[1L], n = nrow(d))
}

# The reply of one cone request: list(status, message, data). data has source_id (text), ra, dec, phot_g_mean_mag, ruwe and
# non_single_star (numbers, NA when empty). A row without a usable id or position makes the whole reply bad_reply.
neighbour_read_cone <- function(text, need = CONFIG_NEIGHBOURS$cone_columns) {
  p <- parse_csv_reply(text, need)
  if (!identical(p$status, "ok")) {
    return(list(status = p$status, message = p$message, data = NULL))
  }
  d <- p$data
  out <- tibble::tibble(source_id = d$source_id, ra = to_num(d$ra), dec = to_num(d$dec),
                        phot_g_mean_mag = to_num(d$phot_g_mean_mag), ruwe = to_num(d$ruwe),
                        non_single_star = to_num(d$non_single_star))
  unusable <- !vapply(out$source_id, is_source_id, logical(1)) | is.na(out$ra) | is.na(out$dec)
  if (any(unusable)) {
    return(list(status = "bad_reply", message = sprintf("%d row%s of the cone have no usable id or position",
                                                        sum(unusable), plural_s(sum(unusable))), data = NULL))
  }
  list(status = "ok", message = NA_character_, data = out)
}

# ---- running the requests -------------------------------------------------------------------------------------------------

neighbour_tap_post <- function(adql) list(REQUEST = "doQuery", LANG = "ADQL", FORMAT = "csv", QUERY = adql)

# The name of a cached reply: the label and a short hash of the request itself, so a changed radius, position or id list is a
# different request and never reads an older reply.
neighbour_cache_key <- function(label, url, post) {
  paste0(label, "_", substr(cli::hash_md5(paste(c(url, names(post), unlist(post)), collapse = "\n")), 1L, 12L))
}

# Makes the requests of the census through `fetch` and returns the verdict of every star.
#   stars:  neighbour_stars()'s table
#   fetch:  function(url, post, cfg) giving list(ok, http_status, text, message), as followup_http() does; the ONLY way
#           a request is made
#   cfg:    the network settings handed to `fetch` (tic_api_url, gaia_tap_url, ...)
#   cache_dir: where the replies are kept; a request whose reply is there is not made again
#   sleep:  called with ncfg$request_gap_s between two requests that are made
#   budget: the most requests made in one run; a request beyond it is an error, before it is made
# Returns list(verdicts, neighbours, queries, requests_made, attempts_made): a request that was retried is one request against the
# budget and one row of `queries`, whose `attempts` column says how many HTTP attempts it took. The TIC request comes first; then, for each star whose TIC row
# has a Gaia DR2 id, the request for its DR3 id; then, for each star whose DR3 id and position are known, its cone.
neighbour_run <- function(stars, fetch, cfg, ncfg, cache_dir, sleep = Sys.sleep,
                          budget = neighbour_request_budget(nrow(stars))) {
  if (!is.function(fetch)) {
    cli::cli_abort("{.arg fetch} must be a function: no request is made without one.")
  }
  dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE)
  state <- new.env()
  state$made <- 0L
  state$attempts <- 0L
  state$queries <- list()
  # `attempts`: the HTTP attempts one request took (NA for a reply read from the cache, which made none)
  add_query <- function(purpose, url, detail, http_status, status, message, attempts = NA_integer_) {
    q <- query_row(purpose, url, detail, http_status, status, message)
    q$attempts <- as.integer(attempts)
    state$queries[[length(state$queries) + 1L]] <- q
    length(state$queries)
  }
  ask <- function(label, purpose, url, post, detail) {
    path <- file.path(cache_dir, paste0(neighbour_cache_key(label, url, post), ".txt"))
    if (file.exists(path)) {
      text <- readChar(path, file.size(path), useBytes = TRUE)
      Encoding(text) <- "UTF-8"
      return(list(ok = TRUE, text = text, message = NA_character_, cached = TRUE, path = path,
                  idx = add_query(purpose, url, detail, NA_integer_, "cached", NA_character_)))
    }
    if (state$made >= budget) {
      cli::cli_abort(c("x" = "The request budget of {budget} is used up; the request {.val {purpose}} was not made.",
                       "i" = "plans/0055 names the most requests a run may make"))
    }
    if (state$made > 0L) sleep(ncfg$request_gap_s)
    state$made <- state$made + 1L
    resp <- fetch(url, post, cfg)
    ok <- isTRUE(resp$ok)
    tries <- if (is.null(resp$attempts)) NA_integer_ else resp$attempts
    state$attempts <- state$attempts + if (is.na(tries)) 1L else as.integer(tries)
    list(ok = ok, text = resp$text, message = resp$message, cached = FALSE, path = path,
         idx = add_query(purpose, url, detail, resp$http_status, if (ok) "ok" else "request_failed", resp$message, tries))
  }
  # Records how a reply parsed; a reply that parsed as an answer is kept for the next run.
  settle <- function(a, status, message = NA_character_, n_rows = NA_integer_, keep = FALSE) {
    if (!a$cached) {
      q <- state$queries[[a$idx]]
      if (!identical(status, "ok")) {
        q$status <- status
        q$message <- message
      }
      q$n_rows <- as.integer(n_rows)
      state$queries[[a$idx]] <- q
      if (keep) writeBin(charToRaw(enc2utf8(a$text)), a$path)
    }
  }

  ids_asked <- stars$tic_id
  a <- ask("tic", "TIC rows", cfg$tic_api_url, neighbour_tic_post(ids_asked, ncfg),
           paste("ids:", paste(sprintf("%.0f", ids_asked), collapse = ",")))
  tic <- if (a$ok) parse_tic_batch(a$text, ids_asked) else tic_table_failed(ids_asked, "request_failed", a$message)
  if (a$ok) {
    bad <- "bad_reply" %in% tic$tic_status
    settle(a, if (bad) "bad_reply" else "ok", if (bad) tic$tic_message[1L] else NA_character_,
           sum(tic$tic_status == "ok"), keep = !bad)
  }

  # the DR3 id of every star whose TIC row has a Gaia DR2 id
  has_dr2 <- tic$tic_status == "ok" & vapply(tic$tic_gaia_dr2_id, is_source_id, logical(1))
  ids <- tibble::tibble(ids_status = ifelse(tic$tic_status == "ok", "not_found", "skipped"),
                        ids_message = ifelse(tic$tic_status == "ok", "the TIC row has no Gaia id",
                                             sprintf("the TIC request did not succeed (%s)", tic$tic_status)),
                        dr3_source_id = NA_character_, n_candidates = 0L)
  for (i in which(has_dr2)) {
    adql <- neighbour_dr3_adql(tic$tic_gaia_dr2_id[i], cfg)
    b <- ask(paste0("ids_", sprintf("%.0f", stars$tic_id[i])), sprintf("Gaia DR3 id of TIC %.0f", stars$tic_id[i]),
             cfg$gaia_tap_url, neighbour_tap_post(adql), adql)
    got <- if (b$ok) parse_dr3_id(b$text) else
      tibble::tibble(ids_status = "request_failed", ids_message = b$message, dr3_source_id = NA_character_,
                     n_candidates = 0L)
    if (b$ok) {
      settle(b, got$ids_status, got$ids_message, got$n_candidates, keep = got$ids_status %in% c("ok", "not_found"))
    }
    ids[i, ] <- got
  }

  # one cone per star whose position and DR3 id are known
  rows <- lapply(seq_len(nrow(stars)), function(i) {
    cone <- NULL
    ready <- identical(ids$ids_status[i], "ok") && is.finite(tic$tic_ra[i]) && is.finite(tic$tic_dec[i])
    if (identical(ids$ids_status[i], "ok") && !ready) {
      cone <- list(status = "skipped", message = "the TIC row has no position", data = NULL)
    } else if (ready) {
      adql <- neighbour_cone_adql(tic$tic_ra[i], tic$tic_dec[i], ncfg)
      key <- paste0("cone_", sprintf("%.0f", stars$tic_id[i]))
      purpose <- sprintf("neighbour cone of TIC %.0f", stars$tic_id[i])
      c1 <- ask(key, purpose, cfg$gaia_tap_url, neighbour_tap_post(adql), adql)
      if (c1$ok) {
        cone <- neighbour_read_cone(c1$text)
        settle(c1, cone$status, cone$message, if (is.null(cone$data)) NA_integer_ else nrow(cone$data),
               keep = identical(cone$status, "ok"))
      } else {
        cone <- list(status = "request_failed", message = c1$message, data = NULL)
      }
    }
    neighbour_star_row(stars[i, , drop = FALSE], tic[i, , drop = FALSE], ids[i, , drop = FALSE], cone, ncfg, FOLLOWUP)
  })
  list(verdicts = dplyr::bind_rows(lapply(rows, `[[`, "row")),
       neighbours = dplyr::bind_rows(lapply(rows, `[[`, "neighbours")),
       queries = dplyr::bind_rows(state$queries)[, c(QUERY_COLUMNS, "attempts")],
       requests_made = state$made, attempts_made = state$attempts)
}

# The lines the script prints before it makes any request: the stars with their depth and magnitude limit, the cone radius and
# the request budget. No request is made to write them.
neighbour_plan_lines <- function(stars, ncfg) {
  c(sprintf("Neighbour census (plans/0055-neighbour-census.md): %d stars, cone radius %s arcsec (%s pixels of %s arcsec).",
            nrow(stars), format(neighbour_cone_radius_arcsec(ncfg)), format(ncfg$cone_pixels), format(ncfg$pixel_scale_arcsec)),
    sprintf("At most %d requests: 1 TIC request, %d requests for the DR3 ids, %d cones; each made once, %s s apart.",
            neighbour_request_budget(nrow(stars)), nrow(stars), nrow(stars), format(ncfg$request_gap_s)),
    sprintf("TIC %.0f (%s): depth %s, magnitude limit %s (depth from %s)", stars$tic_id, stars$role,
            format(signif(stars$depth, 4)), format(round(neighbour_mag_limit(stars$depth), 2)), stars$depth_file))
}

# ---- the --go run: requests, the three tables, the record of requests and the run-log row ------------------------------------

# The label of one --go run in plans/run_log.csv: the UTC time to the second, so two runs on one day (a retry of the replies
# that failed) are two labels and append_run_log() never refuses the second.
neighbour_run_label <- function(now = Sys.time()) format(now, "%Y%m%dT%H%M%S", tz = "UTC")

# Appends the requests that were really made in this run to the record file, each with the label of its run. A reply read from
# the cache is not a request and is not written, so the rows of earlier runs (a failed request included) are never replaced.
neighbour_append_queries <- function(queries, run, path) {
  made <- queries[queries$status != "cached", , drop = FALSE]
  made$run <- rep(run, nrow(made))
  text <- c("run", "purpose", "url", "detail", "status", "message")  # `attempts` is read as it comes (a number)
  old <- if (file.exists(path)) {
    utils::read.csv(path, stringsAsFactors = FALSE, colClasses = stats::setNames(rep("character", length(text)), text))
  }
  all <- dplyr::bind_rows(old, as.data.frame(made))
  all$run[is.na(all$run)] <- ""
  dir.create(dirname(path), showWarnings = FALSE, recursive = TRUE)
  utils::write.csv(all[, c(QUERY_COLUMNS, "attempts", "run")], path, row.names = FALSE, na = "")
  invisible(all)
}

# The last printed line: the requests made against the budget and the HTTP attempts they took (a retry is not a new request).
neighbour_requests_line <- function(out, budget) {
  sprintf("requests made: %d of at most %d (%d HTTP attempts, retries included)", out$requests_made, budget, out$attempts_made)
}

# What `neighbour_census.R --go` does, with the fetch function and the project folder handed in so a test makes no request.
# Writes the three tables (this run's verdicts and neighbours replace the old ones; the queries are appended), adds one row to
# the run log, prints the verdicts and returns list(status, out) where status is the exit status: 0 when every star has a PASS or
# FLAG verdict, 3 when at least one is INDETERMINATE.
neighbour_census_go <- function(root, stars, fetch, cfg, ncfg, run_cfg, git_sha, now = Sys.time(), sleep = Sys.sleep) {
  started <- Sys.time()
  out <- neighbour_run(stars, fetch, cfg, ncfg, file.path(root, ncfg$cache_dir), sleep = sleep)
  seconds <- as.numeric(difftime(Sys.time(), started, units = "secs"))
  label <- neighbour_run_label(now)
  write_table <- function(x, rel) {
    dir.create(dirname(file.path(root, rel)), showWarnings = FALSE, recursive = TRUE)
    utils::write.csv(as.data.frame(x), file.path(root, rel), row.names = FALSE, na = "")
    file.path(root, rel)
  }
  written <- c(write_table(out$neighbours, ncfg$out_neighbours_csv),
               write_table(out$verdicts, ncfg$out_verdicts_csv))
  neighbour_append_queries(out$queries, label, file.path(root, ncfg$out_queries_csv))
  written <- c(written, file.path(root, ncfg$out_queries_csv))
  append_run_log(run_log_row("neighbours", label, "neighbour_census", nrow(stars), 1L, seconds,
                             bytes_out = sum(file.size(written)), timestamp_utc = format(now, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC"),
                             git_sha = git_sha),
                 file.path(root, run_cfg$run_log_csv), file.path(root, run_cfg$data_dir))
  print(out$verdicts[, c("tic_id", "role", "verdict", "reason")], n = Inf, width = Inf)
  cat(neighbour_requests_line(out, neighbour_request_budget(nrow(stars))), "\n", sep = "")
  list(status = if (any(out$verdicts$verdict == "INDETERMINATE")) 3L else 0L, out = out)
}
