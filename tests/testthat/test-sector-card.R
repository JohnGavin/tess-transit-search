# Plan 0049, GitHub #85: the text of the sector dataset's card (README.md), built by R/sector_card.R from the settings and the stage
# records. Offline: nothing is uploaded and nothing is fetched. The card has the licence and citation wording of the prototype's cards
# (R/shard_stream.R), and every number in it comes from a setting or a stage record, never from a second typed copy.
testthat::local_edition(3)

card_records <- function(hosted = c(110L, NA_integer_, NA_integer_)) {
  stages <- CONFIG_SECTOR$sector_stage_keys
  data.frame(stage = stages, jobs_planned = c(110L, 436L, 1977L), jobs_hosted = hosted, stars = c(27500, NA, NA), bytes = c(2.75e9, NA, NA),
             gate = c("PASS", NA, NA), stringsAsFactors = FALSE)
}
card <- function(records = card_records(), cfg = CONFIG_SECTOR, shard_size = CONFIG_CCD_FULL$shard_size, sector = CONFIG_PILOT$sector) {
  sector_card_lines(cfg, sector, shard_size, SHARD_LAYERS, records)
}

test_that("the card is a dataset card: front matter, a title naming the sector, and no private text", {
  x <- card()
  expect_identical(x[1L], "---")
  expect_true(any(grepl("^pretty_name: ", x)))
  expect_true(any(grepl(sprintf("Sector %s", CONFIG_PILOT$sector), x, fixed = TRUE)))
  expect_false(any(is_private_text(x)))
  expect_true(any(grepl("^## ", x)))
})

test_that("it says the dataset fills stage by stage and claims no detection", {
  x <- paste(card(), collapse = "\n")
  expect_match(x, "stage by stage", fixed = TRUE)
  expect_match(x, "no claim of detections", fixed = TRUE)
  expect_match(x, "No transit candidate", fixed = TRUE)
})

test_that("the intro says the table shows the stages recorded so far, and that a stage in progress may already have files hosted", {
  x <- paste(card(), collapse = "\n")
  expect_match(x, "shows the stages whose results have been recorded so far", fixed = TRUE)
  expect_match(x, "files of a stage in progress may already be hosted", fixed = TRUE)
  expect_false(grepl("what is hosted today", x, fixed = TRUE))
  expect_false(grepl("not yet run", x, fixed = TRUE)) # a running stage is not "not yet run"
})

test_that("the stages are the configured keys in order, each with its records, and a stage with no record says not yet recorded", {
  x <- card()
  rows <- x[grepl("^\\| (one|rest)", x)]
  stages <- CONFIG_SECTOR$sector_stage_keys
  expect_length(rows, length(stages))
  for (i in seq_along(stages)) expect_match(rows[i], gsub("_", "-", stages[i], fixed = TRUE), fixed = TRUE)
  expect_match(rows[1L], "PASS", fixed = TRUE)
  expect_match(rows[1L], "2,750,000,000", fixed = TRUE) # the bytes of the record, formatted
  expect_match(rows[1L], "27,500", fixed = TRUE)
  expect_match(rows[2L], "not yet recorded", fixed = TRUE)
  expect_match(rows[3L], "not yet recorded", fixed = TRUE)
  empty <- card_records()
  empty[, c("jobs_hosted", "stars", "bytes", "gate")] <- NA
  none <- card(empty)
  nrows <- none[grepl("^\\| (one|rest)", none)]
  expect_length(nrows, length(stages))
  expect_true(all(grepl("not yet recorded", nrows, fixed = TRUE)))
  expect_false(any(grepl("PASS", nrows, fixed = TRUE)))
})

test_that("the layout lists the folders of SHARD_LAYERS in order and the path derives from the sector prefix", {
  x <- card()
  lay <- x[grepl("^\\| `[a-z_0-9]+/` \\|", x)]
  folders <- sub("^\\| `([a-z_0-9]+)/`.*$", "\\1", lay)
  expect_identical(folders, names(SHARD_LAYERS))
  expect_true(any(grepl(sector_prefix(CONFIG_SECTOR$sector_prefix_root, CONFIG_PILOT$sector), x, fixed = TRUE)))
  expect_true(any(grepl(CONFIG_SECTOR$sector_hf_repo, x, fixed = TRUE)))
})

test_that("a number in the card follows its setting: another shard size and another sector change the text, nothing else typed", {
  a <- paste(card(), collapse = "\n")
  b <- paste(card(shard_size = 99L), collapse = "\n")
  expect_match(b, "99 stars", fixed = TRUE)
  expect_false(grepl(paste(CONFIG_CCD_FULL$shard_size, "stars"), b, fixed = TRUE)) # the old size is not typed anywhere in the card
  expect_match(a, paste(CONFIG_CCD_FULL$shard_size, "stars"), fixed = TRUE)
  s <- paste(card(sector = 7L), collapse = "\n")
  expect_match(s, "Sector 7", fixed = TRUE)
  expect_match(s, "s0007", fixed = TRUE)
})

test_that("the citation and the licence wording are the prototype's: the same DOI, the MAST source, no restriction of its own", {
  proto <- paste(readLines(file.path(project_root, "R", "shard_stream.R"), warn = FALSE), collapse = "\n")
  doi <- regmatches(proto, regexpr("10\\.17909/[a-z0-9-]+", proto))
  expect_length(doi, 1L)
  x <- paste(card(), collapse = "\n")
  expect_match(x, doi, fixed = TRUE)
  expect_match(x, "https://archive.stsci.edu/hlsp/qlp", fixed = TRUE)
  expect_match(x, "public data from NASA's Mikulski Archive for Space Telescopes (MAST)", fixed = TRUE)
  expect_match(x, "adds no restriction of its own", fixed = TRUE)
  expect_match(x, "## License", fixed = TRUE)
  expect_match(x, "## Data origin and citation", fixed = TRUE)
})

test_that("the card says where the code and the plan are, from the repository setting", {
  x <- paste(card(), collapse = "\n")
  expect_match(x, paste0("https://github.com/", CONFIG_SECTOR$sector_gh_repo), fixed = TRUE)
  expect_match(x, "plans/0049-sector-scale.md", fixed = TRUE)
})

test_that("the records must have the columns the card reads, and a card with private text is not written", {
  expect_error(sector_card_lines(CONFIG_SECTOR, 98L, 250L, SHARD_LAYERS, card_records()[, c("stage", "gate")]), "column")
  bad <- CONFIG_SECTOR
  bad$sector_gh_repo <- paste0("/Users/", "someone/x")
  out <- file.path(withr::local_tempdir(), "README.md")
  expect_error(sector_card_write(out, sector_card_lines(bad, 98L, 250L, SHARD_LAYERS, card_records())), "local path")
  expect_false(file.exists(out))
  ok <- sector_card_write(out, card())
  expect_true(file.exists(out))
  expect_identical(readLines(out), card())
  expect_identical(ok, out)
})

test_that("a card that cannot be written is an error, not a printed success", {
  blocker <- withr::local_tempfile()
  writeLines("x", blocker)
  expect_error(sector_card_write(file.path(blocker, "sub", "README.md"), card()), "cannot be created")
  out <- file.path(withr::local_tempdir(), "dir", "README.md")
  expect_identical(sector_card_write(out, card()), out)
})

test_that("a card that cannot be copied to its place is an error naming the file, and nothing is left under the final name", {
  skip_if(identical(Sys.info()[["effective_user"]], "root"), "root can write into a read-only folder")
  dir <- withr::local_tempdir()
  Sys.chmod(dir, "555")
  withr::defer(Sys.chmod(dir, "755"))
  out <- file.path(dir, "README.md")
  expect_error(suppressWarnings(sector_card_write(out, card())), "cannot be written")
  expect_false(file.exists(out))
})
