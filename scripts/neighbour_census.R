# The census of neighbouring stars (plans/0055-neighbour-census.md, GitHub #115).
#
#   Rscript scripts/neighbour_census.R          print the stars and the request plan; NO request is made
#   Rscript scripts/neighbour_census.R --go     make the requests of the plan (at most 1 plus two per star), write
#                                               the three tables of CONFIG_NEIGHBOURS (the record of requests is appended to, with the
#                                               label of each run) and one row of plans/run_log.csv (label: the UTC time of the run)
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
sha <- system2("git", c("-C", shQuote(root), "rev-parse", "--short=12", "HEAD"), stdout = TRUE)
res <- neighbour_census_go(root, stars, followup_http, cfg, ncfg, CONFIG, git_sha = sha)
quit(status = res$status)
