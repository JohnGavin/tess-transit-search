# Plan 0049 (GitHub #85): the text of the card (README.md) of the sector's Hugging Face dataset. The sector run writes the shards and no
# card, so the dataset has none. This file builds the card's lines from the settings and from the stage records (R/sector_record.R:
# sector_card_records()); it uploads nothing. The one route to the Hub is R/sector_card_upload.R (the dataset_card choice of the
# workflow's stage input, a manual upload tied to the SHA-256 of this text). The licence and citation wording is the prototype's
# (R/shard_stream.R, shard_card_lines()): public MAST source data, no restriction of its own on what is derived from it, and the QLP
# citation. Every number comes from a setting or a record: the shard size, the sector, the stages (CONFIG_SECTOR$sector_stage_keys), the
# folders (SHARD_LAYERS), the prefix (sector_prefix()), the repositories. No function here reads CONFIG.

SECTOR_PLAN_PATH <- "plans/0049-sector-scale.md"
SECTOR_CARD_DOI <- "10.17909/t9-r086-e880" # the DOI the MAST page of the QLP data asks to be cited (the prototype cards carry the same one)
SECTOR_CARD_RECORD_FIELDS <- c("stage", "jobs_planned", "jobs_hosted", "stars", "bytes", "gate")

# What each folder of a shard holds, by layer name (the folders themselves come from SHARD_LAYERS).
SECTOR_CARD_LAYER_TEXT <- c(
  cadences = "full-resolution light curves (200 s cadence) of the shard's stars with usable rows: `tic_id`, `time`, `flux`, `flux_err`, `quality`",
  cadences_10min = "the same light curves averaged into 10-minute bins",
  cadences_30min = "the same light curves averaged into 30-minute bins",
  by_star = "each star's rows as its own small parquet file, laid end to end in `tic_id` order"
)

# The card as lines. `cfg` holds sector_hf_repo, sector_prefix_root, sector_stage_keys and sector_gh_repo; `layers` is SHARD_LAYERS;
# `records` has the columns of SECTOR_CARD_RECORD_FIELDS, one row per stage in order (sector_card_records()); a stage with no hosted job
# reads "not yet recorded" (it may be running: its results are not in the committed tables yet).
sector_card_lines <- function(cfg, sector, shard_size, layers, records) {
  absent <- setdiff(SECTOR_CARD_RECORD_FIELDS, names(records))
  if (length(absent) > 0L) {
    cli::cli_abort("The stage records lack the column{?s} {.field {absent}}.")
  }
  n <- function(x) format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
  sec <- as.integer(sector)
  prefix <- sector_prefix(cfg$sector_prefix_root, sec)
  stage_row <- function(i) {
    r <- records[i, ]
    name <- gsub("_", "-", r$stage, fixed = TRUE)
    if (is.na(r$jobs_hosted)) {
      return(sprintf("| %s | not yet recorded | - | - | - |", name))
    }
    sprintf("| %s | %s of %s | %s | %s | %s |", name, n(r$jobs_hosted), n(r$jobs_planned), if (is.na(r$stars)) "-" else n(r$stars),
            if (is.na(r$bytes)) "-" else n(r$bytes), if (is.na(r$gate)) "-" else r$gate)
  }
  text <- SECTOR_CARD_LAYER_TEXT[names(layers)]
  text[is.na(text)] <- "a further layer of the same shards"
  c(
    "---",
    sprintf("pretty_name: TESS QLP Sector %d, the whole sector, in shards", sec),
    "tags:", "  - astronomy", "  - tess", "  - light-curves",
    "---", "",
    sprintf("# TESS QLP Sector %d, the whole sector, in shards", sec), "",
    paste0("TESS (the Transiting Exoplanet Survey Satellite) watched the sky in strips called sectors. This dataset holds the light curves of ",
           "Sector ", sec, " from the Quick-Look Pipeline (QLP, the MIT team whose light curves these are), fetched from MAST (the Mikulski ",
           "Archive for Space Telescopes), reduced and cut into shards. It is filling stage by stage: a stage is run only after the gate ",
           "before it has passed. The table below shows the stages whose results have been recorded so far; files of a stage in progress may already be hosted."),
    "",
    paste0("This dataset makes no claim of detections. The same run also searches the light curves for transits. No transit candidate is ",
           "published here, and nothing here is a vetted signal."),
    "",
    "## Stages", "",
    "| Stage | Jobs hosted | Stars | Bytes | Gate |", "|---|---|---|---|---|",
    vapply(seq_len(nrow(records)), stage_row, character(1)), "",
    paste0("A job is one shard of up to ", n(shard_size), " stars. \"Hosted\" counts the accepted copy of each job (the upload was accepted ",
           "and the hosted file read back equal); a copy that was repeated or failed stays hosted and is not counted. The gate is the outcome of ",
           "the stage's gate: PASS, FAIL or INDETERMINATE."),
    "",
    "## Layout", "",
    sprintf("Every job writes into `%s/<run label>/cam<c>-ccd<d>/`, where the camera and CCD (charge-coupled device) are those the star was sliced under, and the run label names the dispatch that wrote it. Each folder below holds one file per shard, named `shard-NNNNN` (5 digits):", prefix),
    "", "| Folder | Contents |", "|---|---|",
    sprintf("| `%s/` | %s |", names(layers), unname(text)), "",
    sprintf("Only cadences with `QUALITY == 0` and finite time, flux and flux error are kept. There is no sector index yet: it is written after the last stage, from the accepted copies. The dataset is `%s`.", cfg$sector_hf_repo),
    "",
    "## Code and plan", "",
    sprintf("- Code, tests and the plan (%s): https://github.com/%s", SECTOR_PLAN_PATH, cfg$sector_gh_repo),
    "",
    "## Data origin and citation", "",
    sprintf("- QLP target list: https://archive.stsci.edu/hlsps/qlp/target_lists/s%04d.csv", sec),
    "- QLP light curves (MAST High Level Science Product): https://archive.stsci.edu/hlsp/qlp",
    sprintf("- Cite the QLP data as the MAST HLSP page asks: DOI %s (https://doi.org/%s).", SECTOR_CARD_DOI, SECTOR_CARD_DOI), "",
    "## License", "",
    paste0("The source light curves are public data from NASA's Mikulski Archive for Space Telescopes (MAST). ",
           "This derived dataset adds no restriction of its own; follow the citation request on the MAST page above."),
    ""
  )
}

# Write the card to `path` after the same check the other cards pass (no local path, user name or email). Nothing is written when the
# check fails, and an error when the folder cannot be made or the file cannot be written. Returns the path.
sector_card_write <- function(path, lines) {
  tmp <- tempfile(fileext = ".md")
  on.exit(unlink(tmp), add = TRUE)
  writeLines(lines, tmp)
  assert_clean_text_file(tmp)
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  if (!dir.exists(dirname(path))) {
    cli::cli_abort(c("x" = "The folder {.path {dirname(path)}} for the card cannot be created.", "i" = "No card was written."))
  }
  if (!isTRUE(file.copy(tmp, path, overwrite = TRUE))) {
    cli::cli_abort(c("x" = "The card {.file {basename(path)}} cannot be written to {.path {dirname(path)}}.", "i" = "No card was written."))
  }
  path
}
