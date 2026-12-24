# Read the account's concurrent-job number for step 0 of plans/0049-sector-scale.md (GitHub #85), into the untracked file only.
#   Rscript --vanilla scripts/read_sector_account_limit.R --date=<YYYY-MM-DD>
# Runs `gh api user --jq .plan.name` (a read-only call), maps the name through the public table in config.R
# (CONFIG_SECTOR$sector_gh_plan_caps) and writes the limit row of CONFIG_SECTOR$sector_inputs_path: the number, the
# command and the page, and the date. Nothing is printed but "limit: read" or "limit: not read (<reason class>)": the plan
# name and the number are never echoed, and never written anywhere else. No plan field in the answer (a token without the
# scope) or a name the table does not hold is a NOT READ row with that reason, not a guess.
# Exit codes: 0 the row was written (read or not read), 1 the file is malformed, 2 usage.
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
date_read <- sub("^--date=", "", grep("^--date=", args, value = TRUE))
if (length(date_read) != 1L || !grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", date_read) || length(args) != 1L) {
  message("usage: read_sector_account_limit.R --date=<YYYY-MM-DD>")
  quit(save = "no", status = 2L)
}
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
cfg <- CONFIG_SECTOR

res <- tryCatch({
  out <- suppressWarnings(system2("gh", c("api", "user", "--jq", ".plan.name"), stdout = TRUE, stderr = TRUE))
  status <- attr(out, "status")
  plan <- sector_plan_from_output(out, if (is.null(status)) 0L else status)
  rm(out)
  cap <- sector_plan_job_cap(plan$name, cfg$sector_gh_plan_caps)
  why <- if (!is.na(plan$name)) cap$reason else plan$reason
  source_text <- if (is.na(cap$limit)) {
    sprintf("not read: %s; command: gh api user --jq .plan.name; table: %s", why, cfg$sector_gh_plan_caps_url)
  } else {
    sprintf("gh api user --jq .plan.name, mapped by sector_plan_job_cap() with the table at %s (read %s)", cfg$sector_gh_plan_caps_url, cfg$sector_gh_plan_caps_read)
  }
  sector_record_limit(cfg$sector_inputs_path, cap$limit, source_text, date_read)
  cat(if (is.na(cap$limit)) sprintf("limit: not read (%s)\n", why) else "limit: read\n")
  0L
}, error = function(e) {
  message("read_sector_account_limit.R: ", conditionMessage(e))
  1L
})
quit(save = "no", status = res)
