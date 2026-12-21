testthat::local_edition(3)

# plans/0048-models-box-search-slice.md, test 11 (as revised by F2): the second model's page does not change when a third is added, except
# by named commits. The rendered block of each of its questions is saved under tests/testthat/fixtures/models_search_prep/ (made from the page
# as it was before the third slice, fd68256). Each change allowed is its own commit, which updates the fixture it touches:
#   1. the archived confirmation script (its readers leave the lists of where a setting is read);
#   2. the sentence of the preparation entry that called the box search "a later slice" (models/models.yml, F2);
#   3. the same sentence of the cutoff entry (F2).
# The `passed_on` reason of search_one (the third place of F2) is words of the registry and is not on the page.

test_that("11. each block of the second model equals its saved fixture, in a fresh build and in the committed page", {
  fx <- models_fix_prep_blocks()
  s <- prep_sub()
  expect_setequal(names(fx), vapply(s$questions, function(q) q$id, character(1)))
  built <- models_fix_split_page(models_build_text(project_root, CONFIG_MODELS, prep_fix_config()))
  committed <- models_fix_split_page(models_fix_read_utf8(file.path(project_root, CONFIG_MODELS$page)))
  for (id in names(fx)) {
    expect_identical(models_fix_norm_lines(built$articles[[id]]), models_fix_norm_lines(fx[[id]]), info = paste("built", id))
    expect_identical(models_fix_norm_lines(committed$articles[[id]]), models_fix_norm_lines(fx[[id]]), info = paste("committed", id))
  }
})

test_that("11. the guard can fail: one changed character, a missing block and an unreadable page are all reported", {
  fx <- models_fix_prep_blocks()
  id <- names(fx)[[1L]]
  changed <- sub("a", "b", fx[[id]], fixed = TRUE)
  expect_false(identical(models_fix_norm_lines(changed), models_fix_norm_lines(fx[[id]])))
  none <- models_fix_split_page("no page here")
  expect_null(none$articles[[id]])
  expect_false(identical(models_fix_norm_lines(none$articles[[id]]), models_fix_norm_lines(fx[[id]])))
})
