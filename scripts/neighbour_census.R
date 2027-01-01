# The census of neighbouring stars (plans/0055-neighbour-census.md, GitHub #115).
#
#   Rscript scripts/neighbour_census.R          print the stars and the request plan; NO request is made
#   Rscript scripts/neighbour_census.R --go     make the requests of the plan (at most 1 plus two per star), write
#                                               the three tables of CONFIG_NEIGHBOURS and one row of plans/run_log.csv
#
# `--go` is for after the owner has approved the request plan (a dated note in the plan quotes the approval). Without it this
# script only reads the committed tables and prints. Replies are cached under data/neighbours/ (gitignored): a re-run reads
# them and makes no request for an answer it already holds.
#
# Exit codes: 0 done (every star has a PASS or FLAG verdict; with no --go, the plan was printed); 2 usage;
#             3 INDETERMINATE (at least one star has no decided verdict; the tables are written and the reasons printed).
args <- commandArgs(trailingOnly = TRUE)
if (!all(args %in% "--go")) {
  message("usage: neighbour_census.R [--go]")
  quit(status = 2)
}
go <- "--go" %in% args

this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

ncfg <- CONFIG_NEIGHBOURS
stars <- neighbour_stars(root, ncfg)
cat(neighbour_plan_lines(stars, ncfg), sep = "\n")

if (!go) {
  cat("no request made: run with --go after the request plan is approved\n")
  quit(status = 0)
}

cfg <- stage_cfg(CONFIG, CONFIG_STAGES$followup)
started <- Sys.time()
out <- neighbour_run(stars, followup_http, cfg, ncfg, file.path(root, ncfg$cache_dir))
seconds <- as.numeric(difftime(Sys.time(), started, units = "secs"))

write_table <- function(x, rel) {
  utils::write.csv(as.data.frame(x), file.path(root, rel), row.names = FALSE, na = "")
  file.path(root, rel)
}
written <- c(write_table(out$neighbours, ncfg$out_neighbours_csv),
             write_table(out$verdicts, ncfg$out_verdicts_csv),
             write_table(out$queries, ncfg$out_queries_csv))

sha <- system2("git", c("-C", shQuote(root), "rev-parse", "--short=12", "HEAD"), stdout = TRUE)
now <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
append_run_log(run_log_row("neighbours", format(Sys.Date()), "neighbour_census", nrow(stars), 1L, seconds,
                           bytes_out = sum(file.size(written)), timestamp_utc = now, git_sha = sha),
               CONFIG$run_log_csv, CONFIG$data_dir)

print(out$verdicts[, c("tic_id", "role", "verdict", "reason")], n = Inf, width = Inf)
cat(sprintf("requests made: %d of at most %d\n", out$requests_made, neighbour_request_budget(nrow(stars))))
quit(status = if (any(out$verdicts$verdict == "INDETERMINATE")) 3L else 0L)
