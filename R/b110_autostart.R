# The automatic start of plan 0032 step 2 (plans/0042-b110-step2-actions.md, dated note; GitHub #11):
# .github/workflows/b110-autostart.yml runs scripts/b110_autostart.R daily. It starts b110-step2 once the Sector 110 QLP
# target list is published, and never over committed results, an active or successful run, or a run that got past preflight.
# Base R only (the runner installs no package). Settings come in as arguments.
# Exit status: 0 nothing to do, or started; 1 a person or Claude session must look; 3 INDETERMINATE (a query failed or could
# not be read: it is never taken as "not published" or "nothing running").

B110_AUTOSTART_STATUSES <- c("completed", "queued", "in_progress", "waiting", "pending", "requested")

# A command's standard output, one element a line. Stops when it did not end with status 0.
b110_autostart_cmd <- function(command, args) {
  out <- suppressWarnings(system2(command, shQuote(args), stdout = TRUE))
  status <- attr(out, "status")
  if (!is.null(status)) {
    stop(sprintf("`%s %s` ended with status %d", command, paste(args[seq_len(min(2L, length(args)))], collapse = " "), status),
         call. = FALSE)
  }
  as.character(out)
}

# The HTTP status of `url` (a HEAD request, redirects followed). A transient answer (curl itself failing, 5xx, 429) is asked
# again, up to `tries` times in all, after waits_s[1], waits_s[2], ... seconds (the last one repeats). Any other status is
# returned at once. It stops when every try was transient: that is never an answer about the list.
b110_autostart_http <- function(url, timeout_s, tries, waits_s) {
  args <- c("-sS", "-I", "-L", "--max-time", timeout_s, "-o", "/dev/null", "-w", "%{http_code}", url)
  for (i in seq_len(tries)) {
    out <- tryCatch(b110_autostart_cmd("curl", args), error = identity)
    if (inherits(out, "error")) {
      failure <- conditionMessage(out)
    } else {
      if (length(out) != 1L || !grepl("^[0-9]{3}$", out)) {
        stop("curl did not print an HTTP status", call. = FALSE)
      }
      code <- as.integer(out)
      if (code != 429L && (code < 500L || code > 599L)) {
        return(code)
      }
      failure <- sprintf("the target list answered HTTP %d", code)
    }
    if (i < tries) {
      wait <- waits_s[min(i, length(waits_s))]
      message(sprintf("Try %d of %d: %s; trying again in %g s.", i, tries, failure, wait))
      Sys.sleep(wait)
    }
  }
  stop(sprintf("no usable answer about the target list after %d tries, the last: %s", tries, failure), call. = FALSE)
}

# The runs of `workflow` as a data frame (id, status, conclusion). A list as long as its limit may miss a run: it stops.
b110_autostart_runs <- function(workflow, limit) {
  rows <- b110_autostart_cmd("gh", c("run", "list", "--workflow", workflow, "--limit", limit, "--json",
                                     "databaseId,status,conclusion", "--jq",
                                     ".[] | [.databaseId, .status, .conclusion] | @tsv"))
  if (length(rows) >= limit) {
    stop(sprintf("the run list has %d runs, as many as its limit", length(rows)), call. = FALSE)
  }
  fields <- lapply(strsplit(rows, "\t", fixed = TRUE), function(x) c(x, "")[1:3])
  runs <- data.frame(id = vapply(fields, `[`, "", 1L), status = vapply(fields, `[`, "", 2L),
                     conclusion = vapply(fields, `[`, "", 3L))
  if (!all(grepl("^[0-9]+$", runs$id)) || !all(runs$status %in% B110_AUTOSTART_STATUSES)) {
    stop("a row of the run list cannot be read", call. = FALSE)
  }
  runs
}

# The jobs of every attempt of run `id` as a data frame (name, conclusion). Stops unless all of them came back.
b110_autostart_jobs <- function(id) {
  rows <- b110_autostart_cmd("gh", c("api", sprintf("repos/{owner}/{repo}/actions/runs/%s/jobs?filter=all&per_page=100", id),
                                     "--jq", "[\"total\", .total_count], (.jobs[] | [\"job\", .name, .status, .conclusion]) | @tsv"))
  fields <- strsplit(rows, "\t", fixed = TRUE)
  kind <- vapply(fields, function(x) c(x, "")[1L], "")
  total <- vapply(fields[kind == "total"], function(x) c(x, "")[2L], "")
  jobs <- fields[kind == "job"]
  # compared as text, so a count that is not a number cannot pass
  if (!identical(total, as.character(length(jobs)))) {
    stop(sprintf("the jobs of run %s cannot all be read", id), call. = FALSE)
  }
  out <- data.frame(name = vapply(jobs, function(x) c(x, "")[2L], ""),
                    conclusion = vapply(jobs, function(x) c(x, "", "", "")[4L], ""))
  if (!"preflight" %in% out$name) {
    stop(sprintf("run %s shows no preflight job", id), call. = FALSE)
  }
  out
}

# How far a run that did not succeed got: "after" (a job behind preflight was not skipped), "preflight" (preflight failed and
# nothing else ran) or "other" (stopped at preflight some other way, such as cancelled by a person).
b110_autostart_reached <- function(jobs) {
  if (any(jobs$conclusion[jobs$name != "preflight"] != "skipped")) {
    "after"
  } else if (all(jobs$conclusion[jobs$name == "preflight"] == "failure")) {
    "preflight"
  } else {
    "other"
  }
}

b110_autostart_title <- function(sector) sprintf("Sector %d: step 2 of plan 0032 was started automatically", sector)

b110_autostart_body <- function(sector, link) {
  c(sprintf("The Sector %d QLP target list is published, so the b110-autostart workflow started b110-step2 (plan 0032 step 2) on main.", sector),
    "",
    paste("Run:", link),
    "",
    "Next: when the run succeeds, download its `b110-evidence` artifact, put the files under `plans/` and open a pull request.",
    "The artifact expires, so do not leave it. A run that fails is not restarted once it got past preflight: it needs a look first.")
}

# The link of the run just started: from what `gh workflow run` printed, else a run that was not there before, else the
# workflow's own page. It never fails: the run is already started.
b110_autostart_link <- function(printed, before, auto) {
  repo <- Sys.getenv("GH_REPO")
  base <- paste0("https://github.com/", repo, "/actions")
  url <- regmatches(printed, regexpr("https://github\\.com/[^[:space:]]+/actions/runs/[0-9]+", printed))
  if (length(url) > 0L) {
    return(url[1L])
  }
  for (i in seq_len(auto$b110_autostart_link_tries)) {
    Sys.sleep(auto$b110_autostart_link_wait_s)
    now <- tryCatch(b110_autostart_runs(auto$b110_autostart_workflow, auto$b110_autostart_run_limit), error = function(e) NULL)
    new <- setdiff(now$id, before)
    if (length(new) == 1L) {
      return(sprintf("%s/runs/%s", base, new))
    }
  }
  sprintf("%s/workflows/%s (the run's own link was not obtained)", base, auto$b110_autostart_workflow)
}

# One check. `url`: the target list; `result_paths`: the files step 2 leaves; `auto`: CONFIG_B110_AUTOSTART.
b110_autostart_check <- function(url, sector, result_paths, timeout_s, auto) {
  http <- b110_autostart_http(url, timeout_s, auto$b110_autostart_http_tries, auto$b110_autostart_http_waits_s)
  state <- s110_watch_list_status(http)
  if (state == "absent") {
    message(sprintf("The Sector %d target list is not published (HTTP 404): nothing to do.", sector))
    return(0L)
  }
  if (state != "present") {
    stop(sprintf("the target list answered HTTP %d, which says neither published nor not", http), call. = FALSE)
  }
  there <- result_paths[file.exists(result_paths)]
  if (length(there) > 0L) {
    message("Step 2 results are already committed (", paste(there, collapse = ", "), "): nothing to do.")
    return(0L)
  }
  runs <- b110_autostart_runs(auto$b110_autostart_workflow, auto$b110_autostart_run_limit)
  if (any(runs$status != "completed")) {
    message("A b110-step2 run is queued or in progress: nothing to do.")
    return(0L)
  }
  if (any(runs$conclusion == "success")) {
    message("A b110-step2 run already succeeded: nothing to start. Its b110-evidence artifact belongs in a pull request.")
    return(0L)
  }
  reached <- vapply(runs$id, function(id) b110_autostart_reached(b110_autostart_jobs(id)), "")
  look <- runs$id[reached != "preflight"]
  if (length(look) > 0L) {
    message("Not restarted: a person or Claude session must look at b110-step2 run(s) ", paste(look, collapse = ", "),
            ". Each got past preflight, or stopped there other than by failing (plan 0032's stop rules are not retried silently).")
    return(1L)
  }
  # read before the start, so a failure here leaves nothing started without its issue
  title <- b110_autostart_title(sector)
  open <- b110_autostart_cmd("gh", c("issue", "list", "--state", "open", "--limit", auto$b110_autostart_issue_limit, "--json",
                                     "title", "--jq", ".[].title"))
  if (length(open) >= auto$b110_autostart_issue_limit) {
    stop("the open issue list is as long as its limit, so the title cannot be shown absent", call. = FALSE)
  }
  printed <- tryCatch(
    b110_autostart_cmd("gh", c("workflow", "run", auto$b110_autostart_workflow, "--ref", auto$b110_autostart_ref)),
    error = function(e) stop("the start of b110-step2 could not be confirmed: ", conditionMessage(e), call. = FALSE))
  message("Started b110-step2 on ", auto$b110_autostart_ref, ".")
  if (title %in% open) {
    message("An open issue with this title exists: no second one is opened.")
    return(0L)
  }
  body <- tempfile(fileext = ".md")
  on.exit(unlink(body), add = TRUE)
  writeLines(b110_autostart_body(sector, b110_autostart_link(printed, runs$id, auto)), body)
  tryCatch(b110_autostart_cmd("gh", c("issue", "create", "--title", title, "--body-file", body)),
           error = function(e) stop("step 2 WAS started, but its issue could not be opened: ", conditionMessage(e), call. = FALSE))
  0L
}

# b110_autostart_check(), with any error reported as INDETERMINATE (3).
b110_autostart_run <- function(url, sector, result_paths, timeout_s, auto) {
  tryCatch(b110_autostart_check(url, sector, result_paths, timeout_s, auto), error = function(e) {
    message("INDETERMINATE: ", conditionMessage(e))
    3L
  })
}
