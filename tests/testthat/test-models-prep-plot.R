testthat::local_edition(3)

# plans/0046-models-search-prep-slice.md, "Plots" and "Changes to the slice-1 machinery" point 6: two generic builders (a line-and-points
# plot against a numeric setting with the configured value marked, and a count plot), inline SVG, colours only from the dashboard's own
# classes, every range from the data.

g <- function() utils::modifyList(CONFIG_MODELS$plot, prep_cfg()$plot_extra)
panels_fix <- function(shift = 0) {
  list(list(ylab = "Signals removed", x = c(0.1, 0.2, 0.3, 0.4), series = list(all = c(2, 4, 6, 8) + shift, above = c(1, 2, 3, 4))),
       list(ylab = "Cadences dropped", x = c(0.1, 0.2, 0.3, 0.4), series = list(loss = c(100, 200, 300, 400) + shift)))
}
line_plot <- function(panels = panels_fix(), mark = 0.3) {
  models_svg_line_plot(panels, mark, "configured", "Margin (days)", g(), "edge", "Title of the plot", "Description of the plot")
}

test_that("5. the line plot is an inline SVG with a role, a title and a description, and no colour of its own", {
  s <- line_plot()
  expect_match(s, "^<svg ")
  expect_match(s, 'role="img"', fixed = TRUE)
  expect_match(s, "<title id=\"models-edge-title\">[^<]+</title>")
  expect_match(s, "<desc id=\"models-edge-desc\">[^<]+</desc>")
  expect_identical(models_svg_problems(s, list(plot = g())), character(0))
  expect_true(grepl("configured", s, fixed = TRUE)) # the mark is labelled
  expect_gte(lengths(regmatches(s, gregexpr("<circle|<rect|<polygon", s)))[1L], 8L)
  expect_match(models_svg_problems(sub("<circle ", "<circle fill=\"#ff0000\" ", s, fixed = TRUE), list(plot = g())), "colour", all = FALSE)
})

test_that("5. the axes come from the data: the ticks move when the data move, and a mark outside the data widens the axis", {
  ticks <- function(s) as.numeric(regmatches(s, gregexpr("(?<=class=\"s-label tick\">)[0-9.]+(?=<)", s, perl = TRUE))[[1L]])
  a <- ticks(line_plot())
  b <- ticks(line_plot(panels_fix(shift = 1000)))
  expect_gt(max(b), max(a))
  wide <- ticks(line_plot(mark = 0.9))
  expect_gte(max(wide), 0.9)
  pd <- utils::getParseData(parse(file.path(project_root, "R", "models_plot.R"), keep.source = TRUE))
  expect_identical(setdiff(unique(sub("L$", "", pd$text[pd$token == "NUM_CONST"])), c("0", "1", "2")), character(0)) # no literal limit in the code
})

test_that("5. the count plot draws one dot per class with its count, and marks the configured limit between two classes", {
  labs <- c("(0.1,0.2]", "(0.2,0.3]", "(0.4,0.5]", "(0.5,1]", "(4,Inf]")
  s <- models_svg_count_plot(labs, c(4, 4348, 768, 34, 2388), 3L, "split here", "Gaps (count)", g(), "gaps", "Gaps by length", "Description")
  expect_match(s, "^<svg ")
  expect_identical(models_svg_problems(s, list(plot = g())), character(0))
  expect_identical(lengths(regmatches(s, gregexpr("<circle", s)))[1L], length(labs))
  for (l in labs) expect_true(grepl(l, s, fixed = TRUE))
  expect_true(grepl("4,348", s, fixed = TRUE)) # the counts are written beside the dots
  expect_true(grepl("split here", s, fixed = TRUE))
  # a zero count is drawn and written, never dropped
  z <- models_svg_count_plot(labs, c(0, 4348, 768, 34, 2388), 3L, "split here", "Gaps", g(), "gaps", "Gaps by length", "Description")
  expect_identical(lengths(regmatches(z, gregexpr("<circle", z)))[1L], length(labs))
  # an unknown mark position is not drawn as if it were known
  u <- models_svg_count_plot(labs, c(4, 4348, 768, 34, 2388), NA_integer_, "split here", "Gaps", g(), "gaps", "Gaps by length", "Description")
  expect_false(grepl("split here", u, fixed = TRUE))
  expect_match(u, "not determined", fixed = TRUE)
})

test_that("5. an empty set is a frame that says so, never an empty frame that passes", {
  s <- models_svg_count_plot(character(), numeric(), 1L, "m", "Count", g(), "gaps", "Gaps by length", "Description")
  expect_match(s, "nothing to draw", ignore.case = TRUE)
  expect_identical(models_svg_problems(s, list(plot = g())), character(0))
  e <- models_svg_line_plot(list(), 0.3, "m", "Margin", g(), "edge", "Title", "Description")
  expect_match(e, "nothing to draw", ignore.case = TRUE)
})

test_that("5. the two plots of the page are built from the committed tables, and their descriptions carry the data's numbers", {
  v <- prep_values_of()
  expect_setequal(names(v$plots), c("edge", "gaps"))
  for (nm in names(v$plots)) expect_identical(models_svg_problems(v$plots[[nm]]$svg, CONFIG_MODELS), character(0))
  desc <- function(s) sub("^.*<desc[^>]*>([^<]*)</desc>.*$", "\\1", s)
  expect_match(desc(v$plots$edge$svg), "[0-9]")
  expect_match(desc(v$plots$gaps$svg), "[0-9]")
  cfg2 <- prep_fix_config()
  cfg2$CONFIG$seg_edge_trim_days <- 0.4
  expect_false(identical(desc(prep_values_of(cfg2)$plots$edge$svg), desc(v$plots$edge$svg)))
  src <- paste(readLines(file.path(project_root, "R", "models_plot.R"), warn = FALSE), collapse = "\n")
  expect_false(grepl("<desc[^>]*>[^<$]*[0-9]", src))
})
