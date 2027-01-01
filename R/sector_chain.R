# The chunk chain (plans/0049-sector-scale.md, last fold; GitHub #85): the rules of the workflow .github/workflows/sector-chain.yml. When a
# dispatch of the sector run finishes, the chain learns which chunk it was, records it with the recorder that already exists
# (R/sector_record.R, scripts/record_sector_gate.R), reads the verdict, and starts the next chunk only after a PASS. This file holds the
# decisions and the readings, so they are tested without GitHub; the script scripts/sector_chain.R and the workflow call them.
# No function here reads CONFIG: the settings arrive as arguments. Nothing here deletes, overwrites or starts anything by itself: a function
# returns what is to be done, and the workflow does it. An outcome is PASS, FAIL or INDETERMINATE, and a verdict that cannot be read is
# INDETERMINATE, never a pass. Exit status of a decision: 0 PASS or nothing to do, 1 FAIL, 3 INDETERMINATE (2 is a usage error of the script).

SECTOR_CHAIN_RUN_BRANCH <- "main" # the branch a finished run must be on: the chain acts on dispatches of the default branch only
SECTOR_CHAIN_PREFLIGHT_JOB <- "preflight" # the job of sector-run.yml whose log holds the plan of the dispatch
SECTOR_CHAIN_OUTCOMES <- c("PASS", "FAIL", "INDETERMINATE")
SECTOR_CHAIN_OUTPUT_DELIM <- "SECTOR_CHAIN_EOF" # the line that ends a multi-line value in the file GitHub reads job outputs from
SECTOR_CHAIN_NO_MARKUP <- "[`*#<>|$\\\\]" # a notice is plain text: these are blanked in anything that is not fixed text

# ---- the kill switch ---------------------------------------------------------------------------------------------------------------------

# Whether the chain may act. `value` is the repository variable as the workflow reads it: empty when it was never set. Empty or `true` (any
# case, as GitHub compares strings) lets the chain act; any other value, a typo included, stops it. The workflow's own `if:` lines say the
# same in the expression language (a test keeps the two equal).
sector_chain_enabled <- function(value) {
  if (!is.character(value) || length(value) != 1L || is.na(value)) {
    cli::cli_abort("The kill switch value must be one text: the repository variable, empty when it is not set.")
  }
  tolower(value) %in% c("", "true")
}

# ---- reading a finished run ------------------------------------------------------------------------------------------------------------

# The plan the preflight job printed (scripts/sector_preflight.R): the line `stage: <stage>  chunk: <n>  label: <label>` and the line
# `jobs: <count> ( <first> to <last> )`, found in the lines of the job log (each has a time in front). Returns list(ok, reason, stage,
# chunk, label, n_jobs, first_job, last_job). Not ok when either line is absent, malformed, or doubled with different values.
sector_chain_plan_line <- function(lines) {
  bad <- function(why) list(ok = FALSE, reason = why, stage = NA_character_, chunk = NA_integer_, label = NA_character_,
                            n_jobs = NA_integer_, first_job = NA_integer_, last_job = NA_integer_)
  lines <- as.character(lines)
  grab <- function(re) {
    m <- regmatches(lines, regexec(re, lines, perl = TRUE))
    m <- m[lengths(m) > 0L]
    if (length(m) == 0L) matrix(character(), ncol = 0L) else do.call(rbind, lapply(m, function(x) x[-1L]))
  }
  s <- grab("(?:^|\\s)stage:\\s+([a-z][a-z_]*)\\s+chunk:\\s+(\\S+)\\s+label:\\s+(\\S+)\\s*$")
  if (nrow(s) == 0L) {
    return(bad("the log has no plan line (stage, chunk and label)"))
  }
  s <- unique(s)
  if (nrow(s) != 1L) {
    return(bad("the log has more than one plan line, with different values"))
  }
  if (!grepl("^[0-9]+$", s[1L, 2L]) || !grepl("^[a-z0-9-]{1,24}$", s[1L, 3L])) {
    return(bad("the plan line of the log is malformed (a chunk is a whole number, a label lower case letters, digits and hyphens)"))
  }
  j <- grab("(?:^|\\s)jobs:\\s+([0-9]+)\\s+\\(\\s*([0-9]+)\\s+to\\s+([0-9]+)\\s*\\)")
  j <- unique(j)
  if (nrow(j) != 1L) {
    return(bad("the log has no single plan line of the jobs (count, first and last)"))
  }
  n <- as.integer(j[1L, ])
  if (anyNA(n) || n[2L] > n[3L] || n[1L] < 1L) {
    return(bad("the jobs line of the plan is malformed"))
  }
  list(ok = TRUE, reason = "", stage = s[1L, 1L], chunk = as.integer(s[1L, 2L]), label = s[1L, 3L], n_jobs = n[1L], first_job = n[2L], last_job = n[3L])
}

# One scalar field of a parsed JSON record as text, NA when it is absent or null.
sector_chain_field <- function(x, name) {
  v <- x[[name]]
  if (is.null(v) || length(v) != 1L || is.na(v)) NA_character_ else if (is.numeric(v)) sprintf("%.0f", v) else as.character(v)
}

# The record of one run (`gh api repos/<repo>/actions/runs/<id>`, the JSON text) as list(ok, reason, id, path, event, head_branch, status,
# conclusion, url, created_at). Not ok when the text is not a run record. `conclusion` is NA while the run goes on.
sector_chain_run_facts <- function(text) {
  x <- tryCatch(jsonlite::fromJSON(paste(text, collapse = "\n"), simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(x) || is.null(names(x))) {
    return(list(ok = FALSE, reason = "the run record is not a JSON object"))
  }
  f <- function(name) sector_chain_field(x, name)
  out <- list(ok = TRUE, reason = "", id = f("id"), path = f("path"), event = f("event"), head_branch = f("head_branch"), status = f("status"),
              conclusion = f("conclusion"), url = f("html_url"), created_at = f("created_at"))
  need <- c("id", "path", "event", "head_branch", "status", "created_at")
  absent <- need[vapply(need, function(k) is.na(out[[k]]), logical(1))]
  if (length(absent) > 0L) {
    return(list(ok = FALSE, reason = paste0("the run record lacks ", paste(absent, collapse = ", "))))
  }
  out
}

# The other runs of the workflow, from `gh api repos/<repo>/actions/workflows/<file>/runs?per_page=100` (the JSON text): how many are not
# finished (`busy`) and how many were started after the run `run_id` that began at `created_at` (`newer`), the run itself not counted, and
# whether one of them was started for the chunk labelled `next_label` (`next_started`): the title of a run of sector-run holds its stage and
# label (its `run-name`), and the label counts as a whole word, so one-camera-1 is not one-camera-10. A run without a title, or of the
# old kind whose title is only the workflow's name, is never a match: it is counted in busy and newer, which hold the chain. No
# `next_label` (NA: the last chunk) is `next_started` FALSE.
# Returns list(ok, reason, busy, newer, next_started); not ok when the list cannot be read, so the answer is unknown and never "none".
sector_chain_runs_state <- function(text, run_id, created_at, next_label = NA_character_) {
  bad <- function(why) list(ok = FALSE, reason = why, busy = NA_integer_, newer = NA_integer_, next_started = NA)
  x <- tryCatch(jsonlite::fromJSON(paste(text, collapse = "\n"), simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(x) || !is.list(x$workflow_runs) || length(x$workflow_runs) == 0L) {
    return(bad("the list of runs is not a JSON object with a workflow_runs list that holds runs"))
  }
  at <- function(s) as.POSIXct(s, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
  rows <- lapply(x$workflow_runs, function(r) c(id = sector_chain_field(r, "id"), status = sector_chain_field(r, "status"), created = sector_chain_field(r, "created_at"),
                                                title = sector_chain_field(r, "display_title")))
  m <- do.call(rbind, rows)
  when <- at(m[, "created"])
  here <- at(created_at)
  if (anyNA(m[, c("id", "status")]) || anyNA(when) || is.na(here)) {
    return(bad("a run of the list has no id, status or start time"))
  }
  other <- m[, "id"] != as.character(run_id)
  started <- !is.na(next_label) && any(other & vapply(m[, "title"], function(t) !is.na(t) && next_label %in% strsplit(t, "[[:space:]]+")[[1L]], logical(1)))
  list(ok = TRUE, reason = "", busy = sum(other & m[, "status"] != "completed"), newer = sum(other & when > here), next_started = started)
}

# ---- waiting for the run to finish -----------------------------------------------------------------------------------------------------------
# GitHub #85: the job `handoff`, the last job of the sector run, starts the chain while its own run is still going (it is that run's last job), so
# the chain waits for the run to complete. `read_fn()` returns the run as sector_chain_run_facts() does (ok, status, ...), `limit_s` is the most
# seconds to wait and `poll_s` the pause between two reads. A run that is completed (at the first read or later) is PASS, with the seconds waited
# and the run as last read. A run that is not completed when the next pause would pass the limit is INDETERMINATE, and so is a run that cannot be
# read: never a pass. The pauses are taken with `sleep_fn`, so a test takes none.
sector_chain_wait_completed <- function(read_fn, limit_s, poll_s, sleep_fn = Sys.sleep) {
  if (!is.numeric(limit_s) || length(limit_s) != 1L || is.na(limit_s) || limit_s < 0) {
    cli::cli_abort("The {.arg limit_s} must be one number of seconds, not below 0.")
  }
  if (!is.numeric(poll_s) || length(poll_s) != 1L || is.na(poll_s) || poll_s <= 0) {
    cli::cli_abort("The {.arg poll_s} must be one number of seconds above 0 (a pause of 0 would never end).")
  }
  waited <- 0
  repeat {
    run <- read_fn()
    if (!isTRUE(run$ok)) {
      return(list(state = "INDETERMINATE", reason = paste0("the run could not be read while waiting for it to finish: ", run$reason %||% "no reason given"), waited_s = waited, run = run))
    }
    if (identical(run$status, "completed")) {
      return(list(state = "PASS", reason = "", waited_s = waited, run = run))
    }
    if (waited + poll_s > limit_s) {
      return(list(state = "INDETERMINATE", reason = sprintf("the run did not finish within %s seconds (its status is %s)", format(limit_s), run$status %||% "unknown"),
                  waited_s = waited, run = run))
    }
    sleep_fn(poll_s)
    waited <- waited + poll_s
  }
}

# The run, its jobs and a reader of its logs, from read-only `gh` calls (`gh_fn(args)` returns list(status, out, err); a lost network is
# waited out as in sector_gh_call()). Returns list(run = sector_chain_run_facts(), states = the jobs table of sector_job_states() or NULL,
# log_fn = function(job id) list(ok, lines, reason)).
sector_chain_read_run <- function(run_id, repo, gh_fn, tries, wait_s, sleep_fn = Sys.sleep) {
  call <- function(path, extra = character()) sector_gh_call(c("api", path, extra), gh_fn, tries, wait_s, sleep_fn)
  fail <- function(why) list(run = list(ok = FALSE, reason = why), states = NULL, log_fn = function(id) list(ok = FALSE, lines = character(), reason = why))
  r <- call(sprintf("repos/%s/actions/runs/%s", repo, run_id))
  if (!r$ok) {
    return(fail(sprintf("the run %s could not be read (%s): %s", run_id, r$reason_class, r$detail)))
  }
  run <- sector_chain_run_facts(r$out)
  j <- call(sprintf("repos/%s/actions/runs/%s/jobs?per_page=%d", repo, run_id, SECTOR_JOBS_PER_PAGE))
  states <- if (j$ok) tryCatch(sector_job_states(paste(j$out, collapse = "\n")), error = function(e) NULL) else NULL
  if (!is.null(states) && nrow(states) >= SECTOR_JOBS_PER_PAGE) {
    states <- NULL # more jobs than one page lists: the preflight job may be on another page, so it is not found
  }
  log_fn <- function(id) {
    l <- call(sprintf("repos/%s/actions/jobs/%.0f/logs", repo, as.numeric(id)), "--allow-escape-sequences")
    if (!l$ok) {
      return(list(ok = FALSE, lines = character(), reason = sprintf("the log of the preflight job could not be read (%s): %s", l$reason_class, l$detail)))
    }
    list(ok = TRUE, lines = l$out, reason = "")
  }
  list(run = run, states = states, log_fn = log_fn)
}

# Which chunk a finished run was. `run` is sector_chain_run_facts(), `states` the jobs table of the run (name, id, status, conclusion),
# `log_fn(id)` reads the log of a job lazily (list(ok, lines, reason)), `job_list` is sector_job_list(), `stages` the stage keys, `allowed`
# the stages the chain acts on and `workflow_path` the path of the workflow it follows. Returns list(state, reason, stage, chunk, label):
# IGNORE (not a chunk of an allowed stage: said nothing about), IDENTIFIED, or INDETERMINATE (it cannot be told, so nothing is done and
# someone is told). A run that is no dispatch of that workflow on main, or whose preflight job did not run (a dataset card or a star
# index), or whose stage is not allowed, is IGNORE and its log is not fetched.
sector_chain_identify <- function(run, states, log_fn, job_list, stages, allowed, workflow_path) {
  res <- function(state, reason, stage = NA_character_, chunk = NA_integer_, label = NA_character_) {
    list(state = state, reason = reason, stage = stage, chunk = chunk, label = label)
  }
  if (!isTRUE(run$ok)) {
    return(res("INDETERMINATE", run$reason %||% "the run could not be read"))
  }
  if (!identical(run$path, workflow_path) || !identical(run$event, "workflow_dispatch") || !identical(run$head_branch, SECTOR_CHAIN_RUN_BRANCH)) {
    return(res("IGNORE", "not a dispatch of the sector run on the main branch"))
  }
  if (!identical(run$status, "completed")) {
    return(res("INDETERMINATE", "the run has not finished"))
  }
  pre <- if (is.data.frame(states) && all(c("name", "id", "status", "conclusion") %in% names(states))) states[states$name %in% SECTOR_CHAIN_PREFLIGHT_JOB, , drop = FALSE] else NULL
  if (is.null(pre) || nrow(pre) != 1L) {
    return(res("INDETERMINATE", "the run has no single preflight job in its job list, or the job list could not be read"))
  }
  if (!identical(pre$status, "completed")) {
    return(res("INDETERMINATE", "the preflight job has not finished"))
  }
  if (identical(pre$conclusion, "skipped")) {
    return(res("IGNORE", "the preflight job did not run: a dataset card or a star index, not a chunk"))
  }
  lg <- log_fn(pre$id)
  if (!isTRUE(lg$ok)) {
    return(res("INDETERMINATE", lg$reason))
  }
  p <- sector_chain_plan_line(lg$lines)
  if (!isTRUE(p$ok)) {
    return(res("INDETERMINATE", paste0("the plan of the dispatch cannot be read: ", p$reason)))
  }
  if (!p$stage %in% allowed) {
    return(res("IGNORE", paste0("the stage ", p$stage, " is not in the allow-list of the chain"), p$stage, p$chunk, p$label))
  }
  c1 <- job_list[job_list$stage %in% p$stage & job_list$chunk %in% p$chunk, , drop = FALSE]
  if (!p$stage %in% stages || nrow(c1) == 0L) {
    return(res("INDETERMINATE", paste0("the stage ", p$stage, " has no chunk ", p$chunk), p$stage, p$chunk, p$label))
  }
  if (!identical(p$label, c1$chunk_label[1L])) {
    return(res("INDETERMINATE", paste0("the label ", p$label, " is not the label of chunk ", p$chunk, " (", c1$chunk_label[1L],
                                       "): a re-run or a label typed by hand needs a person"), p$stage, p$chunk, p$label))
  }
  if (!identical(c(p$n_jobs, p$first_job, p$last_job), c(nrow(c1), min(c1$job), max(c1$job)))) {
    return(res("INDETERMINATE", "the run did not cover the whole chunk (its jobs are not the chunk's: a re-run of some units?)", p$stage, p$chunk, p$label))
  }
  res("IDENTIFIED", "", p$stage, p$chunk, p$label)
}

# ---- the records branch -------------------------------------------------------------------------------------------------------------------
# Review of PR #111 (roborev job 19484, finding 1): the absence of an open pull request is no proof that the records were merged (Actions may
# not be allowed to open one), so the branch is rebuilt from main only when every record on it is on main, and is otherwise continued.

# One `git -C <dir>` call: list(status, out). `args` are passed through shQuote; a missing git is status 127.
sector_chain_git <- function(dir, args) {
  out <- tryCatch(suppressWarnings(system2("git", shQuote(c("-C", dir, args)), stdout = TRUE, stderr = TRUE)),
                  error = function(e) structure(character(), status = 127L))
  st <- attr(out, "status")
  list(status = if (is.null(st)) 0L else as.integer(st), out = as.character(out))
}

# Whether every record on `branch_ref` is on `main_ref`. The records are the files the branch changed since its merge base with main. A file
# counts as on main when main holds the same content (the same blob, so a squash merge counts); the run log `log_path` counts when main
# holds every line the branch added to it (main may have appended rows since). A file the branch deleted, or main lacks, is not on main. TRUE
# or FALSE; an error (cli_abort) when git cannot tell, because nothing may be discarded on a guess.
sector_chain_branch_merged <- function(dir, branch_ref, main_ref, log_path) {
  g <- function(...) sector_chain_git(dir, c(...))
  base <- g("merge-base", main_ref, branch_ref)
  if (base$status != 0L || length(base$out) != 1L) {
    cli::cli_abort(c("x" = "The records branch and main have no common history, so it cannot be told whether its records are on main.",
                     "i" = "git said: {paste(base$out, collapse = ' ')}"))
  }
  changed <- g("diff", "--no-ext-diff", "--no-renames", "--name-only", base$out, branch_ref)
  if (changed$status != 0L) {
    cli::cli_abort("The files the records branch changed could not be listed: {paste(changed$out, collapse = ' ')}")
  }
  blob <- function(ref, path) {
    r <- g("rev-parse", "--verify", "--quiet", paste0(ref, ":", path))
    if (r$status == 0L && length(r$out) == 1L) r$out else NA_character_
  }
  lines_of <- function(ref, path) {
    r <- g("show", paste0(ref, ":", path))
    if (r$status == 0L) r$out else NULL
  }
  for (f in changed$out[nzchar(changed$out)]) {
    mine <- blob(branch_ref, f)
    theirs <- blob(main_ref, f)
    if (is.na(mine) || is.na(theirs)) {
      return(FALSE)
    }
    if (identical(mine, theirs)) {
      next
    }
    if (identical(f, log_path)) {
      added <- setdiff(lines_of(branch_ref, f), lines_of(base$out, f))
      if (all(added %in% lines_of(main_ref, f))) {
        next
      }
    }
    return(FALSE)
  }
  TRUE
}

# Put the work tree on the records branch `branch`, as the job needs it, and say how. `dir` is a checkout of main with `main_ref` fetched.
# No branch on `remote`: a new one from main (mode "new"). A branch whose records are all on main: rebuilt from main (mode "rebuilt"), and the
# push then needs the lease `--force-with-lease=refs/heads/<branch>:<old tip>` that is returned. Any other branch: continued from the
# remote branch with main merged into it (mode "continued"; no lease, an ordinary push). A merge that conflicts is stopped (merge --abort)
# and is an error: the run log is merged as a union by .gitattributes, so a conflict is in some other file and a person decides.
# Returns list(mode, lease).
sector_chain_prepare_branch <- function(dir, branch, log_path, remote = "origin", main_ref = paste0(remote, "/main")) {
  g <- function(...) sector_chain_git(dir, c(...))
  must <- function(r, what) {
    if (r$status != 0L) cli::cli_abort(c("x" = "{what} failed.", "i" = "git said: {paste(r$out, collapse = ' ')}"))
    r
  }
  ref <- paste0("refs/heads/", branch)
  remote_ref <- paste0(remote, "/", branch)
  ls <- must(g("ls-remote", "--heads", remote, ref), "Looking for the records branch")
  if (length(ls$out) == 0L || !any(nzchar(ls$out))) {
    must(g("checkout", "-q", "-B", branch, main_ref), "Creating the records branch from main")
    return(list(mode = "new", lease = ""))
  }
  old <- sub("[[:space:]].*$", "", ls$out[1L])
  must(g("fetch", "-q", remote, paste0("+", ref, ":refs/remotes/", remote_ref)), "Fetching the records branch")
  if (sector_chain_branch_merged(dir, remote_ref, main_ref, log_path)) {
    must(g("checkout", "-q", "-B", branch, main_ref), "Rebuilding the records branch from main")
    return(list(mode = "rebuilt", lease = paste0("--force-with-lease=", ref, ":", old)))
  }
  must(g("checkout", "-q", "-B", branch, remote_ref), "Checking out the records branch")
  m <- g("-c", "user.name=github-actions[bot]", "-c", "user.email=41898282+github-actions[bot]@users.noreply.github.com", "merge", "--no-edit", main_ref)
  if (m$status != 0L) {
    clash <- g("diff", "--name-only", "--diff-filter=U")$out
    g("merge", "--abort")
    cli::cli_abort(c("x" = "Main could not be merged into the records branch: a conflict.",
                     "i" = "files: {paste(clash[nzchar(clash)], collapse = ', ')}",
                     "i" = "git said: {paste(m$out, collapse = ' ')}"))
  }
  list(mode = "continued", lease = "")
}

# ---- the chunk after this one -----------------------------------------------------------------------------------------------------------

# The next chunk of the stage and its label, both from the job list (nothing is typed): list(n_chunks, next_chunk, next_label); the last
# chunk has next_chunk NA and next_label NA.
sector_chain_next <- function(job_list, stage, chunk) {
  if (!is.character(stage) || length(stage) != 1L || !stage %in% job_list$stage) {
    cli::cli_abort("The {.arg stage} must be one stage of the job list.")
  }
  n <- max(job_list$chunk[job_list$stage == stage])
  if (!is.numeric(chunk) || length(chunk) != 1L || is.na(chunk) || chunk < 1 || chunk > n || chunk != round(chunk)) {
    cli::cli_abort("The {.arg chunk} must be one whole number from 1 to {n} for the stage {stage}.")
  }
  nxt <- if (chunk < n) as.integer(chunk) + 1L else NA_integer_
  lab <- if (is.na(nxt)) NA_character_ else job_list$chunk_label[job_list$stage == stage & job_list$chunk == nxt][1L]
  list(n_chunks = as.integer(n), next_chunk = nxt, next_label = lab)
}

# TRUE when either committed table of the chunk is already in `out_dir`: the chunk was recorded, so it was started.
sector_chain_next_recorded <- function(out_dir, stage, chunk, stages) {
  any(file.exists(sector_record_paths(stage, out_dir, stages, chunk)))
}

# Whether the run log already holds `label` for the sector gate: TRUE, FALSE (no log yet is FALSE), or NA when the log cannot be read.
sector_chain_label_used <- function(run_log_csv, label) {
  if (!file.exists(run_log_csv)) {
    return(FALSE)
  }
  d <- tryCatch(utils::read.csv(run_log_csv, stringsAsFactors = FALSE, colClasses = "character"), error = function(e) NULL)
  if (is.null(d) || !all(c("stage", "run") %in% names(d))) {
    return(NA)
  }
  any(d$stage == SECTOR_RECORD_LOG_STAGE & d$run == label)
}

# ---- recording ------------------------------------------------------------------------------------------------------------------------------

# The verdict of a committed gate table: its `gate` row, judged. list(outcome, reason_class), or NULL when the file is absent, unreadable,
# or has no such row.
sector_chain_table_verdict <- function(gate_path) {
  if (!file.exists(gate_path)) {
    return(NULL)
  }
  g <- tryCatch(utils::read.csv(gate_path, stringsAsFactors = FALSE, colClasses = "character"), error = function(e) NULL)
  if (is.null(g) || !all(c("part", "kind", "outcome", "reason_class") %in% names(g))) {
    return(NULL)
  }
  r <- g[g$part %in% "gate" & g$kind %in% "judged", , drop = FALSE]
  if (nrow(r) != 1L || !r$outcome %in% SECTOR_CHAIN_OUTCOMES) {
    return(NULL)
  }
  list(outcome = r$outcome, reason_class = r$reason_class)
}

# Record one chunk, or read the record already there. `recorder_fn(stage, chunk, run_id, label)` runs the recorder (scripts/record_sector_gate.R)
# and returns its exit status; it is not called when the tables of the chunk exist (the recorder refuses to overwrite them): they are read
# instead, after a check that their jobs table holds this run's id. The verdict is the committed table's, and the recorder's exit status must
# agree with it (0 and PASS, 1 and FAIL; 3 is INDETERMINATE); a difference, a missing table or any other status is INDETERMINATE. Returns
# list(verdict, reason, recorded, resumed, status).
sector_chain_record <- function(stage, chunk, run_id, label, out_dir, stages, recorder_fn) {
  paths <- sector_record_paths(stage, out_dir, stages, chunk)
  out <- function(verdict, reason, recorded, resumed, status = NA_integer_) {
    list(verdict = verdict, reason = reason, recorded = recorded, resumed = resumed, status = status)
  }
  have <- file.exists(paths)
  if (any(have)) {
    if (!all(have)) {
      return(out("INDETERMINATE", "half of the record of this chunk is there: one table is absent", TRUE, TRUE))
    }
    jobs <- tryCatch(utils::read.csv(paths[["jobs"]], stringsAsFactors = FALSE, colClasses = "character"), error = function(e) NULL)
    if (is.null(jobs) || !"run_id" %in% names(jobs) || !as.character(run_id) %in% jobs$run_id) {
      return(out("INDETERMINATE", "the tables of this chunk are from another run (their jobs table does not hold this run's id), or cannot be read", TRUE, TRUE))
    }
    v <- sector_chain_table_verdict(paths[["gate"]])
    if (is.null(v)) {
      return(out("INDETERMINATE", "the gate table of this chunk has no readable verdict", TRUE, TRUE))
    }
    return(out(v$outcome, v$reason_class, TRUE, TRUE))
  }
  status <- as.integer(recorder_fn(stage, chunk, run_id, label))
  recorded <- all(file.exists(paths))
  v <- if (recorded) sector_chain_table_verdict(paths[["gate"]]) else NULL
  if (identical(status, 3L)) {
    return(out("INDETERMINATE", if (is.null(v)) "the recorder could not decide and wrote nothing" else paste0("the recorder could not decide: ", v$reason_class), recorded, FALSE, status))
  }
  if (identical(status, 0L) || identical(status, 1L)) {
    want <- if (identical(status, 0L)) "PASS" else "FAIL"
    if (is.null(v)) {
      return(out("INDETERMINATE", sprintf("the recorder exited %d and no readable gate table was written", status), recorded, FALSE, status))
    }
    if (!identical(v$outcome, want)) {
      return(out("INDETERMINATE", sprintf("the recorder exited %d (%s) and its gate table says %s", status, want, v$outcome), recorded, FALSE, status))
    }
    return(out(v$outcome, v$reason_class, recorded, FALSE, status))
  }
  out("INDETERMINATE", sprintf("the recorder exited with status %s", format(status)), recorded, FALSE, status)
}

# The paths of `git status --porcelain` lines that the chain may not commit: the files it may commit are the two tables of this chunk (new
# files only) and the run log (appended to or new). Everything else, a rename and a deletion included, is returned (as the path text).
# The tables lie beside the run log, in the same folder.
sector_chain_unexpected_changes <- function(status_lines, stage, chunk, stages, run_log_csv) {
  status_lines <- status_lines[nzchar(status_lines)]
  if (length(status_lines) == 0L) {
    return(character())
  }
  code <- substr(status_lines, 1L, 2L)
  path <- substring(status_lines, 4L)
  tables <- sector_record_paths(stage, dirname(run_log_csv), stages, chunk)
  added <- code %in% c("??", "A ", "AM")
  ok_table <- path %in% tables & added
  ok_log <- path == run_log_csv & code %in% c(" M", "M ", "MM", "??", "A ", "AM")
  path[!(ok_table | ok_log)]
}

# ---- the decision -------------------------------------------------------------------------------------------------------------------------------

# The notice a person reads: plain text (no markup), the stage, chunk, label and verdict, why the chain stopped, and the run's link.
# `kind` is fail, indeterminate, last or held.
sector_chain_notice <- function(state, stage, chunk, label, reason, run_url, kind) {
  clean <- function(x) {
    x <- if (length(x) == 0L || is.na(x)) "unknown" else as.character(x)
    trimws(gsub("[[:space:]]+", " ", gsub(SECTOR_CHAIN_NO_MARKUP, " ", x)))
  }
  what <- switch(kind,
    fail = "The gate of this chunk is FAIL. By plan 0049 no next chunk is started without a recorded owner GO that names the failing reading and the date.",
    indeterminate = "The gate of this chunk is INDETERMINATE, or the chain could not tell which chunk it was or what its verdict was. By plan 0049 the next chunk needs a recorded owner GO that names it.",
    last = "This was the last chunk of the stage and its gate is PASS. Nothing is started: the check that ends the stage (plan 0054) and stage 3 need the session and the owner.",
    held = "The gate is PASS but the next chunk was not started: another run of the sector workflow is not finished, or one was started after this one. Look at the runs, then start the next chunk by hand or run the chain again.",
    cli::cli_abort("The notice {.arg kind} must be fail, indeterminate, last or held."))
  c("The sector chain stopped and needs a person.", paste0("stage: ", clean(stage)), paste0("chunk: ", clean(chunk)), paste0("label: ", clean(label)),
    paste0("verdict: ", clean(state)), paste0("why: ", clean(if (nzchar(reason)) reason else "see the run")), paste0("what to do: ", what),
    paste0("run: ", clean(run_url))) |> paste(collapse = "\n")
}

# What the chain does after a chunk, from facts only. `ident` is sector_chain_identify(), `verdict` list(outcome, reason_class) or NULL
# (not read), `job_list`, `allowed` (the stages the chain acts on), `enabled` (the kill switch), `busy` and `newer` (other runs not finished,
# started after this one; NA: unknown), `next_recorded` and `label_used` (the next chunk is already recorded, its label is already in the run
# log; NA: unknown), `next_started` (a run of the sector workflow already holds the next chunk's label; NA: unknown; FALSE when omitted).
# Returns list(action, state, exit, stage, chunk, label, next_chunk, next_label, reason, notice): action is "dispatch"
# (start next_chunk under next_label), "notice" (a person is told, `notice` is the text) or "none". A chunk is started only on PASS, for an
# allowed stage, with the switch on, nothing else running, nothing recorded, labelled or started for it and a next chunk in the stage.
sector_chain_decide <- function(ident, verdict, job_list, allowed, enabled, busy, newer, next_recorded, label_used, run_url, next_started = FALSE) {
  out <- function(action, state, exit, reason, kind = NULL, notice_state = state, next_chunk = NA_integer_, next_label = NA_character_) {
    text <- if (identical(action, "notice")) sector_chain_notice(notice_state, ident$stage, ident$chunk, ident$label, reason, run_url, kind) else NA_character_
    list(action = action, state = state, exit = as.integer(exit), stage = ident$stage, chunk = ident$chunk, label = ident$label, next_chunk = next_chunk,
         next_label = next_label, reason = reason, notice = text)
  }
  if (!isTRUE(enabled)) {
    return(out("none", "OFF", 0L, "the kill switch is off"))
  }
  if (identical(ident$state, "IGNORE")) {
    return(out("none", "IGNORED", 0L, ident$reason))
  }
  if (!identical(ident$state, "IDENTIFIED")) {
    return(out("notice", "INDETERMINATE", 3L, ident$reason, "indeterminate"))
  }
  if (!ident$stage %in% allowed) {
    return(out("none", "IGNORED", 0L, paste0("the stage ", ident$stage, " is not in the allow-list of the chain")))
  }
  outcome <- if (is.null(verdict)) NA_character_ else verdict$outcome
  reason <- if (is.null(verdict)) "" else as.character(verdict$reason_class %||% "")
  if (length(outcome) != 1L || is.na(outcome) || !outcome %in% SECTOR_CHAIN_OUTCOMES) {
    return(out("notice", "INDETERMINATE", 3L, "the verdict of the chunk could not be read", "indeterminate"))
  }
  if (identical(outcome, "FAIL")) {
    return(out("notice", "FAIL", 1L, reason, "fail"))
  }
  if (identical(outcome, "INDETERMINATE")) {
    return(out("notice", "INDETERMINATE", 3L, reason, "indeterminate"))
  }
  nx <- sector_chain_next(job_list, ident$stage, ident$chunk)
  if (is.na(nx$next_chunk)) {
    return(out("notice", "PASS", 0L, "the last chunk of the stage", "last"))
  }
  if (anyNA(c(busy, newer, next_recorded, label_used, next_started))) {
    return(out("notice", "INDETERMINATE", 3L, "it could not be told whether another run is going, or whether the next chunk is already recorded, labelled or started", "indeterminate"))
  }
  if (isTRUE(next_recorded)) {
    return(out("none", "PASS", 0L, "the next chunk is already recorded"))
  }
  if (isTRUE(label_used)) {
    return(out("none", "PASS", 0L, "the label of the next chunk is already in the run log"))
  }
  # GitHub #85: the chain starts for a chunk twice when a person started the chunk (the event of its end and the hand-off job both start it): the
  # second run finds the chunk the first one started, by its label in the title of a run, and does nothing, with no notice
  if (isTRUE(next_started)) {
    return(out("none", "PASS", 0L, "the next chunk was already started: a run of the sector workflow holds its label"))
  }
  if (busy > 0L || newer > 0L) {
    return(out("notice", "HELD", 0L, "another run of the sector workflow is not finished, or was started after this one", "held", notice_state = "PASS"))
  }
  out("dispatch", "PASS", 0L, "", next_chunk = nx$next_chunk, next_label = nx$next_label)
}

# ---- job outputs --------------------------------------------------------------------------------------------------------------------------------

# The lines to append to the file named by GITHUB_OUTPUT for a named list of single values (an NA is an empty output). A value with a line
# break is written with a delimiter line, which the value must not contain. Names are lower case words, so a name cannot carry a command.
sector_chain_output_lines <- function(x) {
  if (!is.list(x) || (length(x) > 0L && (is.null(names(x)) || any(!nzchar(names(x)))))) {
    cli::cli_abort("The outputs must be a named list.")
  }
  lines <- character()
  for (nm in names(x)) {
    if (!grepl("^[a-z][a-z0-9_]*$", nm)) {
      cli::cli_abort("The output name {.val {nm}} must be lower case letters, digits and underscores.")
    }
    v <- x[[nm]]
    if (length(v) != 1L) {
      cli::cli_abort("The output {.val {nm}} must hold one value, not {length(v)}.")
    }
    v <- if (is.na(v)) "" else as.character(v)
    if (grepl("[\r\n]", v)) {
      if (grepl(SECTOR_CHAIN_OUTPUT_DELIM, v, fixed = TRUE)) {
        cli::cli_abort("The output {.val {nm}} holds the delimiter line {SECTOR_CHAIN_OUTPUT_DELIM}.")
      }
      lines <- c(lines, paste0(nm, "<<", SECTOR_CHAIN_OUTPUT_DELIM), strsplit(gsub("\r", "", v), "\n", fixed = TRUE)[[1L]], SECTOR_CHAIN_OUTPUT_DELIM)
    } else {
      lines <- c(lines, paste0(nm, "=", v))
    }
  }
  lines
}

# One read-only `gh` call as sector_gh_call() takes it: its exit status, its output lines and its error lines (a missing gh is status 127).
sector_chain_gh_fn <- function(args) {
  err <- tempfile(fileext = ".err")
  on.exit(unlink(err), add = TRUE)
  out <- tryCatch(withCallingHandlers(system2("gh", shQuote(args), stdout = TRUE, stderr = err), warning = function(w) invokeRestart("muffleWarning")),
                  error = function(e) structure(character(), status = 127L))
  status <- attr(out, "status")
  list(status = if (is.null(status)) 0L else as.integer(status), out = as.character(out), err = if (file.exists(err)) readLines(err, warn = FALSE) else character())
}
