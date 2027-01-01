# Step 1 of plan 0049 (GitHub #85): the workflow wiring of the sector stages and its scripts. Offline: the workflow file is parsed and never
# started, the scripts are run only on paths that need no network (usage errors, and the refusal while the dataset name is empty).
testthat::local_edition(3)

wf_path <- function() file.path(project_root, ".github", "workflows", "sector-run.yml")
read_wf <- function() yaml::read_yaml(wf_path())
pilot_wf <- function() yaml::read_yaml(file.path(project_root, ".github", "workflows", "shard-pilot.yml"))

# Every child process gets a wall-clock limit (seconds), so a future mistake fails fast instead of hanging.
SECTOR_TEST_TIMEOUT_S <- 180

# The status and the text of a child process; a run cut off by the timeout is status 124.
s1_child_result <- function(out) {
  st <- attr(out, "status")
  list(status = if (is.null(st)) 0L else st, out = paste(out, collapse = "\n"))
}

# Run a script that cannot reach the network on any path (a usage error, the cache check). The three guarded scripts are refused here:
# they go only through run_refusing_script().
SECTOR_GUARDED_SCRIPTS <- c("sector_shard.R", "sector_preflight.R", "upload_sector_card.R", "upload_star_index.R", "time_star_index.R", "time_per_star_read.R")
run_script <- function(script, args = character(), env = character()) {
  if (script %in% SECTOR_GUARDED_SCRIPTS) {
    stop("run ", script, " only through run_refusing_script(): it runs a copy of the project with the dataset name forced empty", call. = FALSE)
  }
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
                                  c("--vanilla", shQuote(file.path(project_root, "scripts", script)), args),
                                  stdout = TRUE, stderr = TRUE, env = env, timeout = SECTOR_TEST_TIMEOUT_S))
  s1_child_result(out)
}

# Every variable a script could read a token from, set blank for the child process.
sector_blank_env <- function() {
  paste0(c("HF_TOKEN", "HUGGING_FACE_HUB_TOKEN", "HUGGINGFACE_HUB_TOKEN", "ASTRO_SECTOR_HF_TOKEN", "ASTRO_PILOT_HF_TOKEN",
           "GITHUB_TOKEN", "GH_TOKEN"), "=")
}

# A copy of the project the guarded scripts can run in: scripts/, R/, the selection table and a config.R whose LAST word on the dataset name
# is the empty string. The live config.R is only read, never changed; `live_name` (a made-up name, for the test of this very property) is
# put in the copy before the forced empty name. Returns the folder; the caller removes it.
sector_safe_project <- function(live_name = NULL) {
  root <- tempfile("sector-safe-")
  dir.create(file.path(root, "plans"), recursive = TRUE)
  file.copy(file.path(project_root, "scripts"), root, recursive = TRUE)
  file.copy(file.path(project_root, "R"), root, recursive = TRUE)
  file.copy(file.path(project_root, "plans", "ccd_slice_selection.csv"), file.path(root, "plans"))
  cfg <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  if (!is.null(live_name)) cfg <- c(cfg, paste0("CONFIG_SECTOR$sector_hf_repo <- \"", live_name, "\""))
  writeLines(c(cfg, 'CONFIG_SECTOR$sector_hf_repo <- "" # the refusal tests only: the guard must refuse whatever the live config holds'),
             file.path(root, "config.R"))
  root
}

# The only way a test starts sector_shard.R or sector_preflight.R: in a copy of the project with the dataset name forced empty, tokens
# blank and a timeout, so the guard refuses (exit 3) before any request or write whatever the live config.R holds. Usage errors (exit 2)
# return before the guard and are unchanged.
run_refusing_script <- function(script, args = character(), env = character(), live_name = NULL) {
  root <- sector_safe_project(live_name)
  on.exit(unlink(root, recursive = TRUE), add = TRUE)
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
                                  c("--vanilla", shQuote(file.path(root, "scripts", script)), args),
                                  stdout = TRUE, stderr = TRUE, env = c(sector_blank_env(), env), timeout = SECTOR_TEST_TIMEOUT_S))
  s1_child_result(out)
}

wf_steps <- function(wf) {
  out <- list()
  for (job in names(wf$jobs)) {
    for (st in wf$jobs[[job]]$steps) {
      out[[length(out) + 1L]] <- list(job = job, name = st$name, run = st$run %||% "", env = st$env, uses = st$uses %||% "", with = st$with,
                                      cond = st[["if"]] %||% "")
    }
  }
  out
}

# ---- the workflow starts by hand only, with explicit inputs ----------------------------------------------------------------------
test_that("the sector workflow exists, parses, and follows the hosted-minutes rules of test-ci-budget (a timeout on every job, the dispatch-only exception)", {
  expect_true(expect_tracked(wf_path()))
  v <- ci_budget_check(wf_path())
  expect_equal(nrow(v), 0L, info = ci_budget_report(v))
})

test_that("it can be started only by workflow_dispatch, with the input stage (required) and chunk, label, only, max_parallel, card_sha256, size_test_label and per_star_test_label (optional, empty by default) and index_scope (a choice of the stage keys)", {
  wf <- read_wf()
  trig <- ci_budget_trigger_block(wf)
  expect_identical(trig$names, "workflow_dispatch")
  inp <- wf[[intersect(c("on", "TRUE"), names(wf))[1L]]]$workflow_dispatch$inputs
  expect_setequal(names(inp), c("stage", "chunk", "label", "only", "max_parallel", "card_sha256", "index_scope", "size_test_label", "per_star_test_label"))
  expect_true(isTRUE(inp$stage$required))
  # chunk and label are needed by the three stages of the run (the preflight refuses them empty, tested below) but not by the card
  for (k in c("chunk", "label", "only", "max_parallel", "card_sha256", "size_test_label", "per_star_test_label")) {
    expect_false(isTRUE(inp[[k]]$required), info = k)
    expect_identical(as.character(inp[[k]]$default), "", info = k)
  }
  # plan 0054: the stage key in scope of the star index is a choice of the stage keys, the first by default
  expect_identical(inp$index_scope$type, "choice")
  expect_identical(as.character(inp$index_scope$options), CONFIG_SECTOR$sector_stage_keys)
  expect_identical(as.character(inp$index_scope$default), CONFIG_SECTOR$sector_stage_keys[1L])
  expect_false(isTRUE(inp$index_scope$required))
  expect_identical(inp$stage$type, "choice")
  # the card is a fourth choice, and not a stage of the run: it is not among the stage keys
  expect_false(SECTOR_CARD_STAGE %in% CONFIG_SECTOR$sector_stage_keys)
  # the fifth choice (plan 0053) fills stage 1 with its results; it is not a stage of the job list either
  expect_false(SECTOR_FILL_STAGE %in% CONFIG_SECTOR$sector_stage_keys)
  # the sixth choice (plan 0054) uploads the star index; it is not a stage of the job list either
  expect_false(SECTOR_INDEX_STAGE %in% CONFIG_SECTOR$sector_stage_keys)
  expect_identical(SECTOR_INDEX_STAGE, "star_index")
  expect_identical(as.character(inp$stage$options), c(CONFIG_SECTOR$sector_stage_keys, SECTOR_CARD_STAGE, SECTOR_FILL_STAGE, SECTOR_INDEX_STAGE))
  expect_identical(as.character(inp$max_parallel$default), "") # no cap by default: the cap is passed at run time and never committed
  expect_identical(as.character(inp$only$default), "")
})

test_that("chunks do not cancel each other (the group is keyed on the run label and nothing is cancelled), and test-ci-budget's exception holds", {
  wf <- read_wf()
  expect_false(isTRUE(wf$concurrency[["cancel-in-progress"]]))
  expect_match(wf$concurrency$group, "inputs.label", fixed = TRUE)
  expect_false(identical(wf$concurrency$group, "sector-run")) # a constant group would queue every chunk behind the last
  expect_match(wf$concurrency$group, "dataset-card", fixed = TRUE) # the card has no label: it gets a group of its own, not "sector-run-"
  expect_match(wf$concurrency$group, SECTOR_CARD_STAGE, fixed = TRUE)
  lines <- readLines(wf_path(), warn = FALSE)
  at <- grep("^concurrency:", lines)
  expect_length(at, 1L)
  expect_match(lines[at - 1L], "^# no-cancel-ok: ")
  expect_true(ci_budget_no_cancel_ok(lines, wf, "workflow_dispatch"))
})

test_that("the batch job has the timeout of the sector's config (300 minutes, under GitHub's 360), the preflight has the cold-build allowance, and the matrix stays within its limit", {
  wf <- read_wf()
  expect_equal(wf$jobs$batch[["timeout-minutes"]], CONFIG_SECTOR$sector_job_timeout_minutes)
  expect_equal(wf$jobs$batch[["timeout-minutes"]], 300)
  pre <- wf$jobs$preflight[["timeout-minutes"]]
  expect_false(is.null(pre))
  expect_gte(pre, 68 + 10) # a cold Nix build of up to 68 minutes (the pilot workflow's own sizing) plus a margin
  expect_lt(wf$jobs$batch[["timeout-minutes"]], CONFIG_SECTOR$sector_job_hours_limit * 60)
  expect_gt(wf$jobs$batch[["timeout-minutes"]], CONFIG_SECTOR$sector_unit_stop_minutes) # room for the last unit, the upload and the read back
  m <- wf$jobs$batch$strategy
  expect_false(isTRUE(m[["fail-fast"]]))
  expect_identical(m$matrix$batch, "${{ fromJSON(needs.preflight.outputs.batches) }}")
  expect_identical(wf$jobs$batch$name, "batch ${{ matrix.batch.n }}") # the log parser reads "batch <n>"; "shard <n>" stays for the old one-unit jobs
  expect_identical(wf$jobs$batch$needs, "preflight")
  expect_null(wf$jobs$shard)
  card <- wf$jobs$card[["timeout-minutes"]] # the card job builds the same shell as the preflight, so it has the same allowance
  expect_false(is.null(card))
  expect_gte(card, 68 + 10)
  expect_identical(card, pre)
})

test_that("max-parallel carries no number: it reads the preflight's output, so the cap is passed at run time and never committed", {
  wf <- read_wf()
  mp <- wf$jobs$batch$strategy[["max-parallel"]]
  expect_identical(mp, "${{ fromJSON(needs.preflight.outputs.max_parallel) }}")
  txt <- readLines(wf_path(), warn = FALSE)
  line <- grep("max-parallel:", txt, value = TRUE)
  expect_length(line, 1L)
  expect_false(grepl("max-parallel:\\s*[0-9]", line)) # no literal
  # no digit-only value is assigned to a key of the strategy, and no number sits next to the words that would say a limit
  expect_false(any(grepl("(concurrent|limit|reserve|slots)[^\\n]{0,40}[0-9]+", txt[!grepl("^\\s*#", txt)], perl = TRUE, ignore.case = TRUE)))
})

test_that("the inputs reach the scripts as environment variables, never as text in a command", {
  for (st in wf_steps(read_wf())) {
    expect_false(grepl("${{", st$run, fixed = TRUE), info = paste(st$job, st$name))
  }
})

SHARD_UPLOAD_STEP <- "Upload the finished units to the sector dataset"
CARD_UPLOAD_STEP <- "Upload the card to the sector dataset"
INDEX_UPLOAD_STEP <- "Upload the star index to the sector dataset"

test_that("the upload token is read in three steps only, the shard upload, the card upload and the star index upload, each in its own job; no other step, job or workflow block mentions a secret", {
  wf <- read_wf()
  secret_ref <- "\\bsecrets\\s*(\\.|\\[)|[(,]\\s*secrets\\s*[,)]"
  has <- function(x) any(grepl(secret_ref, unlist(x), perl = TRUE))
  expect_false(has(wf$env))
  places <- character()
  for (job in names(wf$jobs)) {
    j <- wf$jobs[[job]]
    expect_false(has(j$env), info = job)
    expect_false(has(j[c("if", "strategy", "outputs", "with")]), info = job)
    expect_false(identical(j$secrets, "inherit"))
    for (st in j$steps) {
      if (has(st[c("env", "with", "run", "if")])) places <- c(places, paste0(job, " / ", st$name))
    }
  }
  expect_identical(places, c(paste0("batch / ", SHARD_UPLOAD_STEP), paste0("card / ", CARD_UPLOAD_STEP), paste0("star_index / ", INDEX_UPLOAD_STEP)))
  steps <- wf_steps(wf)
  up <- Filter(function(s) identical(s$job, "batch") && identical(s$name, SHARD_UPLOAD_STEP), steps)[[1L]]
  expect_identical(names(up$env), "HF_TOKEN")
  expect_match(up$env$HF_TOKEN, CONFIG_SECTOR$sector_secret_name, fixed = TRUE)
  cu <- Filter(function(s) identical(s$job, "card") && identical(s$name, CARD_UPLOAD_STEP), steps)[[1L]]
  expect_setequal(names(cu$env), c("HF_TOKEN", "INPUT_CARD_SHA256"))
  expect_match(cu$env$HF_TOKEN, CONFIG_SECTOR$sector_secret_name, fixed = TRUE)
  ix <- Filter(function(s) identical(s$job, "star_index") && identical(s$name, INDEX_UPLOAD_STEP), steps)[[1L]]
  expect_true("HF_TOKEN" %in% names(ix$env))
  expect_match(ix$env$HF_TOKEN, CONFIG_SECTOR$sector_secret_name, fixed = TRUE)
  expect_false(identical(CONFIG_SECTOR$sector_secret_name, CONFIG_PILOT$pilot_secret_name)) # the pilot's token cannot write the sector dataset
})

test_that("every action is pinned to the same full commit as in the pilot workflow, and the permissions are read-only", {
  uses <- function(wf) unique(vapply(Filter(function(s) nzchar(s$uses), wf_steps(wf)), function(s) s$uses, character(1)))
  mine <- uses(read_wf())
  expect_gt(length(mine), 2L)
  expect_true(all(grepl("@[0-9a-f]{40}( |$)", mine)))
  expect_true(all(mine %in% uses(pilot_wf())))
  perms <- unlist(read_wf()$permissions)
  expect_true(all(perms == "read"))
  # every job is read-only except the hand-off job (GitHub #85), whose one permission, `actions: write`, starts the chain (test-sector-chain-handoff.R)
  expect_true(all(vapply(read_wf()$jobs[setdiff(names(read_wf()$jobs), "handoff")], function(j) all(unlist(j$permissions) == "read"), logical(1))))
  expect_identical(unlist(read_wf()$jobs$handoff$permissions), c(actions = "write"))
  expect_true(any(names(perms) == "contents"))
})

test_that("the steps the log parser and the Nix check look for exist under their names, the cache is only restored, and the preflight checks the cache key and the guard", {
  steps <- wf_steps(read_wf())
  nm <- vapply(steps, function(s) s$name, character(1))
  expect_true(SECTOR_RESTORE_STEP %in% nm)
  expect_true(SECTOR_BUILD_STEP %in% nm)
  expect_false(any(grepl("cache-nix-action/save|cache-nix-action@", vapply(steps, function(s) s$uses, character(1))))) # restore only
  pre <- Filter(function(s) identical(s$job, "preflight"), steps)
  runs <- vapply(pre, function(s) s$run, character(1))
  expect_true(any(grepl("sector_cache_check.R", runs, fixed = TRUE)))
  expect_true(any(grepl("sector_preflight.R", runs, fixed = TRUE)))
  # the cache check runs before the plan is made, so a miss stops the run before any shard job exists
  expect_lt(which(grepl("sector_cache_check.R", runs, fixed = TRUE))[1L], which(grepl("sector_preflight.R", runs, fixed = TRUE))[1L])
  out <- read_wf()$jobs$preflight$outputs
  expect_setequal(names(out), c("batches", "label", "max_parallel", "stage"))
  batch_steps <- Filter(function(s) identical(s$job, "batch"), steps)
  batch_runs <- vapply(batch_steps, function(s) s$run, character(1))
  phase_at <- function(p) which(grepl(paste0("--phase=", p), batch_runs, fixed = TRUE))
  expect_true(all(vapply(c("setup", "compute", "upload", "readback"), function(p) length(phase_at(p)) == 1L, logical(1))))
  expect_true(all(grepl("sector_shard.R", batch_runs[grepl("--phase=", batch_runs, fixed = TRUE)], fixed = TRUE)))
  # one setup step writes the target list and the detector labels, then compute all, upload all finished, then read back
  expect_lt(phase_at("setup"), phase_at("compute"))
  expect_lt(phase_at("compute"), phase_at("upload"))
  expect_lt(phase_at("upload"), phase_at("readback"))
  # a unit that failed fails the compute step, but the finished units are still uploaded and read back
  expect_match(batch_steps[[phase_at("upload")]]$cond, "!cancelled()", fixed = TRUE)
  expect_match(batch_steps[[phase_at("readback")]]$cond, "!cancelled()", fixed = TRUE)
  expect_identical(batch_steps[[phase_at("compute")]]$cond, "")
  # the units, the label and the stage reach the scripts as environment variables of the job, never as text in a command
  env <- read_wf()$jobs$batch$env
  expect_setequal(names(env), c("SECTOR_LABEL", "SECTOR_UNITS", "SECTOR_STAGE", "SECTOR_BATCH"))
  for (p in c("setup", "compute", "upload", "readback")) {
    expect_match(batch_runs[phase_at(p)], "--units=\"$SECTOR_UNITS\"", fixed = TRUE, info = p)
    expect_match(batch_runs[phase_at(p)], "--stage=\"$SECTOR_STAGE\"", fixed = TRUE, info = p)
  }
  expect_match(env$SECTOR_UNITS, "matrix.batch.units", fixed = TRUE)
})

# The names of the steps of the batch job, other than the upload step, whose environment, command or inputs mention a token: none in the
# real workflow. A function of the parsed steps, so the same check can be pointed at a copy with a token planted in it.
wf_token_leaks <- function(steps) {
  hit <- Filter(function(st) {
    identical(st$job, "batch") && !identical(st$name, SHARD_UPLOAD_STEP) &&
      ("HF_TOKEN" %in% names(st$env) || grepl("TOKEN|secrets", paste(unlist(st[c("env", "run", "with")]), collapse = " "), ignore.case = TRUE))
  }, steps)
  vapply(hit, function(st) st$name, character(1))
}

test_that("the token is in the upload step only, and the steps that fetch, search and read back never name it", {
  wf <- read_wf()
  steps <- wf_steps(wf)
  expect_identical(wf_token_leaks(steps), character())
  up <- Filter(function(s) identical(s$job, "batch") && identical(s$name, SHARD_UPLOAD_STEP), steps)
  expect_length(up, 1L)
  expect_identical(names(up[[1L]]$env), "HF_TOKEN")
  # falsification, on a copy of the parsed steps: the same check finds a token planted in the compute step, in its env or in its command
  at <- which(vapply(steps, function(s) identical(s$job, "batch") && grepl("--phase=compute", s$run, fixed = TRUE), logical(1)))
  expect_length(at, 1L)
  planted <- steps
  planted[[at]]$env <- list(HF_TOKEN = "${{ secrets.X }}")
  expect_identical(wf_token_leaks(planted), steps[[at]]$name)
  in_run <- steps
  in_run[[at]]$run <- paste(in_run[[at]]$run, "--token=$ASTRO_SECTOR_HF_TOKEN")
  expect_identical(wf_token_leaks(in_run), steps[[at]]$name)
  # a step renamed so the filters no longer match anything would make the check vacuous: the real workflow has batch steps to look at
  expect_gt(sum(vapply(steps, function(s) identical(s$job, "batch"), logical(1))), 3L)
})

# ---- the dataset card: a fourth choice of the stage input, its own job ----------------------------------------------------------------------
# The `if:` lines of the workflow are evaluated here by the same words in R (the expressions are limited to inputs.stage and
# inputs.card_sha256, ==, != and &&), so a test can say which jobs and steps a dispatch would run.
gh_if <- function(expr, stage, card_sha256 = "") {
  if (!nzchar(expr)) return(TRUE)
  expect_match(expr, "^[a-z0-9_.' !=&|()]+$", info = expr) # nothing the evaluator does not understand
  e <- gsub("inputs\\.card_sha256", "card_sha256", gsub("inputs\\.stage", "stage", expr))
  isTRUE(eval(parse(text = e), list(stage = stage, card_sha256 = card_sha256)))
}

test_that("a dataset_card dispatch starts neither the preflight nor a shard job, and no other stage starts the card job", {
  wf <- read_wf()
  for (st in CONFIG_SECTOR$sector_stage_keys) {
    expect_true(gh_if(wf$jobs$preflight[["if"]] %||% "", st), info = st)
    expect_true(gh_if(wf$jobs$batch[["if"]] %||% "", st), info = st)
    expect_false(gh_if(wf$jobs$card[["if"]] %||% "", st), info = st)
  }
  expect_false(gh_if(wf$jobs$preflight[["if"]] %||% "", SECTOR_CARD_STAGE))
  expect_false(gh_if(wf$jobs$batch[["if"]] %||% "", SECTOR_CARD_STAGE)) # not left to the skipped `needs` alone
  expect_true(gh_if(wf$jobs$card[["if"]] %||% "", SECTOR_CARD_STAGE))
  # the fill of stage 1 (plan 0053) runs the preflight and the batch jobs, and not the card
  expect_true(gh_if(wf$jobs$preflight[["if"]] %||% "", SECTOR_FILL_STAGE))
  expect_true(gh_if(wf$jobs$batch[["if"]] %||% "", SECTOR_FILL_STAGE))
  expect_false(gh_if(wf$jobs$card[["if"]] %||% "", SECTOR_FILL_STAGE))
  expect_false(is.null(wf$jobs$preflight[["if"]])) # the three real stages are as before: the preflight is the first job they start
  expect_identical(wf$jobs$batch$needs, "preflight")
  expect_null(wf$jobs$card$needs)
  expect_null(wf$jobs$card$strategy)
})

test_that("the card job: hosted runner with the budget comment, read-only permissions, pinned actions, the cache restored and never saved", {
  wf <- read_wf()
  card <- wf$jobs$card
  expect_identical(card[["runs-on"]], "ubuntu-24.04")
  expect_true(all(unlist(card$permissions) == "read"))
  expect_true(any(names(unlist(card$permissions)) == "contents"))
  lines <- readLines(wf_path(), warn = FALSE)
  at <- grep("^  card:", lines)
  expect_length(at, 1L)
  expect_true(any(grepl("^    # hosted-ok: public repo", lines[at:min(at + 6L, length(lines))])))
  steps <- Filter(function(s) identical(s$job, "card"), wf_steps(wf))
  uses <- Filter(nzchar, vapply(steps, function(s) s$uses, character(1)))
  expect_true(all(grepl("@[0-9a-f]{40}( |$)", uses)))
  expect_true(all(uses %in% vapply(Filter(function(s) nzchar(s$uses), wf_steps(pilot_wf())), function(s) s$uses, character(1))))
  expect_false(any(grepl("cache-nix-action/save|cache-nix-action@", uses)))
  expect_true(any(grepl("cache-nix-action/restore", uses, fixed = TRUE)))
  expect_true(any(grepl("actions/checkout", uses, fixed = TRUE)))
  chk <- Filter(function(s) grepl("actions/checkout", s$uses, fixed = TRUE), steps)[[1L]]
  expect_identical(chk$with[["persist-credentials"]], FALSE) # the checkout does not keep the repository token (a missing key is not FALSE)
  # falsification, on a parsed copy and never the file: with the key removed the same check goes red
  gone <- chk
  gone$with[["persist-credentials"]] <- NULL
  expect_false(identical(gone$with[["persist-credentials"]], FALSE))
  expect_true(SECTOR_RESTORE_STEP %in% vapply(steps, function(s) s$name, character(1)))
  expect_true(SECTOR_BUILD_STEP %in% vapply(steps, function(s) s$name, character(1)))
})

test_that("the card job: build first (a dry run when no digest was given), then the token step and the read back only when a digest was given, in that order", {
  steps <- Filter(function(s) identical(s$job, "card"), wf_steps(read_wf()))
  nm <- vapply(steps, function(s) s$name, character(1))
  run_of <- function(phase) which(grepl(paste0("upload_sector_card.R --phase=", phase), vapply(steps, function(s) s$run, character(1)), fixed = TRUE))
  b <- run_of("build")
  u <- run_of("upload")
  r <- run_of("readback")
  expect_length(b, 1L)
  expect_length(u, 1L)
  expect_length(r, 1L)
  expect_lt(b, u)
  expect_lt(u, r)
  expect_identical(nm[u], CARD_UPLOAD_STEP)
  # the dry run: no digest, so the build step runs and nothing that follows it does
  for (stage_digest in list(c(SECTOR_CARD_STAGE, ""), c(SECTOR_CARD_STAGE, strrep("a", 64L)))) {
    dry <- !nzchar(stage_digest[2L])
    ran <- vapply(steps, function(s) gh_if(s$cond, stage_digest[1L], stage_digest[2L]), logical(1))
    expect_true(ran[b])
    expect_identical(ran[u], !dry, info = paste(stage_digest, collapse = "/"))
    expect_identical(ran[r], !dry, info = paste(stage_digest, collapse = "/"))
  }
  # every step that has the digest reads it from the environment, never from text in the command
  for (i in c(b, u, r)) {
    expect_match(steps[[i]]$run, "\"$INPUT_CARD_SHA256\"", fixed = TRUE)
    expect_false(grepl("${{", steps[[i]]$run, fixed = TRUE))
    expect_match(paste(unlist(steps[[i]]$env), collapse = " "), "inputs.card_sha256", fixed = TRUE)
  }
  # the build and the read back never have the token; the hf shell is built before the token step, in a step without it
  expect_false("HF_TOKEN" %in% names(steps[[b]]$env))
  expect_false("HF_TOKEN" %in% names(steps[[r]]$env))
  hf <- which(grepl("pilot-hf.nix", vapply(steps, function(s) s$run, character(1)), fixed = TRUE) & seq_along(steps) != u)
  expect_length(hf, 1L)
  expect_lt(hf, u)
  expect_false("HF_TOKEN" %in% names(steps[[hf]]$env))
  expect_false(gh_if(steps[[hf]]$cond, SECTOR_CARD_STAGE, ""))
  expect_true(gh_if(steps[[hf]]$cond, SECTOR_CARD_STAGE, strrep("a", 64L)))
})

# ---- plan 0054: the star index, a seventh job of its own ---------------------------------------------------------------------------------------
test_that("the star_index choice starts only its own job: not the preflight, not a shard job, not the card; and no other choice starts it", {
  wf <- read_wf()
  for (st in c(CONFIG_SECTOR$sector_stage_keys, SECTOR_CARD_STAGE, SECTOR_FILL_STAGE)) {
    expect_false(gh_if(wf$jobs$star_index[["if"]] %||% "", st), info = st)
  }
  expect_true(gh_if(wf$jobs$star_index[["if"]] %||% "", SECTOR_INDEX_STAGE))
  expect_false(is.null(wf$jobs$star_index[["if"]])) # an empty condition would run the job for every choice
  expect_false(gh_if(wf$jobs$preflight[["if"]] %||% "", SECTOR_INDEX_STAGE))
  expect_false(gh_if(wf$jobs$batch[["if"]] %||% "", SECTOR_INDEX_STAGE)) # not left to the skipped `needs` alone
  expect_false(gh_if(wf$jobs$card[["if"]] %||% "", SECTOR_INDEX_STAGE))
  for (st in c(CONFIG_SECTOR$sector_stage_keys, SECTOR_FILL_STAGE)) { # the stages and the fill run as before
    expect_true(gh_if(wf$jobs$preflight[["if"]] %||% "", st), info = st)
    expect_true(gh_if(wf$jobs$batch[["if"]] %||% "", st), info = st)
  }
  expect_true(gh_if(wf$jobs$card[["if"]] %||% "", SECTOR_CARD_STAGE))
  expect_null(wf$jobs$star_index$needs)
  expect_null(wf$jobs$star_index$strategy)
  expect_identical(names(wf$jobs), c("preflight", "batch", "card", "star_index", "handoff"))
})

test_that("the star index job: hosted runner, the budget comment, a timeout equal to the card's and the preflight's, read-only permissions, pinned actions, the cache restored and never saved", {
  wf <- read_wf()
  job <- wf$jobs$star_index
  expect_identical(job[["runs-on"]], "ubuntu-24.04")
  expect_equal(job[["timeout-minutes"]], wf$jobs$card[["timeout-minutes"]])
  expect_equal(job[["timeout-minutes"]], wf$jobs$preflight[["timeout-minutes"]])
  expect_gte(job[["timeout-minutes"]], 68 + 10)
  expect_true(all(unlist(job$permissions) == "read"))
  expect_true(any(names(unlist(job$permissions)) == "contents"))
  lines <- readLines(wf_path(), warn = FALSE)
  at <- grep("^  star_index:", lines)
  expect_length(at, 1L)
  expect_true(any(grepl("^    # hosted-ok: public repo", lines[at:min(at + 6L, length(lines))])))
  steps <- Filter(function(s) identical(s$job, "star_index"), wf_steps(wf))
  uses <- Filter(nzchar, vapply(steps, function(s) s$uses, character(1)))
  expect_true(all(grepl("@[0-9a-f]{40}( |$)", uses)))
  expect_true(all(uses %in% vapply(Filter(function(s) nzchar(s$uses), wf_steps(pilot_wf())), function(s) s$uses, character(1))))
  expect_false(any(grepl("cache-nix-action/save|cache-nix-action@", uses)))
  expect_true(any(grepl("cache-nix-action/restore", uses, fixed = TRUE)))
  chk <- Filter(function(s) grepl("actions/checkout", s$uses, fixed = TRUE), steps)[[1L]]
  expect_identical(chk$with[["persist-credentials"]], FALSE)
  nm <- vapply(steps, function(s) s$name, character(1))
  expect_true(SECTOR_RESTORE_STEP %in% nm)
  expect_true(SECTOR_BUILD_STEP %in% nm)
  # the workflow has no other trigger than a hand start, with the new job added
  expect_identical(ci_budget_trigger_block(wf)$names, "workflow_dispatch")
})

test_that("the star index job: build, then the token step, then the anonymous read back, in that order; the token is in the upload step only and the inputs are environment variables", {
  steps <- Filter(function(s) identical(s$job, "star_index"), wf_steps(read_wf()))
  run_of <- function(phase) which(grepl(paste0("upload_star_index.R --phase=", phase), vapply(steps, function(s) s$run, character(1)), fixed = TRUE))
  b <- run_of("build")
  u <- run_of("upload")
  r <- run_of("readback")
  expect_length(b, 1L)
  expect_length(u, 1L)
  expect_length(r, 1L)
  expect_lt(b, u)
  expect_lt(u, r)
  expect_identical(steps[[u]]$name, INDEX_UPLOAD_STEP)
  for (i in seq_along(steps)) {
    expect_identical("HF_TOKEN" %in% names(steps[[i]]$env), i == u, info = steps[[i]]$name) # the upload step, and no other
    if (i != u) expect_false(grepl("TOKEN|secrets", paste(unlist(steps[[i]][c("env", "run", "with")]), collapse = " "), ignore.case = TRUE), info = steps[[i]]$name)
  }
  # the four inputs reach the script as environment variables, never as text in the command
  for (i in c(b, u, r)) {
    expect_false(grepl("${{", steps[[i]]$run, fixed = TRUE))
    expect_match(steps[[i]]$run, "\"$INPUT_LABEL\"", fixed = TRUE)
    expect_match(steps[[i]]$run, "\"$INPUT_INDEX_SCOPE\"", fixed = TRUE)
    expect_match(steps[[i]]$run, "\"$INPUT_SIZE_TEST_LABEL\"", fixed = TRUE)
    expect_match(steps[[i]]$run, "--per-star-test-label=\"$INPUT_PER_STAR_TEST_LABEL\"", fixed = TRUE)
    env <- unlist(steps[[i]]$env)
    expect_match(env[["INPUT_LABEL"]], "inputs.label", fixed = TRUE)
    expect_match(env[["INPUT_INDEX_SCOPE"]], "inputs.index_scope", fixed = TRUE)
    expect_match(env[["INPUT_SIZE_TEST_LABEL"]], "inputs.size_test_label", fixed = TRUE)
    expect_match(env[["INPUT_PER_STAR_TEST_LABEL"]], "inputs.per_star_test_label", fixed = TRUE)
  }
  # the hf shell is built before the token step, in a step without the token
  hf <- which(grepl("pilot-hf.nix", vapply(steps, function(s) s$run, character(1)), fixed = TRUE) & seq_along(steps) != u)
  expect_length(hf, 1L)
  expect_lt(hf, u)
})

test_that("the concurrency group of a star index run is the label, like a stage's, so two index uploads under different labels do not wait for each other", {
  g <- read_wf()$concurrency$group
  expect_match(g, "inputs.label", fixed = TRUE)
  expect_false(grepl(SECTOR_INDEX_STAGE, g, fixed = TRUE)) # it falls through to the label
  expect_match(g, "inputs.stage == 'dataset_card'", fixed = TRUE) # only the card gets the fixed name
})

test_that("the star index script's usage errors are exit 2 and come before the guard: an unknown phase or flag, no label, an unknown scope, a label that is not a run label", {
  ok <- c("--scope=one_detector", "--label=index-a")
  for (args in list(character(), c("--phase=other", ok), c("--phase=", ok), c("--phase=build", "--scope=one_detector"), c("--phase=build", "--scope=one_detector", "--label="),
                    c("--phase=build", "--scope=dataset_card", "--label=index-a"), c("--phase=build", "--scope=", "--label=index-a"),
                    c("--phase=build", "--bogus=1", ok), c("--phase=build", "--phase=upload", ok), c("--phase=build", ok, "--size-test-label=Bad_Label"), c("--phase=build", ok, "--per-star-test-label=Bad_Label"),
                    c("--phase=build", "--scope=one_detector", "--label=Bad_Label"), c("--phase=build", ok, "--out="))) {
    r <- run_refusing_script("upload_star_index.R", args)
    expect_identical(r$status, 2L, info = paste(args, collapse = " "))
  }
})

test_that("the star index script refuses (exit 3) every phase while the dataset name is empty, before any request or write", {
  d <- withr::local_tempdir()
  for (phase in c("build", "upload", "readback")) {
    r <- run_refusing_script("upload_star_index.R", c(paste0("--phase=", phase), "--scope=one_detector", "--label=index-a", paste0("--out=", d)))
    expect_identical(r$status, 3L, info = paste(phase, r$out))
    expect_match(r$out, "REFUSE", fixed = TRUE)
    expect_match(r$out, "the sector dataset is not set", fixed = TRUE)
  }
  expect_identical(list.files(d, all.files = TRUE, no.. = TRUE), character()) # nothing was written
})

test_that("the timing script: usage errors are exit 2, an existing table is never overwritten, and with the dataset name empty it refuses (exit 3) and writes nothing", {
  d <- withr::local_tempdir()
  ok <- c("--stage=one_detector", "--index-label=index-a", "--size-test-label=size-test-a", paste0("--out=", d))
  for (args in list(character(), c("--index-label=index-a"), c("--stage=one_detector"), c("--stage=dataset_card", "--index-label=index-a"), c("--stage=one_detector", "--index-label="),
                    c(ok, "--bogus=1"), c("--stage=one_detector", "--index-label=Bad_Label"), c("--stage=one_detector", "--index-label=index-a", "--size-test-label=Bad_Label"))) {
    r <- run_refusing_script("time_star_index.R", args)
    expect_identical(r$status, 2L, info = paste(args, collapse = " "))
  }
  r <- run_refusing_script("time_star_index.R", ok)
  expect_identical(r$status, 3L, info = r$out)
  expect_match(r$out, "the sector dataset is not set", fixed = TRUE)
  expect_identical(list.files(d, all.files = TRUE, no.. = TRUE), character())
  # a table already there is never overwritten: exit 2, the file as it was
  tab <- sector_index_readings_path("one_detector", d)
  writeLines("keep", tab)
  r2 <- run_refusing_script("time_star_index.R", ok)
  expect_identical(r2$status, 2L, info = r2$out)
  expect_match(r2$out, "already exists", fixed = TRUE)
  expect_identical(readLines(tab), "keep")
})

test_that("the timing script's --check: a complete, well formed table is exit 0, a malformed one exit 1, a missing file exit 3, and it prints no more than the verdict", {
  d <- withr::local_tempdir()
  good <- file.path(d, "good.csv")
  sector_index_readings_write(si_table_ok(), good)
  r <- run_refusing_script("time_star_index.R", paste0("--check=", good))
  expect_identical(r$status, 0L, info = r$out)
  expect_match(r$out, "PASS", fixed = TRUE)
  tab <- si_table_ok()
  tab <- tab[-2L, ]
  bad <- file.path(d, "bad.csv")
  sector_index_readings_write(tab, bad)
  r2 <- run_refusing_script("time_star_index.R", paste0("--check=", bad))
  expect_identical(r2$status, 1L, info = r2$out)
  expect_match(r2$out, "FAIL", fixed = TRUE)
  r3 <- run_refusing_script("time_star_index.R", paste0("--check=", file.path(d, "none.csv")))
  expect_identical(r3$status, 3L, info = r3$out)
  expect_match(r3$out, "INDETERMINATE", fixed = TRUE)
  expect_identical(run_refusing_script("time_star_index.R", c(paste0("--check=", good), "--stage=one_detector"))$status, 2L) # --check stands alone
})

# ---- the small test of a per-star file: its timing script (plans/0054, last fold) -----------------------------------------------------------------
test_that("the per-star timing script: usage errors are exit 2, an existing table is never overwritten, and with the dataset name empty it refuses (exit 3) and writes nothing", {
  d <- withr::local_tempdir()
  ok <- c("--label=per-star-a", paste0("--out=", d))
  for (args in list(character(), c("--out=x"), c("--label="), c("--label=Bad_Label"), c(ok, "--bogus=1"), c(ok, "--label=per-star-b"), c("--label=per-star-a", "--out="),
                    c("--local=", paste0("--out=", d)), c("--local=x", "--label=per-star-a"), c("--check=a.csv", "--label=per-star-a"), c("--child=", "--label=a"))) {
    r <- run_refusing_script("time_per_star_read.R", args)
    expect_identical(r$status, 2L, info = paste(args, collapse = " "))
  }
  r <- run_refusing_script("time_per_star_read.R", ok)
  expect_identical(r$status, 3L, info = r$out)
  expect_match(r$out, "the sector dataset is not set", fixed = TRUE)
  expect_identical(list.files(d, all.files = TRUE, no.. = TRUE), character())
  tab <- file.path(d, basename(CONFIG_SECTOR$sector_perstar_readings_csv))
  writeLines("keep", tab)
  r2 <- run_refusing_script("time_per_star_read.R", ok)
  expect_identical(r2$status, 2L, info = r2$out)
  expect_match(r2$out, "already exists", fixed = TRUE)
  expect_identical(readLines(tab), "keep")
})

test_that("the per-star timing script's --check prints the verdict of a table: PASS exit 0, FAIL exit 1, INDETERMINATE (a dry run, a Hub that did not answer, a missing file) exit 3", {
  d <- withr::local_tempdir()
  mk <- function(secs = rep(0.5, 5), states = rep("read", 5), mode = "hub") {
    p <- tempfile(tmpdir = d, fileext = ".csv")
    res <- list(rounds = lapply(1:5, function(k) {
      list(reading = "per_star", round = k, tic_id = -k, unit = NA_integer_, seconds = if (states[k] == "read") secs[k] else NA_real_, state = states[k],
           n_points = if (states[k] == "read") 50 else NA_real_, n_expected = if (states[k] == "read") 50 else NA_real_, read_utc = "2026-12-30T10:00:00Z")
    }), picks = data.frame(detector = rep("1-1", 5), shard = 1:5, part_bytes = rep(40000, 5), stringsAsFactors = FALSE))
    sector_perstar_readings_write(sector_perstar_table(res, "per-star-a", mode), p)
    p
  }
  r <- run_refusing_script("time_per_star_read.R", paste0("--check=", mk()))
  expect_identical(r$status, 0L, info = r$out)
  expect_match(r$out, "PASS", fixed = TRUE)
  r2 <- run_refusing_script("time_per_star_read.R", paste0("--check=", mk(secs = c(0.5, 2, 0.5, 0.5, 0.5))))
  expect_identical(r2$status, 1L, info = r2$out)
  expect_match(r2$out, "FAIL", fixed = TRUE)
  r3 <- run_refusing_script("time_per_star_read.R", paste0("--check=", mk(states = c("read", "hub_429", "read", "read", "read"))))
  expect_identical(r3$status, 3L, info = r3$out)
  expect_match(r3$out, "INDETERMINATE", fixed = TRUE)
  r4 <- run_refusing_script("time_per_star_read.R", paste0("--check=", mk(mode = "local_dry_run")))
  expect_identical(r4$status, 3L, info = r4$out) # a dry run is never a pass, however fast
  expect_match(r4$out, "dry_run", fixed = TRUE)
  r5 <- run_refusing_script("time_per_star_read.R", paste0("--check=", file.path(d, "none.csv")))
  expect_identical(r5$status, 3L, info = r5$out)
  writeLines("not,a,table", file.path(d, "junk.csv"))
  expect_identical(run_refusing_script("time_per_star_read.R", paste0("--check=", file.path(d, "junk.csv")))$status, 3L)
})

test_that("the dry run, end to end on local files with no network and no dataset name: five rounds, each in a new R process, every row local_dry_run, a verdict that is not a reading, and no table written", {
  d <- withr::local_tempdir()
  sel <- data.frame(label = c("1-1", "1-2", "2-1"), camera = c(1L, 1L, 2L), ccd = c(1L, 2L, 1L), n_stars = c(12, 14, 9), stringsAsFactors = FALSE)
  b <- sector_perstar_stage(sel, 4, CONFIG_SECTOR$sector_index_seed, "dry-run", 20000, 5L, 5L, d) # the folder the script would build itself, made small
  r <- run_refusing_script("time_per_star_read.R", paste0("--local=", d))
  expect_identical(r$status, 0L, info = r$out)
  lines <- strsplit(r$out, "\n", fixed = TRUE)[[1L]]
  csv <- lines[seq_len(grep("^DRY RUN", lines)[1L] - 1L)]
  tab <- utils::read.csv(text = csv, stringsAsFactors = FALSE)
  expect_identical(names(tab), SECTOR_PERSTAR_TABLE_COLUMNS)
  expect_equal(nrow(tab), 5L)
  expect_true(all(tab$state == "read"), info = r$out)
  expect_true(all(tab$mode == "local_dry_run"))
  expect_equal(tab$n_points, tab$n_expected)
  expect_equal(nrow(unique(tab[, c("detector", "shard")])), 5L) # five different files
  expect_true(all(is.finite(tab$seconds)))
  expect_match(r$out, "NOT a reading", fixed = TRUE)
  expect_match(r$out, "INDETERMINATE", fixed = TRUE)
  expect_false(grepl("PASS|FAIL", sub("verdict", "", r$out, fixed = TRUE))) # it never says PASS or FAIL
  expect_identical(sort(list.files(d, recursive = TRUE)), sort(c("MANIFEST.csv", b$man$file))) # nothing was added to the folder, and no table was written
})

test_that("the star index workflow input names, the scripts and the settings carry no home-folder path, private repository name or account detail", {
  for (f in c(".github/workflows/sector-run.yml", "scripts/upload_star_index.R", "scripts/time_star_index.R", "scripts/time_per_star_read.R", "R/sector_index.R",
              "R/sector_index_upload.R", "R/sector_perstar.R")) {
    txt <- paste(readLines(file.path(project_root, f), warn = FALSE), collapse = "\n")
    expect_false(grepl("/Users/|tess-qlp|_private", txt), info = f)
    expect_false(grepl(CONFIG_PILOT$pilot_hf_repo, txt, fixed = TRUE), info = f)
  }
})

test_that("the three real stages still need a chunk and a label: the preflight refuses an empty one (exit 2), and refuses the card as a stage", {
  for (args in list(c("--stage=one_detector", "--chunk=", "--label=a1"), c("--stage=one_detector", "--chunk=1", "--label="),
                    c("--stage=one_camera", "--chunk=", "--label="), c("--stage=rest_of_sector", "--chunk=1", "--label="),
                    c("--stage=dataset_card", "--chunk=", "--label="), c("--stage=dataset_card", "--chunk=1", "--label=a1"),
                    c("--stage=one_detector_results", "--chunk=", "--label=a1"), c("--stage=one_detector_results", "--chunk=2", "--label=a1"),
                    c("--stage=one_detector_results", "--chunk=1", "--label="))) {
    r <- run_refusing_script("sector_preflight.R", args)
    expect_identical(r$status, 2L, info = paste(args, collapse = " "))
  }
})

test_that("the workflow file holds no account number, plan name, reserve or dataset name", {
  txt <- paste(readLines(wf_path(), warn = FALSE), collapse = "\n")
  expect_false(grepl("tess-qlp", txt, fixed = TRUE)) # no production or pilot dataset name
  expect_false(grepl(CONFIG_PILOT$pilot_hf_repo, txt, fixed = TRUE))
  expect_false(grepl("reserve|plan name|usable", txt, ignore.case = TRUE))
})

test_that("the workflow scripts parse", {
  for (s in c("sector_preflight.R", "sector_shard.R", "sector_cache_check.R", "upload_sector_card.R", "upload_star_index.R", "time_star_index.R", "time_per_star_read.R")) {
    expect_no_error(parse(file.path(project_root, "scripts", s)))
  }
})

# ---- the plan of one dispatch -----------------------------------------------------------------------------------------------------------
test_that("the plan of a dispatch: the jobs of the chunk, a cap that defaults to no cap, a re-run of named jobs only, and usage errors that name the input", {
  jobs <- s1_jobs()
  p <- function(stage = "one_camera", chunk = "1", only = "", max_parallel = "") sector_dispatch_plan(jobs, stage, chunk, only, max_parallel)
  a <- p("one_detector", "1")
  expect_null(a$usage_error)
  expect_identical(a$jobs, jobs$job[jobs$stage == "one_detector"])
  expect_identical(a$max_parallel, length(a$jobs)) # no cap: as many at a time as there are jobs
  expect_identical(p("one_camera", "1")$jobs, jobs$job[jobs$stage == "one_camera" & jobs$chunk == 1L])
  b_chunks <- as.integer(s1_num(s1_plan_grab("each its own dispatch with its own new label: ([0-9]+) and ([0-9]+) shards")))
  expect_identical(c(length(p("one_camera", "1")$jobs), length(p("one_camera", "2")$jobs)), b_chunks) # the plan's two chunks of the one-camera stage
  expect_identical(p("one_detector", "1", max_parallel = "7")$max_parallel, 7L)
  expect_identical(p("one_detector", "1", max_parallel = "100000")$max_parallel, length(a$jobs)) # a cap above the jobs is the same as none
  expect_identical(p("one_detector", "1", only = "3,5")$jobs, c(3L, 5L)) # a re-run of two failed jobs, alone
  expect_identical(p("one_detector", "1", only = " 5 , 3 ")$jobs, c(3L, 5L))
  for (bad in list(list("D", "1"), list("a", "1"), list("A", "1"), list("B", "1"), list("C", "1"), list("", "1"), list("one_detector", "0"), list("one_detector", "2"), list("one_detector", "x"), list("one_detector", ""), list("one_detector", "1.5"),
                   list("one_detector", "1", only = "999"), list("one_detector", "1", only = "3,3"), list("one_detector", "1", only = "x"), list("one_detector", "1", only = "3,"),
                   list("one_detector", "1", max_parallel = "0"), list("one_detector", "1", max_parallel = "-3"), list("one_detector", "1", max_parallel = "many"),
                   list("one_camera", "3"), list("one_detector", "1", only = "150"))) {
    r <- do.call(p, bad)
    expect_false(is.null(r$usage_error), info = paste(unlist(bad), collapse = " / "))
    expect_null(r$jobs)
  }
  expect_match(p("D", "1")$usage_error, "stage")
  expect_match(p("one_detector", "9")$usage_error, "chunk")
  expect_match(p("one_detector", "1", only = "999")$usage_error, "only")
  expect_match(p("one_detector", "1", max_parallel = "many")$usage_error, "max_parallel")
})

# ---- the scripts fail closed while the dataset name is empty ---------------------------------------------------------------------------
test_that("the preflight refuses (exit 3) while the dataset name is empty, writes no output for the matrix, and asks the Hub nothing", {
  out <- tempfile("gh-output-")
  withr::defer(unlink(out))
  r <- run_refusing_script("sector_preflight.R", c("--stage=one_detector", "--chunk=1", "--label=a1"), env = paste0("GITHUB_OUTPUT=", out))
  expect_identical(r$status, 3L, info = r$out)
  expect_match(r$out, "REFUSE", fixed = TRUE)
  expect_match(r$out, "dataset", fixed = TRUE)
  expect_false(file.exists(out)) # nothing for the matrix: no shard job can start
})

test_that("the preflight's usage errors are exit 2", {
  for (args in list(character(), "--stage=one_detector", c("--stage=Z", "--chunk=1", "--label=a1"), c("--stage=one_detector", "--chunk=9", "--label=a1"),
                    c("--stage=one_detector", "--chunk=1", "--label=Bad Label"), c("--stage=one_detector", "--chunk=1", "--label=a1", "--only=999"),
                    c("--stage=one_detector", "--chunk=1", "--label=a1", "--bogus=1"))) {
    expect_identical(run_refusing_script("sector_preflight.R", args)$status, 2L, info = paste(args, collapse = " "))
  }
})

test_that("each phase of the unit script refuses (exit 3) while the dataset name is empty, before any request or write", {
  for (phase in c("setup", "compute", "upload", "readback")) {
    r <- run_refusing_script("sector_shard.R", c("--units=1,2", "--stage=one_detector", paste0("--phase=", phase), "--label=a1"))
    expect_identical(r$status, 3L, info = paste(phase, r$out))
    expect_match(r$out, "REFUSE", fixed = TRUE, info = phase)
    expect_false(grepl("detector", r$out, fixed = TRUE), info = phase) # it stopped before the setup that reads the target list
  }
  r1 <- run_refusing_script("sector_shard.R", c("--unit=1", "--stage=one_detector", "--phase=unit", "--label=a1"))
  expect_identical(r1$status, 3L, info = r1$out) # the child of the compute step is behind the same guard
  ok <- c("--units=1", "--stage=one_detector", "--label=a1")
  expect_identical(run_refusing_script("sector_shard.R", c("--units=0", "--stage=one_detector", "--phase=compute", "--label=a1"))$status, 2L)
  expect_identical(run_refusing_script("sector_shard.R", c(ok, "--phase=other"))$status, 2L)
  expect_identical(run_refusing_script("sector_shard.R", c("--units=1", "--stage=one_detector", "--phase=compute", "--label=A"))$status, 2L)
  expect_identical(run_refusing_script("sector_shard.R", c("--units=99999", "--stage=one_detector", "--phase=compute", "--label=a1"))$status, 2L) # no such unit
  expect_identical(run_refusing_script("sector_shard.R", c(ok, "--phase=compute", "--dry-run"))$status, 2L) # dry run is upload only
  expect_identical(run_refusing_script("sector_shard.R", c("--units=1,1", "--stage=one_detector", "--phase=compute", "--label=a1"))$status, 2L) # a unit once
  expect_identical(run_refusing_script("sector_shard.R", c("--units=1", "--stage=nonsense", "--phase=compute", "--label=a1"))$status, 2L)
  expect_identical(run_refusing_script("sector_shard.R", c("--stage=one_detector", "--phase=compute", "--label=a1"))$status, 2L) # no units
  expect_identical(run_refusing_script("sector_shard.R", c("--job=1", "--phase=compute", "--label=a1"))$status, 2L) # the old one-job flags are gone
})

# ---- the card script, in the copy whose dataset name is forced empty: no request, no token, no write ----------------------------------------
test_that("the card script's usage errors are exit 2 and come before the guard: an unknown phase or flag, a malformed digest, no digest for the upload or the read back", {
  good <- strrep("0", 64L)
  for (args in list(character(), "--phase=other", "--phase=", "--phase=build --bogus=1", c("--phase=build", "--bogus=1"), c("--phase=build", paste0("--sha256=", strrep("A", 64L))),
                    c("--phase=build", "--sha256=abc"), c("--phase=upload", paste0("--sha256=", strrep("0", 63L))), c("--phase=upload"), c("--phase=upload", "--sha256="),
                    c("--phase=readback"), c("--phase=readback", "--sha256=zz"), paste0("--sha256=", good), c("--phase=build", "--phase=upload", paste0("--sha256=", good)))) {
    r <- run_refusing_script("upload_sector_card.R", args)
    expect_identical(r$status, 2L, info = paste(args, collapse = " "))
  }
})

test_that("the card script refuses (exit 3) every phase that would write or read the Hub while the dataset name is empty, and the dry run still prints the card", {
  good <- paste0("--sha256=", strrep("0", 64L))
  for (phase in c("build", "upload", "readback")) {
    r <- run_refusing_script("upload_sector_card.R", c(paste0("--phase=", phase), good))
    expect_identical(r$status, 3L, info = paste(phase, r$out))
    expect_match(r$out, "REFUSE", fixed = TRUE)
    expect_match(r$out, "the sector dataset is not set", fixed = TRUE)
  }
  d <- run_refusing_script("upload_sector_card.R", "--phase=build")
  expect_identical(d$status, 0L, info = d$out)
  expect_match(d$out, "DRY RUN", fixed = TRUE)
  expect_match(d$out, "pretty_name: TESS QLP Sector", fixed = TRUE)
  expect_match(d$out, "CARD SHA-256: [0-9a-f]{64}")
  expect_match(d$out, "UPLOAD WOULD BE REFUSED", fixed = TRUE)
  d2 <- run_refusing_script("upload_sector_card.R", c("--phase=build", "--sha256="), live_name = "example-owner/example-dataset") # an empty digest is a dry run
  expect_identical(d2$status, 0L, info = d2$out)
  expect_false(grepl("example-owner/example-dataset", d2$out, fixed = TRUE)) # the copy's forced empty name, not the made-up one
})

test_that("the cache check script: a hit is exit 0, a miss exit 1, a list that could not be read exit 3", {
  d <- withr::local_tempdir()
  key <- sector_nix_cache_key(file.path(project_root, "default.nix"))
  hit <- file.path(d, "hit.json")
  miss <- file.path(d, "miss.json")
  bad <- file.path(d, "bad.json")
  writeLines(sprintf('[{"key":"%s","sizeInBytes":1}]', key), hit)
  writeLines('[{"key":"nix-Linux-other","sizeInBytes":1}]', miss)
  writeLines("<html>", bad)
  expect_identical(run_script("sector_cache_check.R", shQuote(hit))$status, 0L)
  m <- run_script("sector_cache_check.R", shQuote(miss))
  expect_identical(m$status, 1L)
  expect_match(m$out, "FAIL", fixed = TRUE)
  b <- run_script("sector_cache_check.R", shQuote(bad))
  expect_identical(b$status, 3L)
  expect_match(b$out, "INDETERMINATE", fixed = TRUE)
  expect_identical(run_script("sector_cache_check.R", shQuote(file.path(d, "none.json")))$status, 3L) # the call that should have made it failed
  expect_identical(run_script("sector_cache_check.R")$status, 2L)
})

# ---- the refusal tests can never start a real fetch, upload or Hub query ---------------------------------------------------------------
# The three guarded scripts (sector_shard.R, sector_preflight.R, upload_sector_card.R) are run in the tests only through run_refusing_script(): a copy of the project
# whose config.R ends with the dataset name forced empty, with every token variable blank and a wall-clock timeout. Whatever the live
# config.R holds, the copy's guard refuses (exit 3) before any request or write.
test_that("run_script cannot start the guarded scripts: they go only through run_refusing_script", {
  for (s in SECTOR_GUARDED_SCRIPTS) {
    expect_error(run_script(s, "--job=0"), "run_refusing_script", info = s)
  }
})

test_that("no sector test starts a guarded script outside the one safe helper, and every child process has a timeout", {
  files <- list.files(file.path(project_root, "tests", "testthat"), pattern = "^test-sector-.*\\.R$", full.names = TRUE)
  expect_gt(length(files), 0L)
  body <- unlist(lapply(files, function(f) {
    x <- readLines(f, warn = FALSE)
    x <- x[!grepl("^\\s*#", x)]
    paste0(basename(f), ": ", x)
  }))
  expect_identical(grep("run_script\\(\\s*\"(sector_(shard|preflight)|upload_sector_card|upload_star_index|time_star_index)", body, value = TRUE), character()) # not through the plain helper
  r_word <- paste0("Rsc", "ript") # spelt in two parts so this test does not match itself
  # test-sector-time.R is the one other file that starts R: it runs only the offline scripts/sector_time_estimate.R, never a guarded script
  time_lines <- startsWith(body, "test-sector-time.R: ")
  expect_length(grep(paste0("system2\\(.*", r_word), body[time_lines], value = TRUE), 1L)
  expect_identical(grep("sector_(shard|preflight)|upload_sector_card", body[time_lines], value = TRUE), character())
  expect_identical(regmatches(body[time_lines], regexpr("[A-Za-z0-9_]+[.]R\"", body[time_lines])), "sector_time_estimate.R\"") # the only script it names
  expect_length(grep("stdout = TRUE, stderr = TRUE, timeout = [0-9]+\\)\\)$", body[time_lines]), 1L) # its one launch has a timeout
  others <- body[!time_lines]
  launches <- grep(r_word, others, value = TRUE)
  expect_true(all(startsWith(launches, "test-sector-workflow.R: ")), info = paste(launches, collapse = "\n")) # no other test file starts R
  expect_length(grep(paste0("system2\\(.*", r_word), others, value = TRUE), 2L) # run_script and run_refusing_script, nothing else
  expect_identical(grep(paste0("process", "x::|call", "r::|\\bsystem\\(|fut", "ure::"), body, value = TRUE), character()) # no other way to start a child
  src <- paste(readLines(file.path(project_root, "tests", "testthat", "test-sector-workflow.R"), warn = FALSE), collapse = "\n")
  expect_identical(lengths(regmatches(src, gregexpr(paste0("timeout = SECTOR_TEST_", "TIMEOUT_S"), src, fixed = TRUE))), 2L) # one per child-process call
})

test_that("the refusal tests never read the live dataset name: a non-empty name in the copied config changes nothing", {
  made_up <- "example-owner/example-dataset"
  d <- withr::local_tempdir()
  gh_out <- file.path(d, "gh-output")
  for (phase in c("setup", "compute", "upload", "readback")) {
    r <- run_refusing_script("sector_shard.R", c("--units=1", "--stage=one_detector", paste0("--phase=", phase), "--label=a1"), live_name = made_up)
    expect_identical(r$status, 3L, info = paste(phase, r$out))
    expect_match(r$out, "the sector dataset is not set", fixed = TRUE, info = phase)
    expect_false(grepl("detector", r$out, fixed = TRUE), info = phase)
    expect_false(grepl(made_up, r$out, fixed = TRUE), info = phase)
  }
  p <- run_refusing_script("sector_preflight.R", c("--stage=one_detector", "--chunk=1", "--label=a1"), live_name = made_up, env = paste0("GITHUB_OUTPUT=", gh_out))
  expect_identical(p$status, 3L, info = p$out)
  expect_match(p$out, "the sector dataset is not set", fixed = TRUE)
  expect_false(file.exists(gh_out))
  # the copy the scripts read: the made-up name is in it, and the forced empty name is the last word
  root <- sector_safe_project(live_name = made_up)
  withr::defer(unlink(root, recursive = TRUE))
  cfg_lines <- readLines(file.path(root, "config.R"), warn = FALSE)
  set <- grep("^CONFIG_SECTOR\\$sector_hf_repo <-", cfg_lines)
  expect_true(any(grepl(made_up, cfg_lines[set], fixed = TRUE)))
  expect_match(cfg_lines[max(set)], '^CONFIG_SECTOR\\$sector_hf_repo <- ""')
  env <- new.env()
  sys.source(file.path(root, "config.R"), envir = env)
  expect_identical(env$CONFIG_SECTOR$sector_hf_repo, "")
  # and that name, were it the one in force, would pass the empty-name rule: the forced route is what refuses
  cfg <- env$CONFIG_SECTOR
  cfg$sector_hf_repo <- made_up
  g <- sector_guard_check(cfg, env$CONFIG_PILOT$sector, "a1", character(), Filter(is.list, mget(grep("^CONFIG", ls(env), value = TRUE), envir = env)), character())
  expect_false("dataset_not_set" %in% g$reason_class)
})

test_that("the child processes of the refusal tests get no token: every token variable is blank", {
  blank <- sector_blank_env()
  for (v in c("HF_TOKEN", "HUGGING_FACE_HUB_TOKEN", "HUGGINGFACE_HUB_TOKEN", "ASTRO_SECTOR_HF_TOKEN", "ASTRO_PILOT_HF_TOKEN", "GITHUB_TOKEN", "GH_TOKEN")) {
    expect_true(paste0(v, "=") %in% blank, info = v)
  }
})

# ---- plan 0053: the fill of stage 1 and the batch matrix --------------------------------------------------------------------------------
test_that("the preflight's output lines are the matrix of batches, the label, the stage and the cap, in the form the workflow reads", {
  b <- sector_batches(1:25, 10L, 10L)$batches
  lines <- sector_preflight_output(b, "a1", "rest_of_sector", 3L)
  expect_identical(lines, c(paste0("batches=", sector_batch_matrix_json(b)), "label=a1", "stage=rest_of_sector", "max_parallel=3"))
  expect_error(sector_preflight_output(b, "a1", "rest_of_sector", 0L), "max_parallel")
})

test_that("the fill dispatch is guarded like a stage: refused (exit 3, nothing for the matrix) while the dataset name is empty; usage errors are exit 2", {
  out <- tempfile("gh-output-")
  withr::defer(unlink(out))
  r <- run_refusing_script("sector_preflight.R", c("--stage=one_detector_results", "--chunk=1", "--label=one-detector-fill-1"), env = paste0("GITHUB_OUTPUT=", out))
  expect_identical(r$status, 3L, info = r$out)
  expect_match(r$out, "REFUSE", fixed = TRUE)
  expect_false(file.exists(out))
  expect_identical(run_refusing_script("sector_preflight.R", c("--stage=one_detector_results", "--chunk=1", "--label=a1", "--only=999"))$status, 2L)
})

test_that("the workflow scripts of plan 0053 parse, and the shard script no longer takes the old one-job flags", {
  for (s in c("sector_preflight.R", "sector_shard.R", "record_sector_gate.R")) expect_no_error(parse(file.path(project_root, "scripts", s)))
  txt <- paste(readLines(file.path(project_root, "scripts", "sector_shard.R"), warn = FALSE), collapse = "\n")
  expect_false(grepl("--job=", txt, fixed = TRUE))
  expect_match(txt, "--units=", fixed = TRUE)
})

# ---- review round: the fill's `only`, one home for the committed table path, and the wording of the settings --------------------------------
test_that("the fill can be run again for any one unit of stage 1: the preflight accepts a unit past the first chunk (it is then refused by the guard, not by usage), and refuses a unit of no stage", {
  for (u in c("1", "105", "110")) {
    r <- run_refusing_script("sector_preflight.R", c("--stage=one_detector_results", "--chunk=1", "--label=a1", paste0("--only=", u)))
    expect_identical(r$status, 3L, info = paste(u, r$out)) # past the usage checks: the guard stops it while the dataset name is empty
  }
  expect_identical(run_refusing_script("sector_preflight.R", c("--stage=one_detector_results", "--chunk=1", "--label=a1", "--only=111"))$status, 2L)
  expect_identical(run_refusing_script("sector_preflight.R", c("--stage=one_detector_results", "--chunk=1", "--label=a1", "--only=105,105"))$status, 2L)
  expect_identical(run_refusing_script("sector_preflight.R", c("--stage=one_detector_results", "--chunk=2", "--label=a1"))$status, 2L) # the fill is one dispatch
})

test_that("the path of the committed stage 1 job table is not typed in the unit script: it comes from sector_record_paths()", {
  txt <- paste(readLines(file.path(project_root, "scripts", "sector_shard.R"), warn = FALSE), collapse = "\n")
  expect_false(grepl("sector_one_detector_jobs", txt, fixed = TRUE))
  expect_false(grepl("one_detector_jobs.csv", txt, fixed = TRUE))
  expect_match(txt, "sector_record_paths(", fixed = TRUE)
})

test_that("no home-folder path, private repository name, account plan or number of the account's own jobs is written in the workflow, the scripts, the code or the settings of plan 0053, and a setting states only the reason the plan gives", {
  files <- c(file.path(project_root, ".github", "workflows", "sector-run.yml"), file.path(project_root, "scripts", c("sector_shard.R", "sector_preflight.R")),
             file.path(project_root, "R", c("sector_results.R", "sector_record.R", "sector_verdict.R", "sector_logs.R", "sector_jobs.R")))
  txt <- unlist(lapply(files, function(f) paste0(basename(f), ": ", readLines(f, warn = FALSE))))
  words <- paste(c("/Users/", "/home/", "[A-Za-z0-9]_private\\b", "[a-z]-private\\b", "concurrent", "\\b(free|pro|team|enterprise) plan\\b"), collapse = "|")
  expect_identical(grep(words, txt, value = TRUE, ignore.case = TRUE), character())
  cfg <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  runner <- grep("(^|  )sector_max_runner_jobs (<-|=) ", cfg, value = TRUE)
  expect_length(runner, 1L)
  expect_match(runner, "A round number unrelated to your limit, 10", fixed = TRUE) # the owner's words of 2026-12-25, in plans/0049
  expect_true(any(grepl("A round number unrelated to your limit, 10", readLines(file.path(project_root, "plans", "0049-sector-scale.md"), warn = FALSE), fixed = TRUE)))
  per_job <- grep("(^|  )sector_shards_per_job (<-|=) ", cfg, value = TRUE)
  expect_length(per_job, 1L)
  expect_no_match(per_job, "measured the start-up share", fixed = TRUE) # a reason the plan does not give
  expect_match(per_job, "plans/0053", fixed = TRUE)
})
