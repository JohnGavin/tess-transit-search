# Judge a page's cold-load times by the order-statistic interval of plan 0052 (R/dashboard_retime.R, judge_retime_interval()).
# Usage (inside the project's nix shell):
#   Rscript --vanilla scripts/judge_retime_interval.R --limit 2000 --n 11 --lo 3 --hi 9 t1 t2 ... t11
# A time is milliseconds, or "none" for a run that had no time. Prints one line, "<VERDICT>: <reason>".
# Exit codes: 0 PASS, 1 FAIL, 3 INDETERMINATE (a missing time, the wrong number of times, or the interval holds the limit),
# 2 usage. Writes nothing.
args <- commandArgs(trailingOnly = TRUE)
usage <- function(msg) {
  message("judge_retime_interval.R: ", msg)
  message("usage: judge_retime_interval.R --limit MS --n N --lo I --hi J TIME...   (TIME is milliseconds or 'none')")
  quit(status = 2)
}
opts <- list(limit = NA_character_, n = NA_character_, lo = NA_character_, hi = NA_character_)
rest <- character()
i <- 1L
while (i <= length(args)) {
  a <- args[[i]]
  key <- sub("^--", "", a)
  if (startsWith(a, "--") && key %in% names(opts)) {
    if (i == length(args)) usage(paste(a, "needs a value"))
    opts[[key]] <- args[[i + 1L]]
    i <- i + 2L
  } else if (startsWith(a, "--")) {
    usage(paste("unknown option", a))
  } else {
    rest <- c(rest, a)
    i <- i + 1L
  }
}
is_number <- function(x) grepl("^[0-9]+(\\.[0-9]+)?$", x)
if (anyNA(unlist(opts))) usage("--limit, --n, --lo and --hi are all required")
if (!all(is_number(unlist(opts)))) usage("--limit, --n, --lo and --hi must be numbers")
vals <- vapply(opts, as.numeric, numeric(1))
is_none <- tolower(rest) %in% c("none", "na")
if (!all(is_number(rest) | is_none)) usage("a time is neither a number nor 'none'")
times <- as.numeric(ifelse(is_none, NA_character_, rest))

this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
source(file.path(root, "R", "dashboard_retime.R"))

res <- tryCatch(judge_retime_interval(times, vals[["limit"]], vals[["n"]], vals[["lo"]], vals[["hi"]]), error = function(e) e)
if (inherits(res, "error")) usage(gsub("\n", " ", conditionMessage(res)))
cat(sprintf("%s: %s\n", res$verdict, res$reason))
quit(status = c(PASS = 0L, FAIL = 1L, INDETERMINATE = 3L)[[res$verdict]])
