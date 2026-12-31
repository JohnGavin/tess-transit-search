# Plan 0054 (GitHub #85), part A: the manual upload of the star index (the `star_index` choice of the workflow's stage input, the
# `star_index` job, scripts/upload_star_index.R). R/sector_index.R builds the index and uploads nothing; this file is the one route by which
# it reaches the Hub. Three phases, all through sector_index_run():
#   build     no token. Reads each unit's hosted status file (anonymously), builds the index of the units in scope, checks it against the
#             committed job tables, and stages it in <dir>/index with a MANIFEST.csv; with a size-test label it also stages the made-up
#             index in <dir>/size_test; with a per-star test label it also stages the made-up index with part_start and part_bytes and the
#             made-up per-star files of the small test (R/sector_perstar.R) in <dir>/per_star_test. Nothing is uploaded.
#   upload    the only phase that has a token (the `hf` program reads HF_TOKEN itself; nothing here reads, prints or passes it). Checks
#             every staged file against its manifest, then uploads each staged folder once to its NEW folder of the sector dataset (never
#             appending, never into a folder that exists).
#   readback  no token. Reads every uploaded file back from its public address and compares its size and SHA-256 with the manifest. Exit
#             0 only when every file is accepted, so an upload with no accepted read back ends non-zero.
# Refusals (exit 3, the reason printed, nothing read or written): the dataset is empty or not the sector's own, a label that is not a run
# label or was used already, the size-test label equal to the index label, a folder already on the Hub (build), nothing staged (upload,
# readback). Exit codes: 0 pass, 1 fail (a staged file changed, a failed upload, a hosted file that differs or is absent), 2 usage,
# 3 could not decide. No function here reads CONFIG, the environment or a token: settings arrive in `ctx`, the Hub reads and the upload
# are in `fns` (the tests use fakes).

SECTOR_INDEX_STAGE <- "star_index" # the sixth choice of the workflow's stage input; NOT one of CONFIG_SECTOR$sector_stage_keys
SECTOR_INDEX_PHASES <- c("build", "upload", "readback")
SECTOR_INDEX_COMMIT_MESSAGE <- "Add the star index of the sector (plan 0054)"
SECTOR_INDEX_SIZE_MESSAGE <- "Add the made-up star index of the size test (plan 0054)"
SECTOR_INDEX_PERSTAR_MESSAGE <- "Add the made-up per-star files of the small test (plan 0054)"

# The label of the small test of a per-star file ("" for none; a context made before the test existed has none).
sector_index_per_star_label <- function(ctx) {
  x <- ctx$per_star_label
  if (is.character(x) && length(x) == 1L && !is.na(x)) x else ""
}

# ---- the committed tables ---------------------------------------------------------------------------------------------------------------------

# The committed job tables of the light-curve runs (stage 1 whole, the later stages one chunk at a time) and of stage 1's fill, as lists of
# data frames; a table that is not committed is left out (the build then stops on the units it does not cover).
sector_index_tables_load <- function(plans_dir, stages, job_list) {
  read <- function(p) if (file.exists(p)) utils::read.csv(p, stringsAsFactors = FALSE) else NULL
  lc <- unlist(lapply(stages, function(st) {
    if (identical(st, stages[1L])) {
      list(read(sector_record_paths(st, plans_dir, stages)[["jobs"]]))
    } else {
      lapply(seq_len(max(job_list$chunk[job_list$stage == st], na.rm = TRUE)), function(k) read(sector_record_paths(st, plans_dir, stages, chunk = k)[["jobs"]]))
    }
  }), recursive = FALSE)
  list(lc = Filter(Negate(is.null), lc), fill = Filter(Negate(is.null), list(read(sector_record_paths(SECTOR_FILL_STAGE, plans_dir, stages)[["jobs"]]))))
}

# ---- the Hub read with retries -----------------------------------------------------------------------------------------------------------------

# One GET, tried again after an error, HTTP 429 or a 5xx, `wait_s` seconds apart, at most `tries` times (a 404 is an answer and is not
# repeated). Returns the last answer, list(status, content[, detail]); status is NA when the last try got no answer.
sector_index_get_retry <- function(get_fn, url, tries, wait_s, sleep_fn) {
  last <- NULL
  for (i in seq_len(tries)) {
    last <- tryCatch(get_fn(url), error = function(e) list(status = NA_integer_, content = raw(), detail = pilot_short(conditionMessage(e))))
    code <- if (is.list(last) && is.numeric(last$status) && length(last$status) == 1L) as.integer(last$status) else NA_integer_
    if (!(is.na(code) || code == 429L || code >= 500L)) {
      break
    }
    if (i < tries) sleep_fn(wait_s)
  }
  if (!is.list(last)) list(status = NA_integer_, content = raw(), detail = "no answer") else last
}

# status_fn(unit) for sector_index_build(): the unit's hosted status file (under its status label), read anonymously with retries. Stops
# on an answer other than HTTP 200 and on bytes that are not a parquet file.
sector_index_status_reader <- function(repo, root, sector, get_fn, tries, wait_s, sleep_fn) {
  function(u) {
    path <- unname(sector_shard_paths(root, sector, u$status_label, u$camera, u$ccd, u$shard, layers = "status")[["status"]])
    ans <- sector_index_get_retry(get_fn, sector_hub_url(repo, path), tries, wait_s, sleep_fn)
    code <- if (is.numeric(ans$status) && length(ans$status) == 1L) as.integer(ans$status) else NA_integer_
    if (is.na(code)) {
      sector_index_abort("the Hub gave no answer for the status file of unit ", u$job, if (!is.null(ans$detail)) paste0(" (", ans$detail, ")"), ".")
    }
    if (code != 200L || !is.raw(ans$content)) {
      sector_index_abort("the status file of unit ", u$job, " answered HTTP ", code, ".")
    }
    st <- sector_index_parse(ans$content)
    if (is.null(st)) {
      sector_index_abort("the status file of unit ", u$job, " is not a readable parquet file.")
    }
    st
  }
}

# ---- the staged folders --------------------------------------------------------------------------------------------------------------------------

# The staged folders of a run: a list of list(kind, dir, prefix, message, man), the index first, the made-up index when a size-test label
# is given. NULL when a folder is not staged (it has no MANIFEST.csv).
sector_index_staged <- function(ctx) {
  kinds <- list(list(kind = "index", sub = "index", label = ctx$label, message = SECTOR_INDEX_COMMIT_MESSAGE))
  if (nzchar(ctx$size_label)) {
    kinds <- c(kinds, list(list(kind = "size_test", sub = "size_test", label = ctx$size_label, message = SECTOR_INDEX_SIZE_MESSAGE)))
  }
  if (nzchar(sector_index_per_star_label(ctx))) {
    kinds <- c(kinds, list(list(kind = "per_star", sub = "per_star_test", label = sector_index_per_star_label(ctx), message = SECTOR_INDEX_PERSTAR_MESSAGE)))
  }
  out <- lapply(kinds, function(k) {
    dir <- file.path(ctx$dir, k$sub)
    man_path <- file.path(dir, "MANIFEST.csv")
    if (!file.exists(man_path)) {
      return(NULL)
    }
    list(kind = k$kind, dir = dir, prefix = sector_stage_prefix(ctx$cfg$sector_prefix_root, ctx$sector, k$label), message = k$message,
         man = utils::read.csv(man_path, stringsAsFactors = FALSE, colClasses = c(file = "character", sha256 = "character")))
  })
  if (any(vapply(out, is.null, logical(1)))) NULL else out
}

# The reasons a staged folder differs from its manifest: a listed file that is not there or has another SHA-256, a file the manifest does
# not list. Empty when the folder is as the build left it.
sector_index_staged_problems <- function(s) {
  man <- s$man
  have <- list.files(s$dir, recursive = TRUE)
  extra <- setdiff(have, c(man$file, "MANIFEST.csv"))
  changed <- man$file[vapply(man$file, function(f) {
    p <- file.path(s$dir, f)
    !file.exists(p) || !identical(sector_card_file_sha256(p), man$sha256[man$file == f])
  }, logical(1))]
  c(if (length(changed) > 0L) paste0("a staged file changed after the build: ", paste(changed, collapse = ", ")),
    if (length(extra) > 0L) paste0("a staged file the manifest does not list: ", paste(extra, collapse = ", ")))
}

# ---- the run -------------------------------------------------------------------------------------------------------------------------------------

# One run of one phase. `ctx` holds cfg (CONFIG_SECTOR-like), sector, label, size_label ("" for none), scope (a stage key), stages, job_list,
# selection, shard_size, configs, code_paths, dir (the staging folder), tries, wait_s, seed. `fns` holds tables() (list(lc, fill): the
# committed job tables), get_fn(url), hub_fn(path), upload_fn_of(prefix) and sleep_fn. Prints what it did; returns list(exit).
sector_index_run <- function(phase, ctx, fns) {
  say <- function(...) cat(..., "\n", sep = "")
  done <- function(exit) list(exit = exit)
  if (!is.character(phase) || length(phase) != 1L || is.na(phase) || !phase %in% SECTOR_INDEX_PHASES) {
    say("usage: the phase is one of ", paste(SECTOR_INDEX_PHASES, collapse = ", "))
    return(done(2L))
  }
  stop_with <- function(exit, ...) {
    say(...)
    done(exit)
  }
  tabs <- tryCatch(fns$tables(), error = function(e) NULL)
  if (is.null(tabs)) {
    return(stop_with(3L, "INDETERMINATE: the committed job tables could not be read"))
  }
  with_size <- nzchar(ctx$size_label)
  per_label <- sector_index_per_star_label(ctx)
  with_per <- nzchar(per_label)
  if (with_size && identical(ctx$size_label, ctx$label)) {
    return(stop_with(3L, "REFUSE: the size-test label must differ from the index label\nnothing was read from the Hub or written"))
  }
  if (with_per && per_label %in% c(ctx$label, ctx$size_label)) {
    return(stop_with(3L, "REFUSE: the per-star test label must differ from the index label and the size-test label\nnothing was read from the Hub or written"))
  }
  used <- unique(unlist(lapply(c(tabs$lc, tabs$fill), function(t) as.character(t$label))))
  mode <- if (identical(phase, "build")) "preflight" else "shard"
  guards <- list(sector_guard_check(ctx$cfg, ctx$sector, ctx$label, used, ctx$configs, ctx$code_paths, mode, fns$hub_fn))
  if (with_size) {
    guards <- c(guards, list(sector_guard_check(ctx$cfg, ctx$sector, ctx$size_label, c(used, ctx$label), ctx$configs, ctx$code_paths, mode, fns$hub_fn)))
  }
  if (with_per) {
    guards <- c(guards, list(sector_guard_check(ctx$cfg, ctx$sector, per_label, c(used, ctx$label, ctx$size_label), ctx$configs, ctx$code_paths, mode, fns$hub_fn)))
  }
  states <- vapply(guards, function(g) g$state, character(1))
  if (any(states != "PASS")) {
    reasons <- unique(unlist(lapply(guards[states != "PASS"], function(g) paste0(g$state, ": ", g$reasons))))
    for (r in reasons) say(r)
    say("nothing was read from the Hub or written")
    return(done(3L))
  }
  repo <- ctx$cfg[["sector_hf_repo"]]
  root <- ctx$cfg[["sector_prefix_root"]]

  if (identical(phase, "build")) {
    if (any(file.exists(file.path(ctx$dir, c("index", "size_test", "per_star_test"), "MANIFEST.csv")))) {
      return(stop_with(3L, "REFUSE: the staging folder already holds an index; use a new folder"))
    }
    built <- tryCatch({
      acc <- sector_index_accepted(tabs$lc, tabs$fill, ctx$job_list, ctx$stages, sector_index_required(ctx$job_list, ctx$stages, ctx$scope))
      reader <- sector_index_status_reader(repo, root, ctx$sector, fns$get_fn, ctx$tries, ctx$wait_s, fns$sleep_fn)
      list(units = acc$units, index = sector_index_build(acc$units, reader))
    }, error = function(e) {
      say("INDETERMINATE: the index was not built: ", gsub("\\s+", " ", conditionMessage(e)))
      NULL
    })
    if (is.null(built)) {
      return(done(3L))
    }
    man <- sector_index_write(built$index, root, ctx$sector, ctx$label, file.path(ctx$dir, "index"))
    say("INDEX BUILT: ", nrow(built$index), " stars in ", nrow(built$units), " units, label ", ctx$label, ", ", nrow(man), " files staged in ", file.path(ctx$dir, "index"))
    if (with_size) {
      syn <- sector_index_synthetic(ctx$selection, ctx$shard_size, built$index$n_rows, ctx$seed, ctx$size_label)
      sman <- sector_index_write_synthetic(syn, root, ctx$sector, ctx$size_label, file.path(ctx$dir, "size_test"))
      say("SIZE TEST BUILT: ", nrow(syn), " made-up rows, label ", ctx$size_label, ", ", sman$file, " (", sman$bytes, " bytes) staged in ", file.path(ctx$dir, "size_test"))
    }
    if (with_per) {
      small <- tryCatch(sector_perstar_stage(ctx$selection, ctx$shard_size, ctx$seed, per_label, ctx$cfg$sector_perstar_unit_bytes, ctx$cfg$sector_perstar_points_per_bin,
                                             ctx$cfg$sector_perstar_files, file.path(ctx$dir, "per_star_test")),
                        error = function(e) {
                          say("INDETERMINATE: the per-star test was not built: ", gsub("\\s+", " ", conditionMessage(e)))
                          NULL
                        })
      if (is.null(small)) {
        return(done(3L))
      }
      say("PER-STAR TEST BUILT: ", nrow(small$index), " made-up rows, ", nrow(small$man) - 1L, " made-up per-star files (", sum(small$man$bytes[-1L]), " bytes), label ", per_label,
          ", staged in ", file.path(ctx$dir, "per_star_test"))
    }
    return(done(0L))
  }

  staged <- sector_index_staged(ctx)
  if (is.null(staged)) {
    return(stop_with(3L, "INDETERMINATE: nothing is staged (no MANIFEST.csv): run the build phase first"))
  }

  if (identical(phase, "upload")) {
    problems <- unlist(lapply(staged, function(s) sector_index_staged_problems(s)))
    if (length(problems) > 0L) {
      for (p in problems) say("FAIL: ", p)
      say("nothing was uploaded")
      return(done(1L))
    }
    for (s in staged) {
      up <- tryCatch(fns$upload_fn_of(s$prefix)(s$dir, s$message, FALSE),
                     error = function(e) list(status = 1L, stderr = conditionMessage(e)))
      code <- if (is.numeric(up$status) && length(up$status) == 1L && !is.na(up$status)) as.integer(up$status) else 1L
      detail <- ccd_search_safe_message(gsub("\\s+", " ", paste(up$stderr, collapse = " ")))
      if (code == 3L) {
        return(stop_with(3L, "INDETERMINATE: the upload of ", s$prefix, " could not be tried: ", detail))
      }
      if (code != 0L) {
        return(stop_with(1L, "FAIL: the upload of ", s$prefix, " failed (status ", code, "): ", detail))
      }
      say("UPLOADED ", nrow(s$man), " files to ", s$prefix, " of ", repo, "; the read back is the next step")
    }
    return(done(0L))
  }

  # readback: every staged file, read anonymously from its public address, with the size and SHA-256 of the manifest
  differs <- character()
  absent <- character()
  unreadable <- character()
  n_files <- 0L
  for (s in staged) {
    for (i in seq_len(nrow(s$man))) {
      n_files <- n_files + 1L
      f <- s$man$file[i]
      url <- sector_hub_url(repo, paste0(s$prefix, "/", f))
      verdict <- "unreadable"
      for (k in seq_len(ctx$tries)) {
        ans <- tryCatch(fns$get_fn(url), error = function(e) NULL)
        code <- if (is.list(ans) && is.numeric(ans$status) && length(ans$status) == 1L && !is.na(ans$status)) as.integer(ans$status) else NA_integer_
        verdict <- if (is.na(code) || code == 429L || code >= 500L) "unreadable"
        else if (code == 404L) "absent"
        else if (code == 200L && is.raw(ans$content) && length(ans$content) == s$man$bytes[i] &&
                 identical(digest::digest(ans$content, algo = "sha256", serialize = FALSE), s$man$sha256[i])) "accepted"
        else "differs"
        if (identical(verdict, "accepted")) break
        if (k < ctx$tries) fns$sleep_fn(ctx$wait_s)
      }
      path <- paste0(s$prefix, "/", f)
      if (identical(verdict, "differs")) differs <- c(differs, path)
      if (identical(verdict, "absent")) absent <- c(absent, path)
      if (identical(verdict, "unreadable")) unreadable <- c(unreadable, path)
    }
  }
  for (p in differs) say("FAIL: the hosted ", p, " differs from the staged copy (size or SHA-256)")
  for (p in absent) say("FAIL: the hosted ", p, " is absent (HTTP 404)")
  if (length(differs) + length(absent) > 0L) {
    return(done(1L))
  }
  if (length(unreadable) > 0L) {
    return(stop_with(3L, "INDETERMINATE: ", length(unreadable), " hosted file(s) could not be read: ", paste(unreadable, collapse = ", ")))
  }
  say("READBACK: all ", n_files, " hosted files of ", repo, " equal the staged copies (size and SHA-256)")
  done(0L)
}
