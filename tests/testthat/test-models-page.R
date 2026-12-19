testthat::local_edition(3)

# plans/0045-models-faq-asteroid-slice.md, test 7 and the build (as revised by review rounds 1 and 2): the FAQ's tests 8, 9, 10, 12
# and 13 applied to models/models.yml and dashboard/_models.md by the FAQ's own functions; scripts/build_models.R --check; the
# wiring of the page into both dashboard builds; the models_md target (F14).

models <- function() models_fix_models()
config <- function() MODELS_FIX_CONFIG()
values_of <- function(cfg = config(), root = project_root, m = models()) models_values(m, cfg, CONFIG_MODELS, root = root)

test_that("7. words and values agree: every placeholder has a value, every value is used, every value has a source (the FAQ's test 10)", {
  m <- models()
  v <- values_of(m = m)
  expect_identical(models_problems(m, v), character(0))
  # a key renamed in the words: no value for the new name, and the old one is now unused
  bad <- m
  bad$questions[[1L]]$answer <- gsub("{{explained_top}}", "{{explained_tops}}", bad$questions[[1L]]$answer, fixed = TRUE)
  p <- models_problems(bad, v)
  expect_true(any(grepl("explained_tops has no value", p)))
  expect_true(any(grepl("'explained_top' is used by no answer", p)))
  # an unknown plot, setting or code name
  bad2 <- m
  bad2$questions[[1L]]$answer <- paste(bad2$questions[[1L]]$answer, "{{plot:nope}}", "{{setting:nope}}", "{{code:nope}}", sep = "\n\n")
  p2 <- models_problems(bad2, v)
  expect_true(any(grepl("plot.*nope", p2)))
  expect_true(any(grepl("setting.*nope", p2)))
  expect_true(any(grepl("code.*nope", p2)))
  # a value with no recorded source
  v3 <- v
  v3$scalars$explained_top$source <- NULL
  expect_true(any(grepl("'explained_top' has no recorded source", models_problems(m, v3))))
  # a plot with no caption paragraph after it
  bad4 <- m
  bad4$questions[[1L]]$answer <- paste(bad4$questions[[1L]]$answer, "{{plot:counted}}", sep = "\n\n")
  expect_true(any(grepl("plot.*counted.*caption", models_problems(bad4, v))))
})

test_that("7. each entry holds the five parts #73 asks of a setting, and each plot a question-framed caption of at least three sentences", {
  m <- models()
  ids <- vapply(m$settings, function(s) s$entry, character(1))
  have <- vapply(m$questions, function(q) q$id, character(1))
  expect_true(all(ids %in% have))
  expect_gte(length(ids), 7L)
  for (q in m$questions[match(ids, have)]) {
    a <- q$answer
    expect_match(a, "\\{\\{setting:", info = q$id) # its value, read from its home
    expect_match(a, "\\{\\{code:", info = q$id) # a link to the line that computes it
    expect_match(a, "\\{\\{list:uses_", info = q$id) # where it is used, from the registry
    expect_gt(length(q$sources), 0L)
  }
  for (nm in c("counted", "room")) {
    q <- m$questions[[which(vapply(m$questions, function(x) grepl(paste0("{{plot:", nm, "}}"), x$answer, fixed = TRUE), logical(1)))]]
    paras <- trimws(strsplit(q$answer, "\n[[:space:]]*\n")[[1L]])
    at <- which(paras == paste0("{{plot:", nm, "}}"))
    cap <- paras[at + 1L]
    expect_match(cap, "^\\*\\*[^*]+\\?\\*\\*", info = nm) # framed as a question
    expect_gte(lengths(regmatches(cap, gregexpr("[.?!](\\s|$)", cap)))[1L], 3L)
  }
})

test_that("7. glossary links: the first use of a term in each entry is a link, and the scan can fail (the FAQ's test 8)", {
  g <- read_glossary(file.path(project_root, GLOSSARY_TERMS_PATH))
  m <- models()
  v <- values_of(m = m)
  blocks <- models_blocks_text(m, v)
  r <- faq_term_problems(blocks, g, m$term_scan_skip)
  expect_identical(r$problems, character(0), info = paste(r$problems, collapse = "\n"))
  expect_gte(length(r$scanned), 10L)
  unlinked <- lapply(blocks, function(b) sub("\\[([^]]*)\\]\\(#term-[a-z0-9-]+\\)", "\\1", b))
  expect_gt(length(faq_term_problems(unlinked, g, m$term_scan_skip)$problems), 0L)
  # every term the words link has a glossary entry (an unknown id is a problem)
  ids <- unique(unlist(regmatches(unlist(blocks), gregexpr("(?<=\\(#term-)[a-z0-9-]+(?=\\))", unlist(blocks), perl = TRUE))))
  expect_true(all(ids %in% vapply(g$terms, function(t) t$id, character(1))))
})

test_that("7. no typed number in the words, the page file or the scripts (the FAQ's test 9)", {
  m <- models()
  t <- faq_typed_numbers(models_as_faq(m))
  expect_identical(nrow(t), 0L, info = paste(t$where, t$text, collapse = "; "))
  qmd <- readLines(file.path(project_root, "dashboard", "models.qmd"), warn = FALSE)
  expect_identical(nrow(find_typed_numbers_qmd(qmd)), 0L)
  expect_false(any(grepl("[0-9]", qmd[!startsWith(qmd, "title") & !qmd %in% c("---")])))
  expect_true(all(vapply(m$number_allow, function(a) nzchar(a$reason), logical(1))))
  expect_identical(m$number_allow, list()) # no number is allowed: none is typed
})

test_that("7. the page is a function of its inputs: two builds give identical bytes and it carries the generated note", {
  m <- models()
  a <- models_page_text(m, values_of(m = m))
  b <- models_page_text(m, values_of(m = m))
  expect_identical(a, b)
  expect_match(a, "Do not edit", fixed = TRUE)
  expect_match(a, "<h1>Models</h1>", fixed = TRUE)
  expect_match(a, "<svg ", fixed = TRUE) # both plots are inline in the raw-HTML block
  expect_identical(lengths(regmatches(a, gregexpr("<svg ", a, fixed = TRUE))), 2L)
  expect_match(a, "^<!-- Generated", perl = TRUE)
  # nothing is left unfilled
  expect_false(grepl("{{", a, fixed = TRUE))
  expect_false(grepl("NA</td>|>NA<| NaN|not available", a))
  expect_false(grepl("not determined", a))
})

test_that("7. the check has three outcomes: 0 up to date, 1 stale, 3 INDETERMINATE (never 0), and a config edit without a rebuild is caught", {
  root <- models_fix_root()
  dir.create(file.path(root, "dashboard"), showWarnings = FALSE)
  cfg <- config()
  expect_identical(models_check_files(root, CONFIG_MODELS, cfg)$code, 1L) # the page was never built
  build_models_files(root, CONFIG_MODELS, cfg)
  expect_identical(models_check_files(root, CONFIG_MODELS, cfg)$code, 0L)
  cfg2 <- cfg
  cfg2$CONFIG_FLIPPED_TAIL$ft_service$v_minus_t <- 0.8123 # a config edit, the page not rebuilt
  r <- models_check_files(root, CONFIG_MODELS, cfg2)
  expect_identical(r$code, 1L)
  expect_match(r$message, "stale")
  build_models_files(root, CONFIG_MODELS, cfg2)
  expect_identical(models_check_files(root, CONFIG_MODELS, cfg2)$code, 0L)
  expect_match(paste(readLines(file.path(root, CONFIG_MODELS$page), warn = FALSE), collapse = "\n"), "0.8123 mag", fixed = TRUE)
  # an input that is missing or unreadable is INDETERMINATE
  unlink(file.path(root, CONFIG_MODELS$windows))
  expect_identical(models_check_files(root, CONFIG_MODELS, cfg2)$code, 3L)
  root2 <- models_fix_root()
  writeLines("{ not: yaml: [", file.path(root2, CONFIG_MODELS$yml))
  expect_identical(models_check_files(root2, CONFIG_MODELS, cfg)$code, 3L)
  unlink(file.path(root2, CONFIG_MODELS$yml))
  expect_identical(models_check_files(root2, CONFIG_MODELS, cfg)$code, 3L)
})

test_that("7. the committed page is what the committed inputs build (scripts/build_models.R --check is 0)", {
  expect_tracked(file.path(project_root, CONFIG_MODELS$page))
  r <- models_check_files(project_root, CONFIG_MODELS, config())
  expect_identical(r$code, 0L, info = r$message)
  skip_if(!nzchar(Sys.which("Rscript")), "no Rscript")
  out <- suppressWarnings(system2("Rscript", c("--vanilla", shQuote(file.path(project_root, "scripts", "build_models.R")), "--check"), stdout = TRUE, stderr = TRUE))
  expect_null(attr(out, "status"), info = paste(out, collapse = "\n")) # no status attribute: exit 0
  expect_match(paste(out, collapse = "\n"), "up to date")
  bad <- suppressWarnings(system2("Rscript", c("--vanilla", shQuote(file.path(project_root, "scripts", "build_models.R")), "--nonsense"), stdout = TRUE, stderr = TRUE))
  expect_identical(attr(bad, "status"), 2L)
})

test_that("7. the page file has no digit of its own and includes the generated body", {
  qmd <- readLines(file.path(project_root, "dashboard", "models.qmd"), warn = FALSE)
  expect_true(any(grepl("{{< include _models.md >}}", qmd, fixed = TRUE)))
})

test_that("7. the artifact and the site treat Models as a page: static, exempt from the typed-number scan, in the nav after the FAQ", {
  expect_true("models" %in% names(DASHBOARD_STATIC_PAGES))
  expect_identical(DASHBOARD_STATIC_PAGES[["models"]], "models.qmd")
  expect_true("models" %in% ARTIFACT_NUMBER_EXEMPT_PAGES)
  expect_match(artifact_section("models", "x"), 'data-static="1"', fixed = TRUE)
  nav <- readLines(file.path(project_root, "dashboard", "_nav.html"), warn = FALSE)
  pills <- sub('^.*<a class="pill" href="([a-z]+)\\.html".*$', "\\1", nav[grepl('<a class="pill" href="[a-z]+\\.html"', nav)])
  expect_identical(pills[match("faq", pills) + 1L], "models")
  for (s in c("build_dashboard.R", "build_dashboard_artifact.R")) {
    expect_true(any(grepl("build_models_files", readLines(file.path(project_root, "scripts", s), warn = FALSE), fixed = TRUE)), info = s)
  }
  # the browser check and the node test list the page
  for (f in c("scripts/check_artifact_browser.mjs", "dashboard/tests/artifact.test.mjs")) {
    expect_true(any(grepl('"models"', readLines(file.path(project_root, f), warn = FALSE), fixed = TRUE)), info = f)
  }
  # the artifact's own list of pages that must exist
  src <- paste(readLines(file.path(project_root, "R", "dashboard_artifact.R"), warn = FALSE), collapse = "\n")
  expect_match(src, '"faq", "models", "quiz"', fixed = TRUE)
})

test_that("7. the built artifact and the rendered site carry the same page (skipped, with the reason stated, when not built here)", {
  index <- file.path(project_root, ARTIFACT_DIR, "index.html")
  skip_if(!file.exists(index), "dashboard/_artifact is not built here (run scripts/build_dashboard_artifact.R); not a pass")
  html <- paste(readLines(index, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  expect_match(html, '<a class="pill" data-page="models" href="#models"', fixed = TRUE)
  expect_match(html, '<section class="page" id="page-models" data-page="models" data-static="1">', fixed = TRUE)
  section <- sub("(?s)^.*(<section class=\"page\" id=\"page-models\".*?)<section class=\"page\".*$", "\\1", html, perl = TRUE)
  expect_gt(nchar(section), 1000L)
  expect_match(section, "<h1>Models</h1>", fixed = TRUE)
  md <- paste(readLines(file.path(project_root, "dashboard", "_models.md"), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  n_svg <- lengths(regmatches(md, gregexpr("<svg ", md, fixed = TRUE)))
  expect_identical(lengths(regmatches(section, gregexpr("<svg ", section, fixed = TRUE))), n_svg)
  v <- values_of()
  for (k in c("v_minus_t", "vmag_cap", "margin_mag")) expect_match(section, faq_scalar_text(v$scalars[[k]]), fixed = TRUE)
})

test_that("7. the rendered site's Models page holds the same value strings (skipped, with the reason stated, when not rendered here)", {
  site <- file.path(project_root, "dashboard", "_site", "models.html")
  skip_if(!file.exists(site), "dashboard/_site is not rendered here (run scripts/build_dashboard.R); not a pass")
  html <- paste(readLines(site, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  v <- values_of()
  for (k in c("v_minus_t", "vmag_cap", "margin_mag")) expect_match(html, faq_scalar_text(v$scalars[[k]]), fixed = TRUE)
  expect_identical(lengths(regmatches(html, gregexpr("<svg role=\"img\"", html, fixed = TRUE)))[1L] >= 2L, TRUE)
  expect_match(html, '<a class="pill" href="models.html"', fixed = TRUE)
})

# ---- F14: the models_md target ------------------------------------------------------------------------------------------------

test_that("F14. models_md is a file target and its inputs are upstream file targets and the config values the page reads", {
  skip_if_not_installed("targets")
  skip_if_not_installed("callr")
  man <- withr::with_dir(project_root, targets::tar_manifest(fields = c("name", "command", "format"), callr_function = callr::r))
  row <- man[man$name == "models_md", ]
  expect_identical(nrow(row), 1L)
  expect_identical(row$format, "file")
  inputs <- man$name[startsWith(man$name, "models_") & man$name != "models_md"]
  expect_gte(length(inputs), 2L)
  expect_true(all(man$format[match(inputs, man$name)] == "file"))
  net <- withr::with_dir(project_root, targets::tar_network(targets_only = TRUE, outdated = FALSE, callr_function = callr::r))
  from <- net$edges$from[net$edges$to == "models_md"]
  expect_true(all(inputs %in% from))
  # the configuration the page reads enters through the command, so targets tracks it
  gl <- codetools::findGlobals(as.function(c(alist(), parse(text = row$command)[[1L]])), merge = FALSE)$variables
  expect_true(all(c("CONFIG", "CONFIG_FLIPPED_TAIL", "CONFIG_MODELS") %in% gl))
})
