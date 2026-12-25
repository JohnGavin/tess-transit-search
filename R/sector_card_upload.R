# Plan 0049 (GitHub #85): the manual upload of the sector dataset's card (README.md). R/sector_card.R builds the text and uploads nothing;
# this file is the one route by which that text reaches the Hub, and it is started by hand only (the `dataset_card` choice of the
# workflow's stage input, scripts/upload_sector_card.R). Three phases, all through sector_card_run():
#   build     with no digest: a DRY RUN. It builds the card, prints the whole text and its SHA-256, and uploads nothing. With a digest it
#             builds the card and checks that the text has exactly that SHA-256.
#   upload    needs a digest. It uploads only when the freshly built text has exactly that SHA-256, so the approval is of the text and not
#             of whatever the code builds later. It writes ONE file, README.md at the root of the sector dataset, replacing an earlier
#             README.md (the Hub keeps the history) after printing the SHA-256 of the hosted one; it leaves an equal one alone.
#   readback  needs a digest. It reads the hosted README.md back, anonymously, and compares its SHA-256 with the digest.
# Refusals (exit 3, the reason printed, nothing read or written): the target dataset is empty, malformed or a production or pilot dataset,
# or no stage has been recorded in plans/ (the card would show every stage as "not yet recorded" although shards may be hosted). The dry run still prints the text
# and says an upload would be refused. Exit codes: 0 pass, 1 fail (a wrong digest, a failed upload, a different hosted copy, a card that
# cannot be built), 2 usage (a malformed or missing digest, an unknown phase), 3 could not decide (a refusal, a Hub that cannot be read).
# No function here reads CONFIG, the environment or a token: settings arrive in `ctx`, the Hub read and the upload are arguments (the tests
# use fakes), and the `hf` program reads HF_TOKEN itself from the environment it inherits. The Hub read sends no token.

SECTOR_CARD_STAGE <- "dataset_card" # the fourth choice of the workflow's stage input; NOT one of CONFIG_SECTOR$sector_stage_keys
SECTOR_CARD_FILE <- "README.md" # the one file that is ever written, at the root of the dataset
SECTOR_CARD_PHASES <- c("build", "upload", "readback")
SECTOR_CARD_COMMIT_MESSAGE <- "Update the dataset card (README.md)"

# ---- the digest and the settings ---------------------------------------------------------------------------------------------------------

# TRUE for one string of exactly 64 lower case hexadecimal characters.
sector_card_digest_ok <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) && nchar(x) == 64L && !grepl("[^0-9a-f]", x)
}

# The SHA-256 of the bytes of a file.
sector_card_file_sha256 <- function(path) {
  digest::digest(readBin(path, "raw", n = file.size(path)), algo = "sha256", serialize = FALSE)
}

# TRUE when some stage has a hosted job in the committed tables (the records of sector_card_records()).
sector_card_recorded <- function(records) {
  if (!is.data.frame(records) || !"jobs_hosted" %in% names(records)) {
    cli::cli_abort("The stage records need the column {.field jobs_hosted}.")
  }
  any(!is.na(records$jobs_hosted))
}

# Whether the card may go to `cfg$sector_hf_repo`: list(ok, reason). The target is the sector's own dataset only: not empty, owner/name,
# and not one of the production or pilot datasets of any config (`configs`).
sector_card_target_check <- function(cfg, configs) {
  repo <- cfg[["sector_hf_repo"]]
  if (is.null(repo) || !is.character(repo) || length(repo) != 1L || is.na(repo) || !nzchar(repo)) {
    return(list(ok = FALSE, reason = "the sector dataset is not set: the owner creates it and its name goes in config.R"))
  }
  if (!grepl("^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", repo)) {
    return(list(ok = FALSE, reason = "the sector dataset name is not owner/name"))
  }
  if (repo %in% sector_production_repos(configs)) {
    return(list(ok = FALSE, reason = paste0("the sector dataset is a production or pilot dataset: ", repo)))
  }
  list(ok = TRUE, reason = "")
}

# ---- the Hub read and the upload ------------------------------------------------------------------------------------------------------------

# One anonymous GET: list(status, content) with the body as raw bytes. No token, no header that carries one; a cache is not trusted.
sector_card_http_get <- function(url) {
  h <- curl::new_handle(followlocation = TRUE, connecttimeout = 30, timeout = 60)
  curl::handle_setheaders(h, "Cache-Control" = "no-cache")
  r <- curl::curl_fetch_memory(url, h)
  list(status = as.integer(r$status_code), content = r$content)
}

# The hosted README.md of `repo` as list(state, sha256, detail): "found" (HTTP 200, with the SHA-256 of the bytes), "absent" (HTTP 404) or
# "unreadable" (any other status, a failed request or an odd answer; `detail` says which). The dataset is public, so nothing is sent.
sector_card_hosted_read <- function(repo, get_fn = sector_card_http_get) {
  url <- paste0("https://huggingface.co/datasets/", repo, "/resolve/main/", SECTOR_CARD_FILE)
  got <- tryCatch(list(answer = get_fn(url)), error = function(e) list(failure = conditionMessage(e)))
  if (!is.null(got$failure)) {
    return(list(state = "unreadable", sha256 = NA_character_, detail = pilot_short(got$failure)))
  }
  ans <- got$answer
  code <- if (is.list(ans) && is.numeric(ans$status) && length(ans$status) == 1L && !is.na(ans$status)) as.integer(ans$status) else NA_integer_
  if (is.na(code)) {
    return(list(state = "unreadable", sha256 = NA_character_, detail = "no HTTP status in the answer"))
  }
  if (code == 404L) {
    return(list(state = "absent", sha256 = NA_character_, detail = "HTTP 404"))
  }
  if (code != 200L || !is.raw(ans$content)) {
    return(list(state = "unreadable", sha256 = NA_character_, detail = paste0("HTTP ", code)))
  }
  list(state = "found", sha256 = digest::digest(ans$content, algo = "sha256", serialize = FALSE), detail = "HTTP 200")
}

# The command of one `hf upload` of one local file to the same name at the root of the dataset, inside the shell that provides `hf`. The
# token is in neither: `hf` reads HF_TOKEN from the environment it inherits.
sector_card_hf_command <- function(repo, file, message, hf_nix) {
  inner <- paste("hf upload", shQuote(repo), shQuote(file), SECTOR_CARD_FILE, "--repo-type dataset", "--commit-message", shQuote(message))
  list(command = "nix-shell", args = c(hf_nix, "--run", inner))
}

# upload_fn(path, repo, path_in_repo, message) for sector_card_run(): runs that command and returns list(status, detail). It refuses (an
# error) any local file or repository path that is not README.md, so no other file can be written through it. `runner` is processx::run in
# the script and a recorder in tests.
sector_card_upload_fn <- function(hf_nix, runner = processx::run, timeout = 600) {
  function(path, repo, path_in_repo, message) {
    if (!identical(basename(path), SECTOR_CARD_FILE) || !identical(path_in_repo, SECTOR_CARD_FILE)) {
      cli::cli_abort(c("x" = "Only {.file {SECTOR_CARD_FILE}} is ever uploaded, at the root of the dataset.",
                       "i" = "Asked: {.file {basename(path)}} to {.file {path_in_repo}}."))
    }
    cmd <- sector_card_hf_command(repo, path, message, hf_nix)
    r <- runner(cmd$command, cmd$args, env = "current", error_on_status = FALSE, timeout = timeout)
    status <- if (is.numeric(r$status) && length(r$status) == 1L && !is.na(r$status)) as.integer(r$status) else 1L # a timeout has no status
    list(status = status, detail = ccd_search_safe_message(gsub("\n", " ", paste(r$stderr, collapse = " "))))
  }
}

# ---- the run ------------------------------------------------------------------------------------------------------------------------------------

# Reads the hosted README.md up to `tries` times, `wait_s` seconds apart, until `done(answer)` is TRUE. Returns list(answer = the last
# answer that was not "unreadable" (NULL when every read failed), last = the last answer, done).
sector_card_read_until <- function(repo, read_fn, tries, wait_s, sleep_fn, done) {
  answered <- NULL
  last <- NULL
  for (i in seq_len(tries)) {
    last <- read_fn(repo)
    if (!(is.list(last) && is.character(last$state) && length(last$state) == 1L && last$state %in% c("found", "absent", "unreadable"))) {
      last <- list(state = "unreadable", sha256 = NA_character_, detail = "the Hub function returned something unexpected")
    }
    if (!identical(last$state, "unreadable")) answered <- last
    if (isTRUE(done(last))) {
      return(list(answer = last, last = last, done = TRUE))
    }
    if (i < tries) sleep_fn(wait_s)
  }
  list(answer = answered, last = last, done = FALSE)
}

# One run of one phase. `ctx` holds cfg (CONFIG_SECTOR-like), sector, shard_size, layers (SHARD_LAYERS), records (sector_card_records()),
# configs (every CONFIG* list, for the production datasets), tries and wait_s (the Hub read). `digest` is the approved SHA-256 ("" for none).
# `read_fn(repo)` is sector_card_hosted_read() or a fake, `upload_fn` is sector_card_upload_fn() or a fake. Prints what it did; returns
# list(exit) with the exit codes above.
sector_card_run <- function(phase, digest, ctx, read_fn, upload_fn, sleep_fn = Sys.sleep) {
  say <- function(...) cat(..., "\n", sep = "")
  done <- function(exit) list(exit = exit)
  usage <- function(msg) {
    say("usage: ", msg)
    done(2L)
  }
  refuse <- function(reasons) {
    for (r in reasons) say("REFUSE: ", r)
    say("nothing was read from the Hub or uploaded")
    done(3L)
  }
  if (!is.character(phase) || length(phase) != 1L || is.na(phase) || !phase %in% SECTOR_CARD_PHASES) {
    return(usage(paste0("the phase is one of ", paste(SECTOR_CARD_PHASES, collapse = ", "))))
  }
  if (!is.character(digest) || length(digest) != 1L || is.na(digest)) {
    return(usage("the digest is one string"))
  }
  if (nzchar(digest) && !sector_card_digest_ok(digest)) {
    return(usage("the digest is the SHA-256 of the card: exactly 64 lower case hexadecimal characters"))
  }
  if (phase != "build" && !nzchar(digest)) {
    return(usage(paste0("the ", phase, " phase needs the digest of the card (run the build phase first, and give the digest it prints)")))
  }
  target <- sector_card_target_check(ctx$cfg, ctx$configs)
  repo <- ctx$cfg[["sector_hf_repo"]]

  if (identical(phase, "readback")) {
    if (!target$ok) {
      return(refuse(target$reason))
    }
    got <- sector_card_read_until(repo, read_fn, ctx$tries, ctx$wait_s, sleep_fn,
                                  function(a) identical(a$state, "found") && identical(a$sha256, digest))
    if (got$done) {
      say("READBACK: the hosted ", SECTOR_CARD_FILE, " of ", repo, " has SHA-256 ", digest, ", equal to the approved digest")
      return(done(0L))
    }
    if (is.null(got$answer)) {
      say("INDETERMINATE: the hosted ", SECTOR_CARD_FILE, " could not be read (", got$last$detail, ")")
      return(done(3L))
    }
    if (identical(got$answer$state, "absent")) {
      say("FAIL: the dataset has no ", SECTOR_CARD_FILE, " (HTTP 404); the approved digest is ", digest)
    } else {
      say("FAIL: the hosted ", SECTOR_CARD_FILE, " has SHA-256 ", got$answer$sha256, ", not the approved digest ", digest)
    }
    return(done(1L))
  }

  dry <- identical(phase, "build") && !nzchar(digest)
  reasons <- c(if (!target$ok) target$reason,
               if (!sector_card_recorded(ctx$records)) "no stage has been recorded in plans/, so the card would show every stage as \"not yet recorded\" although shards may be hosted")
  if (!dry && length(reasons) > 0L) {
    return(refuse(reasons))
  }

  dir <- tempfile("sector-card-")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  card <- tryCatch({
    lines <- sector_card_lines(ctx$cfg, ctx$sector, ctx$shard_size, ctx$layers, ctx$records)
    path <- sector_card_write(file.path(dir, SECTOR_CARD_FILE), lines)
    list(path = path, text = readLines(path, warn = FALSE), sha256 = sector_card_file_sha256(path))
  }, error = function(e) {
    say("FAIL: the card could not be built: ", gsub("\\s+", " ", conditionMessage(e)))
    NULL
  })
  if (is.null(card)) {
    return(done(1L))
  }
  if (identical(phase, "build")) {
    say("=== CARD TEXT (", SECTOR_CARD_FILE, ") ===")
    for (l in card$text) say(l)
    say("=== END OF CARD TEXT ===")
  }
  say("CARD SHA-256: ", card$sha256)
  if (dry) {
    say("DRY RUN: nothing was uploaded and no token was used. To upload exactly this text, dispatch again with card_sha256 set to ", card$sha256, ".")
    for (r in reasons) say("UPLOAD WOULD BE REFUSED (exit 3): ", r)
    return(done(0L))
  }
  if (!identical(card$sha256, digest)) {
    say("FAIL: the card built now has SHA-256 ", card$sha256, ", not the approved digest ", digest, ": nothing was uploaded")
    return(done(1L))
  }
  if (identical(phase, "build")) {
    say("the card matches the approved digest")
    return(done(0L))
  }

  # upload: the Hub's current README.md first, so a replacement is never silent
  hosted <- sector_card_read_until(repo, read_fn, ctx$tries, ctx$wait_s, sleep_fn, function(a) !identical(a$state, "unreadable"))
  if (!hosted$done) {
    say("INDETERMINATE: the hosted ", SECTOR_CARD_FILE, " could not be read (", hosted$last$detail, "): nothing was uploaded")
    return(done(3L))
  }
  if (identical(hosted$answer$state, "absent")) {
    say("HOSTED ", SECTOR_CARD_FILE, ": none (HTTP 404), so nothing is replaced")
  } else if (identical(hosted$answer$sha256, card$sha256)) {
    say("HOSTED ", SECTOR_CARD_FILE, " SHA-256 ", hosted$answer$sha256, " already equals the card: nothing was uploaded")
    return(done(0L))
  } else {
    say("HOSTED ", SECTOR_CARD_FILE, " SHA-256 (about to be replaced): ", hosted$answer$sha256)
  }
  up <- tryCatch(upload_fn(card$path, repo, SECTOR_CARD_FILE, SECTOR_CARD_COMMIT_MESSAGE),
                 error = function(e) list(status = 1L, detail = ccd_search_safe_message(gsub("\\s+", " ", conditionMessage(e)))))
  if (!identical(as.integer(up$status), 0L)) {
    say("FAIL: the upload failed (status ", up$status, "): ", up$detail)
    return(done(1L))
  }
  say("UPLOADED ", SECTOR_CARD_FILE, " to ", repo, " (SHA-256 ", card$sha256, "); the read back is the next step")
  done(0L)
}
