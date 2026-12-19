# Build the Models page body, dashboard/_models.md, from models/models.yml (the words and the registry), config.R and the committed
# tables of windows and thresholds. Both dashboard builds read it, as they read dashboard/_faq.md: the Quarto site through
# dashboard/models.qmd, the single-page artifact through the same include (plans/0045-models-faq-asteroid-slice.md).
# It needs no targets store: every input is a committed file or config.R.
# Usage (inside the project's nix shell):
#   Rscript --vanilla scripts/build_models.R [--check]
# Without --check it writes dashboard/_models.md and stops with every problem if the words, the registry, the code and the values do
# not fit. --check writes nothing and has three outcomes:
#   0  the committed page is byte-identical to the build from its inputs
#   1  it differs (stale), or is missing
#   3  INDETERMINATE, with the reason: an input is missing or unreadable, or the build finds a problem. Never 0.
# 2 is a usage error.
args <- commandArgs(trailingOnly = TRUE)
if (length(setdiff(args, "--check")) > 0) {
  message("usage: build_models.R [--check]")
  quit(status = 2)
}
this_file <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE))
root <- if (length(this_file) == 1L) dirname(dirname(normalizePath(this_file))) else getwd()
setwd(root)
source("config.R")
for (f in list.files("R", pattern = "\\.R$", full.names = TRUE)) source(f)
config <- list(CONFIG = CONFIG, CONFIG_FLIPPED_TAIL = CONFIG_FLIPPED_TAIL)

if (!"--check" %in% args) {
  written <- build_models_files(".", CONFIG_MODELS, config)
  cat("Models page built:", written, "\n")
  quit(status = 0)
}

res <- models_check_files(".", CONFIG_MODELS, config)
cat(res$message, "\n")
quit(status = res$code)
