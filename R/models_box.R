# The Models page, third model: the box search and its period grid (plans/0048-models-box-search-slice.md). It reuses the generic checks of
# R/models.R and R/models_prep.R (formals, whole settings lists, readers, call sites, code links, frozen evidence) and adds what only this model
# has: what is handed to astropy and by which position or name, what is read back, the grids the code accepts, the constants written in the code,
# the calls that change the number of peaks, and worked examples recomputed from committed tables. Every check is PASS, FAIL or INDETERMINATE;
# a problem is a string, and one that starts with "INDETERMINATE" is a check that could not decide. Nothing here fetches data or runs astropy.

# ---- reading a function ------------------------------------------------------------------------------------------------------------
# The body of the top-level function `fn` of `path` (NULL when the file or the function is missing).
models_box_fn <- function(path, fn) {
  if (!file.exists(path)) {
    return(NULL)
  }
  out <- NULL
  for (e in models_parsed(path)$exprs) {
    if (is.call(e) && identical(e[[1L]], as.name("<-")) && is.symbol(e[[2L]]) && identical(as.character(e[[2L]]), fn)) out <- e[[3L]]
  }
  out
}

# Every call in `e` (depth first) as a list of calls.
models_box_calls <- function(e) {
  out <- list()
  walk <- function(x) {
    if (!is.call(x)) {
      return(invisible())
    }
    out[[length(out) + 1L]] <<- x
    parts <- as.list(x)
    for (i in seq_along(parts)) if (!identical(parts[[i]], quote(expr = ))) walk(parts[[i]])
    if (identical(x[[1L]], as.name("function")) && is.pairlist(x[[2L]])) {
      fm <- as.list(x[[2L]])
      for (i in seq_along(fm)) if (!identical(fm[[i]], quote(expr = ))) walk(fm[[i]])
    }
  }
  walk(e)
  out
}

# The calls of a method `<object>$<method>(...)` in `e`.
models_box_method_calls <- function(e, method) {
  Filter(function(x) is.call(x[[1L]]) && identical(x[[1L]][[1L]], as.name("$")) && identical(as.character(x[[1L]][[3L]]), method), models_box_calls(e))
}

models_box_text <- function(x) paste(deparse(x, width.cutoff = 500L), collapse = " ")

# The file of a function, from the registry's code links.
models_box_file <- function(sub) {
  stats::setNames(vapply(sub$code_links, function(l) l$file, character(1)), vapply(sub$code_links, function(l) l$name, character(1)))
}

# ---- what is handed to astropy (test 3, F5) ----------------------------------------------------------------------------------------
# For each entry of `forwards`: the call `<object>$<method>(...)` in `fn`, the argument by name or, for an unnamed argument, by its position among
# the unnamed ones, and where that argument comes from: `cfg$<key>` written there, or a variable assigned once from `cfg$<key>`. Returns a data
# frame (key, fn, method, arg, position, state, detail); state is PASS, FAIL or INDETERMINATE (`do.call`, a reassigned variable, no such call).
models_box_forward_check <- function(sub, root = ".") {
  where <- models_box_file(sub)
  rows <- lapply(sub$forwards, function(f) {
    row <- function(state, detail) {
      data.frame(key = f$key, fn = f$fn, method = f$method, arg = f$arg, position = if (is.null(f$position)) NA_integer_ else as.integer(f$position),
                 state = state, detail = detail, stringsAsFactors = FALSE)
    }
    path <- file.path(root, where[[f$fn]])
    body <- models_box_fn(path, f$fn)
    if (is.null(body)) {
      return(row("INDETERMINATE", paste0(f$fn, " cannot be read from ", where[[f$fn]])))
    }
    calls <- models_box_calls(body)
    if (any(vapply(calls, function(x) identical(x[[1L]], as.name("do.call")), logical(1)))) {
      return(row("INDETERMINATE", paste0(f$fn, " calls do.call, so the arguments of ", f$method, " cannot be read")))
    }
    mc <- models_box_method_calls(body, f$method)
    if (length(mc) != 1L) {
      return(row("INDETERMINATE", paste0(f$fn, " has ", length(mc), " calls of ", f$method, ", not one")))
    }
    args <- as.list(mc[[1L]])[-1L]
    nm <- names(args)
    if (is.null(nm)) nm <- rep("", length(args))
    arg <- if (f$arg %in% nm) args[[f$arg]] else if (!is.null(f$position)) args[nm == ""][[f$position]] else NULL
    if (is.null(arg)) {
      return(row("FAIL", paste0(f$fn, ": ", f$method, " is not given ", f$arg)))
    }
    want <- paste0("cfg$", f$key)
    txt <- models_box_text(arg)
    if (identical(txt, want)) {
      return(row("PASS", paste0(f$fn, ": ", f$method, " gets ", f$arg, " from ", want)))
    }
    if (is.symbol(arg)) {
      assigns <- Filter(function(x) identical(x[[1L]], as.name("<-")) && identical(x[[2L]], arg), calls)
      if (length(assigns) != 1L) {
        return(row("INDETERMINATE", paste0(f$fn, ": the variable ", txt, " is assigned ", length(assigns), " times, so its source cannot be read")))
      }
      if (identical(models_box_text(assigns[[1L]][[3L]]), want)) {
        return(row("PASS", paste0(f$fn, ": ", f$method, " gets ", f$arg, " from ", want, ", through ", txt)))
      }
      return(row("FAIL", paste0(f$fn, ": ", txt, " is ", models_box_text(assigns[[1L]][[3L]]), ", not ", want)))
    }
    row("FAIL", paste0(f$fn, ": ", f$method, " gets ", f$arg, " from ", txt, ", not ", want))
  })
  do.call(rbind, rows)
}

models_box_forward_problems <- function(sub, root = ".") {
  r <- models_box_forward_check(sub, root)
  bad <- r[r$state != "PASS", , drop = FALSE]
  if (nrow(bad) == 0L) {
    return(character())
  }
  paste0(ifelse(bad$state == "INDETERMINATE", "INDETERMINATE: ", ""), "forward ", bad$key, " to ", bad$method, ": ", bad$detail)
}

# ---- what is read back (test 4) ----------------------------------------------------------------------------------------------------
# Every `<object>$<field>` of the result objects named by `results` is registered, and every registered one is read where it says.
models_box_result_problems <- function(sub, root = ".") {
  p <- character()
  where <- models_box_file(sub)
  objs <- unique(vapply(sub$results, function(r) paste(r$fn, r$object, sep = "|"), character(1)))
  for (o in objs) {
    fn <- sub("\\|.*$", "", o)
    ob <- sub("^.*\\|", "", o)
    body <- models_box_fn(file.path(root, where[[fn]]), fn)
    if (is.null(body)) {
      p <- c(p, paste0("INDETERMINATE: ", fn, " cannot be read, so what it reads from ", ob, " cannot be found"))
      next
    }
    found <- character()
    for (x in models_box_calls(body)) {
      if (identical(x[[1L]], as.name("$")) && identical(x[[2L]], as.name(ob))) found <- c(found, as.character(x[[3L]]))
    }
    want <- vapply(Filter(function(r) identical(r$fn, fn) && identical(r$object, ob), sub$results), function(r) r$field, character(1))
    for (f in setdiff(found, want)) p <- c(p, paste0(fn, ": ", ob, "$", f, " is read and is not registered as a result"))
    for (f in setdiff(want, found)) p <- c(p, paste0(fn, ": the registry says ", ob, "$", f, " is read, and it no longer is"))
  }
  p
}

# ---- the grids the code accepts (test 6) ---------------------------------------------------------------------------------------------
# The names `search_periods` compares the setting with, from its code (`identical(grid, "<name>")`).
models_box_grid_names <- function(sub, root = ".") {
  d <- sub$grid_dispatch
  body <- models_box_fn(file.path(root, models_box_file(sub)[[d$fn]]), d$fn)
  if (is.null(body)) {
    return(NULL)
  }
  nm <- character()
  for (x in models_box_calls(body)) {
    if (identical(x[[1L]], as.name("identical")) && length(x) == 3L && identical(x[[2L]], as.name(d$variable)) && is.character(x[[3L]])) nm <- c(nm, x[[3L]])
  }
  nm
}

models_box_grid_problems <- function(sub, config, root = ".") {
  have <- models_box_grid_names(sub, root)
  if (is.null(have)) {
    return(paste0("INDETERMINATE: ", sub$grid_dispatch$fn, " cannot be read, so the grids it accepts are not known"))
  }
  want <- vapply(sub$grids, function(g) g$name, character(1))
  extra <- setdiff(have, want)
  gone <- setdiff(want, have)
  p <- as.character(c(if (length(extra)) paste0("the code accepts the grid '", extra, "', which the registry does not list"),
                      if (length(gone)) paste0("the registry lists the grid '", gone, "', which the code does not accept")))
  conf <- models_resolve_path(config, "CONFIG", sub$grid_dispatch$key)
  if (!conf %in% have) p <- c(p, paste0("the configured grid '", conf, "' is not one the code accepts"))
  p
}

# ---- the calls that change the number of peaks (test 9) ----------------------------------------------------------------------------
models_box_topn_check <- function(sub, files, root = ".", fenv = globalenv()) {
  fn <- sub$search_function
  p <- character()
  ind <- character()
  for (f in files) {
    pd <- models_parsed(file.path(root, f))$pd
    if (is.null(pd)) next
    sym <- pd[pd$token == "SYMBOL" & pd$text == fn, , drop = FALSE]
    # the definition `fn <- function(...)` is not a use: its name is the first child of an expression that a left assignment follows
    is_def <- vapply(seq_len(nrow(sym)), function(i) {
      grand <- pd$parent[pd$id == sym$parent[i]]
      sib <- pd[pd$parent == grand, , drop = FALSE]
      sib <- sib[order(sib$line1, sib$col1), , drop = FALSE]
      nrow(sib) >= 2L && sib$id[1L] == sym$parent[i] && sib$token[2L] %in% c("LEFT_ASSIGN", "EQ_ASSIGN")
    }, logical(1))
    sym <- sym[!is_def, , drop = FALSE]
    str <- pd[pd$token == "STR_CONST" & gsub("[\"']", "", pd$text) == fn, , drop = FALSE]
    for (i in seq_len(nrow(sym))) ind <- c(ind, paste0("INDETERMINATE: ", f, ", line ", sym$line1[i], " uses ", fn, " other than by calling it, so what it passes as top_n cannot be read"))
    for (i in seq_len(nrow(str))) ind <- c(ind, paste0("INDETERMINATE: ", f, ", line ", str$line1[i], " holds the name ", fn, " as a string, so what it passes as top_n cannot be read"))
  }
  sites <- models_call_sites(file.path(root, files), fn, fenv)
  sites <- sites[sites$arg == "top_n", , drop = FALSE]
  sites$rel <- files[match(sites$file, file.path(root, files))]
  reg <- sub$top_n_calls
  used <- logical(length(reg))
  for (i in seq_len(nrow(sites))) {
    at <- which(vapply(reg, function(r) identical(r$file, sites$rel[i]) && identical(r$within, sites$within[i]) && identical(r$expr, sites$expr[i]), logical(1)))
    if (length(at) == 0L) p <- c(p, paste0(sites$rel[i], ", ", sites$within[i], ", line ", sites$line[i], ": ", fn, " is called with top_n = ", sites$expr[i], ", which the registry does not class")) else used[at] <- TRUE
  }
  for (i in which(!used)) p <- c(p, paste0(reg[[i]]$file, ": the registry says ", reg[[i]]$within, " calls ", fn, " with top_n = ", reg[[i]]$expr, ", and no call does"))
  for (r in reg) {
    if (is.null(r$reason) || !nzchar(trimws(r$reason))) {
      p <- c(p, paste0(r$file, ": the call in ", r$within, " has no reason"))
    }
  }
  list(problems = c(p, ind), sites = sites)
}

# ---- the constants written in the code (test 7, F8) --------------------------------------------------------------------------------
# The numbers of an expression of constants as a numeric vector (NA when it holds anything else).
models_box_numbers <- function(e) {
  txt <- models_box_text(e)
  if (!grepl("^[0-9c(),./* +-]+$", gsub("\\s+", " ", txt))) {
    return(NA_real_)
  }
  tryCatch(as.numeric(eval(e, baseenv())), error = function(err) NA_real_)
}

# The value of one place of a constant: list(text, numbers, line) or list(text = NA) when the place is not found.
models_box_place <- function(pl, root = ".") {
  path <- file.path(root, pl$file)
  none <- list(text = NA_character_, numbers = NA_real_, line = NA_integer_)
  if (!file.exists(path)) {
    return(none)
  }
  exprs <- models_parsed(path)$exprs
  sr <- attr(exprs, "srcref")
  top <- function(name) {
    for (i in seq_along(exprs)) {
      e <- exprs[[i]]
      if (is.call(e) && identical(e[[1L]], as.name("<-")) && is.symbol(e[[2L]]) && identical(as.character(e[[2L]]), name)) return(list(e = e[[3L]], line = sr[[i]][1L]))
    }
    NULL
  }
  mk <- function(e, line) list(text = models_box_text(e), numbers = models_box_numbers(e), line = as.integer(line))
  if (identical(pl$kind, "assign")) {
    t <- top(pl$name)
    if (is.null(t)) {
      return(none)
    }
    # shown as written in the file, not as deparse() prints a large number, so that the page types no value the code holds elsewhere
    src <- sub("[[:space:]]*#.*$", "", sub("^[^<]*<-[[:space:]]*", "", readLines(path, warn = FALSE)[t$line]))
    out <- mk(t$e, t$line)
    out$text <- src
    return(out)
  }
  if (identical(pl$kind, "list_element")) {
    t <- top(pl$name)
    if (is.null(t) || !is.call(t$e)) return(none)
    el <- as.list(t$e)[[pl$element]]
    return(if (is.null(el)) none else mk(el, t$line))
  }
  t <- top(pl$fn)
  if (is.null(t)) {
    return(none)
  }
  if (identical(pl$kind, "formal_default")) {
    d <- as.list(t$e[[2L]])[[pl$formal]]
    return(if (is.null(d) || identical(d, quote(expr = ))) none else mk(d, t$line))
  }
  if (identical(pl$kind, "assigned_expr")) {
    a <- Filter(function(x) identical(x[[1L]], as.name("<-")) && identical(x[[2L]], as.name(pl$var)), models_box_calls(t$e))
    return(if (length(a) != 1L) none else mk(a[[1L]][[3L]], t$line))
  }
  if (identical(pl$kind, "for_sequence")) {
    f <- Filter(function(x) identical(x[[1L]], as.name("for")) && identical(x[[2L]], as.name(pl$var)) && is.call(x[[3L]]), models_box_calls(t$e))
    return(if (length(f) != 1L) none else mk(f[[1L]][[3L]], t$line))
  }
  if (identical(pl$kind, "named_arg_string")) {
    mc <- models_box_method_calls(t$e, pl$method)
    v <- unique(unlist(lapply(mc, function(x) as.list(x)[[pl$arg]])))
    return(if (length(v) != 1L || !is.character(v)) none else list(text = v, numbers = NA_real_, line = as.integer(t$line)))
  }
  none
}

# Per constant, per place: the value found and whether it holds what the home holds. Returns list(rows, problems).
models_box_constant_check <- function(sub, root = ".") {
  rows <- list()
  p <- character()
  for (cn in sub$constants) {
    home <- NULL
    for (pl in cn$places) {
      v <- models_box_place(pl, root)
      if (is.na(v$text)) {
        p <- c(p, paste0("INDETERMINATE: constant ", cn$id, ": the place in ", pl$file, " cannot be found"))
      }
      if (identical(pl$role, "home")) home <- v
      same <- if (identical(pl$role, "home")) TRUE else if (is.na(v$text) || is.null(home) || is.na(home$text)) NA else if (identical(pl$compare, "home_without_one")) {
        isTRUE(all.equal(sort(setdiff(v$numbers, 1)), sort(setdiff(home$numbers, 1)))) && !anyNA(v$numbers)
      } else if (!anyNA(v$numbers) && !anyNA(home$numbers)) isTRUE(all.equal(v$numbers, home$numbers)) else identical(v$text, home$text)
      if (identical(pl$role, "copy") && isFALSE(same)) p <- c(p, paste0("constant ", cn$id, ": the copy in ", pl$file, " holds ", v$text, ", not ", home$text, " (the home)"))
      rows[[length(rows) + 1L]] <- data.frame(id = cn$id, file = pl$file, where = if (!is.null(pl$fn)) pl$fn else if (!is.null(pl$name)) pl$name else "", role = pl$role,
                                              text = v$text, line = v$line, same = same, stringsAsFactors = FALSE)
    }
    if (is.null(cn$reason) || !nzchar(trimws(cn$reason))) p <- c(p, paste0("constant ", cn$id, " has no reason"))
  }
  list(rows = do.call(rbind, rows), problems = p)
}

# ---- the registry against the code --------------------------------------------------------------------------------------------------
# Stage lists: every key is in CONFIG_STAGES$search (the entries' stage) and in CONFIG_STAGES$calibrate, because the injection runs repeat the search.
models_box_stage_problems <- function(sub, stage_lists) {
  p <- character()
  for (s in sub$settings) {
    k <- models_prep_key(s)
    for (st in c(s$stage, sub$also_stage)) {
      if (is.null(stage_lists[[st]])) p <- c(p, paste0("setting '", s$id, "': CONFIG_STAGES has no stage '", st, "'")) else if (!k %in% stage_lists[[st]]) p <- c(p, paste0("setting '", s$id, "': the key ", k, " is not in CONFIG_STAGES$", st))
    }
  }
  p
}

models_box_registry_problems <- function(sub, config, sc, cfg, root = ".", fenv = globalenv()) {
  files <- file.path(root, sc$call_site_files)
  sites <- models_call_sites(files, names(sub$formals), fenv)
  rd <- models_prep_reader_problems(sub, root, sc)
  tn <- models_box_topn_check(sub, models_prep_reader_files(sc, root), root, fenv)
  c(models_prep_formal_problems(sub, fenv), models_path_problems(sub, config, root), models_site_problems(sub, sites, files, NULL, fenv),
    models_prep_cfg_problems(sub, root), rd$problems, rd$indeterminate, models_box_stage_problems(sub, config$CONFIG_STAGES),
    models_box_forward_problems(sub, root), models_box_result_problems(sub, root), models_box_grid_problems(sub, config, root),
    models_box_constant_check(sub, root)$problems, tn$problems, models_box_rationale_problems(sub, sc))
}

# A setting or constant with no recorded reason (recorded: false) must be accepted by the owner (accepted: true), with the date of the
# decision in the model's configuration (accepted_on). Without that it is a problem, so a new value with no reason and no acceptance fails the
# build instead of joining the list quietly (GitHub #87). An acceptance on an item that has a recorded reason is also a problem.
models_box_rationale_problems <- function(sub, sc) {
  items <- c(
    lapply(sub$settings, function(x) list(what = "setting", id = x$id, recorded = x$recorded, accepted = x$accepted)),
    lapply(sub$constants, function(x) list(what = "constant", id = x$id, recorded = x$recorded, accepted = x$accepted))
  )
  p <- character()
  for (it in items) {
    if (isFALSE(it$recorded) && !isTRUE(it$accepted)) {
      p <- c(p, paste0(it$what, " '", it$id, "': no recorded reason and not accepted by the owner (record a reason, or set accepted: true)"))
    }
    if (isTRUE(it$recorded) && !is.null(it$accepted)) {
      p <- c(p, paste0(it$what, " '", it$id, "': it has a recorded reason, so it is not an accepted default"))
    }
  }
  any_acc <- any(vapply(items, function(it) isTRUE(it$accepted), logical(1)))
  if (any_acc && !(is.character(sc$accepted_on) && length(sc$accepted_on) == 1L && grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", sc$accepted_on))) {
    p <- c(p, "accepted_on: the date of the owner's decision is missing or is not a date (YYYY-MM-DD) in the model's configuration")
  }
  p
}

# ---- worked examples from the committed tables --------------------------------------------------------------------------------------
models_box_state <- function(ok) if (is.na(ok)) "INDETERMINATE" else if (isTRUE(ok)) "PASS" else "FAIL"

# The one-minute load of a `uptime` line (the first number after `load_re`), NA when it is not there.
models_box_load <- function(x, load_re) {
  m <- regmatches(x, regexec(load_re, x))
  vapply(m, function(y) if (length(y) == 2L) as.numeric(y[2L]) else NA_real_, numeric(1))
}

# The trial periods of the Ofir grid and of astropy's, by the formulas of the code and of astropy's documentation, for each curve of the table.
models_box_sizes <- function(tab, cfg_set, sc) {
  q1 <- ofir_q1(cfg_set$bls_grid_density)
  ofir <- vapply(tab$baseline_days, function(b) as.numeric(ofir_grid_size(b, cfg_set$bls_min_period, cfg_set$bls_max_period, cfg_set$bls_grid_oversample, q1)), numeric(1))
  auto <- (1 / cfg_set$bls_min_period - 1 / cfg_set$bls_max_period) / (cfg_set$bls_frequency_factor * min(cfg_set$bls_durations) / tab$baseline_days^2)
  ok <- abs(ofir - tab$n_periods_ofir) <= sc$ofir_count_tol & abs(auto - tab$n_periods_autoperiod) / tab$n_periods_autoperiod <= sc$autoperiod_rel_tol
  list(q1 = q1, ofir = ofir, auto = auto, ok = ok)
}

# Whether pick_peaks masks exactly the periods inside the windows around `period` and its multiples: a spectrum with a peak at `period`, a point just
# inside and a point just outside each window (inside higher than outside), then the second pick must be an outside point. `applied` is the share
# handed to pick_peaks (the windows use `mask_frac`), so a test can show the check red when the mask is not the one the page draws.
models_box_mask_check <- function(period, mask_frac, multiples, applied = mask_frac) {
  if (is.na(period) || anyNA(multiples)) {
    return("INDETERMINATE")
  }
  outer_pts <- multiples * period * (1 + mask_frac * 2)
  inner_pts <- c(multiples[multiples != 1] * period * (1 + mask_frac / 2), period * (1 + mask_frac / 2))
  per <- c(period, inner_pts, outer_pts)
  pow <- c(max(length(per), 10) * 2, rep(5, length(inner_pts)), seq(1, 2, length.out = length(outer_pts)))
  j <- pick_peaks(per, pow, 2L, applied)
  if (length(j) != 2L) {
    return("INDETERMINATE")
  }
  if (j[1L] != 1L) {
    return("FAIL")
  }
  models_box_state(j[2L] > 1L + length(inner_pts))
}

# The values the page shows (scalars, tables, lists, plots, choices), as models_prep_values() does for the second model.
models_box_values <- function(models, id, config, cfg, root = ".", fenv = globalenv()) {
  sub <- models_sub(models, id)
  sc <- models_sub_cfg(cfg, id)
  tab <- lapply(sc$tables, function(rel) models_read_csv(root, rel))
  g <- sc$plot_geometry
  cfg_set <- config$CONFIG
  scalars <- models_home_scalars(sub, config, root, fenv)
  links <- models_code_links(sub, sc, root, config)
  for (i in seq_len(nrow(links))) {
    scalars[[paste0("code_", links$name[i])]] <- models_scalar(links$url[i], paste0("[", links$label[i], "](", links$url[i], ")"), "", links$file[i], "code")
  }
  put <- function(key, value, shown, source, kind = "value", unit = "") scalars[[key]] <<- models_scalar(value, shown, unit, source, kind)
  cnt <- function(x) if (is.na(x)) FAQ_NOT_DETERMINED else faq_fmt(x)
  num <- function(x, d = 3L) if (is.na(x)) FAQ_NOT_DETERMINED else formatC(x, digits = d, format = "g")
  rule <- config$PERIOD_GRID_RULE
  configured <- cfg_set$bls_period_grid
  # the plans the page refers to, each linked from the one home of its file name
  for (pl in unique(vapply(sc$basis, function(b) b$plan, character(1)))) {
    key <- paste0("plan_", gsub("[^0-9a-z]+", "_", sub("^plans/", "", sub("\\.md$", "", pl))))
    put(key, pl, paste0("[plan ", sub("^plans/([0-9]+)-.*$", "\\1", pl), "](", sc$code_base, pl, ")"), pl, "code")
  }
  put("rationale_issue", sc$rationale_issue, paste0("[the issue](", sc$rationale_issue, ")"), "config.R: CONFIG_MODELS", "code")
  put("accepted_on", sc$accepted_on, sc$accepted_on, "config.R: CONFIG_MODELS", "code")
  # ---- the decision rule, as code
  put("rule_loss_total", rule$max_loss_total, cnt(rule$max_loss_total), "R/period_grid.R: PERIOD_GRID_RULE", "constant")
  put("rule_loss_depth", rule$max_loss_depth, cnt(rule$max_loss_depth), "R/period_grid.R: PERIOD_GRID_RULE", "constant")
  put("rule_min_ratio", rule$min_time_ratio, num(rule$min_time_ratio), "R/period_grid.R: PERIOD_GRID_RULE", "constant")
  # ---- the registry against the code
  fw <- models_box_forward_check(sub, root)
  fstate <- if (any(fw$state == "INDETERMINATE")) "INDETERMINATE" else if (any(fw$state == "FAIL")) "FAIL" else "PASS"
  put("forward_check", fstate, fstate, "R/bls.R and R/period_grid.R", "check")
  rstate <- if (length(models_box_result_problems(sub, root)) == 0L) "PASS" else "FAIL"
  put("result_check", rstate, rstate, "R/bls.R", "check")
  gp <- models_box_grid_problems(sub, config, root)
  gstate <- if (any(grepl("^INDETERMINATE", gp))) "INDETERMINATE" else if (length(gp) > 0L) "FAIL" else "PASS"
  put("grid_check", gstate, gstate, "R/period_grid.R: search_periods", "check")
  put("n_grids", length(sub$grids), cnt(length(sub$grids)), "models/models.yml: grids", "count")
  tn <- models_box_topn_check(sub, models_prep_reader_files(sc, root), root, fenv)
  tstate <- if (any(grepl("^INDETERMINATE", tn$problems))) "INDETERMINATE" else if (length(tn$problems) > 0L) "FAIL" else "PASS"
  put("topn_check", tstate, tstate, "the code and the scripts that are not archived", "check")
  cc <- models_box_constant_check(sub, root)
  cstate <- if (any(grepl("^INDETERMINATE", cc$problems))) "INDETERMINATE" else if (length(cc$problems) > 0L) "FAIL" else "PASS"
  put("constants_check", cstate, cstate, "the places of each constant in R/", "check")
  cr <- cc$rows
  txt_of <- function(id_, role_ = "home") {
    v <- cr$text[cr$id == id_ & cr$role == role_]
    if (length(v) == 0L || is.na(v[1L])) FAQ_NOT_DETERMINED else v[1L]
  }
  put("twopass_window", txt_of("twopass_window"), txt_of("twopass_window"), "R/period_grid.R: TWOPASS_WINDOW", "constant")
  put("twopass_n_copies", sum(cr$id == "twopass_window" & cr$role == "copy"), cnt(sum(cr$id == "twopass_window" & cr$role == "copy")), "the places of the constant", "count")
  put("twopass_centres", txt_of("second_pass_centres"), gsub("best", "p", sub("^if \\(harmonics\\) ", "", sub(" else best$", "", txt_of("second_pass_centres")))), "R/period_grid.R: twopass_union", "constant")
  put("mask_multiples", txt_of("mask_multiples"), gsub(" ", "", sub("^c\\((.*)\\)$", "\\1", gsub("1 / 2", "0.5", txt_of("mask_multiples")))), "R/bls.R: pick_peaks", "constant")
  put("astropy_method", txt_of("astropy_method"), paste0("`", txt_of("astropy_method"), "`"), "R/bls.R: bls_search", "constant")
  # the formal / tolerance gaps: settings without a recorded reason
  none_s <- Filter(function(s) isFALSE(s$recorded), sub$settings)
  none_c <- Filter(function(cn) isFALSE(cn$recorded), sub$constants)
  put("n_none_settings", length(none_s), cnt(length(none_s)), "models/models.yml: settings", "count")
  put("n_none_constants", length(none_c), cnt(length(none_c)), "models/models.yml: constants", "count")
  # of those, the ones the owner accepted as defaults (a value neither recorded nor accepted is a registry problem and the build stops)
  n_acc <- sum(vapply(c(none_s, none_c), function(x) isTRUE(x$accepted), logical(1)))
  put("n_accepted", n_acc, cnt(n_acc), "models/models.yml: accepted", "count")
  # ---- the sizes of the grids
  sz <- tab$sizes
  szc <- models_box_sizes(sz, cfg_set, sc)
  put("sizes_check", models_box_state(all(szc$ok)), models_box_state(all(szc$ok)), sc$tables$sizes, "check")
  # ---- the speed
  sp <- tab$speed
  med <- stats::median(sp$time_ratio)
  n_under <- sum(sp$time_ratio < rule$min_time_ratio)
  load <- c(models_box_load(sp$load_before, sc$load_re), models_box_load(sp$load_after, sc$load_re))
  put("speed_n", nrow(sp), cnt(nrow(sp)), sc$tables$speed, "count")
  put("speed_n_under", n_under, cnt(n_under), sc$tables$speed, "count")
  put("speed_median", med, num(med), sc$tables$speed, "example")
  put("speed_check", models_box_state(med >= rule$min_time_ratio), models_box_state(med >= rule$min_time_ratio), sc$tables$speed, "check")
  put("load_lo", min(load, na.rm = TRUE), num(min(load, na.rm = TRUE), 3L), sc$tables$speed, "example")
  put("load_hi", max(load, na.rm = TRUE), num(max(load, na.rm = TRUE), 3L), sc$tables$speed, "example")
  # ---- the recovery of injected signals
  rc <- tab$recovery
  rc <- rc[rc$set == sc$recovery_set & !is.na(rc$depth), , drop = FALSE]
  arm_of <- function(a) rc[rc$arm == a, , drop = FALSE][order(rc$depth[rc$arm == a]), , drop = FALSE]
  base <- arm_of(sc$recovery_baseline)
  arm <- arm_of(configured)
  same_depths <- nrow(base) > 0L && identical(base$depth, arm$depth)
  r1 <- if (same_depths) non_inferior_r1(arm$recovered, base$recovered, rule) else NA
  dec <- tab$decision
  dstate <- dec$state[dec$rule == sc$decision_rule_row]
  tstate_tab <- if (length(dstate) == 1L) dstate else "INDETERMINATE"
  loss <- if (same_depths) base$recovered - arm$recovered else NA_real_
  put("rec_set", sc$recovery_set, sc$recovery_set, sc$tables$recovery, "value")
  put("rec_n", if (same_depths) base$n[1L] else NA, if (same_depths) cnt(base$n[1L]) else FAQ_NOT_DETERMINED, sc$tables$recovery, "count")
  put("rec_base_smallest", if (same_depths) base$recovered[1L] else NA, if (same_depths) cnt(base$recovered[1L]) else FAQ_NOT_DETERMINED, sc$tables$recovery, "count")
  put("rec_arm_smallest", if (same_depths) arm$recovered[1L] else NA, if (same_depths) cnt(arm$recovered[1L]) else FAQ_NOT_DETERMINED, sc$tables$recovery, "count")
  put("rec_loss_smallest", if (same_depths) loss[1L] else NA, if (same_depths) cnt(loss[1L]) else FAQ_NOT_DETERMINED, sc$tables$recovery, "count")
  put("rec_loss_total", if (same_depths) sum(loss) else NA, if (same_depths) cnt(sum(loss)) else FAQ_NOT_DETERMINED, sc$tables$recovery, "count")
  put("rec_state", models_box_state(r1), models_box_state(r1), sc$tables$recovery, "check")
  put("rec_state_table", tstate_tab, tstate_tab, sc$tables$decision, "check")
  agree <- if (identical(models_box_state(r1), "INDETERMINATE") || identical(tstate_tab, "INDETERMINATE")) "INDETERMINATE" else if (identical(models_box_state(r1), tstate_tab)) "PASS" else "FAIL"
  put("recovery_check", agree, agree, sc$tables$decision, "check")
  oc <- dec$state[dec$rule == sc$decision_outcome_row]
  put("rec_outcome", if (length(oc) == 1L) oc else "INDETERMINATE", if (length(oc) == 1L) oc else "INDETERMINATE", sc$tables$decision, "check")
  # ---- the ceiling and the widths
  ce <- tab$ceiling
  widest <- max(cfg_set$bls_durations)
  edge1 <- abs(ce$duration_run1 - widest) <= sc$edge_tol_d
  edge2 <- abs(ce$duration_run2 - widest) <= sc$edge_tol_d
  near1 <- ce$period_run1 >= (1 - sc$ceiling_margin_frac) * sc$old_ceiling_days
  near2 <- ce$period_run2 >= (1 - sc$ceiling_margin_frac) * cfg_set$bls_max_period
  ceil_ok <- identical(as.logical(ce$edge_run1), edge1) && identical(as.logical(ce$edge_run2), edge2) && identical(as.logical(ce$within5_run1), near1) && identical(as.logical(ce$within5_run2), near2)
  beyond <- sum(ce$period_run2 > sc$old_ceiling_days)
  put("ceil_n_stars", nrow(ce), cnt(nrow(ce)), sc$tables$ceiling, "count")
  put("ceil_margin", sc$ceiling_margin_frac, models_pct(sc$ceiling_margin_frac, 0L), "config.R: CONFIG_MODELS", "constant")
  put("old_ceiling", sc$old_ceiling_days, as.character(sc$old_ceiling_days), "config.R: CONFIG_MODELS", "constant", "days")
  put("ceiling_check", models_box_state(ceil_ok), models_box_state(ceil_ok), sc$tables$ceiling, "check")
  # ---- the peak mask
  ctl <- tab$control
  mrank <- ctl$matched_rank[ctl$arm == sc$control_arm][1L]
  mperiod <- ctl$period[ctl$arm == sc$control_arm & ctl$rank == mrank][1L]
  mult_nums <- models_box_numbers(parse(text = txt_of("mask_multiples"))[[1L]])
  mfrac <- cfg_set$peak_mask_frac
  mcheck <- models_box_mask_check(mperiod, mfrac, mult_nums)
  put("mask_period", mperiod, num(mperiod, 4L), sc$tables$control, "example", "days")
  put("mask_arm", sc$control_arm, sc$control_arm, sc$tables$control, "value")
  put("mask_check", mcheck, mcheck, "R/bls.R: pick_peaks", "check")
  # ---- the frozen tables
  paths <- unlist(sc$tables, use.names = FALSE)
  frozen <- config$FROZEN_EVIDENCE
  fp <- if (is.null(frozen)) "INDETERMINATE" else models_frozen_problems(paths, frozen, root, sc$scan)
  fz <- if (is.null(frozen)) "INDETERMINATE" else if (length(fp) == 0L) "PASS" else "FAIL"
  put("frozen_check", fz, fz, "config.R: FROZEN_EVIDENCE", "check")
  # ---- tables
  cols2 <- function(ids, heads, source) mapply(function(i, h) faq_col(i, h, "", NA_integer_, source), ids, heads, SIMPLIFY = FALSE, USE.NAMES = FALSE)
  s2 <- function(x) if (is.na(x)) FAQ_NOT_DETERMINED else format(x, scientific = FALSE, trim = TRUE, digits = 6L)
  res_rows <- data.frame(field = vapply(sub$results, function(r) paste0(r$object, "$", r$field), character(1)), read = vapply(sub$results, function(r) r$fn, character(1)),
                         meaning = vapply(sub$results, function(r) r$meaning, character(1)), stringsAsFactors = FALSE)
  eq_rows <- data.frame(quantity = c("Trial periods of the autoperiod grid", "Trial periods of the Ofir grid", "Fractional duration at a period of one day", "Event depth and its signal-to-noise ratio"),
                        formula = c("(1 / shortest period - 1 / longest period) / (frequency factor x shortest width / baseline squared)",
                                    "the number of steps in f^(1/3) that cover the period range, with the fractional duration at each, in `ofir_grid_size()`",
                                    "from the star's mean density and the Sun's mass parameter and radius, in `ofir_q1()`",
                                    "the mean of the points in the event against the median of those outside, over the scatter of the points, in `transit_events()`"),
                        source = c("R/period_grid.R", "R/period_grid.R: ofir_grid_size", "R/period_grid.R: ofir_q1", "R/bls.R: transit_events"), stringsAsFactors = FALSE)
  size_rows <- data.frame(curve = sz$curve, baseline = vapply(sz$baseline_days, function(x) formatC(x, digits = 4L, format = "g"), character(1)),
                          auto_table = vapply(sz$n_periods_autoperiod, faq_fmt, character(1)), auto_formula = vapply(szc$auto, faq_fmt, character(1)),
                          ofir_table = vapply(sz$n_periods_ofir, faq_fmt, character(1)), ofir_formula = vapply(szc$ofir, faq_fmt, character(1)),
                          agree = ifelse(szc$ok, "yes", "no"), stringsAsFactors = FALSE)
  ex <- match(sc$example_curve, sz$curve)
  ex_rows <- data.frame(quantity = c("Baseline (days)", "Fractional duration at one day", "Oversampling", "Trial periods of the Ofir grid, by the formula", "Trial periods of the Ofir grid, in the table",
                                     "Trial periods of the autoperiod grid, by the formula", "Trial periods of the autoperiod grid, in the table"),
                        value = if (is.na(ex)) rep(FAQ_NOT_DETERMINED, 7L) else c(s2(sz$baseline_days[ex]), s2(szc$q1), s2(cfg_set$bls_grid_oversample), faq_fmt(szc$ofir[ex]), faq_fmt(sz$n_periods_ofir[ex]),
                                                                                  faq_fmt(szc$auto[ex]), faq_fmt(sz$n_periods_autoperiod[ex])), stringsAsFactors = FALSE)
  sp_rows <- data.frame(curve = sp$curve, auto_s = vapply(sp$autoperiod_s, num, character(1)), twopass_s = vapply(sp$twopass_s, num, character(1)),
                        ratio = vapply(sp$time_ratio, num, character(1)), periods = vapply(sp$n_periods_twopass, faq_fmt, character(1)), stringsAsFactors = FALSE)
  rec_rows <- if (same_depths) data.frame(depth = vapply(base$depth, s2, character(1)), injected = vapply(base$n, faq_fmt, character(1)), base = vapply(base$recovered, faq_fmt, character(1)),
                                          arm = vapply(arm$recovered, faq_fmt, character(1)), loss = vapply(loss, faq_fmt, character(1)), stringsAsFactors = FALSE) else
    data.frame(depth = FAQ_NOT_DETERMINED, injected = "", base = "", arm = "", loss = "", stringsAsFactors = FALSE)
  ceil_rows <- data.frame(quantity = c("Stars", "Best box at the widest width, first run", "Best box at the widest width, second run", "Best period near the ceiling, first run", "Best period near the ceiling, second run",
                                       "Stars whose best period in the second run is beyond the old ceiling", "The same counts as the columns of the table"),
                          value = c(cnt(nrow(ce)), cnt(sum(edge1)), cnt(sum(edge2)), cnt(sum(near1)), cnt(sum(near2)), cnt(beyond), if (ceil_ok) "yes" else "no"), stringsAsFactors = FALSE)
  win_rows <- if (anyNA(mult_nums) || is.na(mperiod)) data.frame(multiple = FAQ_NOT_DETERMINED, centre = "", lower = "", upper = "", stringsAsFactors = FALSE) else
    data.frame(multiple = vapply(mult_nums, function(m) formatC(m, digits = 4L, format = "g"), character(1)), centre = vapply(mult_nums * mperiod, function(x) formatC(x, digits = 5L, format = "g"), character(1)),
               lower = vapply(mult_nums * mperiod * (1 - mfrac), function(x) formatC(x, digits = 5L, format = "g"), character(1)),
               upper = vapply(mult_nums * mperiod * (1 + mfrac), function(x) formatC(x, digits = 5L, format = "g"), character(1)), stringsAsFactors = FALSE)
  con_tab <- do.call(rbind, lapply(sub$constants, function(cn) data.frame(constant = cn$label, value = txt_of(cn$id), places = sum(cr$id == cn$id), reason = cn$reason, stringsAsFactors = FALSE)))
  basis_rows <- data.frame(table = unname(unlist(sc$tables)), stage = vapply(names(sc$tables), function(n) sc$basis[[n]]$stage, character(1)),
                           plan = vapply(names(sc$tables), function(n) sc$basis[[n]]$plan, character(1)), reason = vapply(names(sc$tables), function(n) sc$basis[[n]]$reason, character(1)),
                           stringsAsFactors = FALSE, row.names = NULL)
  tables <- list(
    symbols = models_prep_symbols_table(models, sub, paste(sc$config_file, "and the code")),
    results = faq_table(res_rows, cols2(c("field", "read", "meaning"), c("What astropy returns", "Read by", "What it is"), "R/bls.R")),
    equations = faq_table(eq_rows, cols2(c("quantity", "formula", "source"), c("Quantity", "How it is computed", "Where"), "R/period_grid.R and R/bls.R")),
    sizes_summary = faq_table(size_rows, cols2(names(size_rows), c("Curve", "Baseline (days)", "Autoperiod, table", "Autoperiod, formula", "Ofir, table", "Ofir, formula", "Agree"), sc$tables$sizes)),
    sizes_example = faq_table(ex_rows, cols2(c("quantity", "value"), c("Quantity", "Value"), sc$tables$sizes)),
    speed_example = faq_table(sp_rows, cols2(names(sp_rows), c("Curve", "Autoperiod (s)", "Configured grid (s)", "Time ratio", "Periods tried by the configured grid"), sc$tables$speed)),
    recovery_example = faq_table(rec_rows, cols2(names(rec_rows), c("Depth", "Injected", "Autoperiod recovered", "Configured grid recovered", "Loss"), sc$tables$recovery)),
    ceiling_example = faq_table(ceil_rows, cols2(c("quantity", "value"), c("Quantity", "Value"), sc$tables$ceiling)),
    mask_example = faq_table(win_rows, cols2(names(win_rows), c("Multiple of the period", "Centre (days)", "Lowest masked (days)", "Highest masked (days)"), sc$tables$control)),
    constants = faq_table(con_tab, cols2(names(con_tab), c("Constant", "Value in the code", "Places", "Why"), "the places of each constant in R/")),
    basis = faq_table(basis_rows, cols2(c("table", "stage", "plan", "reason"), c("Table", "Stage", "Plan", "Why it is the basis"), "config.R: CONFIG_MODELS")))
  # ---- lists
  rd <- models_prep_reader_problems(sub, root, sc)
  lists <- list()
  for (s in sub$settings) {
    k <- models_prep_key(s)
    r <- rd$reads[rd$reads$key == k & rd$reads$class != "not_a_read" & nzchar(rd$reads$class), , drop = FALSE]
    r <- r[order(r$file, r$line, method = "radix"), , drop = FALSE]
    grp <- unique(r[, c("file", "within", "class")])
    items <- vapply(seq_len(nrow(grp)), function(i) {
      ln <- r$line[r$file == grp$file[i] & r$within == grp$within[i] & r$class == grp$class[i]]
      paste0(grp$file[i], ", ", if (nzchar(grp$within[i])) grp$within[i] else "the top level", ", line ", paste(unique(ln), collapse = ", "), ": ", MODELS_READER_LABELS[[grp$class[i]]])
    }, character(1))
    lists[[paste0("uses_", s$id)]] <- faq_list(items, "a scan of R/, the targets files and scripts/")
  }
  lists$forwards <- faq_list(paste0(fw$fn, ": ", sub("^bls_", "", fw$key), " to the ", fw$arg, " argument of ", fw$method, ", by ", ifelse(is.na(fw$position), "name", "position"), ": ", fw$state), "R/bls.R and R/period_grid.R")
  lists$grids <- faq_list(vapply(sub$grids, function(x) paste0(x$name, ": ", x$meaning), character(1)), "R/period_grid.R: search_periods")
  lists$topn_calls <- faq_list(vapply(sub$top_n_calls, function(x) paste0(x$file, ", ", x$within, ": ", x$reason), character(1)), "the code and the scripts that are not archived")
  lists$constant_places <- faq_list(if (is.null(cr)) character() else paste0(cr$file, ", ", cr$where, ", line ", cr$line, ": ", cr$text, " (", cr$role, ")"), "the places of each constant in R/")
  lists$no_reason <- faq_list(c(vapply(none_s, function(s) paste0("the setting: ", s$symbol), character(1)), vapply(none_c, function(cn) paste0("the constant: ", cn$label), character(1))), "models/models.yml")
  lists$frozen_tables <- faq_list(sort(paths, method = "radix"), "config.R: FROZEN_EVIDENCE")
  # ---- plots
  gl <- vapply(sub$grids, function(x) x$name, character(1))
  gcnt <- vapply(gl, function(n) stats::median(sp[[paste0("n_periods_", n)]]), numeric(1))
  after <- match(configured, gl) - 1L
  grids_desc <- sprintf("The median number of trial periods of each grid on the %s curves of the timing table, on a logarithmic scale, from %s to %s. The configured grid is %s.", faq_fmt(nrow(sp)), faq_fmt(min(gcnt)), faq_fmt(max(gcnt)), configured)
  grids_svg <- models_svg_count_plot(gl, gcnt, if (is.na(after) || after < 1L) NA_integer_ else after, paste0("configured grid, ", configured), "Median trial periods (logarithmic scale)", g, "grids",
                                     "Trial periods of each grid", grids_desc)
  arms <- unique(rc$arm)
  ser <- stats::setNames(lapply(arms, function(a) arm_of(a)$recovered), arms)
  rec_desc <- if (same_depths) sprintf("Signals recovered at each of %s injected depths by each of %s grids, on the %s design, from %s to %s injected signals at each depth.", faq_fmt(nrow(base)), faq_fmt(length(arms)), sc$recovery_set,
                                       faq_fmt(min(rc$n)), faq_fmt(max(rc$n))) else FAQ_NOT_DETERMINED
  rec_svg <- if (same_depths) models_svg_line_plot(list(list(ylab = "Signals recovered", x = base$depth, series = ser)), NULL, "", "Injected depth (fraction of the flux)", g, "recovered",
                                                   "Injected signals recovered by each grid", rec_desc) else models_svg_empty("recovered", "Injected signals recovered by each grid", g)
  cl <- c("widest width, first run", "widest width, second run", "near the ceiling, first run", "near the ceiling, second run")
  cv <- c(sum(edge1), sum(edge2), sum(near1), sum(near2))
  ceil_desc <- sprintf("The number of the %s stars whose best box is at the widest width and whose best period is near the ceiling, in each of two runs, from %s to %s, on a logarithmic scale.", faq_fmt(nrow(ce)), faq_fmt(min(cv)), faq_fmt(max(cv)))
  ceil_svg <- models_svg_count_plot(cl, cv, 2L, "widths above the line, ceilings below", "Stars (logarithmic scale)", g, "ceiling", "Stars at the widest width and near the ceiling", ceil_desc)
  alt_rec <- if (!same_depths || is.na(loss[1L])) "indeterminate" else if (loss[1L] == rule$max_loss_depth) "at" else if (loss[1L] < rule$max_loss_depth) "below" else "above"
  alt_speed <- if (is.na(med)) "indeterminate" else if (med < rule$min_time_ratio) "fail" else if (n_under > 0L) "pass" else "clear"
  list(schema = 1L, scalars = scalars, tables = tables, lists = lists,
       plots = list(grids = list(svg = grids_svg, source = sc$tables$speed), recovered = list(svg = rec_svg, source = sc$tables$recovery), ceiling = list(svg = ceil_svg, source = sc$tables$ceiling)),
       choices = list(recovery_limit = alt_rec, speed_limit = alt_speed))
}
