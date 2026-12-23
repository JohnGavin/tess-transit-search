testthat::local_edition(3)

# plans/0050-faq-topics-contents-text-size.md parts A and B: the FAQ is grouped by topic in an explicit order, with a contents list
# of links (each with an optional context text, shown as a popup) at the top. The topics, their order and the contexts are words in
# faq/faq.yml; this file checks the structure, not the choice.

faq_path <- file.path(project_root, FAQ_YML_PATH)
values_path <- file.path(project_root, FAQ_VALUES_PATH)

# Question ids are permalinks (#faq-<id>, the quiz's faq_entry): they must not change when the page is regrouped.
FAQ_FROZEN_IDS <- c("sector-length", "sectors-so-far", "time-system", "light-curve-size", "cadence", "brightness", "gaps", "quality",
                    "held-data", "star-sectors", "checks")

mini <- function() {
  list(title = "T", topics = list(list(id = "first", title = "First"), list(id = "second", title = "Second")),
       questions = list(list(id = "one", topic = "first", question = "Why first", answer = "A."),
                        list(id = "two", topic = "second", question = "Why second", answer = "B."),
                        list(id = "three", topic = "first", question = "Why last", answer = "C.")))
}

test_that("A. a well-formed file has no topic problem, and the questions come out grouped, topics in their order, questions in file order", {
  expect_identical(faq_topic_problems(mini()), character(0))
  g <- faq_by_topic(mini())
  expect_identical(vapply(g, function(x) x$id, character(1)), c("first", "second"))
  expect_identical(vapply(g[[1L]]$questions, function(q) q$id, character(1)), c("one", "three"))
  expect_identical(vapply(g[[2L]]$questions, function(q) q$id, character(1)), "two")
})

test_that("A. the structure test fails: a question with no topic, a question naming an unknown topic, a topic with no question", {
  f <- mini()
  f$questions[[2L]]$topic <- NULL
  expect_match(paste(faq_topic_problems(f), collapse = "\n"), "'two': has no topic", fixed = TRUE)
  f <- mini()
  f$questions[[2L]]$topic <- "third"
  expect_match(paste(faq_topic_problems(f), collapse = "\n"), "'two': the topic 'third' is not in topics", fixed = TRUE)
  f <- mini()
  f$topics[[3L]] <- list(id = "empty", title = "Empty")
  expect_match(paste(faq_topic_problems(f), collapse = "\n"), "the topic 'empty' has no question", fixed = TRUE)
})

test_that("A. the structure test fails: no topics at all, a topic with no title or a repeated id, an empty context", {
  f <- mini()
  f$topics <- NULL
  expect_match(paste(faq_topic_problems(f), collapse = "\n"), "no topics", fixed = TRUE)
  f <- mini()
  f$topics[[2L]]$title <- ""
  expect_match(paste(faq_topic_problems(f), collapse = "\n"), "topic 'second': missing or empty title", fixed = TRUE)
  f <- mini()
  f$topics[[2L]]$id <- "first"
  expect_match(paste(faq_topic_problems(f), collapse = "\n"), "topic id 'first' is used more than once", fixed = TRUE)
  f <- mini()
  f$questions[[1L]]$context <- "  "
  expect_match(paste(faq_topic_problems(f), collapse = "\n"), "'one': the context is empty", fixed = TRUE)
})

test_that("A. the real file: every question has a topic, every topic a question, and no question id changed", {
  faq <- faq_read_yml(faq_path)
  expect_identical(faq_topic_problems(faq), character(0))
  ids <- vapply(faq$questions, function(q) q$id, character(1))
  expect_setequal(ids, FAQ_FROZEN_IDS)
  grouped <- unlist(lapply(faq_by_topic(faq), function(x) vapply(x$questions, function(q) q$id, character(1))))
  expect_setequal(grouped, FAQ_FROZEN_IDS) # each question once, under exactly one topic
  expect_identical(length(grouped), length(FAQ_FROZEN_IDS))
  expect_gte(length(faq$topics), 2L) # a single topic is no grouping
})

test_that("A. the build stops on a topic problem", {
  root <- withr::local_tempdir()
  dir.create(file.path(root, "faq"))
  dir.create(file.path(root, "dashboard"))
  file.copy(values_path, file.path(root, FAQ_VALUES_PATH))
  faq <- faq_read_yml(faq_path)
  faq$questions[[1L]]$topic <- "no-such-topic"
  yaml::write_yaml(faq, file.path(root, FAQ_YML_PATH))
  expect_error(build_faq_files(root), "problem")
})

test_that("B. a context or a topic title with a typed number is found by the same scan as the answers", {
  f <- mini()
  f$questions[[1L]]$context <- "Seen in seven sectors."
  hits <- faq_typed_numbers(f)
  expect_true("one: context" %in% hits$where)
  f <- mini()
  f$topics[[1L]]$title <- "The 3 sectors"
  expect_true("topic first: title" %in% faq_typed_numbers(f)$where)
  expect_identical(nrow(faq_typed_numbers(mini())), 0L)
})

test_that("B. the contents list: one link per question, grouped under its topic in order, each to the question's anchor on the page", {
  faq <- faq_read_yml(faq_path)
  v <- faq_read_values(values_path)
  html <- faq_fragment(faq, v)
  expect_match(html, '<nav class="faq-toc"', fixed = TRUE)
  toc <- sub("(?s)^.*(<nav class=\"faq-toc\".*?</nav>).*$", "\\1", html, perl = TRUE)
  links <- regmatches(toc, gregexpr('<a class="faq-toc-link"[^>]*>', toc))[[1L]]
  expect_identical(length(links), length(faq$questions))
  targets <- sub('^.*data-scroll-to="([^"]+)".*$', "\\1", links)
  expect_identical(targets, paste0("faq-", unlist(lapply(faq_by_topic(faq), function(x) vapply(x$questions, function(q) q$id, character(1))))))
  for (t in targets) expect_true(grepl(paste0('<article class="term faq-item" id="', t, '"'), html, fixed = TRUE), info = t) # the anchor exists
  expect_identical(sub('^.*href="([^"]+)".*$', "\\1", links), paste0("faq.html#", targets)) # the site's address; the artifact rewrites it
  # the topic headings, in the order of the file
  heads <- regmatches(toc, gregexpr('<h3 class="faq-toc-topic"[^>]*>[^<]*', toc))[[1L]]
  expect_identical(sub("^<h3[^>]*>", "", heads), vapply(faq$topics, function(t) t$title, character(1)))
  # the answers follow the same order as the contents
  body_ids <- sub('^<article class="term faq-item" id="([^"]+)".*$', "\\1", regmatches(html, gregexpr('<article class="term faq-item" id="[^"]+"', html))[[1L]])
  expect_identical(body_ids, targets)
})

test_that("B. a context text is the question's popup: a link names the element that holds the text, and a question with none has no popup", {
  faq <- faq_read_yml(faq_path)
  v <- faq_read_values(values_path)
  html <- faq_fragment(faq, v)
  with_ctx <- Filter(function(q) !is.null(q$context), faq$questions)
  expect_gte(length(with_ctx), 3L) # the page has some; "if appropriate" is not "none"
  expect_lt(length(with_ctx), length(faq$questions)) # and not all: a context only where it adds something
  for (q in faq$questions) {
    link <- regmatches(html, regexpr(paste0('<a class="faq-toc-link"[^>]*data-scroll-to="faq-', q$id, '"[^>]*>'), html))
    expect_identical(length(link), 1L)
    if (is.null(q$context)) {
      expect_false(grepl("data-pop-from", link, fixed = TRUE), info = q$id)
    } else {
      src <- sub('^.*data-pop-from="([^"]+)".*$', "\\1", link)
      expect_match(src, paste0("faq-context-", q$id), fixed = TRUE)
      expect_true(grepl(paste0('<p class="faq-context" id="', src, '">'), html, fixed = TRUE), info = q$id) # the one home of the text
    }
  }
})

test_that("B. the contexts obey the page's rules: no typed number, every glossary term linked on first use, placeholders filled", {
  faq <- faq_read_yml(faq_path)
  v <- faq_read_values(values_path)
  expect_identical(nrow(faq_typed_numbers(faq)), 0L)
  g <- read_glossary(file.path(project_root, GLOSSARY_TERMS_PATH))
  ctx <- Filter(Negate(is.null), stats::setNames(lapply(faq$questions, function(q) faq_context_text(q, v)), vapply(faq$questions, function(q) q$id, character(1))))
  expect_gte(length(ctx), 3L)
  r <- faq_term_problems(ctx, g, faq$term_scan_skip)
  expect_identical(r$problems, character(0), info = paste(r$problems, collapse = "\n"))
  expect_false(any(grepl("{{", unlist(ctx), fixed = TRUE)))
})

test_that("B. the artifact keeps its address rules: the contents link to the page, never to a #faq-<id> fragment the router would read as a page", {
  pages <- c("sector", "faq", "glossary")
  site <- '<a class="faq-toc-link" href="faq.html#faq-sector-length" data-scroll-to="faq-sector-length">x</a>'
  art <- artifact_rewrite_page(site, "faq", pages)
  expect_false(grepl("#faq-", art, fixed = TRUE))
  expect_match(art, 'href="#faq" data-scroll-to="faq-sector-length"', fixed = TRUE)
  expect_identical(artifact_link_problems(paste0(art, '<section class="page" id="page-faq">'), pages, character()), character(0))
  # the rewrite does not touch a link to another page or a glossary term
  other <- artifact_rewrite_page('<a href="glossary.html#term-sector">s</a> <a href="faq.html">f</a>', "faq", pages)
  expect_match(other, 'href="#term-sector"', fixed = TRUE)
  expect_match(other, 'href="#faq"', fixed = TRUE)
})

test_that("A and B. the committed page is what the words and values build", {
  r <- faq_check_files(project_root)
  expect_identical(r$code, 0L, info = r$message)
})
