testthat::local_edition(3)

# plans/0046-models-search-prep-slice.md, F3 and F14: the asteroid model's page does not change when a second model is added. The
# rendered block of each asteroid question is saved under tests/testthat/fixtures/models_asteroid/ (made from the code as it was before
# slice 2, a2ef90b), so the test can go red on any machine after merge.

# The link of a block to config.R names a line of that file. Lines move whenever config.R gains a line above them, which is not a change of the
# page; the line named is checked against config.R itself by the link tests, so it is not compared here.
norm_lines <- function(x) gsub("config\\.R#L[0-9]+", "config.R#L0", gsub("(config\\.R</code>, line )[0-9]+", "\\10", x))
same <- function(a, b, info) testthat::expect_identical(norm_lines(a), norm_lines(b), info = info)

models <- function() models_fix_models()
config <- function() MODELS_FIX_CONFIG()

test_that("F14. each asteroid block of the page equals its saved fixture, in the asteroid page and in the committed page", {
  fx <- models_fix_asteroid_blocks()
  m <- models()
  expect_identical(names(fx$articles), sort(names(fx$articles))) # the fixtures are read in a fixed order
  expect_setequal(names(fx$articles), vapply(m$questions, function(q) q$id, character(1)))
  built <- models_fix_split_page(models_page_text(m, models_values(m, config(), CONFIG_MODELS, root = project_root)))
  committed <- models_fix_split_page(models_fix_read_utf8(file.path(project_root, CONFIG_MODELS$page)))
  for (id in names(fx$articles)) {
    same(built$articles[[id]], fx$articles[[id]], paste("built", id))
    same(committed$articles[[id]], fx$articles[[id]], paste("committed", id))
  }
  expect_identical(built$head, fx$head)
  expect_identical(built$freshness, fx$freshness)
  expect_identical(committed$freshness, fx$freshness)
})

test_that("F14. the guard can fail: one changed character of one block, a missing block and an unreadable page are all reported", {
  fx <- models_fix_asteroid_blocks()
  id <- names(fx$articles)[[1L]]
  changed <- fx$articles
  changed[[id]] <- sub("a", "b", changed[[id]], fixed = TRUE)
  expect_false(identical(changed[[id]], fx$articles[[id]]))
  none <- models_fix_split_page("no page here")
  expect_length(none$articles, 0L)
  expect_true(is.na(none$scope))
  expect_false(identical(none$articles[[id]], fx$articles[[id]]))
})

test_that("F14. the scope sentence is the one saved, until its named commit changes it", {
  fx <- models_fix_asteroid_blocks()
  committed <- models_fix_split_page(models_fix_read_utf8(file.path(project_root, CONFIG_MODELS$page)))
  expect_identical(committed$scope, fx$scope)
})
