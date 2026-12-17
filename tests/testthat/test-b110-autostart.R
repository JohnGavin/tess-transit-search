testthat::local_edition(3)

# plans/0042-b110-step2-actions.md, dated note on the automatic start: .github/workflows/b110-autostart.yml runs
# scripts/b110_autostart.R, which starts b110-step2 once the Sector 110 target list is published. Everything here is offline:
# `gh` and `curl` are stubs, and the script runs from a temporary copy of the repository files it reads.

au_files <- c("config.R", "R/b110_autostart.R", "R/b110_step2.R", "R/evidence_records.R", "R/s110_watch.R",
              "scripts/b110_autostart.R")

au_gh_stub <- c(
  "#!/usr/bin/env bash",
  "# every call is logged; the answers are files of $AU_DIR, a missing *.status file means status 0",
  "printf '%s\\n' \"$*\" >>\"$AU_DIR/gh.log\"",
  "st() { if [ -f \"$AU_DIR/$1.status\" ]; then cat \"$AU_DIR/$1.status\"; else echo 0; fi; }",
  "say() { if [ -f \"$AU_DIR/$1\" ]; then cat \"$AU_DIR/$1\"; fi; }",
  "case \"$1 $2\" in",
  "  'run list')",
  "    if [ -f \"$AU_DIR/dispatched\" ] && [ -f \"$AU_DIR/runs_after\" ]; then say runs_after; else say runs; fi",
  "    exit \"$(st runs)\" ;;",
  "  'api '*)",
  "    id=\"${2#*actions/runs/}\"",
  "    id=\"${id%%/*}\"",
  "    say \"jobs_$id\"",
  "    exit \"$(st jobs)\" ;;",
  "  'workflow run') : >\"$AU_DIR/dispatched\"; say dispatch_out; exit \"$(st dispatch)\" ;;",
  "  'issue list') say issues; exit \"$(st issues)\" ;;",
  "  'issue create')",
  "    while [ $# -gt 0 ]; do",
  "      if [ \"$1\" = '--body-file' ]; then cp \"$2\" \"$AU_DIR/body\"; fi",
  "      shift",
  "    done",
  "    exit \"$(st create)\" ;;",
  "  *) exit 97 ;;",
  "esac")

au_curl_stub <- c(
  "#!/usr/bin/env bash",
  "printf '%s\\n' \"$*\" >>\"$AU_DIR/curl.log\"",
  "# a file http.<n> or curl.status.<n> answers the n-th call only, in place of http or curl.status",
  "n=$(($(wc -l <\"$AU_DIR/curl.log\")))",
  "pick() { if [ -f \"$AU_DIR/$1.$n\" ]; then echo \"$AU_DIR/$1.$n\"; else echo \"$AU_DIR/$1\"; fi; }",
  "if [ -f \"$(pick http)\" ]; then cat \"$(pick http)\"; fi",
  "if [ -f \"$(pick curl.status)\" ]; then exit \"$(cat \"$(pick curl.status)\")\"; fi")

# A repository root holding only what the script reads, with the stubs' answers in <root>/au.
au_root <- function(env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  for (d in c("R", "scripts", "plans", "au", "bin", "ghcfg")) dir.create(file.path(root, d))
  for (f in au_files) file.copy(file.path(project_root, f), file.path(root, f))
  cat("\nCONFIG_B110_AUTOSTART$b110_autostart_link_wait_s <- 0\n", file = file.path(root, "config.R"), append = TRUE)
  cat("\nCONFIG_B110_AUTOSTART$b110_autostart_http_waits_s <- 0\n", file = file.path(root, "config.R"), append = TRUE)
  writeLines(au_gh_stub, file.path(root, "bin", "gh"))
  writeLines(au_curl_stub, file.path(root, "bin", "curl"))
  Sys.chmod(file.path(root, "bin", c("gh", "curl")), "755")
  au_set(root, "http", "200")
  root
}

au_set <- function(root, name, ...) writeLines(c(...), file.path(root, "au", name), sep = "\n")

au_run <- function(root) {
  # a real `gh` could not act even if the stub were missed: no token, an empty config folder, a repository that is not there
  withr::local_envvar(PATH = paste(file.path(root, "bin"), Sys.getenv("PATH"), sep = ":"), AU_DIR = file.path(root, "au"),
                      GH_TOKEN = "not-a-token", GITHUB_TOKEN = "not-a-token", GH_CONFIG_DIR = file.path(root, "ghcfg"),
                      GH_REPO = "example/not-a-repository")
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"),
                                  c("--vanilla", shQuote(file.path(root, "scripts", "b110_autostart.R"))),
                                  stdout = TRUE, stderr = TRUE))
  log <- function(name) if (file.exists(file.path(root, "au", name))) readLines(file.path(root, "au", name)) else character()
  list(status = if (is.null(attr(out, "status"))) 0L else attr(out, "status"), text = paste(out, collapse = "\n"),
       gh = log("gh.log"), curl = log("curl.log"), body = paste(log("body"), collapse = "\n"))
}

au_started <- function(r) any(startsWith(r$gh, "workflow run"))
au_issued <- function(r) any(startsWith(r$gh, "issue create"))
au_title <- function() b110_autostart_title(CONFIG$b110_sector)
au_url <- function() sprintf(CONFIG$confirm_target_list_pattern, CONFIG$b110_sector)

au_run_row <- function(id, status = "completed", conclusion = "failure") paste(id, status, conclusion, sep = "\t")
au_jobs <- function(root, id, preflight, rest = "skipped", total = NULL) {
  rows <- c(preflight = preflight, "fetch 1" = rest[1L], "stats 1" = rest[min(2L, length(rest))], combine = rest[length(rest)])
  au_set(root, paste0("jobs_", id), paste("total", if (is.null(total)) length(rows) else total, sep = "\t"),
         paste("job", names(rows), "completed", rows, sep = "\t"))
}

test_that("a target list that is not published (404) is said, exits 0 and asks GitHub nothing", {
  root <- au_root()
  au_set(root, "http", "404")
  r <- au_run(root)
  expect_identical(r$status, 0L, info = r$text)
  expect_match(r$text, "not published")
  expect_identical(r$gh, character())
  expect_match(r$curl, au_url(), fixed = TRUE)
})

test_that("any other answer about the target list is INDETERMINATE (3), never `not published`", {
  for (case in list(list(http = "503"), list(http = "403"), list(http = "000", curl = "6"), list(http = "404", curl = "28"),
                    list(http = "gibberish"))) {
    root <- au_root()
    au_set(root, "http", case$http)
    if (!is.null(case$curl)) au_set(root, "curl.status", case$curl)
    r <- au_run(root)
    expect_identical(r$status, 3L, info = paste(case$http, r$text))
    expect_match(r$text, "INDETERMINATE")
    expect_false(grepl("not published", r$text))
    expect_identical(r$gh, character())
  }
})

au_tries <- function() CONFIG_B110_AUTOSTART$b110_autostart_http_tries

test_that("a transient answer (5xx, 429, curl failing) is asked again, and a 404 that follows is `not published`", {
  for (case in list(list(http = "503"), list(http = "500"), list(http = "429"), list(http = "000", curl = "28"))) {
    root <- au_root()
    au_set(root, "http", "404")
    au_set(root, "http.1", case$http)
    if (!is.null(case$curl)) au_set(root, "curl.status.1", case$curl)
    r <- au_run(root)
    expect_identical(r$status, 0L, info = paste(case$http, r$text))
    expect_length(r$curl, 2L)
    expect_match(r$text, "trying again")
    expect_match(r$text, "not published")
    expect_identical(r$gh, character())
  }
})

test_that("a transient answer followed by a published list starts step 2", {
  root <- au_root()
  au_set(root, "http.1", "503")
  au_set(root, "http.2", "000")
  au_set(root, "curl.status.2", "6")
  r <- au_run(root)
  expect_identical(r$status, 0L, info = r$text)
  expect_length(r$curl, 3L)
  expect_identical(sum(startsWith(r$gh, "workflow run")), 1L)
})

test_that("a failure through every try is INDETERMINATE (3), naming the last answer and the number of tries", {
  expect_gt(au_tries(), 1L)
  for (case in list(list(http = "503", said = "HTTP 503"), list(http = "000", curl = "6", said = "ended with status 6"))) {
    root <- au_root()
    au_set(root, "http", case$http)
    if (!is.null(case$curl)) au_set(root, "curl.status", case$curl)
    r <- au_run(root)
    expect_identical(r$status, 3L, info = r$text)
    expect_length(r$curl, au_tries())
    expect_match(r$text, paste0("INDETERMINATE: .*after ", au_tries(), " tries.*", case$said))
    expect_false(grepl("not published", r$text))
    expect_identical(r$gh, character())
  }
})

test_that("200, 404 and any other status are asked exactly once", {
  for (http in c("200", "404", "403", "gibberish")) {
    root <- au_root()
    au_set(root, "http", http)
    r <- au_run(root)
    expect_length(r$curl, 1L)
  }
})

test_that("every try at its longest, with the waits, takes under half of the job's time limit", {
  wf <- yaml::read_yaml(file.path(project_root, ".github", "workflows", "b110-autostart.yml"))
  auto <- CONFIG_B110_AUTOSTART
  expect_length(auto$b110_autostart_http_waits_s, au_tries() - 1L)
  longest <- au_tries() * CONFIG$download_timeout_s + sum(auto$b110_autostart_http_waits_s)
  expect_lt(longest, wf$jobs$autostart$`timeout-minutes` * 60 / 2)
})

test_that("published and no earlier run: b110-step2 is started on main and one issue is opened", {
  root <- au_root()
  au_set(root, "dispatch_out", "https://github.com/example/not-a-repository/actions/runs/777")
  r <- au_run(root)
  expect_identical(r$status, 0L, info = r$text)
  expect_identical(sum(startsWith(r$gh, "workflow run")), 1L)
  expect_true("workflow run b110-step2.yml --ref main" %in% r$gh)
  expect_identical(sum(startsWith(r$gh, "issue create")), 1L)
  expect_true(any(grepl(au_title(), r$gh, fixed = TRUE)))
  expect_match(r$body, "actions/runs/777", fixed = TRUE)
  expect_match(r$body, "b110-evidence", fixed = TRUE)
  expect_match(r$body, "pull request", fixed = TRUE)
})

test_that("the run link is found in the run list when the start prints none, and left out honestly when there is none", {
  root <- au_root()
  au_set(root, "runs_after", au_run_row("901", "queued", ""))
  r <- au_run(root)
  expect_identical(r$status, 0L, info = r$text)
  expect_match(r$body, "https://github.com/example/not-a-repository/actions/runs/901", fixed = TRUE)
  root <- au_root()
  r <- au_run(root)
  expect_identical(r$status, 0L, info = r$text)
  expect_match(r$body, "actions/workflows/b110-step2.yml", fixed = TRUE)
})

test_that("an open issue with the same title is not opened twice", {
  root <- au_root()
  au_set(root, "issues", "something else", au_title())
  r <- au_run(root)
  expect_identical(r$status, 0L, info = r$text)
  expect_true(au_started(r))
  expect_false(au_issued(r))
})

test_that("committed step-2 results stop a start, whichever one of the files is there", {
  paths <- basename(b110_step2_paths(CONFIG, CONFIG$plans_dir))
  expect_gt(length(paths), 0L)
  for (name in paths) {
    root <- au_root()
    writeLines("x", file.path(root, "plans", name))
    r <- au_run(root)
    expect_identical(r$status, 0L, info = paste(name, r$text))
    expect_match(r$text, "already committed")
    expect_false(au_started(r))
  }
})

test_that("a queued or running b110-step2 run, or a successful one, stops a start", {
  for (status in c("queued", "in_progress", "waiting", "pending", "requested")) {
    root <- au_root()
    au_set(root, "runs", au_run_row("5", status, ""))
    r <- au_run(root)
    expect_identical(r$status, 0L, info = paste(status, r$text))
    expect_match(r$text, "queued or in progress")
    expect_false(au_started(r))
  }
  root <- au_root()
  au_set(root, "runs", au_run_row("6"), au_run_row("5", "completed", "success"))
  r <- au_run(root)
  expect_identical(r$status, 0L, info = r$text)
  expect_match(r$text, "already succeeded")
  expect_false(au_started(r))
})

test_that("earlier runs that failed at preflight do not block", {
  root <- au_root()
  au_set(root, "runs", au_run_row("1"), au_run_row("2"))
  au_jobs(root, "1", "failure")
  au_jobs(root, "2", "failure")
  r <- au_run(root)
  expect_identical(r$status, 0L, info = r$text)
  expect_true(au_started(r))
  expect_identical(sum(startsWith(r$gh, "api ")), 2L)
})

test_that("an earlier run that got past preflight and did not succeed ends red (1) and is not restarted", {
  cases <- list(c("failure", "skipped", "skipped"), c("success", "failure", "skipped"), c("success", "success", "failure"),
                c("cancelled", "cancelled", "cancelled"))
  for (rest in cases) {
    root <- au_root()
    au_set(root, "runs", au_run_row("1"), au_run_row("2"))
    au_jobs(root, "1", "failure")
    au_jobs(root, "2", "success", rest)
    r <- au_run(root)
    expect_identical(r$status, 1L, info = paste(paste(rest, collapse = ","), r$text))
    expect_match(r$text, "person or Claude session")
    expect_match(r$text, "2", fixed = TRUE)
    expect_false(au_started(r))
    expect_false(au_issued(r))
  }
})

test_that("a run stopped at preflight by anything but a failure (cancelled, timed out) also needs a person", {
  for (conclusion in c("cancelled", "timed_out")) {
    root <- au_root()
    au_set(root, "runs", au_run_row("3", "completed", "cancelled"))
    au_jobs(root, "3", conclusion)
    r <- au_run(root)
    expect_identical(r$status, 1L, info = r$text)
    expect_false(au_started(r))
  }
})

test_that("a failed or unreadable gh query is INDETERMINATE (3), never `nothing running`", {
  blocked <- function(r) {
    expect_identical(r$status, 3L, info = r$text)
    expect_match(r$text, "INDETERMINATE")
    expect_false(au_started(r))
    expect_false(au_issued(r))
  }
  # the run list fails (with no output, which would otherwise read as `no runs`)
  root <- au_root()
  au_set(root, "runs.status", "1")
  blocked(au_run(root))
  # unreadable rows, and a status gh does not have
  for (row in c("not a row", au_run_row("7", "sideways", ""), au_run_row("x"))) {
    root <- au_root()
    au_set(root, "runs", row)
    blocked(au_run(root))
  }
  # a list as long as its limit may be missing the run we look for
  root <- au_root()
  cat("\nCONFIG_B110_AUTOSTART$b110_autostart_run_limit <- 2L\n", file = file.path(root, "config.R"), append = TRUE)
  au_set(root, "runs", au_run_row("1"), au_run_row("2"))
  # both failed at preflight, so only the limit stands between this and a start
  au_jobs(root, "1", "failure")
  au_jobs(root, "2", "failure")
  r <- au_run(root)
  blocked(r)
  expect_match(r$text, "as many as its limit")
  # the jobs of a failed run cannot be read, are not all there, or hold no preflight
  root <- au_root()
  au_set(root, "runs", au_run_row("1"))
  au_jobs(root, "1", "failure")
  au_set(root, "jobs.status", "1")
  blocked(au_run(root))
  root <- au_root()
  au_set(root, "runs", au_run_row("1"))
  au_jobs(root, "1", "failure", total = 200)
  blocked(au_run(root))
  for (rows in list(character(), "total\t0", c("total\t1", "job\tother\tcompleted\tfailure"))) {
    root <- au_root()
    au_set(root, "runs", au_run_row("1"))
    au_set(root, "jobs_1", rows)
    blocked(au_run(root))
  }
  # the open issues cannot be read: nothing is started, so no run goes without its issue
  root <- au_root()
  au_set(root, "issues.status", "1")
  blocked(au_run(root))
})

test_that("a start or an issue that fails ends red (3) and says whether step 2 was started", {
  root <- au_root()
  au_set(root, "dispatch.status", "1")
  r <- au_run(root)
  expect_identical(r$status, 3L, info = r$text)
  expect_match(r$text, "could not be confirmed")
  expect_false(au_issued(r))
  root <- au_root()
  au_set(root, "create.status", "1")
  r <- au_run(root)
  expect_identical(r$status, 3L, info = r$text)
  expect_match(r$text, "WAS started")
})

test_that("an error before any check (a broken config.R) exits 3", {
  root <- au_root()
  writeLines("stop('broken')", file.path(root, "config.R"))
  r <- au_run(root)
  expect_identical(r$status, 3L, info = r$text)
  expect_identical(r$gh, character())
})

test_that("the autostart workflow is scheduled daily, pinned, and may only read code, start runs and open issues", {
  path <- file.path(project_root, ".github", "workflows", "b110-autostart.yml")
  wf <- yaml::read_yaml(path)
  code <- paste(grep("^\\s*#", readLines(path), value = TRUE, invert = TRUE), collapse = "\n")
  expect_identical(nrow(ci_budget_check(path)), 0L)
  expect_setequal(ci_budget_trigger_block(wf)$names, c("schedule", "workflow_dispatch"))
  cron <- strsplit(ci_budget_trigger_block(wf)$block$schedule[[1L]]$cron, " ")[[1L]]
  expect_identical(cron[3:5], c("*", "*", "*"))
  expect_identical(wf$permissions, list(contents = "read"))
  expect_identical(names(wf$jobs), "autostart")
  expect_identical(wf$jobs$autostart$permissions, list(contents = "read", actions = "write", issues = "write"))
  uses <- unlist(lapply(wf$jobs$autostart$steps, `[[`, "uses"))
  expect_true(all(grepl("@[0-9a-f]{40}$", uses)))
  expect_match(code, "scripts/b110_autostart.R", fixed = TRUE)
  expect_false(grepl("secrets\\.|git (commit|push)|nix", code))
  expect_true(file.exists(file.path(project_root, ".github", "workflows",
                                    CONFIG_B110_AUTOSTART$b110_autostart_workflow)))
})
