# The four findings of the review of the chunk chain (roborev job 19484 on PR #111; plans/0049-sector-scale.md, last fold): the records branch never
# loses a record that is not on main, the issue text says what really happened, a failed start of the next chunk is reported, and a merge of main
# into the records branch keeps the rows both sides appended to the run log. Offline: scratch git repositories in a temporary folder, and the
# step of the workflow that writes the issue is run with a stand-in for `gh`.
testthat::local_edition(3)

# ---- scratch git repositories ----------------------------------------------------------------------------------------------------------------
fx_git <- function(dir, ...) {
  id <- c("-c", "user.name=t", "-c", "user.email=t@example.test", "-c", "commit.gpgsign=false", "-c", "core.hooksPath=/dev/null")
  out <- suppressWarnings(system2("git", shQuote(c("-C", dir, id, ...)), stdout = TRUE, stderr = TRUE, env = c("GIT_CONFIG_GLOBAL=/dev/null", "GIT_CONFIG_SYSTEM=/dev/null")))
  st <- attr(out, "status")
  list(status = if (is.null(st)) 0L else st, out = as.character(out))
}
fx_write <- function(dir, path, lines, append = FALSE) {
  p <- file.path(dir, path)
  dir.create(dirname(p), recursive = TRUE, showWarnings = FALSE)
  cat(lines, file = p, sep = "\n", append = append)
}
fx_commit <- function(dir, msg) {
  expect_identical(fx_git(dir, "add", "-A")$status, 0L)
  expect_identical(fx_git(dir, "commit", "-q", "-m", msg)$status, 0L)
}
LOG <- "plans/run_log.csv"
fx_tables <- function(chunk) sprintf("plans/sector_x_chunk%d_%s.csv", chunk, c("jobs", "gate"))
fx_record <- function(dir, chunk) {
  for (p in fx_tables(chunk)) fx_write(dir, p, c("a,b", sprintf("chunk%d,%s", chunk, basename(p))))
  fx_write(dir, LOG, sprintf("\"sector_gate\",\"c%d\",\"1\"", chunk), append = TRUE)
}

# origin (bare) with main holding a run log with its header and one row, the project's own .gitattributes, and a clone of it as a runner has
fx_origin <- function(env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  origin <- file.path(root, "origin.git")
  expect_identical(fx_git(root, "init", "-q", "--bare", "-b", "main", origin)$status, 0L)
  seed <- file.path(root, "seed")
  expect_identical(fx_git(root, "clone", "-q", origin, seed)$status, 0L)
  fx_git(seed, "checkout", "-q", "-B", "main")
  fx_write(seed, LOG, c("\"stage\",\"run\",\"n\"", "\"old\",\"r0\",\"1\""))
  file.copy(file.path(project_root, ".gitattributes"), file.path(seed, ".gitattributes"))
  fx_write(seed, "config.R", "x <- 1")
  fx_commit(seed, "main")
  expect_identical(fx_git(seed, "push", "-q", "origin", "main")$status, 0L)
  list(root = root, origin = origin, seed = seed)
}
fx_runner <- function(o, name) { # a fresh checkout of main, as the job has
  d <- file.path(o$root, name)
  expect_identical(fx_git(o$root, "clone", "-q", o$origin, d)$status, 0L)
  d
}
fx_prepare <- function(d) sector_chain_prepare_branch(d, "sector-records", LOG)
fx_push <- function(d, lease = "") {
  args <- c("push", "-q", if (nzchar(lease)) lease, "origin", "HEAD:refs/heads/sector-records")
  expect_identical(do.call(fx_git, c(list(d), as.list(args)))$status, 0L)
}
fx_files <- function(o, ref) fx_git(o$origin, "ls-tree", "-r", "--name-only", ref)$out
fx_show <- function(o, ref, path) fx_git(o$origin, "show", paste0(ref, ":", path))$out

test_that("git is there for the scratch repositories", {
  expect_true(nzchar(Sys.which("git")))
})

# ---- finding 1: nothing that is not on main is discarded -----------------------------------------------------------------------------------
test_that("with no pull request ever opened, the branch holds the tables of both chunks after chunk 2 is recorded", {
  o <- fx_origin()
  r1 <- fx_runner(o, "run1")
  p1 <- fx_prepare(r1)
  expect_identical(p1$mode, "new")
  expect_identical(p1$lease, "")
  fx_record(r1, 1L)
  fx_commit(r1, "chunk 1")
  fx_push(r1)
  # chunk 2: the branch is not on main (the pull request could not be opened, so nobody merged it)
  r2 <- fx_runner(o, "run2")
  p2 <- fx_prepare(r2)
  expect_identical(p2$mode, "continued")
  fx_record(r2, 2L)
  fx_commit(r2, "chunk 2")
  fx_push(r2, p2$lease)
  files <- fx_files(o, "sector-records")
  expect_true(all(c(fx_tables(1L), fx_tables(2L)) %in% files))
  expect_identical(fx_show(o, "sector-records", LOG), c("\"stage\",\"run\",\"n\"", "\"old\",\"r0\",\"1\"", "\"sector_gate\",\"c1\",\"1\"", "\"sector_gate\",\"c2\",\"1\""))
})

test_that("a branch whose records were squash-merged to main is rebuilt from main, even when main has moved on since", {
  o <- fx_origin()
  r1 <- fx_runner(o, "run1")
  fx_prepare(r1)
  fx_record(r1, 1L)
  fx_commit(r1, "chunk 1")
  fx_push(r1)
  old <- fx_git(o$origin, "rev-parse", "sector-records")$out
  # the owner squash-merges: main gets the same files in one new commit with no parent link to the branch, then another row from elsewhere
  fx_record(o$seed, 1L)
  fx_commit(o$seed, "squash of the records")
  fx_write(o$seed, LOG, "\"other\",\"r9\",\"1\"", append = TRUE)
  fx_commit(o$seed, "another script appended a row")
  expect_identical(fx_git(o$seed, "push", "-q", "origin", "main")$status, 0L)
  r2 <- fx_runner(o, "run2")
  p2 <- fx_prepare(r2)
  expect_identical(p2$mode, "rebuilt")
  expect_identical(p2$lease, paste0("--force-with-lease=refs/heads/sector-records:", old))
  expect_identical(fx_git(r2, "rev-parse", "HEAD")$out, fx_git(r2, "rev-parse", "origin/main")$out)
  fx_record(r2, 2L) # chunk 2 is a new record on top of main
  fx_commit(r2, "chunk 2")
  fx_push(r2, p2$lease)
  expect_setequal(setdiff(fx_files(o, "sector-records"), fx_files(o, "main")), fx_tables(2L))
})

test_that("a branch with one record that main lacks, or holds with other content, is continued, never rebuilt", {
  o <- fx_origin()
  r1 <- fx_runner(o, "run1")
  fx_prepare(r1)
  fx_record(r1, 1L)
  fx_commit(r1, "chunk 1")
  fx_record(r1, 2L)
  fx_commit(r1, "chunk 2")
  fx_push(r1)
  # main holds chunk 1's two tables and chunk 2's jobs table with the same content, but not chunk 2's gate table
  for (p in c(fx_tables(1L), fx_tables(2L)[1L])) fx_write(o$seed, p, c("a,b", sprintf("chunk%s,%s", sub(".*chunk([0-9]).*", "\\1", p), basename(p))))
  fx_commit(o$seed, "part of the records")
  expect_identical(fx_git(o$seed, "push", "-q", "origin", "main")$status, 0L)
  r2 <- fx_runner(o, "run2")
  expect_identical(fx_prepare(r2)$mode, "continued")
  expect_true(fx_tables(2L)[2L] %in% fx_git(r2, "ls-files")$out)
  # the same file with other content on main is not "merged" either
  fx_write(o$seed, fx_tables(2L)[2L], c("a,b", "chunk2,changed"))
  fx_commit(o$seed, "other content")
  expect_identical(fx_git(o$seed, "push", "-q", "origin", "main")$status, 0L)
  r3 <- fx_runner(o, "run3")
  expect_error(fx_prepare(r3), "conflict") # both sides add the file with different content: a person decides
})

test_that("a branch that is only a merge of main (no record of its own) is rebuilt; an unreadable history is an error, not a rebuild", {
  o <- fx_origin()
  r1 <- fx_runner(o, "run1")
  fx_prepare(r1)
  fx_push(r1) # the branch is main itself
  expect_identical(fx_prepare(fx_runner(o, "run2"))$mode, "rebuilt")
  unrelated <- file.path(o$root, "unrelated")
  dir.create(unrelated)
  fx_git(unrelated, "init", "-q", "-b", "other")
  fx_write(unrelated, "x.txt", "x")
  fx_commit(unrelated, "other root")
  expect_identical(fx_git(unrelated, "push", "-q", o$origin, "HEAD:refs/heads/sector-records", "--force")$status, 0L)
  expect_error(fx_prepare(fx_runner(o, "run3")), "history")
})

# ---- finding 4: the run log merges ------------------------------------------------------------------------------------------------------------
test_that("the run log is merged as a union: rows appended on both sides all stay, with one header; a conflict in any other file still stops", {
  expect_true(any(grepl(paste0("^", CONFIG$run_log_csv, "\\s+merge=union\\s*$"), readLines(file.path(project_root, ".gitattributes"), warn = FALSE))))
  o <- fx_origin()
  r1 <- fx_runner(o, "run1")
  fx_prepare(r1)
  fx_record(r1, 1L)
  fx_commit(r1, "chunk 1")
  fx_push(r1)
  fx_write(o$seed, LOG, "\"other\",\"r9\",\"1\"", append = TRUE) # another script appends to main while the pull request is open
  fx_commit(o$seed, "other row")
  expect_identical(fx_git(o$seed, "push", "-q", "origin", "main")$status, 0L)
  r2 <- fx_runner(o, "run2")
  p <- fx_prepare(r2)
  expect_identical(p$mode, "continued")
  rows <- readLines(file.path(r2, LOG), warn = FALSE)
  expect_identical(sum(grepl("\"stage\",\"run\",\"n\"", rows, fixed = TRUE)), 1L)
  expect_true(all(c("\"sector_gate\",\"c1\",\"1\"", "\"other\",\"r9\",\"1\"", "\"old\",\"r0\",\"1\"") %in% rows))
  expect_identical(anyDuplicated(rows), 0L)
  expect_identical(fx_git(r2, "status", "--porcelain")$out, character()) # nothing half merged
})

# ---- findings 2 and 3: the issue ----------------------------------------------------------------------------------------------------------------
# The step "Tell the owner" is run as the workflow has it, with a stand-in for `gh` that keeps its arguments and the body it was given.
fx_notice_step <- function() {
  s <- Filter(function(s) identical(s$name, "Tell the owner"), yaml::read_yaml(file.path(project_root, ".github", "workflows", "sector-chain.yml"))$jobs$after$steps)
  expect_length(s, 1L)
  s[[1L]]
}
fx_notice <- function(record = "success", action = "dispatch", pr = "success", dispatch = "success", notice = "", next_chunk = "3", next_label = "lab-3",
                      push = "success", differs = "true", verdict = "PASS", run_id = "777") {
  d <- withr::local_tempdir(.local_envir = parent.frame())
  stub <- file.path(d, "gh")
  writeLines(c("#!/bin/bash", "echo \"$@\" >> \"$STUB_LOG\"", "if [ \"$1 $2\" = \"issue list\" ]; then exit 0; fi",
               "for ((i=1;i<=$#;i++)); do if [ \"${!i}\" = \"--body-file\" ]; then j=$((i+1)); cp \"${!j}\" \"$STUB_BODY\"; fi; done"), stub)
  Sys.chmod(stub, "755")
  withr::local_envvar(c(PATH = paste0(d, ":", Sys.getenv("PATH")), STUB_LOG = file.path(d, "log"), STUB_BODY = file.path(d, "body"),
                        SECTOR_CHAIN_ISSUE_TITLE = CONFIG_SECTOR$sector_chain_issue_title, GH_TOKEN = "x", GH_REPO = "o/r", RUN_URL = "https://example.test/run/9",
                        NOTICE = notice, RECORD_RESULT = record, PR_OUTCOME = pr, ACTION = action, DISPATCH_OUTCOME = dispatch,
                        NEXT_CHUNK = next_chunk, NEXT_LABEL = next_label, PUSH_OUTCOME = push, BRANCH_DIFFERS = differs, VERDICT = verdict,
                        SECTOR_RUN_ID = run_id))
  step <- fx_notice_step()
  out <- suppressWarnings(system2("bash", c("-c", shQuote(step$run)), stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  log <- if (file.exists(file.path(d, "log"))) readLines(file.path(d, "log"), warn = FALSE) else character()
  list(status = if (is.null(st)) 0L else st, issue = any(grepl("^issue (create|comment)", log)),
       body = if (file.exists(file.path(d, "body"))) paste(readLines(file.path(d, "body"), warn = FALSE), collapse = "\n") else "")
}

test_that("a clean success writes no issue", {
  r <- fx_notice()
  expect_identical(r$status, 0L)
  expect_false(r$issue)
})

test_that("the chain that has nothing to do (kill switch, an ignored run) writes no issue", {
  expect_false(fx_notice(action = "none", dispatch = "skipped")$issue)
  expect_false(fx_notice(action = "", dispatch = "skipped", record = "success", pr = "skipped")$issue)
})

test_that("the 'stopped before it could decide' text is for a record job that failed or was cancelled, and says nothing was started", {
  for (res in c("failure", "cancelled")) {
    r <- fx_notice(record = res, action = "", pr = "skipped", dispatch = "skipped", next_chunk = "", next_label = "")
    expect_true(r$issue, info = res)
    expect_match(r$body, "stopped before it could decide", info = res)
    expect_match(r$body, res, fixed = TRUE)
    expect_match(r$body, "nothing was started", fixed = TRUE)
    expect_false(grepl("chain went on", r$body, fixed = TRUE))
  }
})

test_that("when only the pull request failed the issue says the records were pushed, the pull request is for a person, and that the next chunk WAS started", {
  r <- fx_notice(pr = "failure")
  expect_true(r$issue)
  expect_false(grepl("stopped before it could decide|nothing was started|chain went on", r$body))
  expect_match(r$body, "records were pushed", fixed = TRUE)
  expect_match(r$body, "by hand", fixed = TRUE)
  expect_match(r$body, "next chunk: started (chunk 3, label lab-3)", fixed = TRUE)
})

test_that("a failed start of the next chunk is reported, naming the chunk and label, even when nothing else failed", {
  r <- fx_notice(dispatch = "failure")
  expect_true(r$issue)
  expect_match(r$body, "could not be started", fixed = TRUE)
  expect_match(r$body, "chunk: 3", fixed = TRUE)
  expect_match(r$body, "label: lab-3", fixed = TRUE)
  expect_false(grepl("next chunk: started|chain went on|stopped before it could decide", r$body))
  both <- fx_notice(dispatch = "failure", pr = "failure")
  expect_match(both$body, "could not be started", fixed = TRUE)
  expect_match(both$body, "by hand", fixed = TRUE)
  expect_false(grepl("next chunk: started|chain went on", both$body))
})

test_that("after a FAIL, an INDETERMINATE or a hold the text never says the chain went on or that a chunk was started", {
  txt <- sector_chain_notice("FAIL", "one", 1L, "a", "x", "https://example.test/run/9", "fail")
  for (pr in c("success", "failure")) {
    r <- fx_notice(action = "notice", notice = txt, pr = pr, dispatch = "skipped", next_chunk = "", next_label = "")
    expect_true(r$issue)
    expect_match(r$body, "verdict: FAIL", fixed = TRUE)
    expect_false(grepl("chain went on|next chunk: started", r$body))
    expect_match(r$body, "next chunk: not started", fixed = TRUE)
  }
})

# GitHub #125 (roborev job 19498): a chunk that was judged whose records were not pushed is not a chain that "stopped before it could decide"
test_that("a chunk judged but not pushed says it was judged, its records were NOT pushed, nothing was started, and to run the chain again with the run's number", {
  r <- fx_notice(record = "failure", action = "dispatch", push = "failure", dispatch = "skipped", pr = "skipped", verdict = "PASS")
  expect_true(r$issue)
  expect_false(grepl("before it could decide", r$body, fixed = TRUE))
  expect_match(r$body, "was judged", fixed = TRUE)
  expect_match(r$body, "verdict PASS", fixed = TRUE)
  expect_match(r$body, "records were NOT pushed", fixed = TRUE)
  expect_match(r$body, "nothing was started", fixed = TRUE)
  expect_match(r$body, "run the chain again with the run number 777", fixed = TRUE)
  expect_false(grepl("next chunk: started|chain went on", r$body))
})

test_that("after a FAIL or the last chunk, a failed push of the records is still said, and the notice text is kept", {
  txt <- sector_chain_notice("FAIL", "one", 1L, "a", "x", "https://example.test/run/9", "fail")
  r <- fx_notice(record = "failure", action = "notice", notice = txt, push = "failure", dispatch = "skipped", pr = "skipped", next_chunk = "", next_label = "", verdict = "FAIL")
  expect_match(r$body, "verdict: FAIL", fixed = TRUE)
  expect_match(r$body, "records were NOT pushed", fixed = TRUE)
  expect_match(r$body, "run the chain again with the run number 777", fixed = TRUE)
  expect_false(grepl("before it could decide", r$body, fixed = TRUE))
})

test_that("a record job that failed before any push still says it stopped before it could decide", {
  r <- fx_notice(record = "failure", action = "", push = "skipped", dispatch = "skipped", pr = "skipped", next_chunk = "", next_label = "")
  expect_match(r$body, "stopped before it could decide", fixed = TRUE)
  expect_false(grepl("records were NOT pushed", r$body, fixed = TRUE))
})

# GitHub #125: re-running the chain for a chunk already merged to main leaves a records branch that equals main; no pull request can be opened
test_that("a pull request is asked for only when the records branch differs from main", {
  same <- fx_notice(pr = "failure", differs = "false")
  expect_false(same$issue)
  diff <- fx_notice(pr = "failure", differs = "true")
  expect_true(diff$issue)
  expect_match(diff$body, "by hand", fixed = TRUE)
  other <- fx_notice(pr = "failure", differs = "false", dispatch = "failure")
  expect_true(other$issue)
  expect_false(grepl("by hand, or allow Actions", other$body, fixed = TRUE))
})

# The step "Open the pull request of the records" is run as the workflow has it, in a scratch repository whose origin/main is HEAD or is one commit
# behind it, with a stand-in for `gh` that keeps its arguments and reports no open pull request.
fx_pr_step <- function(changed) {
  d <- withr::local_tempdir(.local_envir = parent.frame())
  repo <- file.path(d, "repo")
  dir.create(repo)
  git <- function(...) suppressWarnings(system2("git", c("-C", shQuote(repo), "-c", "user.name=t", "-c", "user.email=t@example.test", ...), stdout = TRUE, stderr = TRUE))
  git("init", "-q")
  writeLines("a", file.path(repo, "records.csv"))
  git("add", "-A")
  git("commit", "-q", "-m", "base")
  git("update-ref", "refs/remotes/origin/main", "HEAD")
  if (changed) {
    writeLines("b", file.path(repo, "records.csv"))
    git("commit", "-q", "-am", "record")
  }
  stub <- file.path(d, "gh")
  writeLines(c("#!/bin/bash", "echo \"$@\" >> \"$STUB_LOG\"", "if [ \"$1 $2\" = \"pr list\" ]; then echo 0; fi"), stub)
  Sys.chmod(stub, "755")
  out_file <- file.path(d, "github_output")
  file.create(out_file)
  withr::local_envvar(c(PATH = paste0(d, ":", Sys.getenv("PATH")), STUB_LOG = file.path(d, "log"), GITHUB_OUTPUT = out_file,
                        SECTOR_CHAIN_BRANCH = "records-branch", GH_TOKEN = "x", GIT_CONFIG_GLOBAL = "/dev/null"))
  step <- Filter(function(s) identical(s$id, "pr"), yaml::read_yaml(file.path(project_root, ".github", "workflows", "sector-chain.yml"))$jobs$record$steps)[[1L]]
  out <- suppressWarnings(system2("bash", c("-c", shQuote(paste0("cd ", shQuote(repo), "\n", step$run))), stdout = TRUE, stderr = TRUE))
  st <- attr(out, "status")
  list(status = if (is.null(st)) 0L else st, output = readLines(out_file, warn = FALSE),
       log = if (file.exists(file.path(d, "log"))) readLines(file.path(d, "log"), warn = FALSE) else character())
}

test_that("the pull request step stops with differs=false, calling no gh, when the records branch equals main", {
  r <- fx_pr_step(changed = FALSE)
  expect_identical(r$status, 0L)
  expect_identical(r$output, "differs=false")
  expect_identical(r$log, character())
})

test_that("the pull request step opens the pull request, with differs=true, when the records branch differs and none is open", {
  r <- fx_pr_step(changed = TRUE)
  expect_identical(r$status, 0L)
  expect_identical(r$output, "differs=true")
  expect_true(any(grepl("^pr list ", r$log)))
  expect_true(any(grepl("^pr create ", r$log)))
})

test_that("the workflow passes the push outcome, the verdict and whether the branch differs to the notice step, and the pull request step looks at the difference", {
  wf <- yaml::read_yaml(file.path(project_root, ".github", "workflows", "sector-chain.yml"))
  tell <- fx_notice_step()
  expect_identical(tell$env$PUSH_OUTCOME, "${{ needs.record.outputs.push }}")
  expect_identical(tell$env$BRANCH_DIFFERS, "${{ needs.record.outputs.differs }}")
  expect_identical(tell$env$VERDICT, "${{ needs.record.outputs.verdict }}")
  expect_identical(tell$env$SECTOR_RUN_ID, "${{ github.event.workflow_run.id || inputs.run_id }}")
  expect_identical(wf$jobs$record$outputs$push, "${{ steps.push.outcome }}")
  expect_identical(wf$jobs$record$outputs$differs, "${{ steps.pr.outputs.differs }}")
  expect_identical(wf$jobs$record$outputs$verdict, "${{ steps.record.outputs.verdict }}")
  pr <- Filter(function(s) identical(s$id, "pr"), wf$jobs$record$steps)[[1L]]
  expect_match(pr$run, "git diff --quiet origin/main HEAD", fixed = TRUE)
})

test_that("the workflow gives the dispatch step an id, and the notice step's condition and environment carry its outcome", {
  steps <- yaml::read_yaml(file.path(project_root, ".github", "workflows", "sector-chain.yml"))$jobs$after$steps
  start <- Filter(function(s) grepl("gh workflow run", s$run %||% "", fixed = TRUE), steps)[[1L]]
  expect_identical(start$id, "start")
  tell <- fx_notice_step()
  expect_match(tell[["if"]], "steps.start.outcome == 'failure'", fixed = TRUE)
  expect_match(tell[["if"]], "always()", fixed = TRUE)
  expect_identical(tell$env$DISPATCH_OUTCOME, "${{ steps.start.outcome }}")
  expect_identical(tell$env$ACTION, "${{ needs.record.outputs.action }}")
})

# ---- the workflow's branch step is thin: it calls the tested script, and the old reset from main is gone --------------------------------------
test_that("the branch step calls the script, has no reset from main and no force-push of its own, and the script parses and takes no arguments", {
  wf <- yaml::read_yaml(file.path(project_root, ".github", "workflows", "sector-chain.yml"))
  prep <- Filter(function(s) identical(s$name, "Prepare the records branch"), wf$jobs$record$steps)[[1L]]
  expect_match(prep$run, "scripts/sector_chain_branch.R", fixed = TRUE)
  runs <- paste(vapply(wf$jobs$record$steps, function(s) s$run %||% "", character(1)), collapse = "\n")
  expect_false(grepl("checkout -B|--force-with-lease=", prep$run))
  expect_false(grepl("git ls-remote|gh pr list", prep$run))
  expect_match(runs, "SECTOR_LEASE", fixed = TRUE)
  expect_no_error(parse(file.path(project_root, "scripts", "sector_chain_branch.R")))
  rs <- file.path(R.home("bin"), paste0("Rsc", "ript"))
  out <- suppressWarnings(system2(rs, c("--vanilla", shQuote(file.path(project_root, "scripts", "sector_chain_branch.R")), "--bogus"), stdout = TRUE, stderr = TRUE))
  expect_identical(attr(out, "status"), 2L)
})
