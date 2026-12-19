testthat::local_edition(3)

# plans/0045-models-faq-asteroid-slice.md, test 5 (as revised by F9): the plots are inline SVG written by R code, with a title, a
# description and a role, generated text, colours only from the dashboard's own classes, and axis ranges that come from the data.

models <- function() models_fix_models()
config <- function() MODELS_FIX_CONFIG()
plots <- function(cfg = config(), root = project_root) models_values(models(), cfg, CONFIG_MODELS, root = root)$plots

test_that("5. each plot has role=img, a <title> and a <desc> joined by aria-labelledby, with ids prefixed models-", {
  p <- plots()
  expect_setequal(names(p), c("counted", "room"))
  for (nm in names(p)) {
    svg <- p[[nm]]$svg
    expect_match(svg, "^<svg ")
    expect_match(svg, 'role="img"', fixed = TRUE)
    expect_match(svg, "<title id=\"models-[a-z-]+-title\">[^<]+</title>")
    expect_match(svg, "<desc id=\"models-[a-z-]+-desc\">[^<]+</desc>")
    expect_match(svg, 'aria-labelledby="models-[a-z-]+-title models-[a-z-]+-desc"')
    expect_identical(models_svg_problems(svg, CONFIG_MODELS), character(0))
    ids <- regmatches(svg, gregexpr('id="[^"]+"', svg))[[1L]]
    expect_true(all(startsWith(sub('id="', "", ids, fixed = TRUE), "models-")))
    expect_false(grepl("<img|alt=", svg)) # SVG has no alt attribute; the title and desc are the alternative text
  }
  expect_false(identical(p$counted$svg, p$room$svg))
})

test_that("5. the check can fail: a literal colour, a missing title, a missing description, a missing role, an id without the prefix", {
  svg <- plots()$counted$svg
  expect_match(models_svg_problems(sub("<circle ", "<circle fill=\"#ff0000\" ", svg, fixed = TRUE), CONFIG_MODELS), "colour", all = FALSE)
  expect_match(models_svg_problems(sub("stroke=\"currentColor\"", "stroke=\"red\"", paste0(svg, "<path stroke=\"currentColor\"/>"), fixed = TRUE), CONFIG_MODELS), "colour", all = FALSE)
  expect_match(models_svg_problems(gsub("<title[^>]*>[^<]*</title>", "", svg), CONFIG_MODELS), "title", all = FALSE)
  expect_match(models_svg_problems(gsub("<desc[^>]*>[^<]*</desc>", "", svg), CONFIG_MODELS), "desc", all = FALSE)
  expect_match(models_svg_problems(sub('role="img"', "", svg, fixed = TRUE), CONFIG_MODELS), "role", all = FALSE)
  expect_match(models_svg_problems(sub('id="models-', 'id="plot-', svg, fixed = TRUE), CONFIG_MODELS), "prefix", all = FALSE)
  expect_match(models_svg_problems(sub("<svg ", "<svg style=\"color: #fff\" ", svg, fixed = TRUE), CONFIG_MODELS), "colour", all = FALSE)
  expect_match(models_svg_problems(sub("<circle ", "<circle class=\"s-nonexistent\" ", svg, fixed = TRUE), CONFIG_MODELS), "class", all = FALSE)
})

test_that("5. the description and the title are generated from the data: the numbers in them change with the data, none is typed", {
  a <- plots()
  cfg <- config()
  cfg$CONFIG_FLIPPED_TAIL$ft_service$v_minus_t <- 0.9
  b <- plots(cfg)
  desc <- function(s) sub("^.*<desc[^>]*>([^<]*)</desc>.*$", "\\1", s)
  expect_false(identical(desc(a$room$svg), desc(b$room$svg)))
  expect_match(desc(a$counted$svg), "[0-9]")
  m <- models_fix_models()
  src <- paste(readLines(file.path(project_root, "R", "models_plot.R"), warn = FALSE), collapse = "\n")
  expect_false(grepl("<desc[^>]*>[^<$]*[0-9]", src)) # no digit typed in a description template
  expect_true(nzchar(m$title))
})

test_that("5. axis ranges come from the data: tick labels cover the data range and move when the data move; no literal limit is in the code", {
  w <- models_fix_windows()
  g <- CONFIG_MODELS$plot
  a <- models_svg_counted(w[w$hit, ], g, "counted", "T", "D")
  w2 <- w
  w2$best_v_lim <- w2$best_v_lim + 5
  w2$best_vmag <- w2$best_vmag + 5
  b <- models_svg_counted(w2[w2$hit, ], g, "counted", "T", "D")
  ticks <- function(s) as.numeric(regmatches(s, gregexpr("(?<=class=\"s-label tick\">)[0-9.]+(?=<)", s, perl = TRUE))[[1L]])
  ta <- ticks(a)
  tb <- ticks(b)
  expect_gt(length(ta), 2L)
  expect_lte(min(ta), min(w$best_vmag[w$hit]))
  expect_gte(max(ta), max(w$best_v_lim[w$hit]))
  expect_gt(min(tb), min(ta) + 4)
  # the code holds no literal axis limit: numbers in R/models_plot.R are indices, 0/1, and fractions of the layout, each named below
  pd <- utils::getParseData(parse(file.path(project_root, "R", "models_plot.R"), keep.source = TRUE))
  nums <- sub("L$", "", pd$text[pd$token == "NUM_CONST"])
  expect_identical(setdiff(unique(nums), c("0", "1", "2")), character(0))
})

test_that("5. an empty set of hits is INDETERMINATE and draws a plot that says so, never an empty frame that passes", {
  w <- models_fix_windows(no_hits = TRUE)
  s <- models_svg_counted(w[w$hit %in% TRUE, ], CONFIG_MODELS$plot, "counted", "T", "D")
  expect_match(s, "no hit", ignore.case = TRUE)
  expect_identical(models_svg_problems(s, CONFIG_MODELS), character(0))
})
