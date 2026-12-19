testthat::local_edition(3)

# A unit is written once, in the right number, in the built FAQ and quiz text. Each test names the input that turns it red.

# ---- units ---------------------------------------------------------------------------------------------------------------------------
UNIT_WORDS <- c("sectors", "sector", "years", "year", "days", "day", "minutes", "minute", "seconds", "second", "points", "point", "orbits")

# A doubled unit word ("sectors sectors"), and a count of one with a plural unit ("1 sectors").
unit_problems <- function(text) {
  text <- gsub("<[^>]*>", " ", text) # markup is not prose
  p <- character()
  w <- paste(UNIT_WORDS, collapse = "|")
  p <- c(p, regmatches(text, gregexpr(paste0("(?i)\\b(", w, ")\\s+\\1\\b"), text, perl = TRUE))[[1L]])
  p <- c(p, regmatches(text, gregexpr("(?<![0-9.,])1 (sectors|years|days|minutes|seconds|points|orbits)\\b", text, perl = TRUE))[[1L]])
  p
}

test_that("the built FAQ and quiz text has no doubled unit word and no '1 <plural>'", {
  expect_identical(unit_problems("lists 112 sectors sectors in all"), "sectors sectors")
  expect_identical(unit_problems("1 sectors in progress"), "1 sectors")
  expect_identical(unit_problems("10.5 sectors and 21 sectors"), character(0))
  faq_md <- paste(readLines(file.path(project_root, "dashboard", "_faq.md"), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  expect_gt(nchar(faq_md), 1000L)
  expect_identical(unit_problems(faq_md), character(0))
  quiz_md <- paste(readLines(file.path(project_root, QUIZ_JSON_PATH), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  expect_gt(nchar(quiz_md), 1000L)
  real <- jsonlite::fromJSON(file.path(project_root, QUIZ_JSON_PATH), simplifyVector = FALSE)
  texts <- vapply(real$questions, function(q) paste(quiz_text(q$stem), quiz_text(q$explanation)), character(1))
  expect_identical(unit_problems(paste(texts, collapse = "\n")), character(0))
})

test_that("a scalar's unit is singular for a value of one, and the FAQ source types no unit after a placeholder", {
  expect_identical(faq_scalar_text(list(value = 1L, shown = "1", unit = "sectors")), "1 sector")
  expect_identical(faq_scalar_text(list(value = 112L, shown = "112", unit = "sectors")), "112 sectors")
  expect_identical(faq_scalar_text(list(value = 0.5, shown = "0.5", unit = "days")), "0.5 days")
  expect_identical(faq_scalar_text(list(value = 1, shown = "1", unit = "days")), "1 day")
  expect_identical(faq_scalar_text(list(value = 3L, shown = "3", unit = "")), "3")
  yml <- paste(readLines(file.path(project_root, FAQ_YML_PATH), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  expect_false(grepl("\\{\\{(sectors_listed|years_before_first_sector|gap_threshold|bin_width)\\}\\} (sectors|years|days|minutes)", yml, perl = TRUE))
  expect_false(grepl("is the width in minutes", yml, fixed = TRUE))
})
