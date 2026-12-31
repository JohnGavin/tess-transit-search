# Plan 0054 (GitHub #85), last fold ("The per-star file for stages 2 and 3"; the owner's decision of 2026-12-30): what a unit of stage 2 or 3
# writes so a reader can fetch ONE star's 10-minute averages with one range request. The file is `by_star_10min/shard-NNNNN.bin`: each star's
# rows (time, flux, flux_err, n_points) as its own small parquet file, laid end to end in star order, built by the writer stage 1's per-star file
# uses (build_star_blob(), R/star_blob.R) from the unit's own 10-minute file. Each star's byte range goes in the unit's status file as
# `part_start` and `part_bytes`, from which the star index (R/sector_index.R) takes it. Nothing here reads CONFIG or the network: the stored layers
# are an argument.

# Writes the per-star file of one unit into its stage folder, checks it, and lists it in the unit's table of files (so the upload and the Hub's
# listing check carry it). `stored` is the layers the stage stores: without SECTOR_PERSTAR_LAYER nothing is written (stage 1, the fill, a
# dispatch that does not store it) and NULL is returned. `n_usable` is the unit's number of stars with rows: a unit with none has no 10-minute
# file and so no per-star file, which is not an error (NULL); one with usable stars and no 10-minute file is. The file is read back against the
# 10-minute file (every star once, parts end to end, each part equal to the star's rows value for value) before it is listed; a failure removes
# the file and stops the unit with the cause. `build_fn` is build_star_blob() (an argument so a test can plant a faulty one). Returns a data frame
# (tic_id, part_start, part_bytes), one row per star of the file.
sector_perstar_unit_write <- function(dirs, id, stored, n_usable, build_fn = build_star_blob, columns = SECTOR_PERSTAR_PART_COLUMNS) {
  if (!SECTOR_PERSTAR_LAYER %in% stored) {
    return(NULL)
  }
  if (length(n_usable) != 1L || is.na(n_usable)) {
    cli::cli_abort("The number of usable stars of shard {id} is not known, so it cannot be told whether it has a per-star file.")
  }
  if (n_usable == 0L) {
    return(NULL)
  }
  src <- file.path(dirs$stage, shard_file_path(SECTOR_PERSTAR_SOURCE_LAYER, id))
  if (!file.exists(src)) {
    cli::cli_abort("Shard {id} has {n_usable} usable star{?s} but no 10-minute file in its stage folder ({.file {src}}).")
  }
  m <- shard_marker_paths(dirs, id)
  if (!file.exists(m$files)) {
    cli::cli_abort("Shard {id} has no table of files: run the compute phase first.")
  }
  rel <- sector_layer_file(SECTOR_PERSTAR_LAYER, id)
  out <- file.path(dirs$stage, rel)
  dir.create(dirname(out), showWarnings = FALSE, recursive = TRUE)
  idx <- build_fn(src, out, columns = columns)
  chk <- verify_star_blob(out, idx, src, columns = columns)
  if (!identical(chk$status, "PASS")) {
    unlink(out)
    cli::cli_abort(c("x" = "Shard {id}: the per-star file does not read back to its 10-minute file.",
                     "i" = "{nrow(chk$bad)} problem{?s}; first: {chk$bad$reason[1]}"))
  }
  files <- utils::read.csv(m$files, stringsAsFactors = FALSE)
  files <- files[files$layer != SECTOR_PERSTAR_LAYER, , drop = FALSE]
  files <- rbind(files, shard_files_table(layer = SECTOR_PERSTAR_LAYER, file = rel, bytes = as.numeric(file.size(out)), rows = sum(idx$cad_rows),
                                          sha256 = file_sha256(out)))
  rownames(files) <- NULL
  tmp <- paste0(m$files, ".tmp")
  utils::write.csv(files, tmp, row.names = FALSE)
  file.rename(tmp, m$files)
  data.frame(tic_id = idx$tic_id, part_start = idx$cad_offset, part_bytes = idx$cad_bytes)
}

# The status table with each star's byte range (`ranges` from sector_perstar_unit_write(); NULL leaves the table as it was). Stops when a part
# is of a star the table does not hold, or a star with rows has no part: a range is never guessed.
sector_status_add_ranges <- function(status, ranges) {
  if (is.null(ranges)) {
    return(status)
  }
  stray <- setdiff(ranges$tic_id, status$tic_id)
  if (length(stray) > 0L) {
    cli::cli_abort("{length(stray)} part{?s} of the per-star file {?is/are} of a star that is not in the status table, first {stray[1L]}.")
  }
  at <- match(status$tic_id, ranges$tic_id)
  lost <- !is.na(status$rows_kept) & status$rows_kept > 0 & is.na(at)
  if (any(lost)) {
    cli::cli_abort("{sum(lost)} star{?s} with rows {?has/have} no part in the per-star file, first {status$tic_id[lost][1L]}.")
  }
  status$part_start <- ranges$part_start[at]
  status$part_bytes <- ranges$part_bytes[at]
  status
}
