# Is the last dashboard timing still true of the sources as they are now? (plan 0041, Step 2, revised 2026-12-12)
# A timing row records a SHA-256 hash of the dashboard sources (a SHA-256 is a 64-character fingerprint of file
# contents). The check compares the newest recorded hash with the hash of the sources now. A git commit id is not used:
# squash merges drop a branch's commit ids from main, so a recorded id can name a commit that no longer exists.
# Verdicts: FRESH (same hash), STALE (different hash), INDETERMINATE (no usable recorded hash, or nothing to compare).
# Exit codes of scripts/check_dashboard_timing_fresh.R: 0 FRESH, 1 STALE, 3 INDETERMINATE.

DASHBOARD_STALENESS_VERDICTS <- c("FRESH", "STALE", "INDETERMINATE")
DASHBOARD_HASH_PATTERN <- "^[0-9a-f]{64}$"

# The dashboard sources as git sees them: tracked files plus new files that no ignore rule covers, so render output and
# other ignored files never count. Excludes the tests, the Quarto cache, the artifact build output and .DS_Store (macOS
# Finder clutter); files listed by git but deleted on disk are dropped. Relative paths, sorted in the C locale so the
# order never depends on the machine. NA when git cannot answer (not a work tree, or git fails).
dashboard_source_files <- function(root = getwd()) {
  if (!dir.exists(file.path(root, "dashboard"))) {
    return(character())
  }
  out <- tempfile()
  on.exit(unlink(out))
  status <- system2("git", c("-C", shQuote(root), "ls-files", "-z", "--cached", "--others", "--exclude-standard",
                             "--", "dashboard"), stdout = out, stderr = FALSE)
  if (!identical(as.integer(status), 0L)) {
    return(NA_character_)
  }
  f <- readBin(out, "character", n = file.size(out))   # reads the NUL-terminated names that -z writes
  Encoding(f) <- "UTF-8"
  f <- unique(sub("^dashboard/", "", f))
  path <- file.path(root, "dashboard", f)
  skip <- grepl("^(tests|\\.quarto|_artifact|_site)/", f) | grepl("\\.quarto_ipynb$", f) |
    grepl("(^|/)\\.DS_Store$", f) | !file.exists(path) | dir.exists(path)
  sort(f[!skip], method = "radix")
}

# One hash over "relative path <tab> file hash" lines, so a rename, an added file or a changed byte all change it.
# NA when there are no sources (a hash of nothing would look like a value) or git cannot list them.
dashboard_source_hash <- function(root = getwd()) {
  f <- dashboard_source_files(root)
  if (length(f) == 0L || anyNA(f)) {
    return(NA_character_)
  }
  one <- function(p) {
    path <- file.path(root, "dashboard", p)
    digest::digest(readBin(path, "raw", n = file.size(path)), algo = "sha256", serialize = FALSE)
  }
  lines <- paste0(enc2utf8(f), "\t", vapply(f, one, character(1), USE.NAMES = FALSE), "\n")
  digest::digest(charToRaw(paste(lines, collapse = "")), algo = "sha256", serialize = FALSE)
}

indeterminate_staleness <- function(reason, recorded = NA_character_, current = NA_character_) {
  list(status = "INDETERMINATE", reason = reason, recorded = recorded, current = current)
}

# run_log: the run-log table (the CSV read with source_hash as character). current_hash: dashboard_source_hash().
dashboard_timing_staleness <- function(run_log, current_hash) {
  if (!is.character(current_hash) || length(current_hash) != 1L || is.na(current_hash) ||
      !grepl(DASHBOARD_HASH_PATTERN, current_hash)) {
    return(indeterminate_staleness(paste("there is no valid hash of the current dashboard sources to compare with",
                                       "(no sources, or git cannot list them)")))
  }
  rows <- run_log[run_log$stage %in% "dashboard" & startsWith(as.character(run_log$step), "page:"), , drop = FALSE]
  if (nrow(rows) == 0L) {
    return(indeterminate_staleness("the run log holds no dashboard page timing rows", current = current_hash))
  }
  ts <- as.character(rows$timestamp_utc)
  if (anyNA(ts) || !all(grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$", ts))) {
    return(indeterminate_staleness("a timing row has no valid timestamp, so the newest recording cannot be told",
                                   current = current_hash))
  }
  newest <- rows[ts == max(ts), , drop = FALSE]
  if (!"source_hash" %in% names(newest)) {
    return(indeterminate_staleness("the newest timing was recorded without a source hash (a log from before the column existed)",
                                   current = current_hash))
  }
  recorded <- unique(as.character(newest$source_hash))
  if (length(recorded) != 1L) {
    return(indeterminate_staleness("the newest timing batch holds more than one source hash", current = current_hash))
  }
  if (is.na(recorded) || !nzchar(recorded)) {
    return(indeterminate_staleness("the newest timing was recorded without a source hash", current = current_hash))
  }
  if (!grepl(DASHBOARD_HASH_PATTERN, recorded)) {
    return(indeterminate_staleness("the recorded source hash is not a 64-character lower-case SHA-256",
                                   recorded = recorded, current = current_hash))
  }
  status <- if (identical(recorded, current_hash)) "FRESH" else "STALE"
  reason <- if (status == "FRESH") {
    "the dashboard sources are byte-identical to those timed"
  } else {
    "the dashboard sources changed after the newest timing"
  }
  list(status = status, reason = reason, recorded = recorded, current = current_hash)
}

dashboard_staleness_exit <- function(status) {
  if (!status %in% DASHBOARD_STALENESS_VERDICTS) {
    cli::cli_abort(c("x" = "Staleness status must be FRESH, STALE or INDETERMINATE, not {.val {status}}."))
  }
  c(FRESH = 0L, STALE = 1L, INDETERMINATE = 3L)[[status]]
}
