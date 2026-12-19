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
