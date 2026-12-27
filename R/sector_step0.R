# Step 0 of plans/0049-sector-scale.md (GitHub #85): the reads, the owner's budgets and the pre-run gate (the plan numbers it 0; the recorded part is `gate0`). Nothing here runs a stage,
# fetches from the archive or touches the Hub. The functions parse what `gh` returned (kept as files by the caller),
# derive numbers from the committed tables, and decide item 1 and the pre-run gate by the plan's rules.
#
# The account's concurrent-job number and the reserve of jobs are kept out of this public repository (owner decision
# 2026-12-24). They are read from ONE untracked file (CONFIG_SECTOR$sector_inputs_path). Without that file the pre-run gate is
# INDETERMINATE for a reason of its own (the file is absent), not FAIL and not PASS. Only the outcome and the comparison of
# the two wall times with W are ever written to a tracked file. No function here reads CONFIG.

SECTOR_RESTORE_STEP <- "Restore the Nix store cache" # step names of .github/workflows/shard-pilot.yml
SECTOR_BUILD_STEP <- "Build the Nix shell"
SECTOR_READ_FIELDS <- c("read", "item", "value", "unit", "source", "date_read", "status", "note")
SECTOR_OUTCOME_FIELDS <- c("part", "outcome", "reason_class")
SECTOR_OUTCOMES <- c("PASS", "FAIL", "INDETERMINATE")
SECTOR_INPUT_FIELDS <- c("input", "value", "status", "source", "date_read")
# The words that, written next to a number, would say one of the held values (the leak scan looks for key then value).
SECTOR_HELD_KEYS <- c(concurrent_job_limit = "concurrent[ _-]?job[ _-]?limit|account[ _-]?limit|job[ _-]?limit",
                      job_reserve = "reserve",
                      usable_jobs = "usable[ _-]?jobs")

# ---- the pilot run's job records (item 7) ------------------------------------------------------------------------------

sector_time <- function(x) as.POSIXct(x, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

# One row per job of the run's job list (`gh api repos/<repo>/actions/runs/<id>/jobs`): seconds from created to started
# (the wait for a runner), and the seconds of the cache-restore and shell-build steps. A step or a time that is absent is
# NA, never a guess. `startup_seconds` is their sum, as plan 0049 item 7 defines the start-up.
sector_parse_jobs <- function(text) {
  x <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(x) || !is.list(x$jobs)) {
    cli::cli_abort("The job list is not a JSON object with a {.field jobs} list.")
  }
  if (length(x$jobs) == 0L) {
    cli::cli_abort("The job list holds no job.")
  }
  secs <- function(from, to) {
    if (is.null(from) || is.null(to)) NA_real_ else as.numeric(difftime(sector_time(to), sector_time(from), units = "secs"))
  }
  step_secs <- function(job, nm) {
    s <- Filter(function(s) identical(s$name, nm), job$steps)
    if (length(s) != 1L) NA_real_ else secs(s[[1L]]$started_at, s[[1L]]$completed_at)
  }
  rows <- lapply(x$jobs, function(j) {
    data.frame(job = as.character(j$name), kind = if (grepl("^shard [0-9]+$", j$name)) "shard" else if (grepl("^batch [0-9]+$", j$name)) "batch" else "other",
               created_at = if (is.null(j$created_at)) NA_character_ else as.character(j$created_at),
               queue_seconds = secs(j$created_at, j$started_at), restore_seconds = step_secs(j, SECTOR_RESTORE_STEP),
               build_seconds = step_secs(j, SECTOR_BUILD_STEP), stringsAsFactors = FALSE)
  })
  d <- do.call(rbind, rows)
  d$startup_seconds <- d$queue_seconds + d$restore_seconds + d$build_seconds
  d
}

# Medians over the SHARD jobs (the preflight job is not a shard job). A median over jobs with an unknown part is NA: a
# partial set would read low.
sector_startup_read <- function(jobs, job_seconds_median) {
  s <- jobs[jobs$kind == "shard", , drop = FALSE]
  med <- function(x) if (length(x) == 0L || anyNA(x)) NA_real_ else stats::median(x)
  startup <- med(s$startup_seconds)
  list(n_shard_jobs = nrow(s), queue_seconds = med(s$queue_seconds), restore_seconds = med(s$restore_seconds),
       build_seconds = med(s$build_seconds), startup_seconds = startup,
       share_of_job = if (is.na(startup) || is.na(job_seconds_median) || job_seconds_median <= 0) NA_real_ else startup / job_seconds_median,
       first_created_at = if (all(is.na(jobs$created_at))) NA_character_ else min(jobs$created_at, na.rm = TRUE))
}

# ---- the cache, the retention, the documentation sentence, the log ------------------------------------------------------

# `gh cache list --json id,key,ref,sizeInBytes,createdAt,lastAccessedAt`: entries, bytes, the latest access (a UTC text).
sector_cache_summary <- function(text) {
  x <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(x) || !is.null(names(x))) {
    cli::cli_abort("The cache list is not a JSON array.")
  }
  size <- vapply(x, function(e) if (is.null(e$sizeInBytes)) NA_real_ else as.numeric(e$sizeInBytes), numeric(1))
  if (anyNA(size)) {
    cli::cli_abort("An entry of the cache list lacks {.field sizeInBytes}.")
  }
  seen <- vapply(x, function(e) if (is.null(e$lastAccessedAt)) NA_character_ else as.character(e$lastAccessedAt), character(1))
  list(entries = length(x), bytes = sum(size), last_accessed = if (length(seen) == 0L || all(is.na(seen))) NA_character_ else max(seen, na.rm = TRUE))
}

# The key the workflows give the Nix cache: nix-<os>-<hashFiles('default.nix')>. hashFiles of one file is the SHA-256 of
# that file's SHA-256 digest taken as bytes (not as hex text).
sector_nix_cache_key <- function(path, os = "Linux") {
  once <- digest::digest(file = path, algo = "sha256", serialize = FALSE)
  bytes <- as.raw(strtoi(substring(once, seq(1L, 63L, 2L), seq(2L, 64L, 2L)), 16L))
  paste0("nix-", os, "-", digest::digest(bytes, algo = "sha256", serialize = FALSE))
}

# TRUE when an entry of `gh cache list --json key,...` has exactly this key (a hit for the primary key, not for a prefix).
sector_cache_has_key <- function(text, key) {
  x <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(x) || !is.null(names(x))) {
    cli::cli_abort("The cache list is not a JSON array.")
  }
  any(vapply(x, function(e) identical(e$key, key), logical(1)))
}

# `gh api repos/<repo>/actions/permissions/artifact-and-log-retention`: the days after which a run's logs are deleted.
sector_retention_days <- function(text) {
  x <- tryCatch(jsonlite::fromJSON(text, simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(x) || !is.numeric(x$days) || length(x$days) != 1L || x$days < 1) {
    cli::cli_abort("The retention answer has no {.field days} number.")
  }
  as.numeric(x$days)
}

# The sentence that follows the heading of `strategy.max-parallel` on the workflow syntax page: tags stripped, the page's
# own contents list (where the same words stand with no sentence after them) not taken for the heading. NA when absent.
sector_maxparallel_sentence <- function(html) {
  if (length(html) != 1L || is.na(html) || !nzchar(html)) {
    return(NA_character_)
  }
  txt <- gsub("(?s)<(script|style)[^>]*>.*?</\\1>", " ", html, perl = TRUE)
  txt <- gsub("<[^>]+>", " ", txt, perl = TRUE)
  txt <- gsub("&lt;", "<", txt, fixed = TRUE)
  txt <- gsub("&gt;", ">", txt, fixed = TRUE)
  txt <- gsub("&#39;|&apos;", "'", txt, perl = TRUE)
  txt <- gsub("&amp;", "&", txt, fixed = TRUE)
  txt <- trimws(gsub("[[:space:]]+", " ", txt))
  hit <- regmatches(txt, regexpr("strategy\\.max-parallel By default[^.]*\\.", txt, perl = TRUE))
  if (length(hit) == 0L) NA_character_ else sub("^strategy\\.max-parallel ", "", hit)
}

# The PILOT_TIMING lines of a job log that carry a JSON object (the same tag the parser of R/pilot_record.R reads).
sector_log_timing_lines <- function(lines) {
  sum(grepl(paste0(PILOT_LOG_TAG, " \\{"), lines, perl = TRUE))
}

# ---- derived from the committed tables -----------------------------------------------------------------------------------

# Bytes already hosted on the same account: the production detector and the pilot (plan 0049 item 4).
sector_hosted_bytes <- function(full_run, pilot_shards) {
  need <- list(full_run = "shard_bytes", pilot_shards = "bytes")
  tabs <- list(full_run = full_run, pilot_shards = pilot_shards)
  for (nm in names(need)) {
    if (!need[[nm]] %in% names(tabs[[nm]])) {
      cli::cli_abort("The table {.arg {nm}} lacks the column {.field {need[[nm]]}}.")
    }
  }
  p <- sum(full_run$shard_bytes)
  q <- sum(pilot_shards$bytes)
  list(production = p, pilot = q, total = p + q)
}

# B in bytes, derived from the one figure the free plan states (CONFIG_SECTOR$sector_hf_free_private_gb, with its page and
# date): gigabytes of 10^9 bytes, the unit of the plan's 53.5 and 152.6 GB (PILOT_BYTES_PER_GB, one home). B has no typed
# copy of its own.
sector_budget_bytes <- function(cfg) {
  gb <- cfg$sector_hf_free_private_gb
  if (is.null(gb) || length(gb) != 1L || !is.numeric(gb) || is.na(gb) || gb <= 0) {
    cli::cli_abort("The storage budget needs {.field sector_hf_free_private_gb} to be a positive number.")
  }
  gb * PILOT_BYTES_PER_GB
}

# The room B leaves for the sector: B (counted over the whole account) minus the bytes already hosted. Computed, not typed.
sector_room_bytes <- function(cfg, hosted) {
  sector_budget_bytes(cfg) - hosted$total
}

# The plan's two public size projections for the whole sector, in bytes: the stars of the selection at the production
# detector's bytes per star and at the pilot's. Recomputed from the committed tables (the plan's 53.5 and 152.6 GB).
sector_size_projections <- function(full_run, pilot_shards, selection) {
  need <- list(full_run = c("shard_bytes", "n_stars"), pilot_shards = c("bytes", "n_stars"), selection = "n_stars")
  tabs <- list(full_run = full_run, pilot_shards = pilot_shards, selection = selection)
  for (nm in names(need)) {
    miss <- setdiff(need[[nm]], names(tabs[[nm]]))
    if (length(miss) > 0L) {
      cli::cli_abort("The table {.arg {nm}} lacks the column {.field {miss}}.")
    }
  }
  stars <- sum(selection$n_stars)
  c(production_rate = sum(full_run$shard_bytes) / sum(full_run$n_stars) * stars,
    pilot_rate = sum(pilot_shards$bytes) / sum(pilot_shards$n_stars) * stars)
}

# For each projection: "WITHIN" when it is at most the room, else "OVER". Information for the owner, not a gate.
sector_size_vs_room <- function(projected, room) {
  if (length(room) != 1L || !is.numeric(room) || is.na(room)) {
    cli::cli_abort("The room must be one number, not {.val {room}}.")
  }
  out <- ifelse(projected <= room, "WITHIN", "OVER")
  names(out) <- names(projected)
  out
}

# The rows of the reads table that hold the free plan's figures, B, the room and the two projections against it. One home
# for the rows, used by scripts/record_sector_step0.R. `hosted` is sector_hosted_bytes(); `proj` is
# sector_size_projections(); `date_read` the day of the read.
sector_storage_reads <- function(cfg, hosted, proj, date_read) {
  num <- function(x) format(x, digits = 15, scientific = FALSE, trim = TRUE)
  budget <- sector_budget_bytes(cfg)
  room <- sector_room_bytes(cfg, hosted)
  vs <- sector_size_vs_room(proj, room)
  page <- sprintf("curl -sL %s (table \"Storage plans\", row \"Free user or org\")", cfg$sector_hf_storage_url)
  mk <- function(read, item, value, unit, source, status, note) {
    data.frame(read = read, item = item, value = value, unit = unit, source = source, date_read = date_read, status = status,
               note = note, stringsAsFactors = FALSE)
  }
  rbind(
    mk("hf_free_public_storage_text", "4", cfg$sector_hf_free_public_text, "text", paste0(page, ", column \"Public storage\""), "READ",
       "the page states no size for public storage; its footnote asks to use it responsibly beyond the first few gigabytes and to upgrade for substantial storage"),
    mk("hf_free_private_storage_gb", "4", num(cfg$sector_hf_free_private_gb), "GB", paste0(page, ", column \"Private storage\""), "READ",
       "the only size the free plan states; recorded once in CONFIG_SECTOR$sector_hf_free_private_gb"),
    mk("storage_budget_bytes", "4", num(budget), "bytes", "hf_free_private_storage_gb times PILOT_BYTES_PER_GB (decimal, 10^9 bytes per GB), by sector_budget_bytes()", "DERIVED",
       "B counts the whole account; B is the free plan's one stated figure used as the run's stop ceiling (the orchestrator's recommendation of 2026-12-24), not a size the host grants for public storage"),
    mk("storage_headroom_bytes", "4", num(room), "bytes", "storage_budget_bytes minus hosted_bytes_floor, by sector_room_bytes()", "DERIVED",
       "the room left for the sector; reported, not judged: B is judged at gates A, B and C against measured bytes"),
    mk("projected_bytes_production_rate", "4", num(proj[["production_rate"]]), "bytes",
       "plans/ccd_full_run.csv bytes per star times the stars of plans/ccd_slice_selection.csv, by sector_size_projections()", "DERIVED", "the plan's lower public size projection"),
    mk("projected_bytes_pilot_rate", "4", num(proj[["pilot_rate"]]), "bytes",
       "plans/actions_pilot_shards.csv bytes per star times the stars of plans/ccd_slice_selection.csv, by sector_size_projections()", "DERIVED", "the plan's higher public size projection"),
    mk("projection_production_rate_vs_headroom", "4", vs[["production_rate"]], "WITHIN or OVER", "projected_bytes_production_rate against storage_headroom_bytes, by sector_size_vs_room()", "DERIVED",
       "information for the owner, not a gate: gate 0 does not use B"),
    mk("projection_pilot_rate_vs_headroom", "4", vs[["pilot_rate"]], "WITHIN or OVER", "projected_bytes_pilot_rate against storage_headroom_bytes, by sector_size_vs_room()", "DERIVED",
       "information for the owner, not a gate: gate 0 does not use B")
  )
}

# The two job times of item 1: the pilot's median job (higher) and the job with the production detector's usable share
# in place of the pilot's (lower): the search part is re-sized, the other parts are the pilot's. Seconds.
sector_scenarios <- function(verdict, pilot_shards, full_run, shard_size) {
  job <- verdict$value[verdict$check == "job_seconds_median"]
  if (length(job) != 1L || is.na(job)) {
    cli::cli_abort("The pilot verdict has no single {.val job_seconds_median} row.")
  }
  per_star <- stats::median(pilot_shards$search_seconds / pilot_shards$n_search_ok)
  search <- stats::median(pilot_shards$search_seconds)
  share <- sum(full_run$n_usable) / sum(full_run$n_stars)
  list(higher_s = job, lower_s = job - search + per_star * share * shard_size, usable_share = share, search_seconds_per_star = per_star)
}

# Whole rounds of `jobs` at a time, each as long as one job: hours.
sector_wall_hours <- function(shards, jobs, job_seconds) {
  if (length(jobs) != 1L || is.na(jobs) || jobs < 1) {
    cli::cli_abort("The number of concurrent jobs must be at least 1, not {.val {jobs}}.")
  }
  ceiling(shards / jobs) * job_seconds / 3600
}

# ---- the held inputs ---------------------------------------------------------------------------------------------------------

# The one untracked file. state: "absent" (no file), "unreadable" (a malformed file), "ok". limit and reserve are NA when
# not recorded; limit_incomplete is TRUE when a limit was entered without its source and date (not a recorded read).
sector_read_inputs <- function(path) {
  out <- list(state = "absent", limit = NA_real_, reserve = NA_real_, limit_incomplete = FALSE)
  if (!file.exists(path)) {
    return(out)
  }
  bad <- function() {
    list(state = "unreadable", limit = NA_real_, reserve = NA_real_, limit_incomplete = FALSE)
  }
  d <- tryCatch(utils::read.csv(path, stringsAsFactors = FALSE, colClasses = "character", na.strings = character()),
                error = function(e) NULL, warning = function(w) NULL)
  if (is.null(d) || !identical(names(d), SECTOR_INPUT_FIELDS) || anyDuplicated(d$input) > 0L ||
      !all(d$input %in% c("concurrent_job_limit", "job_reserve"))) {
    return(bad())
  }
  d[] <- lapply(d, trimws)
  whole <- function(v) grepl("^[0-9]+$", v)
  out$state <- "ok"
  i <- which(d$input == "concurrent_job_limit")
  if (length(i) == 1L) {
    if (d$status[i] == "NOT READ") {
      if (nzchar(d$value[i])) return(bad())
    } else if (d$status[i] == "READ") {
      if (!whole(d$value[i])) return(bad())
      if (nzchar(d$source[i]) && nzchar(d$date_read[i])) out$limit <- as.numeric(d$value[i]) else out$limit_incomplete <- TRUE
    } else {
      return(bad())
    }
  }
  j <- which(d$input == "job_reserve")
  if (length(j) == 1L) {
    if (d$status[j] != "DECIDED" || !whole(d$value[j])) return(bad())
    if (nzchar(d$source[j]) && nzchar(d$date_read[j])) out$reserve <- as.numeric(d$value[j])
  }
  out
}

# ---- the account's plan, read with gh, and the number it maps to ---------------------------------------------------------------
# `gh api user --jq .plan.name` prints the name of the account's plan. The public table (CONFIG_SECTOR$sector_gh_plan_caps,
# one home) maps a name to the number. Neither the name nor the number is ever written to a tracked file, a message or a
# reason: the reasons below are classes with no value in them.

# What the call printed (`out`, its lines) and its exit status: the plan name, or NA with a reason class.
sector_plan_from_output <- function(out, status) {
  none <- function(why) list(name = NA_character_, reason = why)
  if (!identical(as.integer(status), 0L)) {
    return(none("gh_failed"))
  }
  out <- trimws(as.character(out))
  out <- out[nzchar(out)]
  if (length(out) != 1L || out == "null") {
    return(none("no_plan_field"))
  }
  list(name = out, reason = "ok")
}

# The concurrent-job number of a plan name, from the table `caps` (a named, positive numeric vector); the name is matched
# ignoring case and spaces. NA with a reason class for no name or a name the table does not hold.
sector_plan_job_cap <- function(name, caps) {
  if (!is.numeric(caps) || length(caps) == 0L || is.null(names(caps)) || anyNA(caps) || any(caps < 1) || anyDuplicated(names(caps)) > 0L) {
    cli::cli_abort("The plan table must be a named vector of positive numbers.")
  }
  if (is.null(name) || length(name) != 1L || is.na(name) || !nzchar(trimws(name)) || tolower(trimws(name)) == "null") {
    return(list(limit = NA_real_, reason = "no_plan_field"))
  }
  key <- tolower(trimws(name))
  if (!key %in% names(caps)) {
    return(list(limit = NA_real_, reason = "plan_name_not_in_table"))
  }
  list(limit = unname(caps[[key]]), reason = "ok")
}

# Write the concurrent_job_limit row of the untracked inputs file and keep every other row as it is. `limit` NA writes a
# NOT READ row (value empty) whose source is the reason. A malformed file is an error and is not changed; a missing file is
# created with this row only (the folder is made).
sector_record_limit <- function(path, limit, source, date_read) {
  row <- data.frame(input = "concurrent_job_limit", value = if (is.na(limit)) "" else format(limit, scientific = FALSE, trim = TRUE),
                    status = if (is.na(limit)) "NOT READ" else "READ", source = source, date_read = date_read, stringsAsFactors = FALSE)
  keep <- row[0, ]
  if (file.exists(path)) {
    if (!identical(sector_read_inputs(path)$state, "ok")) {
      cli::cli_abort("The inputs file is malformed and is not changed.")
    }
    d <- utils::read.csv(path, stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
    keep <- d[d$input != "concurrent_job_limit", , drop = FALSE]
  } else {
    dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  }
  utils::write.csv(rbind(row, keep), path, row.names = FALSE)
  invisible(path)
}

# The known held numbers by name (the usable number only when both are known and the limit is above the reserve).
sector_held_values <- function(inputs) {
  v <- numeric()
  if (!is.na(inputs$limit)) v[["concurrent_job_limit"]] <- inputs$limit
  if (!is.na(inputs$reserve)) v[["job_reserve"]] <- inputs$reserve
  if (!is.na(inputs$limit) && !is.na(inputs$reserve)) v[["usable_jobs"]] <- inputs$limit - inputs$reserve
  v
}

# "file:line" of every line of `files` (relative to `root`) where a held key is followed, within 40 characters and with no
# digit between, by its value as a whole number. A missing file is an error (the scan must not skip what it cannot read).
sector_held_leaks <- function(root, files, values) {
  hits <- character()
  if (length(values) == 0L) {
    return(hits)
  }
  for (f in files) {
    path <- file.path(root, f)
    if (!file.exists(path)) {
      cli::cli_abort("The leak scan cannot read {.file {f}}.")
    }
    lines <- tryCatch(suppressWarnings(readLines(path, warn = FALSE, encoding = "UTF-8")), error = function(e) character())
    lines <- iconv(lines, "UTF-8", "UTF-8", sub = "")
    lines <- lines[!is.na(lines)]
    for (nm in names(values)) {
      pat <- paste0("(", SECTOR_HELD_KEYS[[nm]], ")[^0-9\\n]{0,40}(?<![0-9.,])", format(values[[nm]], scientific = FALSE), "(?![0-9]|[.,][0-9])")
      hit <- which(grepl(pat, lines, perl = TRUE, ignore.case = TRUE))
      if (length(hit) > 0L) hits <- c(hits, paste0(f, ":", hit))
    }
  }
  unique(hits)
}

# ---- item 1, the reads and the pre-run gate --------------------------------------------------------------------------------------------

sector_join_classes <- function(x) paste(sort(unique(x)), collapse = "+")

# Item 1 (plan 0049): outcomes in the plan's order. INDETERMINATE when J, W or the reserve is not recorded; FAIL when the
# lower scenario's whole-sector time is above W; PASS when the higher scenario's is at most W; else the middle band is
# INDETERMINATE. J is the limit minus the reserve. The result names the outcome, a reason class (no number) and, for each
# scenario, only whether its time is at most W or above it.
sector_item1 <- function(inputs, cfg, shards, lower_s, higher_s) {
  undecided <- c("NOT_DECIDED", "NOT_DECIDED")
  res <- function(outcome, reason, cmp = undecided) {
    list(outcome = outcome, reason_class = reason, lower_vs_W = cmp[1L], higher_vs_W = cmp[2L])
  }
  if (!identical(inputs$state, "ok")) {
    return(res("INDETERMINATE", if (identical(inputs$state, "absent")) "private_input_absent" else "private_input_unreadable"))
  }
  w <- cfg$sector_wall_budget_hours
  why <- character()
  if (is.na(inputs$limit)) why <- c(why, if (isTRUE(inputs$limit_incomplete)) "limit_incomplete" else "limit_not_read")
  if (is.na(inputs$reserve)) why <- c(why, "reserve_not_recorded")
  if (is.null(w) || length(w) != 1L || !is.numeric(w) || is.na(w) || w <= 0) why <- c(why, "budget_not_recorded")
  if (length(why) == 0L && inputs$limit - inputs$reserve < 1) why <- "usable_jobs_below_one"
  if (length(why) > 0L) {
    return(res("INDETERMINATE", sector_join_classes(why)))
  }
  j <- inputs$limit - inputs$reserve
  lo <- sector_wall_hours(shards, j, lower_s)
  hi <- sector_wall_hours(shards, j, higher_s)
  cmp <- c(if (lo <= w) "AT_MOST_W" else "ABOVE_W", if (hi <= w) "AT_MOST_W" else "ABOVE_W")
  if (lo > w) {
    res("FAIL", "lower_scenario_above_W", cmp)
  } else if (hi <= w) {
    res("PASS", "ok", cmp)
  } else {
    res("INDETERMINATE", "middle_band", cmp)
  }
}

# The step-0 reads: each needs a value, a source and a date (plan 0049, the pre-run gate). A NOT READ row has no value. A
# READ_KEPT_OUT row holds its value in the untracked file, so its value must be empty here; it still needs source and date.
sector_reads_check <- function(reads) {
  absent <- setdiff(SECTOR_READ_FIELDS, names(reads))
  if (length(absent) > 0L) {
    cli::cli_abort("The reads table lacks the column{?s} {.field {absent}}.")
  }
  if (nrow(reads) == 0L) {
    return(list(outcome = "INDETERMINATE", reason_class = "no_reads"))
  }
  blank <- function(x) is.na(x) | !nzchar(trimws(x))
  kept <- reads$status %in% "READ_KEPT_OUT"
  if (any(kept & !blank(reads$value))) {
    cli::cli_abort("A READ_KEPT_OUT row must have an empty value: the number is not written to a tracked file.")
  }
  not_read <- reads$status %in% "NOT READ"
  why <- character()
  if (any(not_read)) why <- c(why, "not_read")
  incomplete <- !not_read & (blank(reads$source) | blank(reads$date_read) | (!kept & blank(reads$value)))
  if (any(incomplete)) why <- c(why, "read_incomplete")
  if (length(why) == 0L) list(outcome = "PASS", reason_class = "ok") else list(outcome = "INDETERMINATE", reason_class = sector_join_classes(why))
}

# The pre-run gate (the recorded part `gate0`; plan 0049, "Precedence for every gate"): FAIL if item 1 FAILs; else INDETERMINATE if item 1 or the reads are not
# PASS; else PASS. The reason names the parts that decided the outcome.
sector_pre_run_gate <- function(item1, reads_check) {
  parts <- list(item1, reads_check)
  for (p in parts) {
    if (!p$outcome %in% SECTOR_OUTCOMES) {
      cli::cli_abort("A part of the pre-run gate has an unknown outcome {.val {p$outcome}}.")
    }
  }
  outs <- vapply(parts, function(p) p$outcome, character(1))
  why <- vapply(parts, function(p) p$reason_class, character(1))
  if ("FAIL" %in% outs) {
    list(outcome = "FAIL", reason_class = sector_join_classes(why[outs == "FAIL"]))
  } else if ("INDETERMINATE" %in% outs) {
    list(outcome = "INDETERMINATE", reason_class = sector_join_classes(why[outs == "INDETERMINATE"]))
  } else {
    list(outcome = "PASS", reason_class = "ok")
  }
}

# The committed outcome table: outcome words, reason classes and the two comparisons with W. No number.
sector_outcome_table <- function(item1, reads_check, gate) {
  data.frame(part = c("item1_wall_time", "step0_reads", "gate0", "lower_scenario_vs_W", "higher_scenario_vs_W"),
             outcome = c(item1$outcome, reads_check$outcome, gate$outcome, item1$lower_vs_W, item1$higher_vs_W),
             reason_class = c(item1$reason_class, reads_check$reason_class, gate$reason_class, "wall_time_vs_W", "wall_time_vs_W"),
             stringsAsFactors = FALSE)
}

# Write the two tables into `dir`; refuses to overwrite either (a second recording gets a new name by the caller).
sector_write_tables <- function(reads, outcome, dir) {
  paths <- file.path(dir, c("sector_step0_reads.csv", "sector_step0_gate0.csv"))
  if (any(file.exists(paths))) {
    cli::cli_abort(c("x" = "Refusing to overwrite {.file {basename(paths[file.exists(paths)])}}.",
                     "i" = "Step 0 is recorded once; a later reading is a new, dated table."))
  }
  utils::write.csv(reads, paths[1L], row.names = FALSE)
  utils::write.csv(outcome, paths[2L], row.names = FALSE)
  paths
}
