# Helpers of the second slice of the Models page (plans/0046-models-search-prep-slice.md). A new file, so the helper of slice 1 is
# not edited.

# The page text split into the parts the unchanged-page guard compares (F14): everything before the entries, each article by its id,
# the freshness and the scope sentence of the "About this page" block. The same split is used for the fixtures and for a build.
models_fix_split_page <- function(page) {
  m <- gregexpr("(?s)<article class=\"term faq-item\" id=\"models-([a-z0-9-]+)\">.*?</article>", page, perl = TRUE)
  arts <- regmatches(page, m)[[1L]]
  ids <- sub("(?s)^<article[^>]* id=\"models-([a-z0-9-]+)\">.*$", "\\1", arts, perl = TRUE)
  prose <- regmatches(page, gregexpr("(?s)<div class=\"prose\">\n<p>.*?</p>\n<p>.*?</p>\n</div>", page, perl = TRUE))[[1L]]
  paras <- if (length(prose) == 1L) regmatches(prose, gregexpr("(?s)<p>.*?</p>", prose, perl = TRUE))[[1L]] else character()
  list(head = sub("(?s)^(.*?)<section id=\"models-entries\".*$", "\\1", page, perl = TRUE),
       articles = stats::setNames(as.list(arts), ids),
       freshness = if (length(paras) == 2L) paras[1L] else NA_character_,
       scope = if (length(paras) == 2L) paras[2L] else NA_character_)
}

models_fix_read_utf8 <- function(path) {
  x <- rawToChar(readBin(path, "raw", file.size(path)))
  Encoding(x) <- "UTF-8"
  x
}

# The saved blocks: list(head, articles, freshness, scope), read from tests/testthat/fixtures/models_asteroid/.
models_fix_asteroid_blocks <- function(dir = file.path(project_root, "tests", "testthat", "fixtures", "models_asteroid")) {
  files <- list.files(dir, pattern = "\\.html$", full.names = TRUE)
  ids <- sub("\\.html$", "", basename(files))
  at <- stats::setNames(files, ids)
  art <- ids[!startsWith(ids, "_")]
  list(head = models_fix_read_utf8(at[["_head"]]), articles = stats::setNames(lapply(at[art], models_fix_read_utf8), art),
       freshness = models_fix_read_utf8(at[["_freshness"]]), scope = models_fix_read_utf8(at[["_scope"]]))
}

# ---- the second model (search_prep) -------------------------------------------------------------------------------------------
prep_sub <- function() models_sub(models_fix_models(), "search_prep")
prep_cfg <- function() models_sub_cfg(CONFIG_MODELS, "search_prep")

# A scratch project folder with every file the second model reads or scans: its words, its tables, the code, the targets files, the
# scripts and the dashboard's JavaScript. A test may change one file of the copy.
prep_fix_root <- function(env = parent.frame()) {
  root <- withr::local_tempdir(.local_envir = env)
  cp <- function(files) {
    for (f in unique(files)) {
      dir.create(file.path(root, dirname(f)), recursive = TRUE, showWarnings = FALSE)
      file.copy(file.path(project_root, f), file.path(root, f))
    }
  }
  rel <- function(dir, pattern) file.path(dir, list.files(file.path(project_root, dir), pattern = pattern))
  cp(c(CONFIG_MODELS$yml, CONFIG_MODELS$config_file, unlist(prep_cfg()$tables), unlist(CONFIG_MODELS$models$box_search$tables), CONFIG_FLIPPED_TAIL$ft_files$thr_main, CONFIG_FLIPPED_TAIL$ft_files$thr_ccd,
       CONFIG_MODELS$windows, CONFIG_MODELS$conclusion, CONFIG_MODELS$limit_file, CONFIG_MODELS$params_file, CONFIG_MODELS$call_site_files, CONFIG_MODELS$code_files, # the first model's inputs
      
       rel("R", "\\.R$"), rel(".", "^_targets.*\\.R$"), rel("scripts", "\\.R$"), rel("dashboard/lib", "\\.js$")))
  root
}

# A config for a test: the lists the second model reads (CONFIG, CONFIG_FLIPPED_TAIL, CONFIG_STAGES, FROZEN_EVIDENCE).
prep_fix_config <- function() list(CONFIG = CONFIG, CONFIG_FLIPPED_TAIL = CONFIG_FLIPPED_TAIL, CONFIG_STAGES = CONFIG_STAGES, FROZEN_EVIDENCE = FROZEN_EVIDENCE)

prep_values_of <- function(config = prep_fix_config(), root = project_root, m = models_fix_models()) {
  models_prep_values(m, "search_prep", config, CONFIG_MODELS, root = root)
}

# Edit one file of a scratch copy: `f(lines)` returns the new lines.
prep_fix_edit <- function(root, file, f) {
  p <- file.path(root, file)
  writeLines(f(readLines(p, warn = FALSE)), p)
  invisible(p)
}

# A link of an asteroid block to config.R names a line of that file; the line moves when config.R gains a line above it, which is not a change of
# the block (the link tests check each line against config.R itself). The guard compares the blocks with the line numbers left out.
models_fix_norm_lines <- function(x) gsub("config\\.R#L[0-9]+", "config.R#L0", gsub("(config\\.R</code>, line )[0-9]+", "\\10", x))

# The saved blocks of the second model: list of the articles by id, read from tests/testthat/fixtures/models_search_prep/ (made from the page
# as built at fd68256, before plan 0048's slice, so the test can go red on any machine after merge).
models_fix_prep_blocks <- function(dir = file.path(project_root, "tests", "testthat", "fixtures", "models_search_prep")) {
  files <- list.files(dir, pattern = "\\.html$", full.names = TRUE)
  stats::setNames(lapply(files, models_fix_read_utf8), sub("\\.html$", "", basename(files)))
}
