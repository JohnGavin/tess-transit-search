testthat::local_edition(3)

# Issue 113. A repeat of a signal in a later sector shows that the dips persist. It cannot validate or confirm a planet:
# the ladder is threshold-crossing event (TCE) -> candidate / TOI -> validated -> confirmed (mass measured). Public text
# must not say that a repeat, a forecast, a test or Sector 110 "confirms" a candidate. Each test names the input that turns it red.

CAND_PUBLIC_FILES <- function(root) {
  c("README.qmd", "README.md", "faq/faq.yml", "glossary/terms.yml", "models/models.yml", "quiz/quiz.yml",
    file.path("dashboard", list.files(file.path(root, "dashboard"), pattern = "\\.qmd$")),
    file.path("dashboard", "lib", list.files(file.path(root, "dashboard", "lib"), pattern = "\\.js$")))
}

# Sentences of a text (markup dropped, white space collapsed) that use a form of "confirm".
cand_confirm_sentences <- function(text) {
  text <- text[!grepl("^\\s*-?\\s*(id|term|aka|see_also):", text)] # a glossary id, name or cross-reference is a label, not a claim
  text <- gsub("\\[([^]]*)\\]\\([^)]*\\)", "\\1", paste(text, collapse = "\n")) # a markdown link is its text
  text <- gsub("[A-Za-z0-9_.$-]*[_/][A-Za-z0-9_./$-]*|\\b[A-Za-z0-9]+\\.R\\b", " ", text) # a file path or a code name (R/confirm.R, confirm_fresh) is not prose
  text <- gsub("\"\\}", "\"}.", text) # an entry of a flow list (models.yml) ends a sentence
  text <- gsub("\\s+", " ", gsub("<[^>]*>", " ", text))
  s <- trimws(strsplit(text, "(?<=[.!?;])\\s+", perl = TRUE)[[1L]])
  s[grepl("\\bconfirm", s, ignore.case = TRUE, perl = TRUE)]
}

# A sentence that makes the claim itself: it names a repeat, a forecast, a test or Sector 110 as the thing that
# confirms, with no negation. This is judged before the allow-list, so the allow-list can never excuse it.
cand_repeat_claims <- function(sentences) {
  names_repeat <- grepl("\\b(repeat|forecast|test|sector 110|re-?observ|second look|follow-up)", sentences, ignore.case = TRUE, perl = TRUE)
  # a registry entry of models.yml ("{file: ..., reason: ...}") describes a place in the code (the repeat-search stages are
  # named confirm*), not a result; it still needs its allow-list row below
  names_repeat <- names_repeat & !grepl("\\{file:", sentences, perl = TRUE)
  # a negation counts only when it sits within three words before the verb ("cannot confirm", "is not a confirmation"), not
  # when "No detection is claimed" opens the sentence
  negated <- grepl("\\b(not|cannot|can't|never|no|nothing|neither|nor|without)\\b(\\W+\\w+){0,3}?\\W+confirm", sentences, ignore.case = TRUE, perl = TRUE)
  sentences[names_repeat & !negated]
}

cand_allow <- function(root) {
  a <- utils::read.csv(file.path(root, "tests", "candidate_wording_allow.csv"), stringsAsFactors = FALSE, encoding = "UTF-8")
  stopifnot(identical(names(a), c("file", "phrase", "reason")))
  a
}

cand_unexplained <- function(root, allow) {
  out <- character()
  for (f in CAND_PUBLIC_FILES(root)) {
    for (s in cand_confirm_sentences(readLines(file.path(root, f), warn = FALSE, encoding = "UTF-8"))) {
      ok <- any(allow$file == f & vapply(allow$phrase, function(p) grepl(p, s, fixed = TRUE), logical(1)))
      if (!ok) out <- c(out, paste0(f, ": ", s))
    }
  }
  out
}

test_that("the scan finds the sentence that says a repeat could confirm, and does not flag a negation or a plain sentence", {
  old <- "the signals found so far are candidates, and the test that could confirm them waits for the release of Sector 110 data."
  expect_identical(cand_repeat_claims(cand_confirm_sentences(old)), old)
  expect_identical(cand_repeat_claims(cand_confirm_sentences("A repeat in Sector 110 will confirm the planet.")), "A repeat in Sector 110 will confirm the planet.")
  open_no <- "No detection is claimed, and the Sector 110 test, which could confirm them, waits for the data." # a "No" far from the verb is no negation
  expect_identical(cand_repeat_claims(cand_confirm_sentences(open_no)), open_no)
  expect_identical(cand_repeat_claims(cand_confirm_sentences("A repeat cannot confirm a planet.")), character(0))
  expect_identical(cand_repeat_claims(cand_confirm_sentences("Finding the same period is not a confirmation of a planet.")), character(0))
  expect_identical(cand_confirm_sentences("A repeat shows that the dips persist."), character(0))
})

test_that("no public text says a repeat, a forecast, a test or Sector 110 confirms a candidate", {
  root <- project_root
  files <- CAND_PUBLIC_FILES(root)
  expect_true(all(c("README.qmd", "glossary/terms.yml", "dashboard/lib/charts-predictions.js") %in% files)) # the scan reaches the sources
  claims <- character()
  for (f in files) {
    s <- cand_confirm_sentences(readLines(file.path(root, f), warn = FALSE, encoding = "UTF-8"))
    claims <- c(claims, paste0(f, ": ", cand_repeat_claims(s)))
  }
  claims <- claims[!grepl(": $", claims)]
  expect_identical(claims, character(0))
})

test_that("every other use of 'confirm' in public text is on the allow-list with a reason, and no allow entry is stale", {
  root <- project_root
  allow <- cand_allow(root)
  expect_gt(nrow(allow), 0L)
  expect_true(all(nzchar(trimws(allow$reason)) & nzchar(trimws(allow$phrase))))
  expect_identical(cand_unexplained(root, allow), character(0))
  # red: an allow-list without its entries leaves the real uses unexplained, so the scan can fail
  expect_gt(length(cand_unexplained(root, allow[0L, ])), 0L)
  # an entry that matches no sentence is stale
  hits <- unlist(lapply(unique(allow$file), function(f) {
    s <- cand_confirm_sentences(readLines(file.path(root, f), warn = FALSE, encoding = "UTF-8"))
    vapply(allow$phrase[allow$file == f], function(p) any(grepl(p, s, fixed = TRUE)), logical(1))
  }))
  expect_true(all(hits))
})

test_that("the glossary defines the ladder: TCE, TOI, validated, confirmed, and false-alarm against false-positive probability", {
  g <- yaml::read_yaml(file.path(project_root, GLOSSARY_TERMS_PATH))
  ids <- vapply(g$terms, function(t) as.character(t$id), character(1))
  need <- c("tce", "toi", "validated", "confirmed", "false-alarm-vs-false-positive")
  expect_identical(setdiff(need, ids), character(0))
  text_of <- function(id) {
    e <- g$terms[[match(id, ids)]]
    gsub("\\s+", " ", paste(e$term, e$aka, e$short, e$body))
  }
  expect_match(text_of("tce"), "threshold-crossing event", fixed = TRUE)
  expect_match(text_of("validated"), "false-positive probability", fixed = TRUE)
  expect_match(text_of("confirmed"), "mass", fixed = TRUE)
  expect_match(text_of("false-alarm-vs-false-positive"), "noise", fixed = TRUE)
  expect_match(text_of("false-alarm-vs-false-positive"), "impostor", fixed = TRUE)
  expect_match(text_of("toi"), "does not validate", fixed = TRUE)
})

test_that("the Predictions chart links the first use of 'pre-registration' in each caption to the glossary", {
  js <- paste(readLines(file.path(project_root, "dashboard", "lib", "charts-predictions.js"), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  expect_gte(lengths(regmatches(js, gregexpr("gl\\(\"pre-registration\"", js)))[1L], 2L)
  ids <- vapply(yaml::read_yaml(file.path(project_root, GLOSSARY_TERMS_PATH))$terms, function(t) as.character(t$id), character(1))
  expect_true("pre-registration" %in% ids)
})

test_that("the README and the TOI disposition say what is and is not recorded", {
  readme <- gsub("\\s+", " ", paste(readLines(file.path(project_root, "README.qmd"), warn = FALSE, encoding = "UTF-8"), collapse = " "))
  expect_match(readme, "cannot validate", fixed = TRUE)
  expect_match(readme, "threshold-crossing event", fixed = TRUE)
  # the disposition column of plans/exofop_rows.csv is empty (plan 0027: it is in the record's separate list, which is not kept);
  # the public glossary entry for a TOI must then not claim a recorded disposition of this star
  rows <- utils::read.csv(file.path(project_root, "plans", "exofop_rows.csv"), stringsAsFactors = FALSE)
  expect_true("disposition" %in% names(rows))
  if (all(is.na(rows$disposition) | !nzchar(rows$disposition))) {
    expect_match(readme, "disposition is not recorded", fixed = TRUE)
  }
})
