# The second model of the Models page: light-curve preparation and the noise cutoff (plans/0046-models-search-prep-slice.md, GitHub #73).
# It explains settings the pipeline already uses; it adds no analysis and changes no setting or function a target runs.
#
#   config.R + committed plans/*.csv + models/models.yml (the `models:` block) -> models_prep_values() -> a group of entries of dashboard/_models.md
#
# The machinery of the first model (R/models.R) is used as it is: the words, the placeholders, the code links, the call-site walker and the page
# text. What this file adds is what the first model had no need of: settings handed on as a whole list (`cfg`), a scan of every reader of a
# registered key in the whole code base, a code constant that is a name as well as a literal, and worked examples computed from committed
# evidence tables. Every check is PASS, FAIL or INDETERMINATE; an error path never shares an outcome with a negative result.
# No function here reads the global CONFIG: the lists come in as arguments (`config`: the lists named by CONFIG_MODELS and its models).

MODELS_PREP_CLASSES <- c("setting", "data", "derived", "tolerance", "settings_list") # the first model's four classes and the whole settings list
MODELS_READER_CLASSES <- c("this_model", "another_model", "duplicate_preparation", "duplicate_search", "not_a_read")
MODELS_READER_LABELS <- c(this_model = "this model", another_model = "another model", duplicate_preparation = "a duplicate of the preparation",
                          duplicate_search = "a duplicate of the search", not_a_read = "not a read of the setting")

# The parse of a file (the expressions with their source, and the parse data), remembered by the file's content so a scan that visits the same
# files many times parses each once and a changed file is parsed again.
models_parse_cache <- new.env(parent = emptyenv())
models_parsed <- function(path) {
  key <- unname(tools::md5sum(path)) # by content, so a scratch copy of a file is not parsed again
  hit <- models_parse_cache[[key]]
  if (!is.null(hit)) {
    return(hit)
  }
  exprs <- parse(path, keep.source = TRUE)
  val <- list(exprs = exprs, pd = utils::getParseData(exprs))
  assign(key, val, envir = models_parse_cache)
  val
}

# ---- the models of the page -----------------------------------------------------------------------------------------------------
models_sub_ids <- function(models) names(models$models)

models_sub <- function(models, id) {
  s <- models$models[[id]]
  if (is.null(s)) {
    cli::cli_abort("The Models page has no model {.val {id}} in its {.field models} block.")
  }
  s
}

# The settings of one further model with the keys it shares with the first (the words' file, the config file, the code address and the plot
# geometry, each with one home in CONFIG_MODELS), so a function takes one list.
models_sub_cfg <- function(cfg, id) {
  s <- cfg$models[[id]]
  if (is.null(s)) {
    cli::cli_abort("CONFIG_MODELS has no entry for the model {.val {id}}.")
  }
  s$plot_geometry <- utils::modifyList(cfg$plot, if (is.null(s$plot_extra)) list() else s$plot_extra)
  c(s, cfg[setdiff(c("yml", "config_file", "code_base", "plot"), names(s))])
}

# The lists a further model reads by name (CONFIG_STAGES, FROZEN_EVIDENCE): those the caller's `config` lacks are taken from `env`, by name,
# as models_config() does.
models_config_fill <- function(config, cfg, env = globalenv()) {
  want <- setdiff(unique(unlist(lapply(cfg$models, function(m) m$config_objects))), names(config))
  if (length(want) == 0L) {
    return(config)
  }
  have <- mget(want, envir = env, inherits = TRUE, ifnotfound = list(NULL))
  c(config, have[!vapply(have, is.null, logical(1))])
}

# ---- the registry against the code: formals, whole settings lists, readers, stages ----------------------------------------------
# Every formal of each registered function is classed (read with formals(), so a new argument fails), every class has a reason, every
# setting-class formal has an entry that feeds it, and every settings-list formal has an entry that reads keys from it.
models_prep_formal_problems <- function(sub, fenv = globalenv()) {
  p <- character()
  add <- function(...) p <<- c(p, paste0(...))
  setting_formals <- list_formals <- character()
  for (fn in names(sub$formals)) {
    if (!exists(fn, envir = fenv, mode = "function")) {
      add(fn, ": the function is not defined")
      next
    }
    have <- setdiff(names(formals(get(fn, envir = fenv, mode = "function"))), "...")
    cls <- sub$formals[[fn]]
    for (a in setdiff(have, names(cls))) add(fn, ": the formal '", a, "' is not classed")
    for (a in setdiff(names(cls), have)) add(fn, ": '", a, "' is classed but the function no longer has it")
    for (a in intersect(have, names(cls))) {
      k <- cls[[a]]
      if (!k$class %in% MODELS_PREP_CLASSES) add(fn, "$", a, ": the class '", k$class, "' is not one of ", paste(MODELS_PREP_CLASSES, collapse = ", "))
      if (is.null(k$reason) || !nzchar(trimws(k$reason))) add(fn, "$", a, " has no reason")
      if (identical(k$class, "setting")) setting_formals <- c(setting_formals, paste(fn, a, sep = "$"))
      if (identical(k$class, "settings_list")) list_formals <- c(list_formals, paste(fn, a, sep = "$"))
    }
  }
  feeds <- unlist(lapply(sub$settings, function(s) vapply(s$feeds, function(f) paste(f$fn, f$arg, sep = "$"), character(1))))
  lfeeds <- unlist(lapply(sub$settings, function(s) vapply(s$cfg_feeds, function(f) paste(f$fn, f$formal, sep = "$"), character(1))))
  for (x in setdiff(setting_formals, feeds)) add(sub("\\$.*$", "", x), ": the setting-class formal '", sub("^.*\\$", "", x), "' has no entry in the registry")
  for (x in setdiff(feeds, setting_formals)) add("the registry feeds ", x, ", which is not setting-class (or not a formal of a registered function)")
  for (x in setdiff(list_formals, lfeeds)) add(sub("\\$.*$", "", x), ": the settings-list formal '", sub("^.*\\$", "", x), "' has no entry in the registry")
  for (x in setdiff(lfeeds, list_formals)) add("the registry reads keys of ", x, ", which is not a settings-list formal of a registered function")
  p
}

# The keys a function reads from its whole settings list `formal` (as `<formal>$key`, or `<formal>[["key"]]`), the functions the whole list is
# handed on to, and the reads by a name that is not a constant (`<formal>[[k]]`, with(<formal>, ...)), from the source of the function.
models_cfg_reads <- function(path, fn, formal) {
  none <- list(found = FALSE, keys = character(), passed_on = character(), dynamic = 0L)
  if (!file.exists(path)) {
    return(none)
  }
  exprs <- models_parsed(path)$exprs
  body <- NULL
  for (e in exprs) {
    if (is.call(e) && identical(e[[1L]], as.name("<-")) && is.symbol(e[[2L]]) && identical(as.character(e[[2L]]), fn)) body <- e[[3L]]
  }
  if (is.null(body)) {
    return(none)
  }
  keys <- passed <- character()
  dyn <- 0L
  is_formal <- function(x) is.symbol(x) && identical(as.character(x), formal)
  walk <- function(e) {
    if (!is.call(e)) {
      return(invisible())
    }
    head <- e[[1L]]
    hname <- if (is.symbol(head)) as.character(head) else if (is.call(head) && length(head) == 3L && as.character(head[[1L]]) %in% c("::", ":::")) as.character(head[[3L]]) else NA_character_
    if (identical(hname, "$") && length(e) == 3L && is_formal(e[[2L]])) {
      keys <<- c(keys, as.character(e[[3L]]))
      return(invisible())
    }
    if (hname %in% c("[[", "[") && length(e) >= 3L && is_formal(e[[2L]])) {
      if (is.character(e[[3L]])) keys <<- c(keys, e[[3L]]) else dyn <<- dyn + 1L
      return(invisible())
    }
    if (identical(hname, "function") && length(e) >= 2L && is.pairlist(e[[2L]])) {
      # the default of a formal is code too (plans/0048, F6): `top_n = cfg$bls_top_n` reads a key of the whole list
      fm <- e[[2L]]
      for (i in seq_along(fm)) {
        if (!identical(fm[[i]], quote(expr = )) && is.call(fm[[i]])) walk(fm[[i]])
      }
    }
    parts <- as.list(e)
    for (i in seq_along(parts)[-1L]) { # an empty argument (x[, i]) is skipped without being evaluated
      if (identical(parts[[i]], quote(expr = ))) next
      if (is_formal(parts[[i]])) {
        if (!is.na(hname) && hname %in% c("with", "within", "attach")) dyn <<- dyn + 1L else if (!is.na(hname)) passed <<- c(passed, hname)
      }
    }
    for (i in seq_along(parts)) {
      if (!identical(parts[[i]], quote(expr = )) && is.call(parts[[i]])) walk(parts[[i]])
    }
  }
  walk(body)
  list(found = TRUE, keys = unique(keys), passed_on = unique(passed), dynamic = dyn)
}

# The key an entry's first home names in its config list (the last element of the path).
models_prep_key <- function(s) sub("^.*\\$", "", s$homes[[1L]]$path)

# Every `cfg$<key>` a settings-list function reads is a registered setting (or fails), every registered key is read, and every function the whole
# list is handed on to is named in the registry with a reason. `files` overrides the file of a function (name = function, value = path).
models_prep_cfg_problems <- function(sub, root = ".", files = NULL) {
  p <- character()
  add <- function(...) p <<- c(p, paste0(...))
  where <- stats::setNames(vapply(sub$code_links, function(l) l$file, character(1)), vapply(sub$code_links, function(l) l$name, character(1)))
  where[names(files)] <- files
  for (fn in names(sub$formals)) {
    for (a in names(sub$formals[[fn]])) {
      if (!identical(sub$formals[[fn]][[a]]$class, "settings_list")) next
      if (is.na(where[fn])) {
        add("INDETERMINATE: ", fn, " has no file in the code links, so the keys it reads from '", a, "' cannot be found")
        next
      }
      r <- models_cfg_reads(file.path(root, where[[fn]]), fn, a)
      if (!isTRUE(r$found)) {
        add("INDETERMINATE: ", fn, " cannot be read from ", where[[fn]], ", so the keys it reads from '", a, "' cannot be found")
        next
      }
      if (r$dynamic > 0L) add("INDETERMINATE: ", fn, " reads '", a, "' by a name that is not a constant, so its keys cannot all be found")
      mine <- Filter(function(s) any(vapply(s$cfg_feeds, function(f) identical(f$fn, fn) && identical(f$formal, a), logical(1))), sub$settings)
      reg <- vapply(mine, models_prep_key, character(1))
      for (k in setdiff(r$keys, reg)) add(fn, ": ", a, "$", k, " is read and is not classed (no entry in the registry)")
      for (k in setdiff(reg, r$keys)) add(fn, ": the entry for '", k, "' says it is read from ", a, ", and the function does not read it")
      want <- vapply(sub$passed_on[[fn]], function(x) x$fn, character(1))
      for (x in setdiff(r$passed_on, want)) add(fn, ": the whole list '", a, "' is passed on to ", x, ", which the registry does not name")
      for (x in setdiff(want, r$passed_on)) add(fn, ": the registry says the list is passed on to ", x, ", and it no longer is")
      for (x in sub$passed_on[[fn]]) if (is.null(x$reason) || !nzchar(trimws(x$reason))) add(fn, ": the pass-on to ", x$fn, " has no reason")
    }
  }
  p
}

# The files a scan of readers covers: the R files of the code, the targets files and the scripts that are not archived (relative paths).
models_prep_reader_files <- function(sc, root = ".") {
  rel <- function(dir, pattern) {
    f <- list.files(file.path(root, dir), pattern = pattern)
    if (identical(dir, ".")) f else file.path(dir, f)
  }
  c(rel(sc$scan$r_dir, "\\.R$"), rel(".", sc$scan$targets_pattern), rel(sc$scan$scripts_dir, "\\.R$"))
}

# The files the second model's page depends on besides its own words: everything a scan reads, as one input of the targets pipeline.
models_prep_scan_inputs <- function(cfg, root = ".") {
  unique(unlist(lapply(names(cfg$models), function(id) {
    sc <- models_sub_cfg(cfg, id)
    c(models_prep_reader_files(sc, root), file.path(sc$scan$js_dir, list.files(file.path(root, sc$scan$js_dir), pattern = "\\.js$")), unlist(sc$tables))
  })), use.names = FALSE)
}

# Every `$<key>` (or `[["<key>"]]`) read of a registered key in `files`: file, line, the top-level function that holds it (`within`, "" at top
# level), the key and the text of the object it is read from (`lhs`). `dynamic` lists the reads that cannot be attributed to a key: a settings-like
# object indexed by a name that is not a constant, or opened with with()/within().
models_readers <- function(files, keys, root = ".") {
  reads <- list()
  dyn <- list()
  for (f in files) {
    parsed <- models_parsed(file.path(root, f))
    exprs <- parsed$exprs
    sr <- attr(exprs, "srcref")
    owner <- vapply(seq_along(exprs), function(i) {
      e <- exprs[[i]]
      if (is.call(e) && identical(e[[1L]], as.name("<-")) && is.symbol(e[[2L]])) as.character(e[[2L]]) else ""
    }, character(1))
    within_of <- function(line) {
      i <- which(vapply(sr, function(s) s[1L] <= line && line <= s[3L], logical(1)))
      if (length(i) == 0L) "" else owner[i[1L]]
    }
    pd <- parsed$pd
    if (is.null(pd)) next
    kids <- function(id) pd[pd$parent == id, , drop = FALSE][order(pd$line1[pd$parent == id], pd$col1[pd$parent == id]), , drop = FALSE]
    text_of <- function(id) {
      t <- pd[pd$terminal & pd$line1 >= 0L, , drop = FALSE]
      sub_ids <- c(id)
      repeat {
        nxt <- pd$id[pd$parent %in% sub_ids & !pd$id %in% sub_ids]
        if (length(nxt) == 0L) break
        sub_ids <- c(sub_ids, nxt)
      }
      tt <- pd[pd$id %in% sub_ids & pd$terminal, , drop = FALSE]
      paste(tt$text[order(tt$line1, tt$col1)], collapse = "")
    }
    sets <- function(lhs) grepl("cfg|config", lhs)
    for (r in which(pd$token == "'$'")) {
      k <- kids(pd$parent[r])
      at <- which(k$id == pd$id[r])
      if (at < 2L || at >= nrow(k)) next
      key <- gsub("^[\"'`]|[\"'`]$", "", k$text[at + 1L])
      if (key %in% keys) reads[[length(reads) + 1L]] <- data.frame(file = f, line = pd$line1[r], within = within_of(pd$line1[r]), key = key, lhs = text_of(k$id[at - 1L]), stringsAsFactors = FALSE)
    }
    for (r in which(pd$token == "LBB")) {
      k <- kids(pd$parent[r])
      at <- which(k$id == pd$id[r])
      if (at < 2L || at + 1L > nrow(k)) next
      lhs <- text_of(k$id[at - 1L])
      idx <- k[at + 1L, , drop = FALSE]
      idx_text <- text_of(idx$id)
      if (grepl("^[\"'].*[\"']$", idx_text)) {
        key <- gsub("^[\"']|[\"']$", "", idx_text)
        if (key %in% keys) reads[[length(reads) + 1L]] <- data.frame(file = f, line = pd$line1[r], within = within_of(pd$line1[r]), key = key, lhs = lhs, stringsAsFactors = FALSE)
      } else if (grepl("^[A-Za-z_.][A-Za-z0-9_.]*$", lhs) && sets(lhs)) {
        dyn[[length(dyn) + 1L]] <- data.frame(file = f, line = pd$line1[r], within = within_of(pd$line1[r]), what = paste0(lhs, "[[", idx_text, "]]"), stringsAsFactors = FALSE)
      }
    }
    for (r in which(pd$token == "SYMBOL_FUNCTION_CALL" & pd$text %in% c("with", "within", "attach"))) {
      call_id <- pd$parent[pd$id == pd$parent[r]]
      k <- kids(call_id)
      args <- k[k$token == "expr", , drop = FALSE]
      if (nrow(args) >= 2L) {
        first <- text_of(args$id[2L])
        if (grepl("^[A-Za-z_.][A-Za-z0-9_.]*$", first) && sets(first)) {
          dyn[[length(dyn) + 1L]] <- data.frame(file = f, line = pd$line1[r], within = within_of(pd$line1[r]), what = paste0(pd$text[r], "(", first, ", ...)"), stringsAsFactors = FALSE)
        }
      }
    }
  }
  empty_r <- data.frame(file = character(), line = integer(), within = character(), key = character(), lhs = character(), stringsAsFactors = FALSE)
  empty_d <- data.frame(file = character(), line = integer(), within = character(), what = character(), stringsAsFactors = FALSE)
  list(reads = if (length(reads) == 0L) empty_r else do.call(rbind, reads), dynamic = if (length(dyn) == 0L) empty_d else do.call(rbind, dyn))
}

# The index of the first rule of `rules` that matches a reader of `file` inside the function `within` (NA when none does).
models_reader_rule <- function(rules, file, within) {
  for (i in seq_along(rules)) {
    r <- rules[[i]]
    if (identical(r$file, file) && (is.null(r$within) || within %in% unlist(r$within))) {
      return(i)
    }
  }
  NA_integer_
}

# Problems of the readers against the registry (F2, F13): every read of a registered key is classed by a rule, every rule has a valid class and a reason
# and matches a reader, and a read that cannot be attributed is INDETERMINATE and listed apart. Returns list(problems, indeterminate, reads, used).
models_prep_reader_problems <- function(sub, root = ".", sc) {
  p <- ind <- character()
  keys <- unique(vapply(sub$settings, models_prep_key, character(1)))
  rd <- models_readers(models_prep_reader_files(sc, root), keys, root)
  rules <- sub$readers
  for (i in seq_along(rules)) {
    r <- rules[[i]]
    if (!r$class %in% MODELS_READER_CLASSES) p <- c(p, paste0("the reader rule for ", r$file, " has the class '", r$class, "', which is not one of ", paste(MODELS_READER_CLASSES, collapse = ", ")))
    if (is.null(r$reason) || !nzchar(trimws(r$reason))) p <- c(p, paste0("the reader rule for ", r$file, " has no reason"))
  }
  used <- logical(length(rules))
  cls <- character(nrow(rd$reads))
  for (i in seq_len(nrow(rd$reads))) {
    at <- models_reader_rule(rules, rd$reads$file[i], rd$reads$within[i])
    if (is.na(at)) {
      p <- c(p, paste0(rd$reads$file[i], ": ", if (nzchar(rd$reads$within[i])) rd$reads$within[i] else "the top level", " reads ", rd$reads$key[i], " (line ", rd$reads$line[i], ") and is not classed by any rule"))
    } else {
      used[at] <- TRUE
      cls[i] <- rules[[at]]$class
    }
  }
  rd$reads$class <- cls
  for (i in seq_len(nrow(rd$dynamic))) {
    at <- models_reader_rule(rules, rd$dynamic$file[i], rd$dynamic$within[i])
    if (is.na(at)) {
      ind <- c(ind, paste0("INDETERMINATE: ", rd$dynamic$file[i], ": ", if (nzchar(rd$dynamic$within[i])) rd$dynamic$within[i] else "the top level", " reads a settings list by a name that is not a constant (", rd$dynamic$what[i], ", line ", rd$dynamic$line[i], "), so the keys it reads cannot be found"))
    } else {
      used[at] <- TRUE
    }
  }
  for (i in which(!used)) p <- c(p, paste0(rules[[i]]$file, ": the reader rule matches no reader of a registered key, so it is stale"))
  list(problems = p, indeterminate = ind, reads = rd$reads, used = used)
}

# Stage membership (F9, test 2): every registered key is in the stage list its function receives, the stage list of a function that takes a whole
# settings list is the one its entries name, and the targets files pass that list to it: `search_one(<star>, cfg_search)`, built from
# CONFIG_STAGES$search by `tar_target(cfg_search, CFG_SEARCH)`.
models_prep_stage_problems <- function(sub, config_stages, root = ".", sc, fenv = globalenv()) {
  p <- character()
  add <- function(...) p <<- c(p, paste0(...))
  for (s in sub$settings) {
    if (is.null(s$stage)) next
    k <- models_prep_key(s)
    if (is.null(config_stages[[s$stage]])) {
      add("setting '", s$id, "': CONFIG_STAGES has no stage '", s$stage, "'")
    } else if (!k %in% config_stages[[s$stage]]) {
      add("setting '", s$id, "': the key ", k, " is not in CONFIG_STAGES$", s$stage)
    }
  }
  files <- file.path(root, models_prep_reader_files(sc, root))
  files <- files[grepl("(^|/)_targets[^/]*\\.R$", files)]
  for (fn in names(sub$stages)) {
    st <- sub$stages[[fn]]
    for (s in sub$settings) {
      if (any(vapply(s$cfg_feeds, function(f) identical(f$fn, fn), logical(1))) && !identical(s$stage, st$stage)) {
        add("setting '", s$id, "' is read by ", fn, ", which receives the stage '", st$stage, "', and the entry says '", s$stage, "'")
      }
    }
    sites <- models_call_sites(files, fn, fenv)
    sites <- sites[sites$arg == st$arg, , drop = FALSE]
    if (nrow(sites) == 0L) add("INDETERMINATE: ", fn, " is called at no call site of the targets files, so the list it receives cannot be checked")
    for (i in which(sites$expr != st$target)) add(fn, ": ", st$arg, " is ", sites$expr[i], " at line ", sites$line[i], " of ", basename(sites$file[i]), ", not ", st$target, " (CONFIG_STAGES$", st$stage, ")")
    text <- paste(vapply(files[basename(files) == "_targets.R"], function(f) paste(readLines(f, warn = FALSE), collapse = " "), character(1)), collapse = " ")
    want <- paste0("tar_target(", st$target, ", ", paste0("CFG_", toupper(st$stage)), ")")
    if (!grepl(want, gsub("[[:space:]]+", " ", text), fixed = TRUE)) add("_targets.R does not hold ", want, ", so ", st$target, " is not the list built from CONFIG_STAGES$", st$stage)
  }
  p
}

# ---- the cutoff: a literal and a name (F1, F12, test 5) ----------------------------------------------------------------------------
# The numbers written on the lines of function `fn` that hold `line_has` (parse data): line and value, in order.
models_literals_on_lines <- function(path, fn, line_has) {
  empty <- data.frame(line = integer(), value = numeric())
  if (!file.exists(path)) {
    return(NULL)
  }
  parsed <- models_parsed(path)
  exprs <- parsed$exprs
  src <- NULL
  for (i in seq_along(exprs)) {
    e <- exprs[[i]]
    if (is.call(e) && identical(e[[1L]], as.name("<-")) && is.symbol(e[[2L]]) && identical(as.character(e[[2L]]), fn)) src <- attr(exprs, "srcref")[[i]]
  }
  if (is.null(src)) {
    return(NULL)
  }
  text <- readLines(path, warn = FALSE)
  pd <- parsed$pd
  pd <- pd[pd$terminal & pd$token == "NUM_CONST" & pd$line1 >= src[1L] & pd$line1 <= src[3L] & grepl("^[0-9]*\\.[0-9]+$", pd$text), , drop = FALSE]
  pd <- pd[grepl(line_has, text[pd$line1], fixed = TRUE), , drop = FALSE]
  pd <- pd[order(pd$line1, pd$col1), , drop = FALSE]
  v <- as.numeric(pd$text)
  pd <- pd[v > 0 & v < 1, , drop = FALSE] # a probability: a decimal fraction between 0 and 1 (not `type = 7`, not TRUE)
  if (nrow(pd) == 0L) {
    return(empty)
  }
  data.frame(line = pd$line1, value = as.numeric(pd$text))
}

# The places that hold the cutoff probability and the one above it, read from the code and compared: list(status, cutoff, upper, places, problems).
models_cutoff_literals <- function(sub, root = ".") {
  p <- character()
  rows <- list()
  for (pl in sub$cutoff$places) {
    got <- models_literals_on_lines(file.path(root, pl$file), pl$fn, pl$line_has)
    if (is.null(got) || nrow(got) == 0L) {
      p <- c(p, paste0("INDETERMINATE: ", pl$file, ", ", pl$fn, ": no number is written on a line holding '", pl$line_has, "'"))
      next
    }
    rows[[length(rows) + 1L]] <- data.frame(file = pl$file, fn = pl$fn, role = pl$role, line = got$line[1L], values = paste(vapply(got$value, format, character(1), digits = 15), collapse = ", "), stringsAsFactors = FALSE)
    rows[[length(rows)]]$value_list <- list(got$value)
  }
  places <- if (length(rows) == 0L) data.frame(file = character(), fn = character(), role = character(), line = integer(), values = character(), stringsAsFactors = FALSE) else do.call(rbind, rows)
  first <- function(role) {
    i <- which(places$role == role)
    if (length(i) == 0L) NA_real_ else places$value_list[[i[1L]]][1L]
  }
  cut <- first("cutoff")
  upper <- first("upper")
  if (is.na(cut) || is.na(upper)) {
    return(list(status = "INDETERMINATE", cutoff = cut, upper = upper, places = places, problems = c(p, "INDETERMINATE: the cutoff probability or the one above it cannot be read from its place")))
  }
  for (i in seq_len(nrow(places))) {
    want <- switch(places$role[i], cutoff = cut, upper = upper, both = c(cut, upper))
    got <- places$value_list[[i]]
    if (!identical(as.numeric(got), as.numeric(want))) {
      p <- c(p, paste0(places$file[i], ": ", places$fn[i], " holds ", paste(vapply(got, format, character(1), digits = 15), collapse = " and "), ", and the cutoff probability of threshold_table is ", format(cut, digits = 15), " (the one above it ", format(upper, digits = 15), ")"))
    }
  }
  status <- if (any(grepl("^INDETERMINATE", p))) "INDETERMINATE" else if (length(p) > 0L) "FAIL" else "PASS"
  list(status = status, cutoff = cut, upper = upper, places = places[, c("file", "fn", "role", "line", "values")], problems = p)
}

# A literal equal to the cutoff probability or the one above it, held where the registry lists no place: a place that would not follow a change.
models_cutoff_unregistered <- function(sub, sc, cut, upper, root = ".") {
  p <- character()
  files <- c(file.path(sc$scan$r_dir, list.files(file.path(root, sc$scan$r_dir), pattern = "\\.R$")), file.path(sc$scan$scripts_dir, list.files(file.path(root, sc$scan$scripts_dir), pattern = "\\.R$")))
  listed <- vapply(sub$cutoff$places, function(x) paste(x$file, x$fn), character(1))
  for (f in files) {
    parsed <- models_parsed(file.path(root, f))
    exprs <- parsed$exprs
    pd <- parsed$pd
    pd <- pd[pd$terminal & pd$token == "NUM_CONST" & grepl("^[0-9]*[.]?[0-9]+L?$", pd$text), , drop = FALSE] # a plain number (not TRUE, NA, Inf or hex)
    hit <- pd[as.numeric(sub("L$", "", pd$text)) %in% c(cut, upper), , drop = FALSE]
    if (nrow(hit) == 0L) next
    sr <- attr(exprs, "srcref")
    for (r in seq_len(nrow(hit))) {
      i <- which(vapply(sr, function(s) s[1L] <= hit$line1[r] && hit$line1[r] <= s[3L], logical(1)))[1L]
      owner <- if (!is.na(i) && is.call(exprs[[i]]) && identical(exprs[[i]][[1L]], as.name("<-")) && is.symbol(exprs[[i]][[2L]])) as.character(exprs[[i]][[2L]]) else ""
      if (paste(f, owner) %in% listed) next
      other <- vapply(sub$cutoff$other_literals, function(x) identical(x$file, f) && (is.null(x$fn) || identical(x$fn, owner)), logical(1))
      if (any(other)) next
      p <- c(p, paste0(f, ": ", if (nzchar(owner)) owner else "the top level", " holds the literal ", hit$text[r], " (line ", hit$line1[r], ") and is not registered"))
    }
  }
  p
}

# The names built from a probability by quantile_label(): the quantile of the table, and the counts and shares built from it.
models_cutoff_names <- function(cutoff, upper) {
  one <- function(prob) {
    lab <- quantile_label(prob)
    c(paste0("flipped_", lab), paste0("n_real_above_flipped_", lab), paste0("share_real_above_flipped_", lab), paste0("n_real_above_global_", lab))
  }
  list(cutoff = one(cutoff), upper = one(upper))
}

MODELS_QUANTILE_NAME_RE <- "\\b(?:(?:n_real_above|share_real_above)_)?(?:flipped|global)_q[0-9_]+"

# Every place that selects a quantile by name: the string constants of the R files (parse data), and the text of the words file and the dashboard's
# JavaScript. list(names = file, line, name; problems): a name that is not one of the cutoff's (or the one above it) and is not allowed for its file.
models_cutoff_consumers <- function(sub, sc, root = ".") {
  rows <- list()
  add <- function(file, line, text) {
    m <- regmatches(text, gregexpr(MODELS_QUANTILE_NAME_RE, text, perl = TRUE))[[1L]]
    for (x in m) rows[[length(rows) + 1L]] <<- data.frame(file = file, line = line, name = sub("_$", "", x), stringsAsFactors = FALSE)
  }
  for (f in models_prep_reader_files(sc, root)) {
    pd <- models_parsed(file.path(root, f))$pd
    s <- pd[pd$token == "STR_CONST", , drop = FALSE]
    for (i in seq_len(nrow(s))) add(f, s$line1[i], s$text[i])
  }
  texts <- c(sc$yml, file.path(sc$scan$js_dir, list.files(file.path(root, sc$scan$js_dir), pattern = "\\.js$")))
  for (f in texts) {
    lines <- readLines(file.path(root, f), warn = FALSE)
    for (i in seq_along(lines)) add(f, i, lines[i])
  }
  found <- if (length(rows) == 0L) data.frame(file = character(), line = integer(), name = character(), stringsAsFactors = FALSE) else do.call(rbind, rows)
  ok_names <- NULL
  lits <- models_cutoff_literals(sub, root)
  p <- character()
  if (is.na(lits$cutoff) || is.na(lits$upper)) {
    return(list(names = found, problems = "INDETERMINATE: the cutoff probability cannot be read, so the names that consumers select cannot be compared"))
  }
  nm <- models_cutoff_names(lits$cutoff, lits$upper)
  ok_names <- c(nm$cutoff, nm$upper)
  for (i in seq_len(nrow(found))) {
    if (found$name[i] %in% ok_names) next
    allowed <- any(vapply(sub$cutoff$other_names, function(x) identical(x$file, found$file[i]) && found$name[i] %in% unlist(x$names), logical(1)))
    if (!allowed) p <- c(p, paste0(found$file[i], ": line ", found$line[i], " selects '", found$name[i], "', not one of the names built from the cutoff probability (", paste(nm$cutoff, collapse = ", "), ")"))
  }
  if (nrow(found) == 0L) p <- c(p, "INDETERMINATE: no place selects a quantile by name, so the scan found nothing to check")
  list(names = found, problems = p)
}

# The checks of the cutoff together (test 5): the literals agree, both probabilities are in the configured probabilities, the consumers select the
# right names, and no unregistered literal holds the probability. A problem that starts with INDETERMINATE could not be decided.
models_cutoff_problems <- function(sub, config, sc, root = ".") {
  lits <- models_cutoff_literals(sub, root)
  p <- lits$problems
  if (!is.na(lits$cutoff) && !is.na(lits$upper)) {
    probs <- config$CONFIG$threshold_probs
    for (x in c(lits$cutoff, lits$upper)) {
      if (!any(abs(probs - x) < sc$margin_tol)) p <- c(p, paste0("CONFIG$threshold_probs has no ", format(x, digits = 15), ", so match() in threshold_table would find nothing"))
    }
    p <- c(p, models_cutoff_unregistered(sub, sc, lits$cutoff, lits$upper, root))
  }
  c(p, models_cutoff_consumers(sub, sc, root)$problems)
}

# The names of the committed threshold table are the ones quantile_label() builds from the configured probabilities (F11).
models_threshold_names_check <- function(thr, probs) {
  need <- c("metric", "value", "source_sha256")
  if (!is.data.frame(thr) || !all(need %in% names(thr)) || nrow(thr) == 0L) {
    return(list(result = "INDETERMINATE", detail = paste("the threshold table needs the columns", paste(need, collapse = ", "), "and at least one row")))
  }
  want <- paste0("flipped_", quantile_label(probs))
  have <- thr$metric[grepl("^flipped_q[0-9_]+$", thr$metric)]
  if (setequal(want, have)) {
    list(result = "PASS", detail = "the quantile names of the table are those built from the configured probabilities")
  } else {
    list(result = "FAIL", detail = paste0("the table has ", paste(sort(have), collapse = ", "), "; the probabilities give ", paste(sort(want), collapse = ", ")))
  }
}

# ---- frozen evidence (F8, F15) ----------------------------------------------------------------------------------------------------
# Every evidence table is in FROZEN_EVIDENCE and no code names it: not a string constant equal to its path, its file name or its stem.
models_frozen_problems <- function(paths, frozen, root = ".", scan = list(r_dir = "R", targets_pattern = "^_targets.*\\.R$", scripts_dir = "scripts")) {
  p <- character()
  for (x in setdiff(paths, frozen)) p <- c(p, paste0(x, " is not in FROZEN_EVIDENCE"))
  stems <- unique(c(paths, basename(paths), sub("\\.csv$", "", basename(paths))))
  files <- models_prep_reader_files(list(scan = scan), root)
  for (f in files) {
    pd <- models_parsed(file.path(root, f))$pd
    s <- pd[pd$token == "STR_CONST", , drop = FALSE]
    val <- gsub("^[\"']|[\"']$", "", s$text)
    for (i in which(val %in% stems)) p <- c(p, paste0(f, ": line ", s$line1[i], " names '", val[i], "', an evidence file that no code may write"))
  }
  p
}

# ---- all the registry's checks of one model ---------------------------------------------------------------------------------------
models_prep_registry_problems <- function(sub, config, sc, cfg, root = ".", fenv = globalenv()) {
  files <- file.path(root, sc$call_site_files)
  sites <- models_call_sites(files, names(sub$formals), fenv)
  rd <- models_prep_reader_problems(sub, root, sc)
  c(models_prep_formal_problems(sub, fenv), models_path_problems(sub, config, root), models_site_problems(sub, sites, files, NULL, fenv),
    models_prep_cfg_problems(sub, root), rd$problems, rd$indeterminate, models_prep_stage_problems(sub, config$CONFIG_STAGES, root, sc, fenv),
    models_cutoff_problems(sub, config, sc, root))
}

# ---- worked examples from the committed tables -----------------------------------------------------------------------------------
# The first margin at which `removed` equals `signals` in the cover table; NA when it is never reached.
models_first_full <- function(margin, signals, removed, tol) {
  at <- which(is.finite(signals) & is.finite(removed) & removed >= signals)
  if (length(at) == 0L) NA_real_ else margin[at[1L]]
}

# Edge trim: the margin at which every single-event edge signal (and every one above the floor) is first removed, against the configured margin.
models_edge_trim_check <- function(cover, configured, tol) {
  need <- c("margin_d", "single_event_edge_signals", "single_event_edge_removed", "above_single_event_edge_signals", "above_single_event_edge_removed")
  none <- list(all_margin = NA_real_, above_margin = NA_real_)
  if (!is.data.frame(cover) || nrow(cover) == 0L || !all(need %in% names(cover))) {
    return(c(list(result = "INDETERMINATE", detail = "the cover table is empty or lacks its columns"), none))
  }
  cover <- cover[order(cover$margin_d), , drop = FALSE]
  a <- models_first_full(cover$margin_d, cover$single_event_edge_signals, cover$single_event_edge_removed, tol)
  b <- models_first_full(cover$margin_d, cover$above_single_event_edge_signals, cover$above_single_event_edge_removed, tol)
  r <- list(all_margin = a, above_margin = b)
  if (is.na(a) || is.na(b)) {
    return(c(list(result = "INDETERMINATE", detail = "a full cover is never reached in the table, so the first margin cannot be found"), r))
  }
  if (abs(a - configured) < tol && abs(b - configured) < tol) {
    c(list(result = "PASS", detail = "the first margin that removes every signal is the configured one"), r)
  } else {
    c(list(result = "FAIL", detail = paste0("the first margin that removes every signal is ", format(a), " (above the floor ", format(b), "), and the configured margin is ", format(configured))), r)
  }
}

models_quantity <- function(d, name) {
  v <- d$value[d$quantity == name]
  if (length(v) == 1L && is.finite(v)) v else NA_real_
}

# Short segments: any value from the longest dropped segment plus one to the shortest kept one drops the same segments (the rule is seg_n >= min_points).
models_segment_range <- function(drops) {
  if (!is.data.frame(drops) || !all(c("quantity", "value") %in% names(drops))) {
    return(list(status = "INDETERMINATE", lo = NA_real_, hi = NA_real_))
  }
  d <- models_quantity(drops, "longest dropped segment (cadences)")
  k <- models_quantity(drops, "shortest kept segment (cadences)")
  if (is.na(d) || is.na(k) || d + 1 > k) {
    return(list(status = "INDETERMINATE", lo = NA_real_, hi = NA_real_, dropped_max = d, kept_min = k))
  }
  list(status = "ok", lo = d + 1, hi = k, dropped_max = d, kept_min = k)
}

models_segment_check <- function(drops, min_points) {
  rg <- models_segment_range(drops)
  if (!identical(rg$status, "ok")) {
    return(list(result = "INDETERMINATE", detail = "the table does not give a longest dropped and a shortest kept segment with a range between them", lo = NA_real_, hi = NA_real_))
  }
  ok <- min_points >= rg$lo && min_points <= rg$hi
  list(result = if (ok) "PASS" else "FAIL", detail = paste0("the configured value is ", format(min_points), " and the range is ", format(rg$lo), " to ", format(rg$hi)), lo = rg$lo, hi = rg$hi)
}

# The gap classes as numbers: "(0.4,0.5]" is lo 0.4, hi 0.5; "(4,Inf]" has hi Inf. A label the parser cannot read has ok = FALSE.
models_gap_class_bounds <- function(labels) {
  m <- regmatches(labels, regexec("^[\\[(]([0-9.]+),([0-9.]+|Inf)[\\])]$", labels, perl = TRUE))
  ok <- lengths(m) == 3L
  lo <- hi <- rep(NA_real_, length(labels))
  for (i in which(ok)) {
    lo[i] <- as.numeric(m[[i]][2L])
    hi[i] <- as.numeric(m[[i]][3L])
  }
  data.frame(label = labels, lo = lo, hi = hi, ok = ok & is.finite(lo), stringsAsFactors = FALSE)
}

# Where the configured gap falls: between class `after` and the next, when a class ends at it and the next begins at it.
models_gap_mark <- function(bounds, gap, tol) {
  n <- nrow(bounds)
  if (n < 2L || !all(bounds$ok)) {
    return(list(status = "INDETERMINATE", after = NA_integer_))
  }
  at <- which(abs(bounds$hi[-n] - gap) < tol & abs(bounds$lo[-1L] - gap) < tol)
  if (length(at) != 1L) list(status = "INDETERMINATE", after = NA_integer_) else list(status = "ok", after = at)
}

# ---- values ----------------------------------------------------------------------------------------------------------------------
models_pct <- function(x, digits) paste0(formatC(100 * x, format = "f", digits = digits), "%")

# The values of one further model: scalars, tables, lists, plots and choices, shaped as the first model's, so its words are checked by the same
# functions. `cfg` is CONFIG_MODELS; `config` holds the lists the model reads (CONFIG, CONFIG_FLIPPED_TAIL, CONFIG_STAGES, FROZEN_EVIDENCE).
models_prep_values <- function(models, id, config, cfg, root = ".", fenv = globalenv()) {
  sub <- models_sub(models, id)
  sc <- models_sub_cfg(cfg, id)
  tab <- lapply(sc$tables, function(rel) models_read_csv(root, rel))
  g <- sc$plot_geometry
  tol <- sc$margin_tol
  scalars <- models_home_scalars(sub, config, root, fenv)
  links <- models_code_links(sub, sc, root, config)
  for (i in seq_len(nrow(links))) {
    scalars[[paste0("code_", links$name[i])]] <- models_scalar(links$url[i], paste0("[", links$label[i], "](", links$url[i], ")"), "", links$file[i], "code")
  }
  put <- function(key, value, shown, source, kind = "value", unit = "") scalars[[key]] <<- models_scalar(value, shown, unit, source, kind)
  cnt <- function(x) if (is.na(x)) FAQ_NOT_DETERMINED else faq_fmt(x)
  cfgv <- function(key) scalars[[key]]$value
  # the cutoff: a literal and a name
  lits <- models_cutoff_literals(sub, root)
  cons <- models_cutoff_consumers(sub, sc, root)
  cut <- lits$cutoff
  put("cutoff_prob", cut, if (is.na(cut)) FAQ_NOT_DETERMINED else format(cut, digits = 15), "R/calibrate.R: threshold_table", "constant")
  put("cutoff_pct", cut, if (is.na(cut)) FAQ_NOT_DETERMINED else paste0(format(100 * cut, digits = 15, trim = TRUE), "th"), "R/calibrate.R: threshold_table", "constant")
  put("cutoff_metric", NA, if (is.na(cut)) FAQ_NOT_DETERMINED else paste0("flipped_", quantile_label(cut)), "quantile_label()", "constant")
  put("literal_check", lits$status, lits$status, "R/calibrate.R and R/vetting.R", "check")
  probs <- config$CONFIG$threshold_probs
  probs_problems <- grep("threshold_probs", models_cutoff_problems(sub, config, sc, root), value = TRUE)
  put("probs_check", if (is.na(cut)) "INDETERMINATE" else if (length(probs_problems) == 0L) "PASS" else "FAIL", NA, "config.R: CONFIG$threshold_probs", "check")
  scalars$probs_check$shown <- scalars$probs_check$value
  cons_state <- if (any(grepl("^INDETERMINATE", cons$problems))) "INDETERMINATE" else if (length(cons$problems) > 0L) "FAIL" else "PASS"
  put("consumers_check", cons_state, cons_state, "the code, the scripts, the words and the dashboard's JavaScript", "check")
  in_names <- if (is.na(cut)) cons$names[0, ] else cons$names[cons$names$name %in% unlist(models_cutoff_names(cut, lits$upper)$cutoff), , drop = FALSE]
  put("n_consumers", nrow(in_names), cnt(nrow(in_names)), "a scan of the code", "count")
  put("n_consumer_files", length(unique(in_names$file)), cnt(length(unique(in_names$file))), "a scan of the code", "count")
  thr_rel <- models_resolve_path(config, "CONFIG_FLIPPED_TAIL", "ft_files$thr_main")
  thr <- tab_thr <- models_read_csv(root, thr_rel)
  chk <- models_threshold_names_check(thr, config$CONFIG$threshold_probs)
  put("names_check", chk$result, chk$result, thr_rel, "check")
  put("file_cutoff", thr_rel, paste0("[", thr_rel, "](", sc$code_base, thr_rel, ")"), thr_rel, "code")
  # edge trim
  trim <- cfgv("seg_edge_trim_days")
  ec <- models_edge_trim_check(tab$edge_cover, trim, tol)
  at <- which(abs(tab$edge_cover$margin_d - trim) < tol)
  la <- which(abs(tab$edge_loss$margin_d - trim) < tol)
  put("edge_check", ec$result, ec$result, sc$tables$edge_cover, "check")
  put("edge_first_margin", ec$all_margin, if (is.na(ec$all_margin)) FAQ_NOT_DETERMINED else format(ec$all_margin), sc$tables$edge_cover, "example", "days")
  put("edge_n_signals", tab$edge_cover$single_event_edge_signals[1L], cnt(tab$edge_cover$single_event_edge_signals[1L]), sc$tables$edge_cover, "count")
  put("edge_n_above", tab$edge_cover$above_single_event_edge_signals[1L], cnt(tab$edge_cover$above_single_event_edge_signals[1L]), sc$tables$edge_cover, "count")
  lv <- function(col) if (length(la) == 1L) tab$edge_loss[[col]][la] else NA_real_
  put("edge_loss_dropped", lv("cadences_dropped"), cnt(lv("cadences_dropped")), sc$tables$edge_loss, "count")
  put("edge_loss_before", lv("cadences_before"), cnt(lv("cadences_before")), sc$tables$edge_loss, "count")
  put("edge_loss_share", lv("share_dropped"), if (is.na(lv("share_dropped"))) FAQ_NOT_DETERMINED else models_pct(lv("share_dropped"), 1L), sc$tables$edge_loss, "count")
  put("basis_edge_stage", sc$basis$edge_cover$stage, paste("stage", sc$basis$edge_cover$stage), sc$tables$edge_cover, "basis")
  # short segments
  d <- tab$seg_drops
  rg <- models_segment_range(d)
  sck <- models_segment_check(d, cfgv("seg_min_points"))
  put("seg_check", sck$result, sck$result, sc$tables$seg_drops, "check")
  for (x in list(c("seg_n_total", "segments"), c("seg_n_dropped", "segments dropped"), c("seg_n_stars", "stars"))) {
    put(x[1L], models_quantity(d, x[2L]), cnt(models_quantity(d, x[2L])), sc$tables$seg_drops, "count")
  }
  put("seg_dropped_max", rg$dropped_max, cnt(rg$dropped_max), sc$tables$seg_drops, "count")
  put("seg_kept_min", rg$kept_min, cnt(rg$kept_min), sc$tables$seg_drops, "count")
  put("seg_range_lo", rg$lo, cnt(rg$lo), sc$tables$seg_drops, "count")
  put("seg_range_hi", rg$hi, cnt(rg$hi), sc$tables$seg_drops, "count")
  # gaps
  gc <- tab$gap_classes
  bounds <- models_gap_class_bounds(gc$gap_days)
  mark <- models_gap_mark(bounds, cfgv("seg_gap_days"), tol)
  skip <- sc$gap_class_skip
  put("gap_first_label", gc$gap_days[1L], gc$gap_days[1L], sc$tables$gap_classes, "count")
  put("gap_first_count", gc$n_gaps[1L], cnt(gc$n_gaps[1L]), sc$tables$gap_classes, "count")
  # frozen evidence
  paths <- unlist(sc$tables, use.names = FALSE)
  frozen <- config$FROZEN_EVIDENCE
  fp <- if (is.null(frozen)) "INDETERMINATE" else models_frozen_problems(paths, frozen, root, sc$scan)
  state <- if (is.null(frozen)) "INDETERMINATE" else if (length(fp) == 0L) "PASS" else "FAIL"
  put("frozen_check", state, state, "config.R: FROZEN_EVIDENCE", "check")
  # the minimum of binned points (plans/0047-min-binned-points.md): read from the committed table and the configured value
  mbv <- min_binned_page(tab$min_binned, cfgv("min_binned_points"), cfgv("bin_minutes") * 60)
  txt <- function(x) if (is.na(x)) FAQ_NOT_DETERMINED else x
  put("mb_check", mbv$check, mbv$check, sc$tables$min_binned, "check")
  put("mb_fewest_all", mbv$fewest_all, cnt(mbv$fewest_all), sc$tables$min_binned, "count", "binned points")
  put("mb_days_bin", mbv$days_bin, if (is.na(mbv$days_bin)) FAQ_NOT_DETERMINED else formatC(mbv$days_bin, digits = 3L, format = "g"), sc$tables$min_binned, "example", "days")
  put("mb_days_long", mbv$days_long, if (is.na(mbv$days_long)) FAQ_NOT_DETERMINED else formatC(mbv$days_long, digits = 3L, format = "g"), sc$tables$min_binned, "example", "days")
  put("mb_cadence_long", mbv$cadence_long, cnt(mbv$cadence_long), sc$tables$min_binned, "count", "seconds")
  put("mb_ctl_label", mbv$ctl_label, txt(mbv$ctl_label), sc$tables$min_binned, "count")
  put("mb_ctl_cadences", mbv$ctl_cadences, cnt(mbv$ctl_cadences), sc$tables$min_binned, "count", "cadences")
  put("mb_ctl_binned", mbv$ctl_binned, cnt(mbv$ctl_binned), sc$tables$min_binned, "count", "binned points")
  put("mb_ctl_scaled", mbv$ctl_scaled, cnt(mbv$ctl_scaled), sc$tables$min_binned, "count", "binned points")
  # tables
  src <- paste(sc$tables$edge_cover, "and", sc$tables$edge_loss)
  ex <- data.frame(quantity = c("The configured edge margin (days)", "The first margin that removes every single-event edge signal (days)", "The first margin that removes every one above the floor (days)",
                                "Single-event edge signals, in all", "Of them above the near-cutoff floor", "Cadences dropped at the configured margin", "Cadences before the trim", "Share dropped"),
                   value = c(scalars$seg_edge_trim_days$shown, scalars$edge_first_margin$shown, if (is.na(ec$above_margin)) FAQ_NOT_DETERMINED else format(ec$above_margin),
                             scalars$edge_n_signals$shown, scalars$edge_n_above$shown, scalars$edge_loss_dropped$shown, scalars$edge_loss_before$shown, scalars$edge_loss_share$shown), stringsAsFactors = FALSE)
  gs <- tab$gap_sensitivity
  with_n <- grep("^stars_with_[0-9]+$", names(gs), value = TRUE)
  gs_cols <- list(faq_col("gap_days", "Gap limit", "days", NA_integer_, sc$tables$gap_sensitivity), faq_col("n_segments", "Segments", "", 0L, sc$tables$gap_sensitivity),
                  faq_col(with_n, "Stars with the usual segments", "", 0L, sc$tables$gap_sensitivity),
                  faq_col("short_segments", "Short segments", "", 0L, sc$tables$gap_sensitivity), faq_col("short_cadences", "Cadences in them", "", 0L, sc$tables$gap_sensitivity))
  gs_tbl <- faq_table(gs[, vapply(gs_cols, function(cl) cl$id, character(1)), drop = FALSE], gs_cols)
  names_wanted <- models_cutoff_names(if (is.na(cut)) 0 else cut, if (is.na(lits$upper)) 0 else lits$upper)$cutoff
  tv <- function(metric) {
    v <- thr$value[thr$metric == metric]
    if (length(v) == 1L) v else NA_real_
  }
  sha <- unique(thr$source_sha256)
  cutoff_rows <- data.frame(
    quantity = c("The probabilities of the table", "The probability that decides", "The quantile that decides", "The cutoff, a best SNR", "Flipped light curves it is taken over",
                 "Searched stars whose real best SNR is above it", "The checksum of the run's record"),
    value = c(scalars$threshold_probs$shown, scalars$cutoff_prob$shown, scalars$cutoff_metric$shown, scalars$cutoff_value$shown, scalars$cutoff_n$shown,
              if (is.na(tv(names_wanted[2L]))) FAQ_NOT_DETERMINED else faq_fmt(tv(names_wanted[2L])), if (length(sha) == 1L) sha else FAQ_NOT_DETERMINED), stringsAsFactors = FALSE)
  basis_rows <- data.frame(table = unname(unlist(sc$tables)), stage = vapply(names(sc$tables), function(n) sc$basis[[n]]$stage, character(1)),
                           plan = vapply(names(sc$tables), function(n) sc$basis[[n]]$plan, character(1)), reason = vapply(names(sc$tables), function(n) sc$basis[[n]]$reason, character(1)),
                           stringsAsFactors = FALSE, row.names = NULL)
  cols2 <- function(ids, heads, source) mapply(function(i, h) faq_col(i, h, "", NA_integer_, source), ids, heads, SIMPLIFY = FALSE, USE.NAMES = FALSE)
  tables <- list(
    symbols = models_prep_symbols_table(models, sub, paste(sc$config_file, "and the code")),
    edge_example = faq_table(ex, cols2(c("quantity", "value"), c("Quantity", "Value"), src)), gap_sensitivity = gs_tbl,
    cutoff_example = faq_table(cutoff_rows, cols2(c("quantity", "value"), c("Quantity", "Value"), thr_rel)),
    basis = faq_table(basis_rows, cols2(c("table", "stage", "plan", "reason"), c("Table", "Stage", "Plan", "Why it is the basis"), "config.R: CONFIG_MODELS")))
  # where each setting is used: the readers the scan finds, classed
  rd <- models_prep_reader_problems(sub, root, sc)
  lists <- list()
  for (s in sub$settings) {
    if (isTRUE(s$shared_entry) || identical(s$kind, "result")) next
    k <- models_prep_key(s)
    r <- rd$reads[rd$reads$key == k & rd$reads$class != "not_a_read" & nzchar(rd$reads$class), , drop = FALSE]
    r <- r[order(r$file, r$line, method = "radix"), , drop = FALSE] # radix: the same order in every locale (the page is a function of its inputs)
    grp <- unique(r[, c("file", "within", "class")])
    items <- vapply(seq_len(nrow(grp)), function(i) {
      ln <- r$line[r$file == grp$file[i] & r$within == grp$within[i] & r$class == grp$class[i]]
      paste0(grp$file[i], ", ", if (nzchar(grp$within[i])) grp$within[i] else "the top level", ", line ", paste(unique(ln), collapse = ", "), ": ", MODELS_READER_LABELS[[grp$class[i]]])
    }, character(1))
    lists[[paste0("uses_", s$id)]] <- faq_list(items, "a scan of R/, the targets files and scripts/")
  }
  lists$cutoff_places <- faq_list(if (nrow(lits$places) == 0L) character() else paste0(lits$places$file, ", ", lits$places$fn, ", line ", lits$places$line, ": ", lits$places$values), "R/calibrate.R and R/vetting.R")
  by_file <- split(in_names, factor(in_names$file, levels = sort(unique(in_names$file), method = "radix")))
  lists$cutoff_consumers <- faq_list(vapply(names(by_file), function(f) paste0(f, ": ", paste(unique(by_file[[f]]$name), collapse = ", ")), character(1), USE.NAMES = FALSE), "a scan of the code, the words and the dashboard's JavaScript")
  lists$frozen_tables <- faq_list(sort(paths, method = "radix"), "config.R: FROZEN_EVIDENCE")
  lists$min_binned_runs <- faq_list(min_binned_run_items(tab$min_binned), sc$tables$min_binned)
  # plots
  cover <- tab$edge_cover[order(tab$edge_cover$margin_d), , drop = FALSE]
  loss <- tab$edge_loss[order(tab$edge_loss$margin_d), , drop = FALSE]
  edge_desc <- sprintf("Single-event edge signals removed, of %s, and of the %s above the near-cutoff floor, and cadences dropped, against the edge margin, across %s to %s days. The configured margin is %s days, at which %s of the cadences are dropped.",
                       faq_fmt(cover$single_event_edge_signals[1L]), faq_fmt(cover$above_single_event_edge_signals[1L]), format(min(cover$margin_d)), format(max(cover$margin_d)), format(trim), scalars$edge_loss_share$shown)
  panels <- list(list(ylab = "Signals removed", x = cover$margin_d, series = list(all = cover$single_event_edge_removed, above = cover$above_single_event_edge_removed)),
                 list(ylab = "Cadences dropped", x = loss$margin_d, series = list(loss = loss$cadences_dropped)))
  edge_svg <- models_svg_line_plot(panels, trim, paste0("configured margin, ", format(trim), " days"), "Edge margin (days)", g, "edge", "Signals removed and cadences dropped by each edge margin", edge_desc)
  keep <- seq_len(nrow(gc))[-seq_len(skip)]
  after <- if (identical(mark$status, "ok") && mark$after > skip) mark$after - skip else NA_integer_
  gap_desc <- sprintf("%d classes of gap, from %s to %s days, with the number of gaps in each, from %s to %s on a logarithmic scale. The class %s, with %s gaps, is left out. The gap limit of %s days %s.",
                      length(keep), gc$gap_days[keep[1L]], gc$gap_days[keep[length(keep)]], faq_fmt(min(gc$n_gaps[keep])), faq_fmt(max(gc$n_gaps[keep])), gc$gap_days[1L], faq_fmt(gc$n_gaps[1L]), format(cfgv("seg_gap_days")),
                      if (is.na(after)) "could not be placed between two classes" else paste("falls between", gc$gap_days[keep[after]], "and", gc$gap_days[keep[after] + 1L]))
  gaps_svg <- models_svg_count_plot(gc$gap_days[keep], gc$n_gaps[keep], after, paste0("gap limit, ", format(cfgv("seg_gap_days")), " days"), "Number of gaps (logarithmic scale)", g, "gaps", "Gaps between cadences, by length", gap_desc)
  list(schema = 1L, scalars = scalars, tables = tables, lists = lists, plots = list(edge = list(svg = edge_svg, source = src), gaps = list(svg = gaps_svg, source = sc$tables$gap_classes)),
       choices = list(edge_trim = if (identical(ec$result, "PASS")) "exact" else "other", min_binned_same = mbv$same, min_binned_control = mbv$control))
}

# The symbols table of a further model: its settings, results and inputs, with the heading of the entry that explains each (the first model's
# entry when the setting is shared).
models_prep_symbols_table <- function(models, sub, src) {
  qs <- c(sub$questions, models$questions)
  heads <- stats::setNames(vapply(qs, function(q) q$question, character(1)), vapply(qs, function(q) q$id, character(1)))
  s <- lapply(sub$settings, function(x) c(symbol = x$symbol, meaning = x$meaning, kind = if (identical(x$kind, "result")) "result" else "setting", entry = heads[[x$entry]]))
  i <- lapply(sub$inputs, function(x) c(symbol = x$symbol, meaning = x$meaning, kind = "input", entry = "An input read from the data, not a setting"))
  df <- as.data.frame(do.call(rbind, c(s, i)), stringsAsFactors = FALSE)
  faq_table(df, list(faq_col("symbol", "Symbol", "", NA_integer_, src), faq_col("meaning", "Meaning", "", NA_integer_, src),
                     faq_col("kind", "Kind", "", NA_integer_, src), faq_col("entry", "Where it is explained", "", NA_integer_, src)))
}

# ---- the page --------------------------------------------------------------------------------------------------------------------
# One further model as a group of entries: a heading, then one card of entries shaped as the first model's.
models_sub_html <- function(models, id, values) {
  sub <- models_sub(models, id)
  paste0("<div class=\"section-head\">\n<h2>", gl_h(sub$title), "</h2>\n<p class=\"question\">", gl_inline(sub$subtitle, prefix = FAQ_GLOSSARY_PAGE), "</p>\n</div>\n",
         "<section id=\"models-", gsub("_", "-", id), "\" class=\"card\" aria-label=\"", gl_h(sub$title), "\">\n",
         paste(vapply(sub$questions, models_article, character(1), values = values, models = sub), collapse = "\n"), "\n</section>")
}

# The words of the whole file that carry a typed number: the first model's and each further model's (F14). `where` names the model.
models_typed_numbers <- function(models) {
  # the placeholders are normalised first, so that the name in `{{code:ofir_q1}}` is not read as the digit it holds (plans/0048)
  plain <- function(f) {
    f$questions <- lapply(f$questions, function(q) {
      q$answer <- models_normalise(q$answer)
      q
    })
    f
  }
  one <- faq_typed_numbers(plain(models_as_faq(models)), models$number_allow)
  for (id in models_sub_ids(models)) {
    t <- faq_typed_numbers(plain(models_as_faq(models_sub(models, id))), models$number_allow)
    if (nrow(t) > 0L) one <- rbind(one, data.frame(where = paste0(id, ": ", t$where), text = t$text, stringsAsFactors = FALSE))
  }
  one
}

# Every id of an entry is used once on the whole page.
models_id_problems <- function(models) {
  ids <- c(vapply(models$questions, function(q) q$id, character(1)), unlist(lapply(models_sub_ids(models), function(id) vapply(models_sub(models, id)$questions, function(q) q$id, character(1)))))
  vapply(unique(ids[duplicated(ids)]), function(d) paste0("the id '", d, "' is used by more than one entry of the page"), character(1), USE.NAMES = FALSE)
}
