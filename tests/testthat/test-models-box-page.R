testthat::local_edition(3)

# plans/0048-models-box-search-slice.md: the page. The box model's articles, its three plots, the links from the second model to it, and the
# committed page being the build of its inputs.

test_that("the committed page is the build of its inputs and holds the box model's articles and three plots", {
  res <- models_check_files(project_root, CONFIG_MODELS, models_config(CONFIG_MODELS))
  expect_identical(res$code, 0L)
  page <- models_fix_read_utf8(file.path(project_root, CONFIG_MODELS$page))
  for (id in box_ids()) expect_match(page, paste0("id=\"models-", id, "\""), fixed = TRUE)
  expect_equal(lengths(regmatches(page, gregexpr("<svg", page, fixed = TRUE))), 7L) # four of the earlier two models and three of this
  expect_identical(names(box_values_of()$plots), c("grids", "recovered", "ceiling"))
})

test_that("the second model points to the box model where it said a later slice would explain the search", {
  m <- models_fix_models()
  txt <- paste(unlist(m$models$search_prep), collapse = " ")
  expect_false(grepl("later slice", txt))
  expect_match(txt, "box search model, further down this page", fixed = TRUE)
  page <- models_fix_read_utf8(file.path(project_root, CONFIG_MODELS$page))
  expect_false(grepl("href=\"#models-", page, fixed = TRUE)) # the artifact's router knows pages, not anchors (a link to an entry would point nowhere there)
})

test_that("the words hold no typed number, every plot has a caption and the issue that records the missing reasons is linked", {
  m <- models_fix_models()
  expect_equal(nrow(models_typed_numbers(m)), 0L)
  page <- models_fix_read_utf8(file.path(project_root, CONFIG_MODELS$page))
  expect_match(page, box_cfg()$rationale_issue, fixed = TRUE)
  expect_equal(lengths(regmatches(page, gregexpr("<figcaption", page, fixed = TRUE))), 7L)
})

test_that("the archived script is archived: it is not in scripts/, its path is updated, and its root is found three levels up", {
  expect_false(file.exists(file.path(project_root, "scripts", "confirm_twopass.R")))
  expect_true(file.exists(file.path(project_root, "scripts", "archive", "confirm_twopass.R")))
  expect_match(paste(readLines(file.path(project_root, "scripts", "archive", "confirm_twopass.R")), collapse = "\n"), "dirname(dirname(dirname(normalizePath(this_file))))", fixed = TRUE)
  expect_match(paste(readLines(file.path(project_root, "scripts", "archive", "README.md")), collapse = "\n"), "confirm_twopass.R", fixed = TRUE)
})

test_that("the three comments of config.R that said what the code does not are fixed: comments only", {
  txt <- paste(readLines(file.path(project_root, "config.R")), collapse = "\n")
  expect_false(grepl('used by the "autoperiod" grid only', txt, fixed = TRUE))
  expect_false(grepl("within 5 % of the best peak", txt, fixed = TRUE))
})

test_that("#87: the entry on the values with no recorded reason says the owner accepted them as defaults, with the date from the configuration, and no experiment chose them", {
  page <- models_fix_read_utf8(file.path(project_root, CONFIG_MODELS$page))
  m <- models_fix_models()
  txt <- paste(unlist(m$models$box_search), collapse = " ")
  v <- box_values_of()
  expect_identical(v$scalars$accepted_on$value, box_cfg()$accepted_on)
  expect_identical(v$scalars$n_accepted$value, v$scalars$n_none_settings$value + v$scalars$n_none_constants$value)
  expect_match(page, paste0("The owner accepted these widths as a default on ", box_cfg()$accepted_on), fixed = TRUE)
  expect_match(page, "No experiment chose any of them", fixed = TRUE)
  expect_false(grepl("asks the owner to record a reason", page, fixed = TRUE)) # the wording before the decision
  expect_false(grepl("the open issue", page, fixed = TRUE))
  expect_false(grepl(box_cfg()$accepted_on, txt, fixed = TRUE)) # the date is typed in one place, config.R, and not in the words
})
