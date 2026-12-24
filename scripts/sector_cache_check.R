# The Nix cache check of the whole-sector workflow's preflight (plans/0049-sector-scale.md item 7, GitHub #85). Reads the file
# `gh cache list --json key,sizeInBytes` wrote and says whether the cache holds the key the shard jobs restore (nix-<os>-<hash of
# default.nix>). A miss means every shard job would build the Nix shell (up to 68 minutes each), so the run stops before any shard job
# exists. Writes nothing.
#   Rscript --vanilla scripts/sector_cache_check.R <cache-list.json>
# Exit codes: 0 the cache holds the key, 1 it does not (FAIL), 2 usage, 3 the list could not be read (INDETERMINATE).
args <- commandArgs(trailingOnly = TRUE)
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)

if (length(args) != 1L || startsWith(args, "--")) {
  message("usage: sector_cache_check.R <cache-list.json>")
  quit(save = "no", status = 2L)
}
text <- if (file.exists(args)) paste(readLines(args, warn = FALSE), collapse = "\n") else NA_character_
key <- sector_nix_cache_key("default.nix")
res <- sector_item7_preflight(text, key)
cat(res$outcome, ": item 7 preflight (", res$reason_class, ")\n", sep = "")
quit(save = "no", status = sector_exit_code(res$outcome))
