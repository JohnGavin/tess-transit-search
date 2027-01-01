# The hand-off of the chunk chain (GitHub #85; plans/0049-sector-scale.md, the fold of 2027-01-01). The finding: a chunk started by the chain with the
# repository's own token (run 53056657861) finished with success and raised no workflow_run, so sector-chain did not follow (its runs: 53056483677
# then, by hand, 53129593015). The fix: the last job of sector-run, `handoff`, starts sector-chain by workflow_dispatch, which the repository's
# token may start; the chain waits for the run to finish, and a second chain run for the same run does nothing. Offline: the workflow files are
# parsed and never run, and every read of GitHub is a stand-in.
testthat::local_edition(3)

ho_run_wf <- function() yaml::read_yaml(file.path(project_root, ".github", "workflows", "sector-run.yml"))
ho_chain_wf <- function() yaml::read_yaml(file.path(project_root, ".github", "workflows", "sector-chain.yml"))
ho_job <- function() ho_run_wf()$jobs$handoff
ho_jobs <- function() s1_jobs(max_jobs = CONFIG_SECTOR$sector_chunk_units)
ho_stage <- function() CONFIG_SECTOR$sector_chain_stages[1L]
ho_label <- function(chunk, stage = ho_stage()) {
  j <- ho_jobs()
  j$chunk_label[j$stage == stage & j$chunk == chunk][1L]
}
# the `if:` of a job, evaluated here with the words GitHub gives it (strings compare without regard to case): always(), contains(fromJSON('[...]'),
# inputs.stage), the repository variable, ==, && and ||
ho_if <- function(expr, stage, var = "") {
  e <- gsub("\\s+", " ", expr)
  e <- sub("always\\(\\)", "TRUE", e)
  e <- gsub("contains\\(fromJSON\\('(\\[[^']*\\])'\\), inputs\\.stage\\)", "(stage %in% jsonlite::fromJSON('\\1'))", e)
  e <- gsub("vars\\.[A-Z_]+", "tolower(var)", e)
  isTRUE(eval(parse(text = e), list(stage = stage, var = var)))
}
HO_ALL_STAGES <- function() c(CONFIG_SECTOR$sector_stage_keys, "dataset_card", "one_detector_results", "star_index")

# ---- the job that starts the chain ------------------------------------------------------------------------------------------------------------
test_that("sector-run has a last job `handoff` that waits for the preflight and every batch job, and its name is not the name of a runner job", {
  wf <- ho_run_wf()
  expect_false(is.null(wf$jobs$handoff))
  expect_identical(names(wf$jobs), c("preflight", "batch", "card", "star_index", "handoff"))
  expect_identical(wf$jobs$handoff$name, "handoff")
  expect_setequal(as.character(wf$jobs$handoff$needs), c("preflight", "batch")) # `batch` is the matrix: the job waits for every batch job
  # the recorder reads the jobs named `batch <n>` and `shard <n>` only: the hand-off job is neither, so it is never part of the gate
  expect_false(grepl("^(batch|shard) [0-9]+$", wf$jobs$handoff$name))
  expect_false(grepl("^(batch|shard)", wf$jobs$handoff$name))
})

test_that("the job runs after the batch jobs whatever their result, only for a stage of the chain's allow-list, and only while the kill switch is on", {
  expr <- ho_job()[["if"]]
  expect_false(is.null(expr))
  expect_match(expr, "always()", fixed = TRUE)
  var <- CONFIG_SECTOR$sector_chain_switch_var
  expect_match(gsub("\\s+", " ", expr), paste0("vars.", var, " == '' || vars.", var, " == 'true'"), fixed = TRUE)
  for (st in HO_ALL_STAGES()) {
    want <- st %in% CONFIG_SECTOR$sector_chain_stages
    for (v in c("", "true", "TRUE")) expect_identical(ho_if(expr, st, v), want, info = paste(st, v))
    for (v in c("false", "0", "ture", "no")) expect_false(ho_if(expr, st, v), info = paste(st, v)) # the switch off, or a typo: nothing is started
  }
  expect_true(ho_if(expr, CONFIG_SECTOR$sector_chain_stages[1L], "")) # the list is not empty, so the loop above has a TRUE to see
  for (v in c("", "true", "TRUE", "false", "ture")) expect_identical(ho_if(expr, "one_camera", v), sector_chain_enabled(v), info = v)
})

test_that("its permission is `actions: write` and nothing else, no other job of sector-run has a write permission, and it holds no secret and no checkout", {
  wf <- ho_run_wf()
  expect_identical(unlist(ho_job()$permissions), c(actions = "write"))
  for (j in setdiff(names(wf$jobs), "handoff")) expect_true(all(unlist(wf$jobs[[j]]$permissions) == "read"), info = j)
  expect_true(all(unlist(wf$permissions) == "read"))
  steps <- ho_job()$steps
  expect_false(any(vapply(steps, function(s) grepl("checkout|nix|cache", s$uses %||% "", ignore.case = TRUE) || grepl("nix|secrets", s$run %||% "", ignore.case = TRUE), logical(1))))
  expect_false(grepl("secrets|HF_TOKEN|ASTRO_SECTOR", paste(unlist(ho_job()), collapse = " "), ignore.case = TRUE))
  expect_gte(ho_job()[["timeout-minutes"]], 1)
  expect_identical(ho_job()[["timeout-minutes"]], CONFIG_SECTOR$sector_chain_handoff_timeout_minutes) # the wait of the chain is derived from it
  expect_identical(CONFIG_SECTOR$sector_chain_wait_limit_s, CONFIG_SECTOR$sector_chain_handoff_timeout_minutes * 60 * 2)
})

test_that("it starts sector-chain by workflow_dispatch with this run's number, checked to be digits, through environment variables, and nothing else", {
  steps <- ho_job()$steps
  expect_length(steps, 1L)
  s <- steps[[1L]]
  expect_match(s$run, "gh workflow run sector-chain.yml", fixed = TRUE)
  expect_match(s$run, "--ref main", fixed = TRUE)
  expect_match(s$run, "-f run_id=\"$RUN_ID\"", fixed = TRUE)
  expect_true(grepl("^[0-9]+$", s$run, fixed = TRUE)) # the number is checked before it is used
  expect_false(grepl("${{", s$run, fixed = TRUE)) # no value of the event is put into a command
  expect_false(grepl("-f (stage|chunk|label|only)|pr merge|--admin|gh api", s$run))
  expect_identical(s$env$RUN_ID, "${{ github.run_id }}")
  expect_identical(s$env$GH_TOKEN, "${{ github.token }}")
  expect_identical(s$env$GH_REPO, "${{ github.repository }}")
  chain <- ho_chain_wf()
  expect_true(file.exists(file.path(project_root, ".github", "workflows", "sector-chain.yml")))
  expect_identical(chain$name, "sector-chain")
  on <- chain[[intersect(c("on", "TRUE"), names(chain))[1L]]]
  expect_true("run_id" %in% names(on$workflow_dispatch$inputs)) # the input the hand-off sets
})

test_that("a run started by the chain carries its stage and label in its title, so a second chain run can see that the next chunk was started", {
  rn <- ho_run_wf()[["run-name"]]
  expect_false(is.null(rn))
  expect_match(rn, "inputs.stage", fixed = TRUE)
  expect_match(rn, "inputs.label", fixed = TRUE)
})

# ---- the job is not part of the gate --------------------------------------------------------------------------------------------------------
ho_jobs_json <- function(handoff_status = "in_progress") {
  hn <- ho_job()$name
  j <- function(id, name, status, conclusion) sprintf('{"id":%d,"name":"%s","status":"%s","conclusion":%s}', id, name, status,
                                                       if (is.na(conclusion)) "null" else sprintf('"%s"', conclusion))
  paste0('{"jobs":[', paste(c(j(11, "preflight", "completed", "success"), j(12, "batch 1", "completed", "success"), j(13, "batch 2", "completed", "success"),
                               j(14, hn, handoff_status, if (identical(handoff_status, "completed")) "success" else NA)), collapse = ","), "]}")
}

test_that("the hand-off job has no runner-job number: the recorder's job table leaves it out, and the run is identified with it still going", {
  s <- sector_job_states(ho_jobs_json())
  expect_identical(nrow(s), 4L)
  expect_identical(s$kind, c(NA, "batch", "batch", NA))
  expect_identical(sum(!is.na(s$kind)), 2L) # the gate counts the two batch jobs, not the hand-off
  h <- s[s$name == ho_job()$name, ]
  expect_true(is.na(h$kind) && is.na(h$number) && is.na(h$job))
  # the chunk is identified while the hand-off job is the one job still going
  log <- c(paste0("2027-01-01T03:34:30Z stage: ", ho_stage(), "  chunk: 3  label: ", ho_label(3L), " "),
           sprintf("2027-01-01T03:34:30Z jobs:  %d  ( %d  to  %d )", sum(ho_jobs()$stage == ho_stage() & ho_jobs()$chunk == 3L),
                   min(ho_jobs()$job[ho_jobs()$stage == ho_stage() & ho_jobs()$chunk == 3L]), max(ho_jobs()$job[ho_jobs()$stage == ho_stage() & ho_jobs()$chunk == 3L])))
  run <- list(ok = TRUE, id = "1", path = paste0(".github/workflows/", CONFIG_SECTOR$sector_chain_run_workflow), event = "workflow_dispatch",
              head_branch = "main", status = "completed", conclusion = "success", url = "https://example.test/r")
  r <- sector_chain_identify(run, s, function(id) list(ok = TRUE, lines = log, reason = ""), ho_jobs(), CONFIG_SECTOR$sector_stage_keys,
                             CONFIG_SECTOR$sector_chain_stages, run$path)
  expect_identical(r$state, "IDENTIFIED", info = r$reason)
})

test_that("fetching a run for the recorder asks for the log of the batch jobs only, never for the log of the hand-off job", {
  wanted <- character()
  gh <- function(args) {
    p <- args[2L]
    if (grepl("/jobs\\?", p)) return(list(status = 0L, out = ho_jobs_json("completed"), err = character()))
    wanted <<- c(wanted, p)
    list(status = 0L, out = c("2027-01-01T03:00:00Z a log line"), err = character())
  }
  d <- withr::local_tempdir()
  r <- sector_fetch_run("999", "o/r", gh, 2L, 0, d, sleep_fn = function(s) NULL)
  expect_true(r$ok)
  expect_length(wanted, 2L)
  expect_true(all(grepl("/jobs/(12|13)/logs", wanted)))
  expect_false(any(grepl("/jobs/14/", wanted, fixed = TRUE))) # the hand-off job (id 14) is not a job of the gate
  expect_setequal(list.files(d, pattern = "[.]log$"), c("batch-1.log", "batch-2.log"))
})

# ---- the wait for the run to finish -----------------------------------------------------------------------------------------------------------
ho_reader <- function(statuses) {
  i <- 0L
  function() {
    i <<- min(i + 1L, length(statuses))
    s <- statuses[[i]]
    if (is.list(s)) s else list(ok = TRUE, id = "1", status = s, conclusion = NA_character_)
  }
}

test_that("a run that is still going is waited for, each poll after a pause, until it has completed: PASS, with the time it waited", {
  slept <- numeric()
  w <- sector_chain_wait_completed(ho_reader(c("in_progress", "in_progress", "completed")), 600, 15, sleep_fn = function(s) slept <<- c(slept, s))
  expect_identical(w$state, "PASS")
  expect_identical(w$waited_s, 30)
  expect_identical(slept, c(15, 15))
  expect_identical(w$run$status, "completed")
  # a run that has finished is not waited for at all
  slept <- numeric()
  w2 <- sector_chain_wait_completed(ho_reader("completed"), 600, 15, sleep_fn = function(s) slept <<- c(slept, s))
  expect_identical(c(w2$state, w2$waited_s), c("PASS", "0"))
  expect_length(slept, 0L)
})

test_that("a run that never completes is INDETERMINATE after the limit, never a pass, and the wait is bounded by the limit", {
  slept <- numeric()
  reads <- 0L
  never <- function() {
    reads <<- reads + 1L
    list(ok = TRUE, id = "1", status = "in_progress", conclusion = NA_character_)
  }
  w <- sector_chain_wait_completed(never, 100, 30, sleep_fn = function(s) slept <<- c(slept, s))
  expect_identical(w$state, "INDETERMINATE")
  expect_match(w$reason, "did not finish", fixed = TRUE)
  expect_match(w$reason, "100", fixed = TRUE)
  expect_lte(sum(slept), 100)
  expect_identical(reads, 4L) # at 0, 30, 60 and 90 seconds; the next would pass the limit
  # the real limit and poll of the settings: a bounded, positive number of reads
  n <- floor(CONFIG_SECTOR$sector_chain_wait_limit_s / CONFIG_SECTOR$sector_chain_wait_poll_s) + 1
  expect_gt(n, 2)
  expect_lt(n, 200)
})

test_that("a run that cannot be read while waiting is INDETERMINATE at once, and a bad limit or poll is refused", {
  slept <- numeric()
  w <- sector_chain_wait_completed(ho_reader(list(list(ok = FALSE, reason = "HTTP 404"))), 600, 15, sleep_fn = function(s) slept <<- c(slept, s))
  expect_identical(w$state, "INDETERMINATE")
  expect_match(w$reason, "HTTP 404", fixed = TRUE)
  expect_length(slept, 0L)
  for (bad in list(c(NA, 15), c(-1, 15), c(600, 0), c(600, NA), c("a", 15))) {
    expect_error(sector_chain_wait_completed(ho_reader("completed"), bad[[1L]], bad[[2L]], sleep_fn = function(s) NULL), "limit|poll", info = paste(bad, collapse = " "))
  }
})

test_that("the script waits for a run that has not finished before it identifies it, with the limit and poll of the settings", {
  txt <- paste(readLines(file.path(project_root, "scripts", "sector_chain.R"), warn = FALSE), collapse = "\n")
  expect_match(txt, "sector_chain_wait_completed", fixed = TRUE)
  expect_match(txt, "CONFIG_SECTOR$sector_chain_wait_limit_s", fixed = TRUE)
  expect_match(txt, "CONFIG_SECTOR$sector_chain_wait_poll_s", fixed = TRUE)
  expect_no_error(parse(file.path(project_root, "scripts", "sector_chain.R")))
})

# ---- a second chain run for the same run does nothing --------------------------------------------------------------------------------------
ho_runs_json <- function(...) {
  rows <- list(...)
  paste0('{"workflow_runs":[', paste(vapply(rows, function(r) sprintf('{"id":%s,"status":"%s","created_at":"%s","display_title":%s}', r$id, r$status, r$created,
                                                                        if (is.null(r$title)) "null" else sprintf('"%s"', r$title)), character(1)), collapse = ","), "]}")
}
HO_RUN_AT <- "2027-01-01T03:30:00Z"

test_that("the list of runs says whether a run with the next chunk's label was started: its title holds the label as a whole word", {
  nx <- ho_label(4L)
  txt <- ho_runs_json(list(id = 10, status = "completed", created = HO_RUN_AT, title = paste("sector-run", ho_stage(), ho_label(3L))),
                      list(id = 11, status = "in_progress", created = "2027-01-01T03:40:00Z", title = paste("sector-run", ho_stage(), nx)))
  s <- sector_chain_runs_state(txt, "10", HO_RUN_AT, nx)
  expect_true(s$ok)
  expect_true(s$next_started)
  expect_identical(c(s$busy, s$newer), c(1L, 1L))
  none <- ho_runs_json(list(id = 10, status = "completed", created = HO_RUN_AT, title = "sector-run"),
                       list(id = 11, status = "in_progress", created = "2027-01-01T03:40:00Z", title = "sector-run"))
  expect_false(sector_chain_runs_state(none, "10", HO_RUN_AT, nx)$next_started) # a run of the old kind has no label in its title: not seen, so held, never started twice
  # one-camera-1 is not one-camera-10 or one-camera-11: a label counts as a whole word only
  prefix <- ho_runs_json(list(id = 10, status = "completed", created = HO_RUN_AT, title = "sector-run"),
                         list(id = 11, status = "completed", created = "2027-01-01T03:40:00Z", title = "sector-run one_camera one-camera-11"))
  expect_false(sector_chain_runs_state(prefix, "10", HO_RUN_AT, "one-camera-1")$next_started)
  expect_true(sector_chain_runs_state(prefix, "10", HO_RUN_AT, "one-camera-11")$next_started)
  # the run itself is not counted, and a run that lacks a title is a run without one
  own <- ho_runs_json(list(id = 10, status = "completed", created = HO_RUN_AT, title = paste("sector-run", nx)))
  expect_false(sector_chain_runs_state(own, "10", HO_RUN_AT, nx)$next_started)
  expect_false(sector_chain_runs_state(ho_runs_json(list(id = 10, status = "completed", created = HO_RUN_AT)), "10", HO_RUN_AT, nx)$next_started)
})

ho_decide <- function(chunk = 3L, next_started = FALSE, busy = 0L, newer = 0L, next_recorded = FALSE, label_used = FALSE) {
  ident <- list(state = "IDENTIFIED", reason = "", stage = ho_stage(), chunk = chunk, label = ho_label(chunk))
  sector_chain_decide(ident, list(outcome = "PASS", reason_class = "ok"), ho_jobs(), CONFIG_SECTOR$sector_chain_stages, TRUE, busy, newer, next_recorded,
                      label_used, "https://example.test/run/1", next_started = next_started)
}

test_that("PASS with the next chunk already started is left alone, silently and with exit 0; the first chain run for a run still starts the next chunk", {
  first <- ho_decide()
  expect_identical(first$action, "dispatch")
  expect_identical(first$next_chunk, 4L)
  second <- ho_decide(next_started = TRUE, busy = 1L, newer = 1L) # the chunk the first run started is going
  expect_identical(second$action, "none")
  expect_identical(second$state, "PASS")
  expect_identical(second$exit, 0L)
  expect_match(second$reason, "already started", fixed = TRUE)
  expect_true(is.na(second$notice)) # no notice: the owner is told of nothing that went right
  expect_identical(ho_decide(next_started = TRUE)$action, "none") # also when that run has finished meanwhile
})

test_that("whether the next chunk was started that cannot be told is INDETERMINATE and starts nothing; a later run that cannot be matched holds the chain, never starts a chunk twice", {
  u <- ho_decide(next_started = NA)
  expect_identical(u$action, "notice")
  expect_identical(u$exit, 3L)
  expect_identical(u$state, "INDETERMINATE")
  held <- ho_decide(busy = 1L, newer = 1L) # a later run with no label in its title (the old kind of run)
  expect_identical(held$action, "notice")
  expect_identical(held$state, "HELD")
})

test_that("the last chunk, a FAIL, an INDETERMINATE verdict and the switch off are as before, whatever next_started says", {
  n <- max(ho_jobs()$chunk[ho_jobs()$stage == ho_stage()])
  expect_identical(ho_decide(chunk = n, next_started = TRUE)$action, "notice") # the last chunk: the notice that the end check needs a person
  for (o in c("FAIL", "INDETERMINATE")) {
    d <- sector_chain_decide(list(state = "IDENTIFIED", reason = "", stage = ho_stage(), chunk = 3L, label = ho_label(3L)), list(outcome = o, reason_class = "x"),
                             ho_jobs(), CONFIG_SECTOR$sector_chain_stages, TRUE, 0L, 0L, FALSE, FALSE, "u", next_started = TRUE)
    expect_identical(d$action, "notice", info = o)
  }
  off <- sector_chain_decide(list(state = "IDENTIFIED", reason = "", stage = ho_stage(), chunk = 3L, label = ho_label(3L)), list(outcome = "PASS", reason_class = "ok"),
                             ho_jobs(), CONFIG_SECTOR$sector_chain_stages, FALSE, 0L, 0L, FALSE, FALSE, "u", next_started = FALSE)
  expect_identical(off$action, "none")
  expect_identical(off$state, "OFF")
})

test_that("the script tells the decision whether the next chunk was started, from the list of runs and the next chunk's label", {
  txt <- paste(readLines(file.path(project_root, "scripts", "sector_chain.R"), warn = FALSE), collapse = "\n")
  expect_match(txt, "next_started", fixed = TRUE)
  expect_match(txt, "sector_chain_runs_state(runs$out, run_id, read$run$created_at, nx$next_label)", fixed = TRUE)
})

test_that("the chain's header says what was found and no longer says UNVERIFIED about the three levels, and cites the runs", {
  txt <- paste(readLines(file.path(project_root, ".github", "workflows", "sector-chain.yml"), warn = FALSE), collapse = "\n")
  expect_false(grepl("UNVERIFIED: GitHub limits chains of workflow_run to three levels", txt, fixed = TRUE))
  for (id in c("53025210996", "53056483677", "53056657861", "53129593015")) expect_match(txt, id, fixed = TRUE)
  expect_match(txt, "handoff", fixed = TRUE)
})
