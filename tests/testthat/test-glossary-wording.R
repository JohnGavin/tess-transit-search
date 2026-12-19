testthat::local_edition(3)

# The direction of the colour term in the glossary. V minus T is positive (config.R, v_minus_t), so V is the larger magnitude: an
# asteroid is fainter in V and brighter in the TESS band. The entry must not say the reverse. The value itself is not typed here.

test_that("the V minus T entry says an asteroid is brighter in the TESS band than in V, never fainter", {
  expect_gt(CONFIG_FLIPPED_TAIL$ft_service$v_minus_t, 0) # the premise of the wording: the colour term is positive
  g <- yaml::read_yaml(file.path(project_root, GLOSSARY_TERMS_PATH))
  ids <- vapply(g$terms, function(t) as.character(t$id), character(1))
  expect_true("v-minus-t" %in% ids)
  e <- g$terms[[match("v-minus-t", ids)]]
  txt <- gsub("\\s+", " ", paste(e$short, e$body))
  expect_false(grepl("fainter in (the )?TESS", txt, ignore.case = TRUE))
  expect_match(txt, "brighter in the TESS band than in V", fixed = TRUE)
  # red: the scan does catch the reversed sentence
  expect_true(grepl("fainter in (the )?TESS", "it looks a little fainter in the TESS band than in V", ignore.case = TRUE))
})
