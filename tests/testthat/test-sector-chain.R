# The chunk chain (plans/0049-sector-scale.md, last fold; GitHub #85): the decision that records a finished chunk and starts the next, its
# reading of the finished run, the workflow that calls it and its script. Offline: nothing is fetched, recorded or started; the workflow
# file is parsed and never run, and the script is run only on its usage errors.
testthat::local_edition(3)

chain_wf_path <- function() file.path(project_root, ".github", "workflows", "sector-chain.yml")
chain_read_wf <- function() yaml::read_yaml(chain_wf_path())
chain_run_wf <- function() yaml::read_yaml(file.path(project_root, ".github", "workflows", "sector-run.yml"))
chain_jobs <- function() s1_jobs(max_jobs = CONFIG_SECTOR$sector_chunk_units)
chain_stage <- function() CONFIG_SECTOR$sector_chain_stages[1L]
chain_n_chunks <- function(stage = chain_stage()) max(chain_jobs()$chunk[chain_jobs()$stage == stage])
chain_label <- function(stage, chunk) {
  j <- chain_jobs()
  j$chunk_label[j$stage == stage & j$chunk == chunk][1L]
}
chain_fx <- function(name) file.path(project_root, "tests", "testthat", "fixtures", "sector-chain", name)
CHAIN_URL <- "https://example.test/run/1"

# the answer of the identification of a finished chunk
chain_ident <- function(stage = chain_stage(), chunk = 1L, state = "IDENTIFIED", reason = "") {
  list(state = state, reason = reason, stage = stage, chunk = chunk, label = chain_label(stage, chunk))
}

chain_decide <- function(ident = chain_ident(), outcome = "PASS", reason = "ok", enabled = TRUE, busy = 0L, newer = 0L, next_recorded = FALSE,
                         label_used = FALSE, allowed = CONFIG_SECTOR$sector_chain_stages) {
  verdict <- if (is.null(outcome)) NULL else list(outcome = outcome, reason_class = reason)
  sector_chain_decide(ident, verdict, chain_jobs(), allowed, enabled, busy, newer, next_recorded, label_used, CHAIN_URL)
}

# ---- the settings -----------------------------------------------------------------------------------------------------------------------
test_that("the chain acts on stage 2 only: its allow-list is derived from the stage keys, holds the second and never the third", {
  keys <- CONFIG_SECTOR$sector_stage_keys
  expect_identical(CONFIG_SECTOR$sector_chain_stages, keys[2L])
  expect_false(keys[3L] %in% CONFIG_SECTOR$sector_chain_stages) # stage 3 has no go-ahead (plan 0049, last fold)
  expect_false(keys[1L] %in% CONFIG_SECTOR$sector_chain_stages)
  expect_false(CONFIG_SECTOR$sector_chain_branch %in% c("main", "master", ""))
  expect_match(CONFIG_SECTOR$sector_chain_switch_var, "^[A-Z][A-Z0-9_]*$")
  expect_true(file.exists(file.path(project_root, ".github", "workflows", CONFIG_SECTOR$sector_chain_run_workflow)))
})

# ---- the kill switch --------------------------------------------------------------------------------------------------------------------
test_that("the kill switch: an unset variable or `true` lets the chain act, any other value (false, a typo) stops it", {
  expect_true(sector_chain_enabled(""))
  expect_true(sector_chain_enabled("true"))
  expect_true(sector_chain_enabled("TRUE"))
  for (v in c("false", "False", "0", "no", "off", "ture", "1", "yes", " false")) expect_false(sector_chain_enabled(v), info = v)
  expect_error(sector_chain_enabled(NA_character_), "switch")
  expect_error(sector_chain_enabled(c("true", "")), "switch")
  expect_error(sector_chain_enabled(TRUE), "switch")
})

# ---- the decision -----------------------------------------------------------------------------------------------------------------------
test_that("PASS on a chunk with a next chunk starts the next chunk, with the label the job list gives it, and says nothing to anyone", {
  for (k in seq_len(chain_n_chunks() - 1L)) {
    d <- chain_decide(chain_ident(chunk = k))
    expect_identical(d$action, "dispatch", info = as.character(k))
    expect_identical(d$stage, chain_stage())
    expect_identical(d$next_chunk, k + 1L, info = as.character(k))
    expect_identical(d$next_label, chain_label(chain_stage(), k + 1L), info = as.character(k))
    expect_identical(d$exit, 0L)
    expect_true(is.na(d$notice))
  }
  expect_gt(chain_n_chunks(), 1L) # stage 2 is more than one chunk, so the loop above is not empty
})

test_that("PASS on the last chunk starts nothing and opens a notice that the end check and stage 3 need a person", {
  d <- chain_decide(chain_ident(chunk = chain_n_chunks()))
  expect_identical(d$action, "notice")
  expect_identical(d$exit, 0L)
  expect_true(is.na(d$next_chunk))
  expect_match(d$notice, "plan 0054", fixed = TRUE)
  expect_match(d$notice, "stage 3", fixed = TRUE)
  expect_match(d$notice, chain_label(chain_stage(), chain_n_chunks()), fixed = TRUE)
  expect_match(d$notice, CHAIN_URL, fixed = TRUE)
})

test_that("INDETERMINATE and FAIL start nothing, give the exit status of the outcome and a notice with the stage, chunk, label, verdict and run link", {
  i <- chain_decide(outcome = "INDETERMINATE", reason = "job_running")
  expect_identical(i$action, "notice")
  expect_identical(i$exit, 3L)
  f <- chain_decide(outcome = "FAIL", reason = "item6_mast")
  expect_identical(f$action, "notice")
  expect_identical(f$exit, 1L)
  for (d in list(i, f)) {
    expect_match(d$notice, chain_stage(), fixed = TRUE)
    expect_match(d$notice, chain_label(chain_stage(), 1L), fixed = TRUE)
    expect_match(d$notice, "chunk: 1", fixed = TRUE)
    expect_match(d$notice, CHAIN_URL, fixed = TRUE)
  }
  expect_match(i$notice, "INDETERMINATE", fixed = TRUE)
  expect_match(i$notice, "job_running", fixed = TRUE)
  expect_match(f$notice, "FAIL", fixed = TRUE)
  expect_match(f$notice, "recorded owner GO", fixed = TRUE) # plan 0049: after FAIL or INDETERMINATE the next chunk needs one
})

test_that("a verdict that is missing or not one of the three outcomes is INDETERMINATE, never a pass", {
  for (o in list(NULL, NA_character_, "", "OK", "pass", "REPORTED")) {
    d <- chain_decide(outcome = o)
    expect_identical(d$action, "notice", info = deparse(o))
    expect_identical(d$exit, 3L, info = deparse(o))
    expect_identical(d$state, "INDETERMINATE", info = deparse(o))
  }
})

test_that("a run that could not be identified is INDETERMINATE with a notice and starts nothing, and a run to ignore is ignored without a word", {
  d <- chain_decide(ident = chain_ident(state = "INDETERMINATE", reason = "the preflight job printed no plan"))
  expect_identical(d$action, "notice")
  expect_identical(d$exit, 3L)
  expect_match(d$notice, "the preflight job printed no plan", fixed = TRUE)
  g <- chain_decide(ident = chain_ident(state = "IGNORE", reason = "not a dispatch"))
  expect_identical(g$action, "none")
  expect_identical(g$exit, 0L)
  expect_true(is.na(g$notice))
})

test_that("a stage that is not in the allow-list is never started, whatever the verdict", {
  for (st in setdiff(CONFIG_SECTOR$sector_stage_keys, CONFIG_SECTOR$sector_chain_stages)) {
    d <- chain_decide(ident = chain_ident(stage = st, chunk = 1L))
    expect_identical(d$action, "none", info = st)
  }
  expect_identical(chain_decide(allowed = character())$action, "none")
})

test_that("the kill switch off does nothing at all: no dispatch and no notice, even for a FAIL", {
  for (o in c("PASS", "FAIL", "INDETERMINATE")) {
    d <- chain_decide(outcome = o, enabled = FALSE)
    expect_identical(d$action, "none", info = o)
    expect_true(is.na(d$notice), info = o)
    expect_identical(d$exit, 0L)
  }
})

test_that("nothing is started twice: a next chunk already recorded, or its label already in the run log, is left alone", {
  expect_identical(chain_decide(next_recorded = TRUE)$action, "none")
  expect_identical(chain_decide(label_used = TRUE)$action, "none")
  expect_match(chain_decide(label_used = TRUE)$reason, "label", fixed = TRUE)
})

test_that("another sector-run that is not finished, or one started after this one, holds the chain with a notice; a count that could not be read is INDETERMINATE", {
  for (b in list(list(busy = 1L), list(newer = 2L))) {
    d <- do.call(chain_decide, b)
    expect_identical(d$action, "notice", info = names(b))
    expect_identical(d$state, "HELD", info = names(b))
    expect_identical(d$exit, 0L)
  }
  for (b in list(list(busy = NA_integer_), list(newer = NA_integer_), list(next_recorded = NA), list(label_used = NA))) {
    d <- do.call(chain_decide, b)
    expect_identical(d$action, "notice", info = names(b))
    expect_identical(d$exit, 3L, info = names(b))
  }
})

test_that("truth table: a chunk is started exactly when the verdict is PASS, the stage is allowed, the switch is on, nothing else runs, nothing is recorded or labelled, and a next chunk exists", {
  last <- chain_n_chunks()
  n <- 0L
  for (o in c("PASS", "FAIL", "INDETERMINATE", NA_character_)) {
    for (en in c(TRUE, FALSE)) {
      for (busy in c(0L, 1L, NA_integer_)) {
        for (rec in c(FALSE, TRUE, NA)) {
          for (used in c(FALSE, TRUE)) {
            for (k in c(1L, last)) {
              d <- chain_decide(chain_ident(chunk = k), outcome = o, enabled = en, busy = busy, next_recorded = rec, label_used = used)
              want <- identical(o, "PASS") && en && identical(busy, 0L) && identical(rec, FALSE) && !used && k < last
              expect_identical(d$action == "dispatch", want, info = paste(o, en, busy, rec, used, k))
              n <- n + 1L
            }
          }
        }
      }
    }
  }
  expect_identical(n, 4L * 2L * 3L * 3L * 2L * 2L)
})

test_that("the notice is plain text with the fields and no markup, and the output writer carries a multi-line value safely", {
  t <- sector_chain_notice("FAIL", chain_stage(), 2L, "one-camera-2", "item4_size", CHAIN_URL, "fail")
  expect_match(t, "stage: one_camera", fixed = TRUE)
  expect_match(t, "chunk: 2", fixed = TRUE)
  expect_match(t, "label: one-camera-2", fixed = TRUE)
  expect_match(t, "verdict: FAIL", fixed = TRUE)
  expect_match(t, "run: https://example.test/run/1", fixed = TRUE)
  expect_false(grepl("[`*#<>|]", t))
  lines <- sector_chain_output_lines(list(action = "notice", notice = t, exit = 3L, next_chunk = NA_integer_))
  expect_identical(lines[1L], "action=notice")
  expect_true("exit=3" %in% lines)
  expect_true("next_chunk=" %in% lines) # an NA is an empty output
  start <- grep("^notice<<", lines)
  expect_length(start, 1L)
  delim <- sub("^notice<<", "", lines[start])
  expect_identical(lines[start + 1L + length(strsplit(t, "\n", fixed = TRUE)[[1L]])], delim)
  expect_error(sector_chain_output_lines(list("a")), "named")
  expect_error(sector_chain_output_lines(list(notice = "x\nSECTOR_CHAIN_EOF\ny")), "delimiter")
  expect_error(sector_chain_output_lines(list(a = c("1", "2"))), "one value")
})

# ---- the preflight lines and the finished run -----------------------------------------------------------------------------------------
test_that("the plan lines of a real preflight log are read: stage, chunk, label and the units of the chunk", {
  p <- sector_chain_plan_line(readLines(chain_fx("preflight_log_excerpt.txt"), warn = FALSE))
  expect_true(p$ok, info = p$reason)
  expect_identical(p$stage, "one_camera")
  expect_identical(p$chunk, 1L)
  expect_identical(p$label, "one-camera-1")
  j <- chain_jobs()
  c1 <- j[j$stage == "one_camera" & j$chunk == 1L, ]
  expect_identical(c(p$n_jobs, p$first_job, p$last_job), c(nrow(c1), min(c1$job), max(c1$job))) # the log's own numbers are the chunk's
})

test_that("plan lines that are absent, doubled with different values, or malformed are not read", {
  ok <- c("2026-12-31T15:43:30Z stage: one_camera  chunk: 1  label: one-camera-1 ", "2026-12-31T15:43:31Z jobs:  80  ( 111  to  190 )")
  expect_true(sector_chain_plan_line(ok)$ok)
  expect_true(sector_chain_plan_line(c(ok, ok))$ok) # the same pair twice is the same plan
  expect_false(sector_chain_plan_line(character())$ok)
  expect_false(sector_chain_plan_line(ok[2L])$ok)
  expect_false(sector_chain_plan_line(ok[1L])$ok)
  expect_false(sector_chain_plan_line(c(ok, "stage: one_camera  chunk: 2  label: one-camera-2 "))$ok)
  expect_false(sector_chain_plan_line(c("stage: one_camera  chunk: x  label: one-camera-1", ok[2L]))$ok)
  expect_false(sector_chain_plan_line(c("stage: one_camera  chunk: 1  label: Bad Label", ok[2L]))$ok)
  expect_false(sector_chain_plan_line(c(ok[1L], "jobs:  80  ( 190  to  111 )"))$ok)
  expect_match(sector_chain_plan_line(character())$reason, "plan", fixed = TRUE)
})

chain_run <- function(...) {
  utils::modifyList(list(ok = TRUE, id = "52992756411", path = ".github/workflows/sector-run.yml", event = "workflow_dispatch",
                         head_branch = "main", status = "completed", conclusion = "success", url = CHAIN_URL), list(...))
}
chain_states <- function(preflight = "success") {
  data.frame(name = c("preflight", "star_index", "card", "batch 1"), id = c(11, 12, 13, 14), status = "completed",
             conclusion = c(preflight, "skipped", "skipped", "success"), stringsAsFactors = FALSE)
}
# the preflight log of a chunk, as the script prints it, from the job list
chain_log <- function(stage = chain_stage(), chunk = 1L, label = chain_label(stage, chunk), n = NULL, first = NULL, last = NULL) {
  j <- chain_jobs()
  c1 <- j[j$stage == stage & j$chunk == chunk, ]
  c(paste0("2026-12-31T15:43:30Z stage: ", stage, "  chunk: ", chunk, "  label: ", label, " "),
    sprintf("2026-12-31T15:43:30Z jobs:  %d  ( %d  to  %d )", n %||% nrow(c1), first %||% min(c1$job), last %||% max(c1$job)))
}
chain_identify <- function(run = chain_run(), states = chain_states(), log = chain_log(), calls = NULL) {
  log_fn <- function(id) {
    if (!is.null(calls)) calls$n <- calls$n + 1L
    if (is.null(log)) list(ok = FALSE, lines = character(), reason = "no log") else list(ok = TRUE, lines = log, reason = "")
  }
  sector_chain_identify(run, states, log_fn, chain_jobs(), CONFIG_SECTOR$sector_stage_keys, CONFIG_SECTOR$sector_chain_stages,
                        paste0(".github/workflows/", CONFIG_SECTOR$sector_chain_run_workflow))
}

test_that("a finished dispatch of a chunk of an allowed stage on main is identified by the stage, chunk and label of its preflight log", {
  for (k in seq_len(chain_n_chunks())) {
    r <- chain_identify(log = chain_log(chunk = k))
    expect_identical(r$state, "IDENTIFIED", info = paste(k, r$reason))
    expect_identical(c(r$stage, r$chunk, r$label), c(chain_stage(), k, chain_label(chain_stage(), k)))
  }
})

test_that("a run that is not a stage chunk is ignored, and its log is not even fetched", {
  calls <- new.env()
  calls$n <- 0L
  skip_states <- chain_states()
  skip_states$conclusion[1L] <- "skipped" # a star index or a card: the preflight job does not run
  cases <- list(chain_identify(run = chain_run(event = "push"), calls = calls), chain_identify(run = chain_run(head_branch = "feat/x"), calls = calls),
                chain_identify(run = chain_run(path = ".github/workflows/tests.yml"), calls = calls),
                chain_identify(states = skip_states, calls = calls))
  for (r in cases) expect_identical(r$state, "IGNORE", info = r$reason)
  expect_identical(calls$n, 0L)
})

test_that("a stage that is not in the allow-list is ignored: the first stage, the third stage, the fill", {
  for (st in setdiff(CONFIG_SECTOR$sector_stage_keys, CONFIG_SECTOR$sector_chain_stages)) {
    r <- chain_identify(log = chain_log(stage = st, chunk = 1L))
    expect_identical(r$state, "IGNORE", info = st)
    expect_match(r$reason, "allow-list", fixed = TRUE)
  }
  fill <- c("2026-12-27T20:15:41Z stage: one_detector_results  chunk: 1  label: one-detector-fill-2 ", "2026-12-27T20:15:41Z jobs:  109  ( 1  to  109 )")
  expect_identical(chain_identify(log = fill)$state, "IGNORE")
})

test_that("what cannot be told is INDETERMINATE, with a reason: a run still going, no preflight job, no log, no plan, a re-run label, part of a chunk, a chunk that does not exist", {
  expect_identical(chain_identify(run = chain_run(status = "in_progress"))$state, "INDETERMINATE")
  expect_identical(chain_identify(states = chain_states()[-1L, ])$state, "INDETERMINATE")
  running <- chain_states()
  running$status[1L] <- "in_progress"
  expect_identical(chain_identify(states = running)$state, "INDETERMINATE")
  expect_identical(chain_identify(log = NULL)$state, "INDETERMINATE")
  expect_identical(chain_identify(log = c("nothing", "here"))$state, "INDETERMINATE")
  r <- chain_identify(log = chain_log(label = "one-camera-1b")) # a re-run of failed units has its own label
  expect_identical(r$state, "INDETERMINATE")
  expect_match(r$reason, "label", fixed = TRUE)
  p <- chain_identify(log = chain_log(n = 3L)) # an `only` re-run covers part of the chunk
  expect_identical(p$state, "INDETERMINATE")
  expect_match(p$reason, "whole chunk", fixed = TRUE)
  expect_identical(chain_identify(log = chain_log(first = 112L))$state, "INDETERMINATE")
  expect_identical(chain_identify(log = chain_log(last = 189L))$state, "INDETERMINATE")
  nochunk <- c("Z stage: one_camera  chunk: 99  label: one-camera-99", "Z jobs:  80  ( 111  to  190 )")
  expect_identical(chain_identify(log = nochunk)$state, "INDETERMINATE")
  expect_identical(chain_identify(run = list(ok = FALSE, reason = "the run could not be read"))$state, "INDETERMINATE")
})

test_that("the run record and the run list are read from the API's JSON, and a text that is not JSON is not a run", {
  txt <- '{"id":52992756411,"name":"sector-run","path":".github/workflows/sector-run.yml","event":"workflow_dispatch","head_branch":"main","status":"completed","conclusion":"success","html_url":"https://example.test/r","created_at":"2026-12-31T15:42:08Z"}'
  r <- sector_chain_run_facts(txt)
  expect_true(r$ok)
  expect_identical(c(r$id, r$event, r$head_branch, r$status, r$conclusion, r$created_at), c("52992756411", "workflow_dispatch", "main", "completed", "success", "2026-12-31T15:42:08Z"))
  expect_false(sector_chain_run_facts("<html>")$ok)
  expect_false(sector_chain_run_facts('{"id":1}')$ok)
  list_txt <- '{"workflow_runs":[{"id":10,"status":"completed","created_at":"2026-12-31T15:42:08Z"},{"id":11,"status":"in_progress","created_at":"2026-12-31T16:00:00Z"},{"id":9,"status":"completed","created_at":"2026-12-30T10:00:00Z"}]}'
  s <- sector_chain_runs_state(list_txt, "10", "2026-12-31T15:42:08Z")
  expect_true(s$ok)
  expect_identical(c(s$busy, s$newer), c(1L, 1L)) # run 11 is not finished and was started after run 10
  s2 <- sector_chain_runs_state(list_txt, "11", "2026-12-31T16:00:00Z")
  expect_identical(c(s2$busy, s2$newer), c(0L, 0L)) # the run itself is not counted
  expect_false(sector_chain_runs_state("[]", "10", "2026-12-31T15:42:08Z")$ok)
  expect_false(sector_chain_runs_state("<html>", "10", "2026-12-31T15:42:08Z")$ok)
  expect_false(sector_chain_runs_state('{"workflow_runs":[{"id":10}]}', "10", "2026-12-31T15:42:08Z")$ok)
})

test_that("the run, its jobs and its preflight log are read with read-only gh calls and the chunk is identified from them end to end; a lost network is waited out and ends INDETERMINATE", {
  run_json <- sprintf('{"id":52992756411,"name":"sector-run","path":".github/workflows/sector-run.yml","event":"workflow_dispatch","head_branch":"main","status":"completed","conclusion":"success","html_url":"%s","created_at":"2026-12-31T15:42:08Z"}', CHAIN_URL)
  jobs_json <- '{"jobs":[{"id":11,"name":"preflight","status":"completed","conclusion":"success"},{"id":12,"name":"batch 1","status":"completed","conclusion":"success"}]}'
  calls <- list()
  gh <- function(args) {
    calls[[length(calls) + 1L]] <<- args
    p <- args[2L]
    if (grepl("/jobs/11/logs$", p)) return(list(status = 0L, out = chain_log(chunk = 2L), err = character()))
    if (grepl("/runs/52992756411/jobs", p, fixed = TRUE)) return(list(status = 0L, out = jobs_json, err = character()))
    if (grepl("/runs/52992756411$", p)) return(list(status = 0L, out = run_json, err = character()))
    list(status = 1L, out = character(), err = "HTTP 404 not found")
  }
  r <- sector_chain_read_run("52992756411", "owner/repo", gh, 3L, 0, sleep_fn = function(s) NULL)
  expect_true(r$run$ok)
  id <- sector_chain_identify(r$run, r$states, r$log_fn, chain_jobs(), CONFIG_SECTOR$sector_stage_keys, CONFIG_SECTOR$sector_chain_stages,
                              paste0(".github/workflows/", CONFIG_SECTOR$sector_chain_run_workflow))
  expect_identical(c(id$state, id$stage, id$chunk, id$label), c("IDENTIFIED", chain_stage(), "2", chain_label(chain_stage(), 2L)))
  expect_identical(vapply(calls, function(a) a[1L], character(1)), rep("api", length(calls)))
  expect_false(any(unlist(calls) %in% c("-X", "--method", "-f", "-F", "--field", "--raw-field", "--input"))) # reads only
  # a run that does not exist: no run, so INDETERMINATE and no log call
  missing <- sector_chain_read_run("999", "owner/repo", gh, 3L, 0, sleep_fn = function(s) NULL)
  expect_false(missing$run$ok)
  expect_identical(sector_chain_identify(missing$run, missing$states, missing$log_fn, chain_jobs(), CONFIG_SECTOR$sector_stage_keys,
                                         CONFIG_SECTOR$sector_chain_stages, "x")$state, "INDETERMINATE")
  # a lost network is retried the number of times given, then INDETERMINATE (never a pass, never a FAIL)
  tries <- 0L
  down <- function(args) {
    tries <<- tries + 1L
    list(status = 1L, out = character(), err = "dial tcp: i/o timeout")
  }
  waits <- 0
  net <- sector_chain_read_run("52992756411", "owner/repo", down, 4L, 7, sleep_fn = function(s) waits <<- waits + s)
  expect_false(net$run$ok)
  expect_match(net$run$reason, "network_cap", fixed = TRUE)
  expect_identical(tries, 4L)
  expect_identical(waits, 21) # three waits between four tries
})

test_that("the records branch holds records only: the file filter of the workflow admits the recorder's tables of every chunk and the run log, and nothing else", {
  prep <- Filter(function(s) identical(s$name, "Prepare the records branch"), chain_read_wf()$jobs$record$steps)
  expect_length(prep, 1L)
  pat <- sub(".*grep -Ev '([^']+)'.*", "\\1", grep("grep -Ev", strsplit(prep[[1L]]$run, "\n")[[1L]], value = TRUE))
  expect_length(pat, 1L)
  jobs <- chain_jobs()
  stages <- CONFIG_SECTOR$sector_stage_keys
  mine <- character()
  for (st in stages) for (k in unique(jobs$chunk[jobs$stage == st])) mine <- c(mine, sector_record_paths(st, "plans", stages, k))
  expect_gt(length(mine), 20L)
  expect_true(all(grepl(pat, c(mine, CONFIG$run_log_csv))))
  for (other in c("config.R", "R/sector_chain.R", "plans/0049-sector-scale.md", ".github/workflows/sector-run.yml", "plans/sector_one_camera_close_gate.csv",
                  "plans/sector_one_camera_chunk1_jobs.csv.bak", "plans/sector_one_camera_chunk_jobs.csv", "scripts/plans/run_log.csv", "plans/run_log.csv.old")) {
    expect_false(grepl(pat, other), info = other)
  }
})

test_that("a notice of a kind that is not one of the four is refused", {
  expect_error(sector_chain_notice("FAIL", chain_stage(), 1L, "a", "x", CHAIN_URL, "pr_failed"), "kind")
  expect_error(sector_chain_notice("FAIL", chain_stage(), 1L, "a", "x", CHAIN_URL, "other"), "kind")
})

# ---- the recorder's verdict and the tables ------------------------------------------------------------------------------------------------
chain_write_tables <- function(dir, stage = chain_stage(), chunk = 1L, outcome = "PASS", run_id = "52992756411", half = FALSE) {
  p <- sector_record_paths(stage, dir, CONFIG_SECTOR$sector_stage_keys, chunk)
  utils::write.csv(data.frame(stage = stage, job = 111L, run_id = run_id), p[["jobs"]], row.names = FALSE)
  if (!half) {
    utils::write.csv(data.frame(stage = stage, part = c("chunk", "gate"), kind = "judged", outcome = c("PASS", outcome), reason_class = c("ok", "x"),
                                value = ""), p[["gate"]], row.names = FALSE)
  }
  p
}

test_that("the verdict is the `gate` row of the committed gate table, and a table without one, or an unreadable one, has none", {
  d <- withr::local_tempdir()
  p <- chain_write_tables(d, outcome = "FAIL")
  v <- sector_chain_table_verdict(p[["gate"]])
  expect_identical(v$outcome, "FAIL")
  expect_identical(v$reason_class, "x")
  expect_null(sector_chain_table_verdict(file.path(d, "none.csv")))
  writeLines("a,b\n1,2", file.path(d, "junk.csv"))
  expect_null(sector_chain_table_verdict(file.path(d, "junk.csv")))
  utils::write.csv(data.frame(stage = "s", part = "gate", kind = "reported", outcome = "REPORTED", reason_class = "", value = ""), file.path(d, "rep.csv"), row.names = FALSE)
  expect_null(sector_chain_table_verdict(file.path(d, "rep.csv")))
})

chain_record <- function(dir, status = 0L, outcome = "PASS", write = TRUE, run_id = "52992756411", stage = chain_stage(), chunk = 1L) {
  calls <- new.env()
  calls$n <- 0L
  fn <- function(stage, chunk, run_id, label) {
    calls$n <- calls$n + 1L
    if (write) chain_write_tables(dir, stage, chunk, outcome, run_id)
    status
  }
  r <- sector_chain_record(stage, chunk, run_id, chain_label(stage, chunk), dir, CONFIG_SECTOR$sector_stage_keys, fn)
  r$calls <- calls$n
  r
}

test_that("a chunk is recorded by the recorder and its verdict read back from the table; the recorder's exit status and the table must agree", {
  for (cs in list(list(0L, "PASS"), list(1L, "FAIL"))) {
    d <- withr::local_tempdir()
    r <- chain_record(d, status = cs[[1L]], outcome = cs[[2L]])
    expect_identical(r$verdict, cs[[2L]])
    expect_true(r$recorded)
    expect_false(r$resumed)
    expect_identical(r$calls, 1L)
  }
  d <- withr::local_tempdir()
  expect_identical(chain_record(d, status = 0L, outcome = "FAIL")$verdict, "INDETERMINATE") # exit says PASS, the table says FAIL
  d2 <- withr::local_tempdir()
  expect_identical(chain_record(d2, status = 1L, outcome = "PASS")$verdict, "INDETERMINATE")
  d3 <- withr::local_tempdir()
  expect_identical(chain_record(d3, status = 0L, write = FALSE)$verdict, "INDETERMINATE") # PASS and no table
  d4 <- withr::local_tempdir()
  r4 <- chain_record(d4, status = 3L, outcome = "INDETERMINATE")
  expect_identical(r4$verdict, "INDETERMINATE")
  d5 <- withr::local_tempdir()
  expect_identical(chain_record(d5, status = 3L, write = FALSE)$verdict, "INDETERMINATE") # a job still running: nothing was written
  d6 <- withr::local_tempdir()
  r6 <- chain_record(d6, status = 2L, write = FALSE)
  expect_identical(r6$verdict, "INDETERMINATE")
  expect_match(r6$reason, "2", fixed = TRUE)
  expect_false(r6$recorded)
})

test_that("a chunk already recorded is not recorded again: the tables are read, after a check that they hold this run's id; half a record is INDETERMINATE", {
  d <- withr::local_tempdir()
  chain_write_tables(d, outcome = "PASS")
  r <- chain_record(d)
  expect_true(r$resumed)
  expect_identical(r$calls, 0L)
  expect_identical(r$verdict, "PASS")
  other <- withr::local_tempdir()
  chain_write_tables(other, run_id = "111")
  o <- chain_record(other)
  expect_identical(o$verdict, "INDETERMINATE")
  expect_identical(o$calls, 0L)
  expect_match(o$reason, "another run", fixed = TRUE)
  h <- withr::local_tempdir()
  chain_write_tables(h, half = TRUE)
  expect_identical(chain_record(h)$verdict, "INDETERMINATE")
  expect_identical(chain_record(h)$calls, 0L)
})

test_that("only the recorder's own files may change: the two tables of the chunk and the run log; anything else stops the commit", {
  p <- sector_record_paths(chain_stage(), "plans", CONFIG_SECTOR$sector_stage_keys, 2L)
  ok <- c(paste0("?? ", p[["jobs"]]), paste0("?? ", p[["gate"]]), " M plans/run_log.csv")
  expect_identical(sector_chain_unexpected_changes(ok, chain_stage(), 2L, CONFIG_SECTOR$sector_stage_keys, CONFIG$run_log_csv), character())
  expect_identical(sector_chain_unexpected_changes(character(), chain_stage(), 2L, CONFIG_SECTOR$sector_stage_keys, CONFIG$run_log_csv), character())
  bad <- c(ok, " M config.R", "?? plans/sector_one_camera_chunk3_jobs.csv", " M plans/sector_one_camera_chunk2_gate.csv", "D  plans/run_log.csv")
  found <- sector_chain_unexpected_changes(bad, chain_stage(), 2L, CONFIG_SECTOR$sector_stage_keys, CONFIG$run_log_csv)
  expect_true(all(c("config.R", "plans/sector_one_camera_chunk3_jobs.csv") %in% found))
  expect_true("plans/run_log.csv" %in% found) # a deletion of the log is not an append
  expect_true("plans/sector_one_camera_chunk2_gate.csv" %in% found) # a table of the chunk may be added, never changed
  expect_identical(sector_chain_unexpected_changes("R  old.R -> plans/run_log.csv", chain_stage(), 2L, CONFIG_SECTOR$sector_stage_keys, CONFIG$run_log_csv), "old.R -> plans/run_log.csv")
})

test_that("a label is used when the run log already holds it for the sector gate, and the next chunk is recorded when either of its tables exists", {
  d <- withr::local_tempdir()
  log <- file.path(d, "run_log.csv")
  expect_false(sector_chain_label_used(log, "one-camera-2")) # no log yet: nothing used
  rows <- data.frame(stage = c(SECTOR_RECORD_LOG_STAGE, "other"), run = c("one-camera-1", "one-camera-2"), step = "setup", stars = 1, n_workers = 1, seconds = 1,
                     bytes_out = NA_real_, git_sha = "x", timestamp_utc = "2026-12-31T00:00:00Z", source_hash = "x", stringsAsFactors = FALSE)
  rows <- rows[, intersect(RUN_LOG_COLUMNS, names(rows))]
  utils::write.csv(rows, log, row.names = FALSE, na = "")
  expect_true(sector_chain_label_used(log, "one-camera-1"))
  expect_false(sector_chain_label_used(log, "one-camera-2")) # the label of another stage of the log is not a sector gate
  writeLines("not,a,run,log", log)
  expect_true(is.na(sector_chain_label_used(log, "one-camera-1"))) # unreadable is unknown, never "unused"
  q <- withr::local_tempdir()
  expect_false(sector_chain_next_recorded(q, chain_stage(), 2L, CONFIG_SECTOR$sector_stage_keys))
  chain_write_tables(q, chunk = 2L, half = TRUE)
  expect_true(sector_chain_next_recorded(q, chain_stage(), 2L, CONFIG_SECTOR$sector_stage_keys))
})

test_that("the next chunk and its label come from the job list; the last chunk has none", {
  n <- chain_n_chunks()
  for (k in seq_len(n)) {
    x <- sector_chain_next(chain_jobs(), chain_stage(), k)
    expect_identical(x$n_chunks, n)
    expect_identical(x$next_chunk, if (k < n) k + 1L else NA_integer_, info = as.character(k))
    expect_identical(x$next_label, if (k < n) chain_label(chain_stage(), k + 1L) else NA_character_, info = as.character(k))
  }
  expect_error(sector_chain_next(chain_jobs(), chain_stage(), n + 1L), "chunk")
  expect_error(sector_chain_next(chain_jobs(), "no_such_stage", 1L), "stage")
})

# ---- the workflow file ------------------------------------------------------------------------------------------------------------------------
chain_wf_steps <- function(wf, job) wf$jobs[[job]]$steps
chain_all_run <- function(wf) unlist(lapply(wf$jobs, function(j) vapply(j$steps, function(s) s$run %||% "", character(1))))

test_that("the chain workflow exists, is tracked, and follows the hosted-minutes rules of test-ci-budget", {
  expect_true(expect_tracked(chain_wf_path()))
  v <- ci_budget_check(chain_wf_path())
  expect_equal(nrow(v), 0L, info = ci_budget_report(v))
})

test_that("it starts when a sector-run finishes on main, or by hand with a run id; sector-run itself stays dispatch-only", {
  wf <- chain_read_wf()
  on <- wf[[intersect(c("on", "TRUE"), names(wf))[1L]]]
  expect_setequal(names(on), c("workflow_run", "workflow_dispatch"))
  expect_identical(as.character(on$workflow_run$workflows), chain_run_wf()$name)
  expect_identical(as.character(on$workflow_run$types), "completed")
  expect_identical(as.character(on$workflow_run$branches), "main")
  expect_identical(names(on$workflow_dispatch$inputs), "run_id")
  expect_true(isTRUE(on$workflow_dispatch$inputs$run_id$required))
  expect_identical(ci_budget_trigger_block(chain_run_wf())$names, "workflow_dispatch") # nothing about sector-run changed
  lines <- readLines(chain_wf_path(), warn = FALSE)
  at <- grep("^\\s+workflow_run:", lines)
  expect_length(at, 1L)
  expect_match(lines[at - 1L], "^\\s+# workflow-run-ok: ")
})

test_that("permissions: read-only by default; contents and pull-requests write only in the job that records; actions write only in the job that starts the next chunk", {
  wf <- chain_read_wf()
  expect_identical(unlist(wf$permissions), c(contents = "read"))
  expect_setequal(names(wf$jobs), c("record", "after"))
  rec <- unlist(wf$jobs$record$permissions)
  nxt <- unlist(wf$jobs$after$permissions)
  expect_identical(rec[["contents"]], "write")
  expect_identical(rec[["pull-requests"]], "write")
  expect_identical(rec[["actions"]], "read")
  expect_false("actions" %in% names(rec) && rec[["actions"]] == "write")
  expect_identical(nxt[["actions"]], "write")
  expect_identical(nxt[["issues"]], "write")
  expect_false(any(c("contents", "pull-requests") %in% names(nxt[nxt == "write"])))
  expect_setequal(names(rec), c("contents", "pull-requests", "actions"))
  expect_setequal(names(nxt), c("actions", "issues", "contents"))
  expect_identical(nxt[["contents"]], "read")
})

test_that("the Hugging Face token and every secret are absent from the chain workflow, and so is the sector dataset's name", {
  txt <- paste(readLines(chain_wf_path(), warn = FALSE), collapse = "\n")
  expect_false(grepl("HF_TOKEN|HUGGING|secrets|ASTRO_SECTOR|hf upload|huggingface", txt, ignore.case = TRUE))
  expect_false(grepl(CONFIG_SECTOR$sector_secret_name, txt, fixed = TRUE))
  expect_false(grepl(CONFIG_SECTOR$sector_hf_repo, txt, fixed = TRUE))
  expect_false(grepl("/Users/|tess-qlp|_private", txt))
  expect_match(txt, "github.token", fixed = TRUE) # the one token it has
})

test_that("every action is pinned to a full commit that sector-run also uses, and no checkout keeps the token", {
  uses <- function(wf) unique(unlist(lapply(wf$jobs, function(j) vapply(Filter(function(s) !is.null(s$uses), j$steps), function(s) s$uses, character(1)))))
  mine <- uses(chain_read_wf())
  expect_gt(length(mine), 2L)
  expect_true(all(grepl("@[0-9a-f]{40}( |$)", mine)))
  expect_true(all(mine %in% uses(chain_run_wf())))
  expect_false(any(grepl("cache-nix-action/save|cache-nix-action@", mine))) # restore only
  for (s in Filter(function(s) grepl("actions/checkout", s$uses %||% "", fixed = TRUE), chain_wf_steps(chain_read_wf(), "record"))) {
    expect_identical(s$with[["persist-credentials"]], FALSE)
    expect_identical(s$with$ref, "main") # the recorder that runs is main's, whatever started the chain
  }
})

test_that("one concurrency group for every chain run, nothing cancelled, with the reason line test-ci-budget asks for; every job has a timeout", {
  wf <- chain_read_wf()
  expect_identical(wf$concurrency$group, "sector-chain")
  expect_false(isTRUE(wf$concurrency[["cancel-in-progress"]]))
  lines <- readLines(chain_wf_path(), warn = FALSE)
  at <- grep("^concurrency:", lines)
  expect_length(at, 1L)
  expect_match(lines[at - 1L], "^# no-cancel-ok: ")
  for (j in names(wf$jobs)) expect_false(is.null(wf$jobs[[j]][["timeout-minutes"]]), info = j)
  expect_gte(wf$jobs$record[["timeout-minutes"]], 68 + 10) # a cold Nix build as in the other jobs that build the shell
})

test_that("no value from the event or the inputs is put into a command; they reach the scripts as environment variables", {
  expect_false(any(grepl("${{", chain_all_run(chain_read_wf()), fixed = TRUE)))
})

test_that("it never pushes to main: the one push is to the records branch of config.R, and the branch is an environment value that equals it", {
  wf <- chain_read_wf()
  runs <- chain_all_run(wf)
  pushes <- grep("git[^\n]* push", runs, value = TRUE)
  expect_length(pushes, 1L)
  expect_match(pushes, "HEAD:refs/heads/\\$SECTOR_CHAIN_BRANCH", perl = TRUE)
  expect_false(any(grepl("push[^\n]*\\bmain\\b", runs)))
  expect_false(any(grepl("--admin|pr merge|gh api[^\n]*(-X|--method)", runs)))
  env <- unlist(wf$env)
  expect_identical(env[["SECTOR_CHAIN_BRANCH"]], CONFIG_SECTOR$sector_chain_branch)
})

test_that("the recorder is the project's own, run in the Nix shell, with the run id and the checked values; the identification comes before the recording and the recording before the push", {
  steps <- chain_wf_steps(chain_read_wf(), "record")
  run <- vapply(steps, function(s) s$run %||% "", character(1))
  at <- function(p) which(grepl(p, run, fixed = TRUE))
  expect_length(at("--phase=identify"), 1L)
  expect_length(at("--phase=record"), 1L)
  expect_lt(at("--phase=identify"), at("--phase=record"))
  expect_lt(at("--phase=record"), grep("git[^\n]* push", run))
  expect_true(all(grepl("nix-shell default.nix", run[c(at("--phase=identify"), at("--phase=record"))], fixed = TRUE)))
  expect_true(all(grepl("scripts/sector_chain.R", run[c(at("--phase=identify"), at("--phase=record"))], fixed = TRUE)))
  rec_step <- steps[[at("--phase=record")]]
  expect_true(all(c("GH_TOKEN", "SECTOR_RUN_ID") %in% names(rec_step$env)))
})

test_that("the job that starts the next chunk has no checkout and no Nix, runs only after the records are pushed, and passes only the stage, chunk and label", {
  wf <- chain_read_wf()
  nxt <- wf$jobs$after
  steps <- nxt$steps
  expect_false(any(vapply(steps, function(s) grepl("checkout|nix", s$uses %||% "", ignore.case = TRUE) || grepl("nix", s$run %||% "", ignore.case = TRUE), logical(1))))
  expect_identical(nxt$needs, "record")
  dispatch <- Filter(function(s) grepl("gh workflow run", s$run %||% "", fixed = TRUE), steps)
  expect_length(dispatch, 1L)
  d <- dispatch[[1L]]
  expect_match(d[["if"]], "needs.record.result == 'success'", fixed = TRUE)
  expect_match(d[["if"]], "dispatch", fixed = TRUE)
  expect_match(d$run, CONFIG_SECTOR$sector_chain_run_workflow, fixed = TRUE)
  expect_match(d$run, "--ref main", fixed = TRUE)
  expect_match(d$run, "-f stage=\"$NEXT_STAGE\"", fixed = TRUE)
  expect_match(d$run, "-f chunk=\"$NEXT_CHUNK\"", fixed = TRUE)
  expect_match(d$run, "-f label=\"$NEXT_LABEL\"", fixed = TRUE)
  expect_false(grepl("max_parallel|only|card_sha256|index_scope|test_label", d$run))
  expect_true(grepl("^[a-z0-9-]{1,24}$", d$run, fixed = TRUE)) # the label is checked against the run-label rule before it is used
  expect_true(grepl("^[0-9]+$", d$run, fixed = TRUE)) # and the chunk is a whole number
})

test_that("the kill switch is read by the record job and read again by the job that starts the chunk, with the semantics of sector_chain_enabled()", {
  wf <- chain_read_wf()
  var <- CONFIG_SECTOR$sector_chain_switch_var
  expect_identical(var, "SECTOR_CHAIN_ENABLED")
  expr <- paste0("vars.", var, " == '' || vars.", var, " == 'true'")
  expect_match(wf$jobs$record[["if"]], expr, fixed = TRUE)
  expect_match(wf$jobs$after[["if"]], expr, fixed = TRUE)
  # the same two comparisons, evaluated here the way GitHub does (strings compare without regard to case), agree with the R function
  for (v in c("", "true", "TRUE", "True", "false", "0", "ture", "no")) {
    gh <- tolower(v) == "" || tolower(v) == "true"
    expect_identical(gh, sector_chain_enabled(v), info = v)
  }
})

test_that("a notice goes to one issue: found by its title, opened only when none is open, and the title is the setting's", {
  wf <- chain_read_wf()
  notice <- Filter(function(s) grepl("gh issue", s$run %||% "", fixed = TRUE), wf$jobs$after$steps)
  expect_length(notice, 1L)
  run <- notice[[1L]]$run
  expect_match(run, "gh issue list", fixed = TRUE)
  expect_match(run, "gh issue comment", fixed = TRUE)
  expect_match(run, "gh issue create", fixed = TRUE)
  expect_false(grepl("--label|close|delete|--assignee", run))
  expect_identical(unlist(wf$env)[["SECTOR_CHAIN_ISSUE_TITLE"]], CONFIG_SECTOR$sector_chain_issue_title)
  expect_match(run, "--body-file", fixed = TRUE)
})

# ---- the script ---------------------------------------------------------------------------------------------------------------------------------
chain_script <- function(args) {
  rs <- file.path(R.home("bin"), paste0("Rsc", "ript"))
  out <- suppressWarnings(system2(rs, c("--vanilla", shQuote(file.path(project_root, "scripts", "sector_chain.R")), shQuote(args)), stdout = TRUE, stderr = TRUE, env = c("GH_TOKEN=", "GITHUB_TOKEN="),
                                  timeout = 120))
  st <- attr(out, "status")
  list(status = if (is.null(st)) 0L else st, out = paste(out, collapse = "\n"))
}

test_that("the script parses, and its usage errors are exit 2 before anything is read or fetched", {
  expect_no_error(parse(file.path(project_root, "scripts", "sector_chain.R")))
  ok <- c("--phase=identify", "--run-id=52992756411")
  for (args in list(character(), "--phase=other", c("--phase=identify"), c("--phase=identify", "--run-id="), c("--phase=identify", "--run-id=abc"),
                    c("--phase=identify", "--run-id=1;ls"), c(ok, "--bogus=1"), c(ok, "--run-id=1"), c("--phase=record", "--run-id=1"),
                    c("--phase=record", "--run-id=1", "--stage=one_camera", "--chunk=0", "--label=a"), c("--phase=record", "--run-id=1", "--stage=one_camera", "--chunk=1", "--label=Bad Label"),
                    c("--phase=record", "--run-id=1", "--stage=nonsense", "--chunk=1", "--label=a"))) {
    r <- chain_script(args)
    expect_identical(r$status, 2L, info = paste(args, collapse = " "))
  }
})

test_that("the settings and files of the chain carry no home-folder path, private repository name or account plan", {
  for (f in c(".github/workflows/sector-chain.yml", "scripts/sector_chain.R", "R/sector_chain.R")) {
    txt <- paste(readLines(file.path(project_root, f), warn = FALSE), collapse = "\n")
    expect_false(grepl("/Users/|tess-qlp|_private\\b", txt), info = f)
  }
})
