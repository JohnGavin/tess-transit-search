# Plan 0049, GitHub #85: the manual upload of the sector dataset's card (README.md). The logic is in R/sector_card_upload.R with the Hub read and
# the upload injected, so every test here is offline: no network, no token, no child process (the script's own tests are in
# test-sector-workflow.R). A fake Hub answers, and a recorder counts the upload calls.
testthat::local_edition(3)

cu_records <- function(hosted = c(110L, NA_integer_, NA_integer_)) {
  stages <- CONFIG_SECTOR$sector_stage_keys
  data.frame(stage = stages, jobs_planned = c(110L, 436L, 1977L), jobs_hosted = hosted, stars = c(27500, NA, NA), bytes = c(2.75e9, NA, NA),
             gate = c("PASS", NA, NA), stringsAsFactors = FALSE)
}
cu_cfg <- function(repo = "someone/new-card-dataset") utils::modifyList(CONFIG_SECTOR, list(sector_hf_repo = repo))
cu_ctx <- function(records = cu_records(), cfg = cu_cfg(), tries = 3L, wait_s = 7) {
  list(cfg = cfg, sector = CONFIG_PILOT$sector, shard_size = CONFIG_CCD_FULL$shard_size, layers = SHARD_LAYERS, records = records,
       configs = s1_all_configs(), tries = tries, wait_s = wait_s)
}
# the digest of the card these settings give, computed here without the code under test
cu_sha <- function(path) digest::digest(readBin(path, "raw", n = file.size(path)), algo = "sha256", serialize = FALSE)
cu_card_sha <- function(ctx = cu_ctx()) {
  f <- withr::local_tempfile(fileext = ".md")
  writeLines(sector_card_lines(ctx$cfg, ctx$sector, ctx$shard_size, ctx$layers, ctx$records), f)
  cu_sha(f)
}
HOSTED_NONE <- list(state = "absent", sha256 = NA_character_, detail = "HTTP 404")
HOSTED_OTHER <- list(state = "found", sha256 = strrep("a", 64L), detail = "")
HOSTED_GONE <- list(state = "unreadable", sha256 = NA_character_, detail = "HTTP 503")

# a fake Hub (`hosted` is one answer, or a function of the number of the read) and a recorder of the upload calls
cu_fakes <- function(hosted = HOSTED_NONE, upload_status = 0L) {
  rec <- new.env()
  rec$reads <- 0L
  rec$read_repos <- character()
  rec$uploads <- list()
  rec$sleeps <- numeric()
  list(rec = rec,
       read_fn = function(repo) {
         rec$reads <- rec$reads + 1L
         rec$read_repos <- c(rec$read_repos, repo)
         if (is.function(hosted)) hosted(rec$reads) else hosted
       },
       upload_fn = function(path, repo, path_in_repo, message) {
         rec$uploads[[length(rec$uploads) + 1L]] <- list(basename = basename(path), repo = repo, path_in_repo = path_in_repo, message = message,
                                                         sha = cu_sha(path), text = readLines(path, warn = FALSE))
         list(status = upload_status, detail = if (upload_status == 0L) "" else "the hf program failed")
       },
       sleep_fn = function(s) rec$sleeps <- c(rec$sleeps, s))
}
cu_run <- function(phase, digest = "", ctx = cu_ctx(), fk = cu_fakes()) {
  out <- utils::capture.output(res <- sector_card_run(phase, digest, ctx, fk$read_fn, fk$upload_fn, sleep_fn = fk$sleep_fn))
  list(exit = res$exit, out = paste(out, collapse = "\n"), lines = out, rec = fk$rec)
}

# ---- the digest -------------------------------------------------------------------------------------------------------------------------
test_that("a digest is exactly 64 lower case hex characters, and the SHA-256 of a file is the known one", {
  expect_true(sector_card_digest_ok(strrep("0", 64L)))
  expect_true(sector_card_digest_ok(strrep("0123456789abcdef", 4L)))
  for (bad in list(strrep("0", 63L), strrep("0", 65L), strrep("A", 64L), strrep("g", 64L), paste0(" ", strrep("0", 63L)), paste0(strrep("0", 64L), "\n"),
                   "", NA_character_, NULL, 12L, c(strrep("0", 64L), strrep("0", 64L)))) {
    expect_false(sector_card_digest_ok(bad), info = paste(format(bad), collapse = " "))
  }
  f <- withr::local_tempfile()
  writeBin(charToRaw("abc"), f)
  expect_identical(sector_card_file_sha256(f), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
})

test_that("a stage counts as recorded only when some stage has a hosted job", {
  expect_true(sector_card_recorded(cu_records()))
  expect_false(sector_card_recorded(cu_records(hosted = rep(NA_integer_, 3L))))
  expect_true(sector_card_recorded(cu_records(hosted = c(NA, 3L, NA))))
})

# ---- the dry run ------------------------------------------------------------------------------------------------------------------------
test_that("with no digest the run is a dry run: it prints the whole card and its SHA-256, reads no Hub and uploads nothing", {
  ctx <- cu_ctx()
  r <- cu_run("build", "", ctx)
  expect_identical(r$exit, 0L, info = r$out)
  want <- sector_card_lines(ctx$cfg, ctx$sector, ctx$shard_size, ctx$layers, ctx$records)
  from <- grep("=== CARD TEXT", r$lines, fixed = TRUE)
  to <- grep("=== END OF CARD TEXT", r$lines, fixed = TRUE)
  expect_length(from, 1L)
  expect_length(to, 1L)
  expect_identical(r$lines[(from + 1L):(to - 1L)], want) # every line of the card, in order, between the two markers
  expect_match(r$out, cu_card_sha(ctx), fixed = TRUE)
  expect_match(r$out, "DRY RUN", fixed = TRUE)
  expect_match(r$out, "nothing was uploaded", fixed = TRUE)
  expect_false(grepl("WOULD BE REFUSED", r$out, fixed = TRUE)) # a recorded stage and a good dataset: nothing to refuse
  expect_identical(r$rec$reads, 0L)
  expect_length(r$rec$uploads, 0L)
})

test_that("the dry run of a card that could not be uploaded still prints it and says the upload would be refused, with the reason", {
  none <- cu_run("build", "", cu_ctx(records = cu_records(hosted = rep(NA_integer_, 3L))))
  expect_identical(none$exit, 0L, info = none$out)
  expect_match(none$out, "pretty_name:", fixed = TRUE)
  expect_match(none$out, "UPLOAD WOULD BE REFUSED", fixed = TRUE)
  expect_match(none$out, "no stage has been recorded", fixed = TRUE)
  expect_match(none$out, cu_card_sha(cu_ctx(records = cu_records(hosted = rep(NA_integer_, 3L)))), fixed = TRUE)
  empty <- cu_run("build", "", cu_ctx(cfg = cu_cfg("")))
  expect_identical(empty$exit, 0L, info = empty$out)
  expect_match(empty$out, "UPLOAD WOULD BE REFUSED", fixed = TRUE)
  expect_match(empty$out, "not set", fixed = TRUE)
  prod <- cu_run("build", "", cu_ctx(cfg = cu_cfg(CONFIG_PILOT$pilot_hf_repo)))
  expect_identical(prod$exit, 0L, info = prod$out)
  expect_match(prod$out, "UPLOAD WOULD BE REFUSED", fixed = TRUE)
  expect_match(prod$out, "production or pilot", fixed = TRUE)
  for (x in list(none, empty, prod)) {
    expect_identical(x$rec$reads, 0L)
    expect_length(x$rec$uploads, 0L)
  }
})

# ---- a digest that is not the card's ----------------------------------------------------------------------------------------------------
test_that("a malformed digest is a usage error (exit 2) in every phase, before the Hub is read or anything is built", {
  for (bad in c(strrep("A", 64L), strrep("0", 63L), strrep("0", 65L), "not-a-digest", paste0("sha256:", strrep("0", 64L)))) {
    for (phase in c("build", "upload", "readback")) {
      r <- cu_run(phase, bad)
      expect_identical(r$exit, 2L, info = paste(phase, bad))
      expect_identical(r$rec$reads, 0L, info = paste(phase, bad))
      expect_length(r$rec$uploads, 0L)
    }
  }
})

test_that("the upload and the read back need a digest (exit 2); an unknown phase is exit 2", {
  for (phase in c("upload", "readback")) {
    r <- cu_run(phase, "")
    expect_identical(r$exit, 2L, info = phase)
    expect_identical(r$rec$reads, 0L)
    expect_length(r$rec$uploads, 0L)
  }
  expect_identical(cu_run("other", strrep("0", 64L))$exit, 2L)
  expect_identical(cu_run("", "")$exit, 2L)
})

test_that("a well-formed digest that is not the card's text is exit 1 naming both digests, and uploads nothing", {
  ctx <- cu_ctx()
  wrong <- strrep("0", 64L)
  for (phase in c("build", "upload")) {
    r <- cu_run(phase, wrong, ctx)
    expect_identical(r$exit, 1L, info = paste(phase, r$out))
    expect_match(r$out, wrong, fixed = TRUE)
    expect_match(r$out, cu_card_sha(ctx), fixed = TRUE)
    expect_match(r$out, "nothing was uploaded", fixed = TRUE)
    expect_length(r$rec$uploads, 0L)
  }
  expect_identical(cu_run("upload", wrong, ctx)$rec$reads, 0L) # the text is checked before the Hub is asked
})

test_that("the digest follows the text: another record gives another card, so the old digest no longer approves it", {
  old <- cu_card_sha(cu_ctx())
  moved <- cu_ctx(records = cu_records(hosted = c(110L, 5L, NA)))
  expect_false(identical(old, cu_card_sha(moved)))
  r <- cu_run("upload", old, moved)
  expect_identical(r$exit, 1L, info = r$out)
  expect_length(r$rec$uploads, 0L)
})

test_that("build with the right digest passes (exit 0) and says it matches, without reading the Hub or uploading", {
  ctx <- cu_ctx()
  r <- cu_run("build", cu_card_sha(ctx), ctx)
  expect_identical(r$exit, 0L, info = r$out)
  expect_match(r$out, "matches", fixed = TRUE)
  expect_false(grepl("DRY RUN", r$out, fixed = TRUE))
  expect_identical(r$rec$reads, 0L)
  expect_length(r$rec$uploads, 0L)
})

# ---- the refusals -----------------------------------------------------------------------------------------------------------------------
test_that("with a digest and no recorded stage the run is refused (exit 3) with the reason, and nothing is read or uploaded", {
  ctx <- cu_ctx(records = cu_records(hosted = rep(NA_integer_, 3L)))
  for (phase in c("build", "upload")) {
    r <- cu_run(phase, cu_card_sha(ctx), ctx)
    expect_identical(r$exit, 3L, info = paste(phase, r$out))
    expect_match(r$out, "REFUSE", fixed = TRUE)
    expect_match(r$out, "no stage has been recorded", fixed = TRUE)
    expect_identical(r$rec$reads, 0L)
    expect_length(r$rec$uploads, 0L)
  }
})

test_that("an empty, malformed or production target dataset is refused (exit 3) in every phase, before any request", {
  for (repo in list("", "no-slash", CONFIG_PILOT$pilot_hf_repo, CONFIG$hf_repo)) {
    ctx <- cu_ctx(cfg = cu_cfg(repo))
    for (phase in c("build", "upload", "readback")) {
      r <- cu_run(phase, strrep("1", 64L), ctx)
      expect_identical(r$exit, 3L, info = paste(phase, repo, r$out))
      expect_match(r$out, "REFUSE", fixed = TRUE)
      expect_identical(r$rec$reads, 0L, info = paste(phase, repo))
      expect_length(r$rec$uploads, 0L)
    }
  }
  expect_match(cu_run("upload", strrep("1", 64L), cu_ctx(cfg = cu_cfg("")))$out, "not set", fixed = TRUE)
  expect_match(cu_run("upload", strrep("1", 64L), cu_ctx(cfg = cu_cfg(CONFIG_PILOT$pilot_hf_repo)))$out, "production or pilot", fixed = TRUE)
})

test_that("the target check names the production datasets of every config and lets the sector's own dataset pass", {
  cfgs <- s1_all_configs()
  expect_true(sector_card_target_check(cu_cfg("someone/new-card-dataset"), cfgs)$ok)
  expect_false(sector_card_target_check(cu_cfg(CONFIG_PILOT$pilot_hf_repo), cfgs)$ok)
  expect_false(sector_card_target_check(cu_cfg(""), cfgs)$ok)
  expect_false(sector_card_target_check(cu_cfg(NA_character_), cfgs)$ok)
  expect_true(sector_card_target_check(CONFIG_SECTOR, cfgs)$ok) # the live name is not a production name
})

# ---- the upload -------------------------------------------------------------------------------------------------------------------------
test_that("the right digest uploads exactly one file, README.md, to the sector dataset, and the file is the approved text", {
  ctx <- cu_ctx()
  sha <- cu_card_sha(ctx)
  fk <- cu_fakes(HOSTED_NONE)
  r <- cu_run("upload", sha, ctx, fk)
  expect_identical(r$exit, 0L, info = r$out)
  expect_length(r$rec$uploads, 1L)
  up <- r$rec$uploads[[1L]]
  expect_identical(up$path_in_repo, "README.md")
  expect_identical(up$basename, "README.md")
  expect_identical(up$repo, ctx$cfg$sector_hf_repo)
  expect_identical(up$sha, sha)
  expect_identical(up$text, sector_card_lines(ctx$cfg, ctx$sector, ctx$shard_size, ctx$layers, ctx$records))
  expect_true(nzchar(up$message))
  expect_identical(r$rec$read_repos, ctx$cfg$sector_hf_repo) # the Hub was read once, for the same dataset, before the upload
  expect_match(r$out, "none (HTTP 404)", fixed = TRUE) # no earlier README.md: said so
})

test_that("an earlier README.md is replaced after its SHA-256 is printed", {
  ctx <- cu_ctx()
  r <- cu_run("upload", cu_card_sha(ctx), ctx, cu_fakes(HOSTED_OTHER))
  expect_identical(r$exit, 0L, info = r$out)
  expect_length(r$rec$uploads, 1L)
  expect_match(r$out, HOSTED_OTHER$sha256, fixed = TRUE)
  at_hosted <- regexpr(HOSTED_OTHER$sha256, r$out, fixed = TRUE)[[1L]]
  at_done <- regexpr("UPLOADED", r$out, fixed = TRUE)[[1L]]
  expect_gt(at_done, at_hosted) # the hosted digest is printed before the upload is reported
})

test_that("a hosted README.md that already equals the card is left alone (exit 0, nothing uploaded)", {
  ctx <- cu_ctx()
  sha <- cu_card_sha(ctx)
  r <- cu_run("upload", sha, ctx, cu_fakes(list(state = "found", sha256 = sha, detail = "")))
  expect_identical(r$exit, 0L, info = r$out)
  expect_length(r$rec$uploads, 0L)
  expect_match(r$out, "already equals", fixed = TRUE)
})

test_that("a Hub that cannot be read is exit 3 after the tries, with the waits between them, and nothing is uploaded", {
  ctx <- cu_ctx(tries = 4L, wait_s = 7)
  r <- cu_run("upload", cu_card_sha(ctx), ctx, cu_fakes(HOSTED_GONE))
  expect_identical(r$exit, 3L, info = r$out)
  expect_identical(r$rec$reads, 4L)
  expect_identical(r$rec$sleeps, rep(7, 3L))
  expect_length(r$rec$uploads, 0L)
  expect_match(r$out, "could not be read", fixed = TRUE)
  expect_match(r$out, "HTTP 503", fixed = TRUE)
})

test_that("a Hub that fails once and then answers is read again, and the upload goes ahead", {
  ctx <- cu_ctx()
  fk <- cu_fakes(function(i) if (i == 1L) HOSTED_GONE else HOSTED_NONE)
  r <- cu_run("upload", cu_card_sha(ctx), ctx, fk)
  expect_identical(r$exit, 0L, info = r$out)
  expect_identical(r$rec$reads, 2L)
  expect_length(r$rec$uploads, 1L)
})

test_that("a failed upload is exit 1 and says so", {
  ctx <- cu_ctx()
  r <- cu_run("upload", cu_card_sha(ctx), ctx, cu_fakes(HOSTED_NONE, upload_status = 1L))
  expect_identical(r$exit, 1L, info = r$out)
  expect_length(r$rec$uploads, 1L)
  expect_match(r$out, "upload failed", fixed = TRUE)
  expect_false(grepl("UPLOADED", r$out, fixed = TRUE))
})

test_that("a card with private text cannot be built, so nothing is printed as uploadable or uploaded (exit 1)", {
  bad <- cu_cfg()
  bad$sector_gh_repo <- paste0("/Users/", "someone/x")
  for (phase in c("build", "upload")) {
    r <- cu_run(phase, if (phase == "upload") strrep("2", 64L) else "", cu_ctx(cfg = bad))
    expect_identical(r$exit, 1L, info = paste(phase, r$out))
    expect_length(r$rec$uploads, 0L)
  }
})

# ---- the read back ----------------------------------------------------------------------------------------------------------------------
test_that("the read back is 0 when the hosted README.md equals the approved digest, on the first read", {
  sha <- strrep("3", 64L)
  r <- cu_run("readback", sha, cu_ctx(), cu_fakes(list(state = "found", sha256 = sha, detail = "")))
  expect_identical(r$exit, 0L, info = r$out)
  expect_identical(r$rec$reads, 1L)
  expect_length(r$rec$sleeps, 0L)
  expect_length(r$rec$uploads, 0L)
})

test_that("the read back is 1 when the hosted README.md stays different, naming both digests, after the tries", {
  sha <- strrep("3", 64L)
  ctx <- cu_ctx(tries = 3L, wait_s = 5)
  r <- cu_run("readback", sha, ctx, cu_fakes(HOSTED_OTHER))
  expect_identical(r$exit, 1L, info = r$out)
  expect_identical(r$rec$reads, 3L)
  expect_identical(r$rec$sleeps, rep(5, 2L))
  expect_match(r$out, sha, fixed = TRUE)
  expect_match(r$out, HOSTED_OTHER$sha256, fixed = TRUE)
  expect_length(r$rec$uploads, 0L)
})

test_that("the read back waits out a stale copy: different at first, equal on a later read, is 0", {
  sha <- strrep("3", 64L)
  fk <- cu_fakes(function(i) if (i < 3L) HOSTED_OTHER else list(state = "found", sha256 = sha, detail = ""))
  r <- cu_run("readback", sha, cu_ctx(tries = 5L), fk)
  expect_identical(r$exit, 0L, info = r$out)
  expect_identical(r$rec$reads, 3L)
})

test_that("the read back is 3 when the Hub never answers, and 1 when the file is absent after the upload", {
  sha <- strrep("3", 64L)
  gone <- cu_run("readback", sha, cu_ctx(tries = 3L), cu_fakes(HOSTED_GONE))
  expect_identical(gone$exit, 3L, info = gone$out)
  expect_match(gone$out, "could not be read", fixed = TRUE)
  none <- cu_run("readback", sha, cu_ctx(tries = 3L), cu_fakes(HOSTED_NONE))
  expect_identical(none$exit, 1L, info = none$out)
  expect_match(none$out, "no README.md", fixed = TRUE)
})

test_that("the read back needs no recorded stage: it checks what was hosted against the digest it was given", {
  sha <- strrep("3", 64L)
  ctx <- cu_ctx(records = cu_records(hosted = rep(NA_integer_, 3L)))
  expect_identical(cu_run("readback", sha, ctx, cu_fakes(list(state = "found", sha256 = sha, detail = "")))$exit, 0L)
})

# ---- the Hub read and the upload command ------------------------------------------------------------------------------------------------
test_that("the Hub read hashes the bytes it gets: 200 is found, 404 is absent, any other status or a failure is unreadable", {
  seen <- character()
  get <- function(status, body = charToRaw("abc")) {
    function(url) {
      seen <<- c(seen, url)
      list(status = status, content = body)
    }
  }
  a <- sector_card_hosted_read("owner/name", get(200L))
  expect_identical(a$state, "found")
  expect_identical(a$sha256, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
  expect_match(seen, "owner/name", fixed = TRUE)
  expect_match(seen, "/resolve/main/README.md", fixed = TRUE)
  expect_identical(sector_card_hosted_read("owner/name", get(404L, raw()))$state, "absent")
  for (code in c(401L, 403L, 429L, 500L, 503L)) {
    r <- sector_card_hosted_read("owner/name", get(code, raw()))
    expect_identical(r$state, "unreadable", info = code)
    expect_match(r$detail, paste("HTTP", code), fixed = TRUE)
  }
  err <- sector_card_hosted_read("owner/name", function(url) stop("no route to host"))
  expect_identical(err$state, "unreadable")
  expect_match(err$detail, "no route to host", fixed = TRUE)
  odd <- sector_card_hosted_read("owner/name", function(url) "not a list")
  expect_identical(odd$state, "unreadable")
})

test_that("the Hub read is anonymous: nothing in it reads or sends a token", {
  src <- paste(c(deparse(sector_card_hosted_read), readLines(file.path(project_root, "R", "sector_card_upload.R"), warn = FALSE)), collapse = "\n")
  body <- paste(deparse(sector_card_hosted_read), collapse = "\n")
  expect_false(grepl("Sys.getenv|Sys.setenv|TOKEN|Authorization|Bearer", body, ignore.case = TRUE))
  expect_false(grepl("Authorization|Bearer", src))
})

test_that("the upload command is one hf call for one file, inside the hf shell, and holds no token", {
  cmd <- sector_card_hf_command("owner/name", "/tmp/x/README.md", "Update the dataset card", "nix/pilot-hf.nix")
  expect_identical(cmd$command, "nix-shell")
  expect_identical(cmd$args[1L], "nix/pilot-hf.nix")
  expect_identical(cmd$args[2L], "--run")
  inner <- cmd$args[3L]
  expect_match(inner, "hf upload", fixed = TRUE)
  expect_match(inner, "owner/name", fixed = TRUE)
  expect_match(inner, "--repo-type dataset", fixed = TRUE)
  expect_match(inner, "README.md", fixed = TRUE)
  expect_equal(lengths(regmatches(inner, gregexpr("hf upload", inner, fixed = TRUE))), 1L)
  expect_false(any(grepl("token", c(cmd$command, cmd$args), ignore.case = TRUE)))
  expect_false(grepl("--include|--delete|--exclude|--create-pr", inner)) # one file, no deletion pattern
})

test_that("the upload function runs that command with the inherited environment and reports its status", {
  seen <- NULL
  runner <- function(command, args, env, error_on_status, timeout) {
    seen <<- list(command = command, args = args, env = env, timeout = timeout)
    list(status = 0L, stdout = "ok", stderr = "")
  }
  f <- sector_card_upload_fn("nix/pilot-hf.nix", runner = runner, timeout = 99)
  res <- f("/tmp/x/README.md", "owner/name", "README.md", "msg")
  expect_identical(res$status, 0L)
  expect_identical(seen$command, "nix-shell")
  expect_identical(seen$env, "current") # the token, if any, comes from the process environment and is not in the command or here
  expect_identical(seen$timeout, 99)
  bad <- sector_card_upload_fn("nix/pilot-hf.nix", runner = function(...) list(status = 1L, stdout = "", stderr = "boom"))
  expect_identical(bad("/tmp/x/README.md", "owner/name", "README.md", "msg")$status, 1L)
  expect_error(f("/tmp/x/other.md", "owner/name", "README.md", "msg"), "README.md") # only the one file name is ever written
  expect_error(f("/tmp/x/README.md", "owner/name", "dir/README.md", "msg"), "README.md")
})
