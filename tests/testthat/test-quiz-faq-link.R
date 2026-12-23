testthat::local_edition(3)

# plans/0050-faq-topics-contents-text-size.md, note of 2026-12-23: the FAQ answer a quiz question points to is chosen by term_faq in
# quiz/quiz.yml, never by where an answer stands on the page. Regrouping or reordering the FAQ must not move a quiz link.

# term id -> the FAQ answer its question points to, and every FAQ reference of the bank, in question order
term_links <- function(bank) {
  q <- Filter(function(x) identical(x$format, "mc_term"), bank$questions)
  stats::setNames(vapply(q, function(x) x$faq_entry, character(1)), vapply(q, function(x) x$id, character(1)))
}

all_faq_refs <- function(bank) {
  stats::setNames(vapply(bank$questions, function(x) x$faq_entry, character(1)), vapply(bank$questions, function(x) x$id, character(1)))
}

reorder_faq <- function(faq, order) {
  faq$questions <- faq$questions[order]
  faq
}

test_that("L1. the fixture quiz links the same FAQ answers when the FAQ is reversed or shuffled", {
  base <- all_faq_refs(quiz_fix_bank(quiz_fix_project()))
  n <- length(quiz_fix_faq()$questions)
  for (ord in list(rev(seq_len(n)), withr::with_seed(7L, sample.int(n)), c(2L, 5L, 1L, 6L, 4L, 3L))) {
    p <- quiz_fix_project(faq = reorder_faq(quiz_fix_faq(), ord))
    expect_identical(all_faq_refs(quiz_fix_bank(p)), base, info = paste(ord, collapse = ","))
  }
  # the term the fixture FAQ links from two answers is the one that was stored, whichever stands first
  expect_identical(term_links(quiz_fix_bank(quiz_fix_project()))[["term-describe-sector"]], "sector-length")
})

test_that("L2. the real quiz links the same FAQ answers when the real FAQ is reversed or shuffled", {
  root <- project_root
  cfg <- stage_cfg(CONFIG, CONFIG_STAGES$quiz)
  faq <- yaml::read_yaml(file.path(root, FAQ_YML_PATH))
  build <- function(order) {
    d <- withr::local_tempdir(.local_envir = parent.frame())
    faq$questions <- faq$questions[order]
    faq_path <- file.path(d, "faq.yml")
    yaml::write_yaml(faq, faq_path)
    quiz_build_bank(file.path(root, FAQ_VALUES_PATH), file.path(root, GLOSSARY_TERMS_PATH), c(file.path(root, QUIZ_YML_PATH), faq_path), cfg)
  }
  n <- length(faq$questions)
  base <- all_faq_refs(build(seq_len(n)))
  expect_gt(length(term_links(build(seq_len(n)))), 0L)
  expect_identical(all_faq_refs(build(rev(seq_len(n)))), base)
  expect_identical(all_faq_refs(build(withr::with_seed(11L, sample.int(n)))), base)
})

test_that("L3. the stored choice is checked: unknown term, unknown answer, an answer that does not link the term, an unstored ambiguous term", {
  problems <- function(term_faq) quiz_term_faq_problems(quiz_fix_faq(), term_faq, quiz_fix_glossary())
  expect_identical(problems(list(sector = "sector-length")), character())
  expect_match(problems(list(sector = "sector-length", no_such = "cadence")), "not in the glossary", all = FALSE)
  expect_match(problems(list(sector = "no-such-answer")), "'no-such-answer', which is not in faq/faq.yml", all = FALSE)
  expect_match(problems(list(sector = "gaps")), "'gaps', which does not link that term", all = FALSE) # gaps links no term
  expect_match(problems(list(sector = "light-curve-size")), "which does not link that term", all = FALSE) # it links light-curve, not sector
  amb <- problems(list())
  expect_length(amb, 1L)
  expect_match(amb, "'sector' is linked by 2 FAQ answers")
  expect_match(amb, "sector-length, sectors-so-far")
  # an ambiguous term the quiz never asks about (no short description) needs no choice
  g <- quiz_fix_glossary()
  g$terms[[1L]]$short <- NULL
  expect_identical(quiz_term_faq_problems(quiz_fix_faq(), list(), g), character())
})

test_that("L4. the build stops on each of those problems and names it", {
  w <- quiz_fix_words(); w$term_faq <- NULL
  p <- quiz_fix_project(words = w)
  expect_error(quiz_read_inputs(p$values, p$glossary, p$words), "linked by 2 FAQ answers")
  expect_error(quiz_fix_bank(p), "linked by 2 FAQ answers")
  w <- quiz_fix_words(); w$term_faq <- list(sector = "no-such-answer")
  p <- quiz_fix_project(words = w)
  expect_error(quiz_read_inputs(p$values, p$glossary, p$words), "no-such-answer")
  w <- quiz_fix_words(); w$term_faq <- list(sector = "sectors-so-far", orbit = "sectors-so-far")
  p <- quiz_fix_project(words = w)
  expect_error(quiz_read_inputs(p$values, p$glossary, p$words), "does not link that term")
})

test_that("L5. no rule reads the page order: the fallback for a term with one answer is that answer, the choice wins over position", {
  faq <- quiz_fix_faq()
  expect_identical(quiz_linked_terms(faq, list(sector = "sectors-so-far"))[["sector"]], "sectors-so-far")
  expect_identical(quiz_linked_terms(faq, list(sector = "sector-length"))[["sector"]], "sector-length")
  a <- quiz_linked_terms(faq, list(sector = "sector-length"))
  b <- quiz_linked_terms(reorder_faq(faq, rev(seq_along(faq$questions))), list(sector = "sector-length"))
  expect_identical(b[order(names(b))], a[order(names(a))])
  expect_false("sector" %in% names(quiz_linked_terms(faq, list()))) # ambiguous and unstored: left out, never first-matched
})
