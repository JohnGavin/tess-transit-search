# The records branch of the chunk chain (plans/0049-sector-scale.md, last fold; GitHub #85), prepared by .github/workflows/sector-chain.yml in the
# project's Nix shell: Rscript --vanilla scripts/sector_chain_branch.R
# It puts the work tree on the branch CONFIG_SECTOR$sector_chain_branch: a new branch from main when none is on the remote; main's own tip when
# every record on the remote branch is already on main (merged, a squash merge included); otherwise the remote branch with main merged into it.
# Nothing that is not on main is ever dropped (R/sector_chain.R, sector_chain_prepare_branch()). Outputs, to the file named by GITHUB_OUTPUT or
# printed: mode (new, rebuilt, continued) and lease (the --force-with-lease argument the push needs, empty unless the branch was rebuilt).
# Exit codes: 0 done, 1 a merge conflict or another git failure (nothing is pushed, a person decides).
args <- commandArgs(trailingOnly = TRUE)
if (length(args) > 0L) {
  message("usage: sector_chain_branch.R (no arguments)")
  quit(save = "no", status = 2L)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

status <- tryCatch({
  p <- sector_chain_prepare_branch(root, CONFIG_SECTOR$sector_chain_branch, CONFIG$run_log_csv)
  lines <- sector_chain_output_lines(list(mode = p$mode, lease = p$lease))
  out <- Sys.getenv("GITHUB_OUTPUT")
  if (nzchar(out)) cat(lines, file = out, sep = "\n", append = TRUE) else cat(lines, sep = "\n")
  cat("records branch: ", p$mode, "\n", sep = "")
  0L
}, error = function(e) {
  message("sector_chain_branch.R: ", gsub("\\s+", " ", conditionMessage(e)))
  1L
})
quit(save = "no", status = status)
