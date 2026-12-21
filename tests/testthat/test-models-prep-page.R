testthat::local_edition(3)

# plans/0046-models-search-prep-slice.md, test 8 and F14: the words of the second model against its values (the FAQ's scans extended to
# the `models:` blocks), the page, and scripts/build_models.R --check.

m <- function() models_fix_models()
sub <- function() prep_sub()

test_that("F14. every word check reaches the nested block: a typed digit, a number word, an unknown placeholder and a missing value all fail", {
  expect_identical(nrow(models_typed_numbers(m())), 0L)
  bad <- m()
  bad$models$search_prep$questions[[1L]]$answer <- paste(bad$models$search_prep$questions[[1L]]$answer, "The value 0.7 is typed.")
  t <- models_typed_numbers(bad)
  expect_gt(nrow(t), 0L)
  expect_match(t$where[1L], "search_prep")
  spelled <- m()
  spelled$models$search_prep$questions[[1L]]$answer <- paste(spelled$models$search_prep$questions[[1L]]$answer, "A hundred stars.")
  expect_gt(nrow(models_typed_numbers(spelled)), 0L)
  # a digit in a question, a symbol meaning and an alternative sentence of the nested block
  q <- m()
  q$models$search_prep$questions[[2L]]$question <- paste(q$models$search_prep$questions[[2L]]$question, "at 9")
  expect_gt(nrow(models_typed_numbers(q)), 0L)
  mean <- m()
  mean$models$search_prep$settings[[1L]]$meaning <- paste(mean$models$search_prep$settings[[1L]]$meaning, "of 3 days")
  expect_gt(nrow(models_typed_numbers(mean)), 0L)
  v <- prep_values_of()
  expect_identical(models_problems(sub(), v), character(0))
  b2 <- sub()
  b2$questions[[1L]]$answer <- paste(b2$questions[[1L]]$answer, "{{plot:nope}}", "{{setting:nope}}", "{{code:nope}}", sep = "\n\n")
  p2 <- models_problems(b2, v)
  expect_true(any(grepl("plot.*nope", p2)))
  expect_true(any(grepl("setting.*nope", p2)))
  expect_true(any(grepl("code.*nope", p2)))
  v3 <- v
  v3$scalars$seg_gap_days$source <- NULL
  expect_true(any(grepl("'seg_gap_days' has no recorded source", models_problems(sub(), v3))))
})

test_that("8. each setting entry holds the five parts #73 asks of a setting; each plot has a question-framed caption of three sentences", {
  s <- sub()
  have <- vapply(s$questions, function(q) q$id, character(1))
  own <- Filter(function(x) !isTRUE(x$shared_entry), s$settings)
  expect_gte(length(own), 5L)
  for (x in own) {
    q <- s$questions[[match(x$entry, have)]]
    expect_false(is.null(q), info = x$id)
    expect_match(q$answer, "\\{\\{setting:", info = x$id) # its value, read from its home
    expect_match(q$answer, "\\{\\{code:", info = x$id) # the line that computes or sets it
    if (!identical(x$kind, "result")) expect_match(q$answer, "\\{\\{list:uses_", info = x$id) # where it is used, from the scan (a result is produced, not read)
    expect_gt(length(q$sources), 0L) # what to read
  }
  # the shared setting has no second entry: it points at the asteroid model's
  shared <- Filter(function(x) isTRUE(x$shared_entry), s$settings)
  expect_identical(vapply(shared, function(x) x$id, character(1)), "bin_minutes")
  expect_true(shared[[1L]]$entry %in% vapply(m()$questions, function(q) q$id, character(1)))
  expect_false(shared[[1L]]$entry %in% have)
  for (nm in c("edge", "gaps")) {
    q <- s$questions[[which(vapply(s$questions, function(x) grepl(paste0("{{plot:", nm, "}}"), x$answer, fixed = TRUE), logical(1)))]]
    paras <- trimws(strsplit(q$answer, "\n[[:space:]]*\n")[[1L]])
    cap <- paras[which(paras == paste0("{{plot:", nm, "}}")) + 1L]
    expect_match(cap, "^\\*\\*[^*]+\\?\\*\\*", info = nm)
    expect_gte(lengths(regmatches(cap, gregexpr("[.?!](\\s|$)", cap)))[1L], 3L)
  }
  ids <- c(have, vapply(m()$questions, function(q) q$id, character(1)))
  expect_identical(anyDuplicated(ids), 0L) # one id per entry on the whole page
})

test_that("8. glossary links: the first use of a term in each entry of the second model is a link, and the scan can fail", {
  g <- read_glossary(file.path(project_root, GLOSSARY_TERMS_PATH))
  v <- prep_values_of()
  blocks <- models_blocks_text(sub(), v)
  r <- faq_term_problems(blocks, g, m()$term_scan_skip)
  expect_identical(r$problems, character(0), info = paste(r$problems, collapse = "\n"))
  expect_gte(length(r$scanned), 10L)
  unlinked <- lapply(blocks, function(b) base::sub("\\[([^]]*)\\]\\(#term-[a-z0-9-]+\\)", "\\1", b))
  expect_gt(length(faq_term_problems(unlinked, g, m()$term_scan_skip)$problems), 0L)
})

test_that("8. the page holds both models, in order, with the asteroid blocks unchanged and the scope text counting no models", {
  mm <- m()
  a <- models_build_text(project_root, CONFIG_MODELS, prep_fix_config())
  expect_match(a, "<h1>Models</h1>", fixed = TRUE)
  parts <- models_fix_split_page(a)
  fx <- models_fix_asteroid_blocks()
  for (id in names(fx$articles)) expect_identical(models_fix_norm_lines(parts$articles[[id]]), models_fix_norm_lines(fx$articles[[id]]), info = id)
  sub_ids <- vapply(sub()$questions, function(q) q$id, character(1))
  expect_true(all(sub_ids %in% names(parts$articles)))
  expect_identical(names(parts$articles), c(vapply(mm$questions, function(q) q$id, character(1)), sub_ids, box_ids())) # the asteroid model first, in its own order, then the second, then the box model (plan 0048)
  expect_identical(lengths(regmatches(a, gregexpr("<svg ", a, fixed = TRUE))), 7L) # four of the first two models and the box model's three
  expect_false(grepl("{{", a, fixed = TRUE))
  expect_false(grepl("NA</td>|>NA<| NaN|not determined", a))
  expect_false(grepl("one model", parts$scope))
  expect_false(grepl("[0-9]", gsub("<[^>]*>", "", parts$scope)))
  # the check has three outcomes on the whole page
  root <- models_fix_root()
  dir.create(file.path(root, "dashboard"), showWarnings = FALSE)
  root2 <- prep_fix_root()
  dir.create(file.path(root2, "dashboard"), showWarnings = FALSE)
  cfg <- prep_fix_config()
  expect_identical(models_check_files(root2, CONFIG_MODELS, cfg)$code, 1L)
  build_models_files(root2, CONFIG_MODELS, cfg)
  expect_identical(models_check_files(root2, CONFIG_MODELS, cfg)$code, 0L)
  cfg2 <- cfg
  cfg2$CONFIG$seg_gap_days <- 0.6 # a configuration edit, the page not rebuilt
  expect_identical(models_check_files(root2, CONFIG_MODELS, cfg2)$code, 1L)
  unlink(file.path(root2, prep_cfg()$tables$gap_classes))
  expect_identical(models_check_files(root2, CONFIG_MODELS, cfg)$code, 3L)
})

test_that("8. the committed page is what the committed inputs build (build_models.R --check is 0), with both models", {
  r <- models_check_files(project_root, CONFIG_MODELS, prep_fix_config())
  expect_identical(r$code, 0L, info = r$message)
  txt <- models_fix_read_utf8(file.path(project_root, CONFIG_MODELS$page))
  expect_identical(lengths(regmatches(txt, gregexpr("<svg ", txt, fixed = TRUE))), 7L)
  skip_if(!nzchar(Sys.which("Rscript")), "no Rscript")
  out <- suppressWarnings(system2("Rscript", c("--vanilla", shQuote(file.path(project_root, "scripts", "build_models.R")), "--check"), stdout = TRUE, stderr = TRUE))
  expect_null(attr(out, "status"), info = paste(out, collapse = "\n"))
  expect_match(paste(out, collapse = "\n"), "up to date")
})

test_that("8. the frozen-evidence statement reads FROZEN_EVIDENCE and the check behind it, not a typed list", {
  v <- prep_values_of()
  expect_identical(v$scalars$frozen_check$value, "PASS")
  cfg2 <- prep_fix_config()
  cfg2$FROZEN_EVIDENCE <- setdiff(cfg2$FROZEN_EVIDENCE, unlist(prep_cfg()$tables)[1L])
  expect_identical(prep_values_of(cfg2)$scalars$frozen_check$value, "FAIL")
  expect_identical(v$lists$frozen_tables$items |> unlist() |> sort(), sort(unlist(prep_cfg()$tables, use.names = FALSE)))
})
