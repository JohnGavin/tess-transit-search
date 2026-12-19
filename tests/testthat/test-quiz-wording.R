testthat::local_edition(3)

# The wording of the quiz: an explanation must be true wherever the shuffled correct option sits. Each test names the input that turns it red.

QUIZ_POSITION_WORDS <- c(first = 1L, second = 2L, third = 3L, fourth = 4L, fifth = 5L)

# The position an explanation claims for the correct option ("the first option", "option c", "the last option"), or NA when it claims none.
quiz_claimed_positions <- function(text, n_options) {
  out <- integer()
  low <- tolower(text)
  for (w in names(QUIZ_POSITION_WORDS)) {
    if (grepl(paste0("\\b", w, " option\\b"), low, perl = TRUE)) out <- c(out, QUIZ_POSITION_WORDS[[w]])
  }
  if (grepl("\\blast option\\b", low, perl = TRUE)) out <- c(out, n_options)
  for (m in regmatches(low, gregexpr("\\boption ([a-e])\\b", low, perl = TRUE))[[1L]]) {
    out <- c(out, match(sub("^option ", "", m), letters))
  }
  out
}

# Questions whose explanation claims a position that is not the correct option's.
quiz_position_lies <- function(questions) {
  bad <- character()
  for (q in questions) {
    correct <- which(vapply(q$options, function(o) isTRUE(o$correct), logical(1)))
    claimed <- quiz_claimed_positions(quiz_text(q$explanation), length(q$options))
    if (length(claimed) > 0L && !all(claimed %in% correct)) bad <- c(bad, q$id)
  }
  bad
}

test_that("an explanation never claims a position the correct option does not hold (fixture and real bank)", {
  bank <- quiz_fix_bank(quiz_fix_project())
  expect_identical(quiz_position_lies(bank$questions), character(0))
  real <- jsonlite::fromJSON(file.path(project_root, QUIZ_JSON_PATH), simplifyVector = FALSE)
  expect_gt(length(real$questions), 0L) # a bank with no questions would pass vacuously
  expect_identical(quiz_position_lies(real$questions), character(0))
  # red: the scan does catch a false claim (the correct option is not the first one in the fixture questions of the term family)
  terms <- Filter(function(q) identical(q$template, "term-describe"), real$questions)
  expect_gt(length(terms), 0L)
  lie <- lapply(terms, function(q) { q$explanation <- list(list(text = "The glossary describes it as the first option says.")); q })
  expect_gt(length(quiz_position_lies(lie)), 0L)
  # and a correct claim passes
  truth <- lapply(terms, function(q) {
    pos <- which(vapply(q$options, function(o) isTRUE(o$correct), logical(1)))
    q$explanation <- list(list(text = paste0("It is option ", letters[pos], ".")))
    q
  })
  expect_identical(quiz_position_lies(truth), character(0))
})
