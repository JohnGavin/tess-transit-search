# Step 1 of plan 0049 (GitHub #85): the verdict functions of the item rules and the gates. Offline. Every rule is planted at each of its
# three outcomes (PASS, FAIL, INDETERMINATE), at its boundary, and with a measured negative next to a missing input (FAIL must
# outrank INDETERMINATE, and the two must never share an outcome). All numbers are made up for the test; the thresholds are those of
# CONFIG_PILOT and CONFIG_SECTOR, and the plan's own wording is read back from the plan text.
testthat::local_edition(3)

vc <- function(...) utils::modifyList(utils::modifyList(CONFIG_PILOT, CONFIG_SECTOR), list(...))
tab <- function(n = 4L, ...) {
  d <- s1_job_table(n)
  ch <- list(...)
  for (nm in names(ch)) d[[nm]] <- ch[[nm]]
  d
}
outcome <- function(x) x$outcome
BASE <- list(fetch_seconds = 410, job_seconds = 1136) # made up: the healthy table below has exactly these

# ---- the thresholds have one home each, with a source ------------------------------------------------------------------------
test_that("the proposed thresholds are the plan's, read from the plan text, and sit in CONFIG_SECTOR; the others are CONFIG_PILOT's", {
  expect_equal(CONFIG_SECTOR$sector_nix_start_max_share * 100, s1_num(s1_plan_grab("is at most ([0-9]+) % of the median job seconds of the same stage")))
  expect_equal(CONFIG_SECTOR$sector_job_seconds_go_ratio, s1_num(s1_plan_grab("median job seconds is at most ([0-9.]+) times 1,314.8085 s")))
  expect_equal(CONFIG_SECTOR$sector_job_seconds_nogo_ratio, s1_num(s1_plan_grab("and is rejected if it is over ([0-9.]+) times")))
  expect_identical(CONFIG_SECTOR$sector_job_seconds_nogo_ratio, CONFIG_PILOT$pilot_fetch_ratio_go) # the plan: 2 is also plan 0038's go bound
  expect_equal(CONFIG_SECTOR$sector_index_read_target_s, CONFIG$read_one_star_target_s) # the plan's 2 s, derived and not retyped
  expect_equal(CONFIG_SECTOR$sector_hf_folder_max_entries, s1_num(s1_plan_grab("fewer than ([0-9]+)k entries per folder")) * 1000)
  expect_equal(CONFIG_SECTOR$sector_job_hours_limit, s1_num(s1_plan_grab("([0-9]+) hours per job")))
  expect_equal(CONFIG_SECTOR$sector_job_share_max, 2 / 3)
  src <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  for (k in c("sector_job_seconds_nogo_ratio", "sector_index_read_target_s", "sector_hf_folder_max_entries", "sector_matrix_max_jobs",
              "sector_job_hours_limit", "sector_job_share_max", "sector_hf_repo", "sector_prefix_root", "sector_secret_name")) {
    line <- grep(paste0("^CONFIG_SECTOR\\$", k, " <- "), src, value = TRUE)
    expect_length(line, 1L)
    expect_match(line, "Source:|derived", info = k)
  }
})

test_that("every setting a verdict function reads exists in CONFIG_PILOT or CONFIG_SECTOR (so a threshold cannot be typed in the function)", {
  fns <- ls(pattern = "^sector_", envir = globalenv())
  fns <- fns[vapply(fns, function(n) is.function(get(n, envir = globalenv())), logical(1))]
  read <- unique(unlist(lapply(fns, function(n) grep("^(pilot|sector)_[a-z0-9_]+$", all.names(body(get(n, envir = globalenv()))), value = TRUE))))
  read <- Filter(function(n) !exists(n, mode = "function"), read)
  expect_gt(length(read), 8L)
  expect_identical(setdiff(read, c(names(CONFIG_PILOT), names(CONFIG_SECTOR))), character(0))
})

# ---- outcome words, the precedence and the exit codes ---------------------------------------------------------------------------
mk <- function(o, r = "r") list(outcome = o, reason_class = r)
test_that("sector_combine: FAIL outranks INDETERMINATE, INDETERMINATE outranks PASS, PASS needs every part PASS; an unknown word is an error", {
  expect_identical(outcome(sector_combine(list(a = mk("PASS"), b = mk("PASS")))), "PASS")
  expect_identical(outcome(sector_combine(list(a = mk("PASS"), b = mk("INDETERMINATE")))), "INDETERMINATE")
  expect_identical(outcome(sector_combine(list(a = mk("FAIL"), b = mk("INDETERMINATE")))), "FAIL")
  expect_identical(outcome(sector_combine(list(a = mk("INDETERMINATE"), b = mk("FAIL"), c = mk("PASS")))), "FAIL")
  x <- sector_combine(list(item6 = mk("FAIL", "share"), item7 = mk("INDETERMINATE", "x"), memory = mk("PASS", "ok")))
  expect_identical(x$reason_class, "item6:share") # only the parts that decided the outcome are named
  expect_identical(sector_combine(list(a = mk("PASS", "ok")))$reason_class, "ok")
  expect_error(sector_combine(list(a = mk("MAYBE"))), "outcome")
  expect_error(sector_combine(list()), "part")
  expect_identical(sector_combine(list(a = mk("PARTIAL")), allow = "PARTIAL")$outcome, "PASS") # a partial reading is left out of the PASS test
})

test_that("exit codes: 0 PASS, 1 FAIL, 3 INDETERMINATE; nothing else shares them", {
  expect_identical(c(sector_exit_code("PASS"), sector_exit_code("FAIL"), sector_exit_code("INDETERMINATE")), c(0L, 1L, 3L))
  expect_error(sector_exit_code("PARTIAL"), "outcome")
})

# ---- item 6: MAST under many clients ----------------------------------------------------------------------------------------
test_that("item 6: a healthy stage is PASS", {
  r <- sector_item6(tab(), 4L, BASE$fetch_seconds, vc())
  expect_identical(r$outcome, "PASS")
  expect_identical(r$reason_class, "ok")
})

test_that("item 6: the 429 share is FAIL at the bound and PASS under it", {
  n429 <- function(k) tab(n_failed_429 = c(k, 0L, 0L, 0L), n_download_failed = c(k, 0L, 0L, 0L), n_ok = c(250L - k, 250L, 250L, 250L))
  expect_identical(outcome(sector_item6(n429(9L), 4L, BASE$fetch_seconds, vc())), "PASS") # 9 of 1000 stars
  r <- sector_item6(n429(10L), 4L, BASE$fetch_seconds, vc()) # 10 of 1000 is exactly 1 %
  expect_identical(r$outcome, "FAIL")
  expect_match(r$reason_class, "failed_429_share", fixed = TRUE)
})

test_that("item 6: the non-ok share is FAIL at the bound and PASS under it", {
  nok <- function(k) tab(n_ok = c(250L - k, 250L, 250L, 250L))
  expect_identical(outcome(sector_item6(nok(19L), 4L, BASE$fetch_seconds, vc())), "PASS")
  r <- sector_item6(nok(20L), 4L, BASE$fetch_seconds, vc())
  expect_identical(r$outcome, "FAIL")
  expect_match(r$reason_class, "nonok_share", fixed = TRUE)
})

test_that("item 6: the fetch ratio is PASS up to the go bound, INDETERMINATE up to the no-go bound, FAIL over it", {
  d <- tab() # fetch plus write is 410 s a job
  expect_identical(outcome(sector_item6(d, 4L, 410, vc())), "PASS") # ratio 1
  expect_identical(outcome(sector_item6(d, 4L, 205, vc())), "PASS") # exactly the go bound (2)
  mid <- sector_item6(d, 4L, 200, vc())
  expect_identical(mid$outcome, "INDETERMINATE")
  expect_match(mid$reason_class, "fetch_ratio", fixed = TRUE)
  expect_identical(outcome(sector_item6(d, 4L, 102.5, vc())), "INDETERMINATE") # exactly the no-go bound (4): not over it
  expect_identical(outcome(sector_item6(d, 4L, 100, vc())), "FAIL")
  expect_identical(outcome(sector_item6(tab(fetch_seconds = NA_real_), 4L, 410, vc())), "INDETERMINATE") # no fetch time recorded
})

test_that("item 6: fewer jobs reported than started is INDETERMINATE, unless the shares reported so far are already over the bound (then FAIL)", {
  d <- tab(3L)
  r <- sector_item6(d, 4L, BASE$fetch_seconds, vc())
  expect_identical(r$outcome, "INDETERMINATE")
  expect_match(r$reason_class, "jobs_missing", fixed = TRUE)
  bad <- tab(3L, n_failed_429 = c(30L, 0L, 0L), n_download_failed = c(30L, 0L, 0L), n_ok = c(220L, 250L, 250L)) # 30 of 750 is 4 %
  expect_identical(outcome(sector_item6(bad, 4L, BASE$fetch_seconds, vc())), "FAIL")
  # missing jobs and a ratio in the middle band: still INDETERMINATE; no compute line at all: INDETERMINATE
  expect_identical(outcome(sector_item6(tab(0L), 4L, BASE$fetch_seconds, vc())), "INDETERMINATE")
  # a retry of a job counts as one job reported, not two
  dup <- rbind(tab(4L), tab(1L, label = "a1-r1"))
  expect_identical(outcome(sector_item6(dup, 4L, BASE$fetch_seconds, vc())), "PASS")
})

# ---- item 4: commits --------------------------------------------------------------------------------------------------------
test_that("item 4 commits: every job uploaded within the tries and listed is PASS; an upload that failed or a listing that differs is FAIL", {
  expect_identical(outcome(sector_item4_commits(tab(), 4L, vc())), "PASS")
  expect_identical(outcome(sector_item4_commits(tab(upload_status = c("uploaded", "already_on_hub", "uploaded", "uploaded")), 4L, vc())), "PASS")
  expect_identical(outcome(sector_item4_commits(tab(upload_attempts = c(3L, 1L, 1L, 1L)), 4L, vc())), "PASS") # the tries of config, not more
  for (st in c("upload_failed", "listing_mismatch")) {
    r <- sector_item4_commits(tab(upload_status = c(st, "uploaded", "uploaded", "uploaded")), 4L, vc())
    expect_identical(r$outcome, "FAIL", info = st)
  }
  expect_identical(outcome(sector_item4_commits(tab(upload_attempts = c(4L, 1L, 1L, 1L)), 4L, vc())), "FAIL")
})

test_that("item 4 commits: a Hub that could not be read, a job that did not report and a shard with nothing to upload are INDETERMINATE; FAIL outranks", {
  expect_identical(outcome(sector_item4_commits(tab(upload_status = c("indeterminate", "uploaded", "uploaded", "uploaded")), 4L, vc())), "INDETERMINATE")
  expect_identical(outcome(sector_item4_commits(tab(upload_status = c(NA, "uploaded", "uploaded", "uploaded")), 4L, vc())), "INDETERMINATE")
  expect_identical(outcome(sector_item4_commits(tab(upload_status = c("no_usable_star", "uploaded", "uploaded", "uploaded")), 4L, vc())), "INDETERMINATE")
  expect_identical(outcome(sector_item4_commits(tab(3L), 4L, vc())), "INDETERMINATE") # a job is missing
  both <- tab(upload_status = c("upload_failed", "indeterminate", "uploaded", "uploaded"))
  expect_identical(outcome(sector_item4_commits(both, 4L, vc())), "FAIL")
  expect_identical(outcome(sector_item4_commits(tab(0L), 4L, vc())), "INDETERMINATE")
})

test_that("item 4 commits: a shard whose re-run was accepted counts as uploaded (the first failure stays on record)", {
  d <- rbind(tab(4L, upload_status = c("upload_failed", "uploaded", "uploaded", "uploaded")), tab(1L, label = "a1-r1"))
  expect_identical(outcome(sector_item4_commits(d, 4L, vc())), "PASS")
  e <- rbind(tab(4L, upload_status = c("upload_failed", "uploaded", "uploaded", "uploaded")),
             tab(1L, label = "a1-r1", upload_status = "upload_failed"))
  expect_identical(outcome(sector_item4_commits(e, 4L, vc())), "FAIL")
})

# ---- item 4: the size rule and the running projection -----------------------------------------------------------------------
size <- function(cfg = vc(), accepted_bytes = 1e9, accepted_stars = 1e4, accepted_shards = 40, stars_left = 1e5, shards_left = 400,
                 orphan_bytes = 0, repeat_share = 0, hosted_before = 5e9) {
  sector_item4_size(accepted_bytes, accepted_stars, accepted_shards, stars_left, shards_left, orphan_bytes, repeat_share, hosted_before, cfg)
}
test_that("item 4 size: the total is the accepted bytes, the projection from bytes per star, the orphan term and the bytes already hosted", {
  r <- size()
  expect_identical(r$outcome, "PASS")
  expect_equal(r$total_bytes, 1e9 + 1e5 * (1e9 / 1e4) + 5e9) # accepted so far + bytes per star times the stars left + already hosted
  expect_equal(r$budget_bytes, sector_budget_bytes(CONFIG_SECTOR)) # B is derived from the one recorded figure
  r2 <- size(repeat_share = 0.1, orphan_bytes = 2e8)
  expect_equal(r2$total_bytes, r$total_bytes + 2e8 + 0.1 * (1e9 / 40) * 400) # repeat share times bytes per shard times shards left
  s <- size(cfg = vc(sector_storage_counts = "sector_only"))
  expect_equal(s$total_bytes, r$total_bytes - 5e9) # a sector-only budget leaves the bytes already hosted out
})

test_that("item 4 size: exactly B is PASS, one byte over is FAIL", {
  tot <- size()$total_bytes
  expect_identical(outcome(size(cfg = vc(sector_hf_free_private_gb = tot / PILOT_BYTES_PER_GB))), "PASS")
  expect_identical(outcome(size(cfg = vc(sector_hf_free_private_gb = (tot - 1) / PILOT_BYTES_PER_GB))), "FAIL")
  big <- size(stars_left = 1e7)
  expect_identical(big$outcome, "FAIL")
  expect_match(big$reason_class, "over_budget", fixed = TRUE)
})

test_that("item 4 size: an input not recorded is INDETERMINATE (B, what it counts, the plan, the bytes, the orphans), and a FAIL that holds even without the missing term is FAIL", {
  expect_identical(outcome(size(cfg = vc(sector_hf_free_private_gb = NA_real_))), "INDETERMINATE")
  expect_match(size(cfg = vc(sector_hf_free_private_gb = NA_real_))$reason_class, "budget_not_recorded", fixed = TRUE)
  expect_identical(outcome(size(cfg = vc(sector_storage_counts = NULL))), "INDETERMINATE")
  expect_identical(outcome(size(cfg = vc(sector_storage_counts = "everything"))), "INDETERMINATE")
  expect_identical(outcome(size(cfg = vc(sector_hf_plan = NULL))), "INDETERMINATE")
  expect_identical(outcome(size(cfg = vc(sector_hf_plan = "not recorded"))), "INDETERMINATE")
  expect_match(size(cfg = vc(sector_hf_plan = ""))$reason_class, "plan_not_recorded", fixed = TRUE)
  expect_identical(outcome(size(accepted_bytes = NA_real_)), "INDETERMINATE") # no measured bytes yet
  expect_identical(outcome(size(accepted_stars = 0)), "INDETERMINATE")
  expect_identical(outcome(size(orphan_bytes = NA_real_)), "INDETERMINATE") # orphan bytes unreadable
  expect_identical(outcome(size(repeat_share = NA_real_)), "INDETERMINATE") # share of repeated jobs to be measured
  expect_identical(outcome(size(hosted_before = NA_real_)), "INDETERMINATE") # a whole-account budget needs the bytes already hosted
  expect_identical(outcome(size(hosted_before = NA_real_, cfg = vc(sector_storage_counts = "sector_only"))), "PASS") # ... a sector-only one does not
  # the known part alone is already over B: FAIL, not INDETERMINATE
  expect_identical(outcome(size(stars_left = 1e7, orphan_bytes = NA_real_)), "FAIL")
  expect_identical(outcome(size(stars_left = 1e7, repeat_share = NA_real_, hosted_before = NA_real_)), "FAIL")
  # a measured negative does not wait for the plan or for what B counts: only a PASS needs them
  expect_identical(outcome(size(stars_left = 1e7, cfg = vc(sector_hf_plan = NULL))), "FAIL")
  expect_identical(outcome(size(stars_left = 1e7, cfg = vc(sector_storage_counts = NULL))), "FAIL")
  expect_identical(outcome(size(stars_left = 1e7, cfg = vc(sector_hf_free_private_gb = NA_real_))), "INDETERMINATE") # without B nothing is over it
})

test_that("item 4 size at the rest-of-sector gate leaves no projection: with no stars left, bytes per star and the repeat share play no part", {
  a <- size(stars_left = 0, shards_left = 0, accepted_bytes = 3e10, accepted_stars = 1e4, repeat_share = 0.5)
  b <- size(stars_left = 0, shards_left = 0, accepted_bytes = 3e10, accepted_stars = 1e9, repeat_share = NA_real_) # a different rate, no repeat share
  expect_equal(a$total_bytes, 3e10 + 5e9)
  expect_equal(a$total_bytes, b$total_bytes)
  expect_identical(b$outcome, "PASS")
  expect_equal(size(stars_left = 0, shards_left = 0, orphan_bytes = 4e9)$total_bytes, 1e9 + 4e9 + 5e9) # the measured orphan bytes count
})

# ---- item 7: the Nix start --------------------------------------------------------------------------------------------------
test_that("item 7 preflight: a cache hit is PASS, a miss is FAIL (exit 1), a cache that could not be queried is INDETERMINATE (exit 3)", {
  key <- "nix-Linux-abc"
  hit <- sprintf('[{"key":"%s","sizeInBytes":1},{"key":"nix-Linux-other","sizeInBytes":1}]', key)
  expect_identical(outcome(sector_item7_preflight(hit, key)), "PASS")
  miss <- sector_item7_preflight('[{"key":"nix-Linux-other","sizeInBytes":1}]', key)
  expect_identical(miss$outcome, "FAIL")
  expect_identical(miss$reason_class, "cache_miss")
  expect_identical(outcome(sector_item7_preflight("[]", key)), "FAIL") # an empty cache is a measured miss
  expect_identical(outcome(sector_item7_preflight('[{"key":"nix-Linux-abcd","sizeInBytes":1}]', key)), "FAIL") # a longer key is not a hit
  for (bad in list(NULL, NA_character_, "not json", "{\"message\":\"Not Found\"}")) {
    r <- sector_item7_preflight(bad, key)
    expect_identical(r$outcome, "INDETERMINATE")
    expect_match(r$reason_class, "cache_")
  }
  expect_identical(sector_exit_code(miss$outcome), 1L)
  expect_identical(sector_exit_code(sector_item7_preflight(NULL, key)$outcome), 3L)
})

test_that("item 7 gate: the median of runner wait + restore + build is PASS up to the share of the median job, FAIL over it, INDETERMINATE when a timing is missing", {
  expect_identical(outcome(sector_item7_gate(tab(), vc())), "PASS") # 63 s of 1,136 s
  slow <- sector_item7_gate(tab(restore_seconds = 120), vc())
  expect_identical(slow$outcome, "FAIL")
  expect_match(slow$reason_class, "nix_start_over_share", fixed = TRUE)
  # exactly the share: 568 of 1,136 s with a share of 0.5 (both exact in binary floating point)
  expect_identical(outcome(sector_item7_gate(tab(restore_seconds = 545), vc(sector_nix_start_max_share = 0.5))), "PASS")
  expect_identical(outcome(sector_item7_gate(tab(restore_seconds = 546), vc(sector_nix_start_max_share = 0.5))), "FAIL")
  expect_identical(outcome(sector_item7_gate(tab(restore_seconds = c(40, NA, 40, 40)), vc())), "INDETERMINATE") # a partial set would read low
  expect_identical(outcome(sector_item7_gate(tab(queue_seconds = NA_real_), vc())), "INDETERMINATE")
  expect_identical(outcome(sector_item7_gate(tab(upload_seconds = NA_real_), vc())), "INDETERMINATE") # no job seconds to compare with
  expect_identical(outcome(sector_item7_gate(tab(0L), vc())), "INDETERMINATE")
})

# ---- item 8: job seconds against the pilot's ------------------------------------------------------------------------------------
test_that("item 8: PASS up to the go ratio, INDETERMINATE up to the no-go ratio, FAIL over it, INDETERMINATE when not recorded; the counts are only reported", {
  d <- tab() # 1,136 s a job
  expect_identical(outcome(sector_item8(d, 1136, vc())), "PASS")
  expect_identical(outcome(sector_item8(d, 1136, vc(sector_job_seconds_go_ratio = 1))), "PASS") # exactly at the go bound
  expect_identical(outcome(sector_item8(d, 1135, vc(sector_job_seconds_go_ratio = 1))), "INDETERMINATE")
  expect_identical(outcome(sector_item8(d, 568, vc())), "INDETERMINATE") # exactly the no-go ratio
  r <- sector_item8(d, 567, vc())
  expect_identical(r$outcome, "FAIL")
  expect_match(r$reason_class, "job_seconds_ratio", fixed = TRUE)
  expect_identical(outcome(sector_item8(tab(upload_seconds = c(30, NA, 30, 30)), 1136, vc())), "INDETERMINATE")
  expect_identical(outcome(sector_item8(tab(0L), 1136, vc())), "INDETERMINATE")
  expect_identical(outcome(sector_item8(d, NA_real_, vc())), "INDETERMINATE")
  expect_equal(r$reported$stars_searched_per_job, 200)
  expect_equal(r$reported$search_seconds_per_star, 3) # 600 s over 200 stars
  expect_equal(r$reported$ratio, 1136 / 567)
})

# ---- memory -----------------------------------------------------------------------------------------------------------------------
test_that("memory: PASS up to the bound in every phase of every job, FAIL over it in any, INDETERMINATE when a reported phase has no peak or a job is missing", {
  limit <- CONFIG_PILOT$pilot_rss_max_gb * PILOT_BYTES_PER_GB
  expect_identical(outcome(sector_memory(tab(), 4L, vc())), "PASS")
  expect_identical(outcome(sector_memory(tab(peak_rss_bytes = limit), 4L, vc())), "PASS") # exactly the bound
  for (col in c("peak_rss_bytes", "upload_peak_rss_bytes", "readback_peak_rss_bytes")) {
    d <- tab()
    d[[col]][3] <- limit + 1
    expect_identical(outcome(sector_memory(d, 4L, vc())), "FAIL", info = col)
    e <- tab()
    e[[col]][2] <- NA_real_
    expect_identical(outcome(sector_memory(e, 4L, vc())), "INDETERMINATE", info = col)
  }
  both <- tab(peak_rss_bytes = c(limit + 1, NA, 9e8, 9e8))
  expect_identical(outcome(sector_memory(both, 4L, vc())), "FAIL")
  expect_identical(outcome(sector_memory(tab(3L), 4L, vc())), "INDETERMINATE")
  expect_identical(outcome(sector_memory(tab(0L), 4L, vc())), "INDETERMINATE")
  # a phase that did not report has no peak and is not a missing peak
  no_up <- tab(upload_status = NA_character_, upload_peak_rss_bytes = NA_real_, readback_state = NA_character_, readback_peak_rss_bytes = NA_real_)
  expect_identical(outcome(sector_memory(no_up, 4L, vc())), "PASS")
})

# ---- completeness, and what a re-run does to it ----------------------------------------------------------------------------------------
test_that("completeness: every job reported, uploaded, listed and read back is PASS; a failed upload, listing or read-back is FAIL; a job that did not report is INDETERMINATE", {
  expect_identical(outcome(sector_completeness(tab(), 1:4)), "PASS")
  expect_identical(outcome(sector_completeness(tab(upload_status = c("upload_failed", "uploaded", "uploaded", "uploaded")), 1:4)), "FAIL")
  expect_identical(outcome(sector_completeness(tab(upload_status = c("listing_mismatch", "uploaded", "uploaded", "uploaded")), 1:4)), "FAIL")
  expect_identical(outcome(sector_completeness(tab(readback_state = c("FAIL", "PASS", "PASS", "PASS")), 1:4)), "FAIL")
  expect_identical(outcome(sector_completeness(tab(3L), 1:4)), "INDETERMINATE") # job 4 never reported
  expect_identical(outcome(sector_completeness(tab(upload_status = c("indeterminate", "uploaded", "uploaded", "uploaded")), 1:4)), "INDETERMINATE")
  expect_identical(outcome(sector_completeness(tab(readback_state = c("INDETERMINATE", "PASS", "PASS", "PASS")), 1:4)), "INDETERMINATE")
  expect_identical(outcome(sector_completeness(tab(readback_state = c(NA, "PASS", "PASS", "PASS")), 1:4)), "INDETERMINATE")
  expect_identical(outcome(sector_completeness(tab(0L), 1:4)), "INDETERMINATE")
  # FAIL outranks INDETERMINATE: one failed upload and one job that did not report
  expect_identical(outcome(sector_completeness(tab(3L, upload_status = c("upload_failed", "uploaded", "uploaded")), 1:4)), "FAIL")
})

test_that("completeness over accepted copies: a re-run that was accepted cures its shard, and the first failure stays on record", {
  first <- tab(4L, upload_status = c("upload_failed", "uploaded", "uploaded", "uploaded"))
  rerun <- tab(1L, label = "a1-r1")
  d <- rbind(first, rerun)
  r <- sector_completeness(d, 1:4)
  expect_identical(r$outcome, "PASS")
  expect_identical(r$cured_by_rerun, 1L) # the job whose first failure is on record
  # a re-run that failed too, or one that has not reported, does not cure it
  expect_identical(outcome(sector_completeness(rbind(first, tab(1L, label = "a1-r1", readback_state = "FAIL")), 1:4)), "FAIL")
  expect_identical(outcome(sector_completeness(first, 1:4)), "FAIL")
  # a re-run of a job that was never reported counts as reported
  late <- tab(1L, label = "a1-r1")
  late$job <- 4L
  expect_identical(outcome(sector_completeness(rbind(tab(3L), late), 1:4)), "PASS")
  expect_identical(sector_completeness(tab(), 1:4)$cured_by_rerun, integer())
  # the other rules still count every job that ran: the failed first attempt keeps its 429s
  noisy <- rbind(tab(4L, n_failed_429 = c(30L, 0L, 0L, 0L), n_download_failed = c(30L, 0L, 0L, 0L), upload_status = c("upload_failed", "uploaded", "uploaded", "uploaded")), rerun)
  expect_identical(outcome(sector_completeness(noisy, 1:4)), "PASS")
  expect_identical(outcome(sector_item6(noisy, 4L, BASE$fetch_seconds, vc())), "FAIL")
})

# ---- search errors ------------------------------------------------------------------------------------------------------------------
test_that("search errors: PASS under the bound with every job reported, FAIL at it (even with jobs missing), INDETERMINATE when counts are missing and the share is under it", {
  d <- function(k, n = 4L) tab(n, n_search_error = c(k, rep(0L, n - 1L)))
  expect_identical(outcome(sector_search_errors(tab(), 4L, vc())), "PASS")
  expect_identical(outcome(sector_search_errors(d(8L), 4L, vc())), "PASS") # 8 of 808
  expect_identical(outcome(sector_search_errors(d(17L), 4L, vc())), "FAIL") # 17 of 817
  exact <- tab(1L, n_search_ok = 98L, n_search_error = 2L) # 2 of 100 is exactly the bound
  expect_identical(outcome(sector_search_errors(exact, 1L, vc())), "FAIL")
  expect_identical(outcome(sector_search_errors(tab(1L, n_search_ok = 99L, n_search_error = 1L), 1L, vc())), "PASS")
  expect_identical(outcome(sector_search_errors(d(17L, 3L), 4L, vc())), "FAIL") # a job is missing; the reported share is already over
  expect_identical(outcome(sector_search_errors(tab(3L), 4L, vc())), "INDETERMINATE")
  expect_identical(outcome(sector_search_errors(tab(n_search_ok = c(200L, NA, 200L, 200L)), 4L, vc())), "INDETERMINATE")
  expect_identical(outcome(sector_search_errors(tab(n_search_ok = 0L, n_search_error = 0L), 4L, vc())), "INDETERMINATE") # nothing was searched
  expect_identical(outcome(sector_search_errors(tab(0L), 4L, vc())), "INDETERMINATE")
})

test_that("search accounting (the rest-of-sector gate): usable stars equal search rows plus search-error stars in every job; a star with neither is FAIL", {
  expect_identical(outcome(sector_search_accounting(tab(), 4L)), "PASS")
  expect_identical(outcome(sector_search_accounting(tab(n_usable = c(201L, 200L, 200L, 200L)), 4L)), "FAIL")
  expect_identical(outcome(sector_search_accounting(tab(n_search_ok = c(199L, 200L, 200L, 200L), n_search_error = c(1L, 0L, 0L, 0L)), 4L)), "PASS")
  expect_identical(outcome(sector_search_accounting(tab(n_usable = c(200L, 200L, 200L, 199L), n_search_ok = c(200L, 200L, 200L, 200L)), 4L)), "FAIL") # more searched than usable
  expect_identical(outcome(sector_search_accounting(tab(3L), 4L)), "INDETERMINATE")
  expect_identical(outcome(sector_search_accounting(tab(n_search_error = c(NA, 0L, 0L, 0L)), 4L)), "INDETERMINATE")
  expect_identical(outcome(sector_search_accounting(tab(3L, n_usable = c(201L, 200L, 200L)), 4L)), "FAIL") # FAIL outranks the missing job
})

test_that("search accounting of a table with the results counts: usable stars equal the search rows, so a too_few_points star is no mismatch; a missing search row is still FAIL", {
  r <- function(n_searched, ...) tab(results_n_searched = n_searched, ...)
  # 3 of 200 usable stars are too_few_points: they have a search row but are in neither the ok nor the error count
  few <- r(rep(200L, 4L), n_search_ok = rep(195L, 4L), n_search_error = rep(2L, 4L))
  expect_identical(outcome(sector_search_accounting(few, 4L)), "PASS")
  expect_identical(outcome(sector_search_accounting(r(c(199L, 200L, 200L, 200L)), 4L)), "FAIL") # a usable star with no search row
  expect_identical(outcome(sector_search_accounting(r(c(201L, 200L, 200L, 200L)), 4L)), "FAIL") # a search row of no usable star
  expect_identical(outcome(sector_search_accounting(r(c(NA, 200L, 200L, 200L)), 4L)), "INDETERMINATE")
  expect_identical(outcome(sector_search_accounting(tab(3L, results_n_searched = c(199L, 200L, 200L)), 4L)), "FAIL") # FAIL outranks the missing job
})


# ---- the chunk reading -----------------------------------------------------------------------------------------------------------------
reading <- function(d = tab(), jobs = 1:4, cfg = vc()) sector_chunk_reading(d, jobs, BASE, cfg)
test_that("the chunk reading is the one-detector gate rules on the chunk's jobs, named part by part, with FAIL outranking INDETERMINATE", {
  r <- reading()
  expect_identical(r$outcome, "PASS")
  expect_identical(r$parts$part, c("item6_mast", "item4_commits", "item7_nix_start", "item8_job_seconds", "memory", "completeness", "search_errors"))
  expect_true(all(r$parts$outcome == "PASS"))
  f <- reading(tab(peak_rss_bytes = 3e9))
  expect_identical(f$outcome, "FAIL")
  expect_match(f$reason_class, "memory", fixed = TRUE)
  i <- reading(tab(3L), 1:4)
  expect_identical(i$outcome, "INDETERMINATE")
  both <- reading(tab(3L, peak_rss_bytes = c(3e9, 9e8, 9e8)), 1:4)
  expect_identical(both$outcome, "FAIL") # the measured negative is not hidden by the missing job
  slow <- reading(tab(restore_seconds = 120))
  expect_identical(slow$outcome, "FAIL") # item 7
  expect_match(slow$reason_class, "item7_nix_start", fixed = TRUE)
  expect_identical(reading(tab(search_seconds = 2500))$outcome, "FAIL") # item 8: a job of 3,036 s is over twice 1,136 s
  expect_identical(reading(tab(upload_status = c("upload_failed", "uploaded", "uploaded", "uploaded")))$outcome, "FAIL")
})

# ---- gates and the pair between chunks --------------------------------------------------------------------------------------------------
sz <- function(o) list(outcome = o, reason_class = if (o == "PASS") "ok" else "size", total_bytes = 1)
test_that("between chunks: FAIL if the chunk reading FAILs or the projected total is over B; INDETERMINATE if either is; PASS otherwise; and what happens next", {
  b <- function(chunk, size) sector_between_chunks(list(outcome = chunk, reason_class = "c"), sz(size))
  expect_identical(b("PASS", "PASS")$outcome, "PASS")
  expect_identical(b("PASS", "PASS")$next_step, "dispatch_next")
  expect_identical(b("FAIL", "PASS")$outcome, "FAIL")
  expect_identical(b("PASS", "FAIL")$outcome, "FAIL") # the projected total is over B
  expect_identical(b("FAIL", "INDETERMINATE")$outcome, "FAIL")
  expect_identical(b("INDETERMINATE", "FAIL")$outcome, "FAIL")
  expect_identical(b("INDETERMINATE", "PASS")$outcome, "INDETERMINATE")
  expect_identical(b("PASS", "INDETERMINATE")$outcome, "INDETERMINATE")
  expect_identical(b("INDETERMINATE", "PASS")$next_step, "owner_go_naming_indeterminate")
  expect_identical(b("FAIL", "PASS")$next_step, "owner_go_naming_failure")
  expect_identical(b("PASS", "FAIL")$next_step, "owner_go_naming_failure")
  # the plan's own example: a 429 share at or over 1 % is a FAIL of the chunk, so the next chunk waits for a recorded GO
  bad <- tab(n_failed_429 = c(10L, 0L, 0L, 0L), n_download_failed = c(10L, 0L, 0L, 0L), n_ok = c(240L, 250L, 250L, 250L))
  r <- sector_between_chunks(reading(bad), size())
  expect_identical(r$outcome, "FAIL")
  expect_identical(r$next_step, "owner_go_naming_failure")
  expect_identical(sector_between_chunks(reading(), size())$outcome, "PASS")
  expect_identical(sector_between_chunks(reading(), size(stars_left = 1e7))$outcome, "FAIL")
})

test_that("the one-detector gate: the chunk reading and the running size projection, by the precedence", {
  expect_identical(sector_gate_one_detector(reading(), size())$outcome, "PASS")
  expect_identical(sector_gate_one_detector(reading(tab(peak_rss_bytes = 3e9)), size())$outcome, "FAIL")
  expect_identical(sector_gate_one_detector(reading(), size(stars_left = 1e7))$outcome, "FAIL")
  expect_identical(sector_gate_one_detector(reading(tab(3L)), size())$outcome, "INDETERMINATE")
  expect_identical(sector_gate_one_detector(reading(), size(cfg = vc(sector_hf_plan = NULL)))$outcome, "INDETERMINATE")
  expect_identical(sector_gate_one_detector(reading(tab(3L)), size(stars_left = 1e7))$outcome, "FAIL")
})

# Item 1 by starts and rounds (plan 0054): the starts of the whole sector, the runner jobs of each, and the jobs that run at once: the smaller of
# the dispatch cap (sector_max_runner_jobs, 10) and the held number of jobs. `held` is what sector_parallel_slots() returns.
held_slots <- function(n) list(slots = n, reason_class = if (is.na(n)) "held_input_absent" else "ok")
# starts of 10, 10, 10, 10 and 4 runner jobs, each round the median job plus its start-up: 3,600 s = 1 h
item1b <- function(held = 26, w = 72, starts = c(10L, 10L, 10L, 10L, 4L), round_s = 3600, cfg = vc(sector_wall_budget_hours = w), ...) {
  sector_item1_one_camera_gate(held_slots(held), cfg, starts, round_s, ...)
}
test_that("item 1 at the one-camera gate: the sum over the starts of ceiling(runner jobs / jobs at once) times the median job plus start-up, against W; INDETERMINATE when a figure is missing", {
  # the held number 26 is above the cap of 10: 10 jobs at once, one round for every start: 5 rounds of 1 h
  expect_identical(outcome(item1b(w = 5)), "PASS") # exactly W
  r <- item1b(w = 4.999)
  expect_identical(r$outcome, "FAIL")
  expect_identical(r$reason_class, "wall_over_W")
  expect_identical(r$time_vs_W, "ABOVE_W")
  expect_identical(item1b(w = 5)$time_vs_W, "AT_MOST_W")
  expect_equal(r$private$hours, 5)
  expect_equal(r$private$rounds, 5)
  expect_equal(r$private$jobs_at_once, 10)
  expect_identical(outcome(item1b(held = NA_real_)), "INDETERMINATE")
  expect_identical(item1b(held = NA_real_)$reason_class, "held_input_absent") # the reason class of the held reading, with no number
  expect_identical(outcome(item1b(w = NA_real_)), "INDETERMINATE")
  expect_identical(outcome(item1b(round_s = NA_real_)), "INDETERMINATE")
  expect_identical(item1b(round_s = NA_real_, round_why = "first_run_not_known")$reason_class, "first_run_not_known")
  expect_identical(outcome(item1b(starts = integer())), "INDETERMINATE")
  expect_identical(outcome(item1b(starts = c(10L, NA))), "INDETERMINATE")
  expect_identical(outcome(item1b(held = NA_real_, w = 0.001)), "INDETERMINATE") # a FAIL needs the held number
  expect_identical(item1b(w = 5)$reason_class, "ok")
  expect_identical(item1b(held = NA_real_)$time_vs_W, "NOT_DECIDED")
  expect_true(is.na(item1b(held = NA_real_)$private$hours))
})

test_that("item 1: the jobs that run at once are the smaller of the dispatch cap and the held number, in both directions", {
  # the held number 4 is below the cap of 10: rounds are ceiling(10 / 4) = 3 for each of four starts and ceiling(4 / 4) = 1 for the last: 13 rounds
  r <- item1b(held = 4, w = 13)
  expect_identical(r$outcome, "PASS")
  expect_equal(r$private$rounds, 13)
  expect_equal(r$private$jobs_at_once, 4)
  expect_identical(item1b(held = 4, w = 12.999)$outcome, "FAIL")
  # a cap of 6 below the held number 26: ceiling(10 / 6) = 2 for each of four starts, ceiling(4 / 6) = 1: 9 rounds
  low <- vc(sector_wall_budget_hours = 9, sector_max_runner_jobs = 6L)
  expect_identical(sector_item1_one_camera_gate(held_slots(26), low, c(10L, 10L, 10L, 10L, 4L), 3600)$outcome, "PASS")
  expect_equal(sector_item1_one_camera_gate(held_slots(26), low, c(10L, 10L, 10L, 10L, 4L), 3600)$private$rounds, 9)
  low$sector_wall_budget_hours <- 8.999
  expect_identical(sector_item1_one_camera_gate(held_slots(26), low, c(10L, 10L, 10L, 10L, 4L), 3600)$outcome, "FAIL")
  # the round is the median job plus its start-up: 10,770 s over 5 rounds is 14.958333 h
  expect_equal(item1b(round_s = 10770, w = 100)$private$hours, 5 * 10770 / 3600)
  expect_identical(item1b(round_s = 10770, w = 14.9583)$time_vs_W, "ABOVE_W")
  expect_identical(item1b(round_s = 10770, w = 14.9584)$time_vs_W, "AT_MOST_W")
})

test_that("the account's number stays private: the public view of item 1 holds words only, and the slots come from the held file, never from a tracked one", {
  pub <- sector_public_view(item1b(w = 5))
  expect_false("private" %in% names(pub))
  expect_identical(sort(names(pub)), c("outcome", "reason_class", "time_vs_W"))
  expect_false(any(grepl("[0-9]", unlist(pub))))
  p <- function(limit, reserve, state = "ok") list(state = state, limit = limit, reserve = reserve, limit_incomplete = FALSE)
  expect_equal(sector_parallel_slots(p(37, 9))$slots, 28)
  for (bad in list(p(37, 9, "absent"), p(NA, 9), p(37, NA), p(9, 9), p(5, 9), p(37, 9, "unreadable"))) {
    r <- sector_parallel_slots(bad)
    expect_true(is.na(r$slots))
    expect_false(grepl("[0-9]", r$reason_class)) # a reason class never carries a number
  }
})

item3 <- function(...) sector_item3(..., stages = CONFIG_SECTOR$sector_stage_keys)
structural <- function(o) list(outcome = o, reason_class = if (o == "PASS") "ok" else "structural")
reading_of <- function(o) list(outcome = o, reason_class = if (o == "PASS") "ok" else "reading")
test_that("item 3 at the one-camera gate: FAIL if a structural check or a reading FAILs, else INDETERMINATE if any is, else a PARTIAL reading (never PASS)", {
  expect_identical(item3("one_camera", structural("PASS"), reading_of("PASS"), reading_of("PASS"))$outcome, "PARTIAL")
  expect_identical(item3("one_camera", structural("FAIL"), reading_of("PASS"), reading_of("PASS"))$outcome, "FAIL")
  expect_identical(item3("one_camera", structural("PASS"), reading_of("FAIL"), reading_of("PASS"))$outcome, "FAIL")
  expect_identical(item3("one_camera", structural("PASS"), reading_of("PASS"), reading_of("FAIL"))$outcome, "FAIL") # the size test can fail the gate
  expect_identical(item3("one_camera", structural("PASS"), reading_of("INDETERMINATE"), reading_of("PASS"))$outcome, "INDETERMINATE")
  expect_identical(item3("one_camera", structural("INDETERMINATE"), reading_of("PASS"), reading_of("PASS"))$outcome, "INDETERMINATE")
  expect_identical(item3("one_camera", structural("INDETERMINATE"), reading_of("FAIL"), reading_of("PASS"))$outcome, "FAIL")
  expect_identical(item3("one_camera", structural("PASS"), NULL, reading_of("PASS"))$outcome, "INDETERMINATE") # a reading not made
  expect_identical(item3("one_camera", structural("PASS"), reading_of("PASS"), NULL)$outcome, "INDETERMINATE")
})

test_that("item 3 at the rest-of-sector gate: FAIL if a structural check or the full-size reading FAILs, else INDETERMINATE if any is, else PASS", {
  expect_identical(item3("rest_of_sector", structural("PASS"), full = reading_of("PASS"))$outcome, "PASS")
  expect_identical(item3("rest_of_sector", structural("FAIL"), full = reading_of("PASS"))$outcome, "FAIL")
  expect_identical(item3("rest_of_sector", structural("PASS"), full = reading_of("FAIL"))$outcome, "FAIL")
  expect_identical(item3("rest_of_sector", structural("PASS"), full = reading_of("INDETERMINATE"))$outcome, "INDETERMINATE")
  expect_identical(item3("rest_of_sector", structural("INDETERMINATE"), full = reading_of("FAIL"))$outcome, "FAIL")
  expect_identical(item3("rest_of_sector", structural("PASS"), full = NULL)$outcome, "INDETERMINATE")
  # the readings of the one-camera gate do not count at the rest-of-sector gate, and a partial reading cannot stand in for the full one
  expect_identical(item3("rest_of_sector", structural("PASS"), partial = reading_of("PASS"))$outcome, "INDETERMINATE")
  expect_error(item3("D", structural("PASS")), "gate")
})

test_that("an index reading: PASS under the target, FAIL at it or over it or on an error while the file was listed, INDETERMINATE when it could not be made or timed", {
  tgt <- CONFIG_SECTOR$sector_index_read_target_s
  rd <- function(seconds, state = "read") sector_index_reading(seconds, state, vc())
  expect_identical(outcome(rd(tgt - 0.01)), "PASS")
  expect_identical(outcome(rd(tgt)), "FAIL") # exactly the target is not under it
  expect_identical(outcome(rd(tgt + 5)), "FAIL")
  expect_identical(outcome(rd(NA_real_, "read_error")), "FAIL") # a read that errors while the Hub answered is a failed read, not a time
  for (st in c("not_built", "hub_unreachable", "hub_429")) expect_identical(outcome(rd(NA_real_, st)), "INDETERMINATE", info = st)
  expect_identical(rd(NA_real_, "hub_429")$reason_class, "index_hub_429") # a Hub that answers HTTP 429 (too many requests) is not decided, and says so
  expect_identical(outcome(rd(NA_real_)), "INDETERMINATE") # the time was not recorded
  expect_identical(outcome(rd(1, "hub_unreachable")), "INDETERMINATE")
  expect_identical(outcome(rd(1, "hub_429")), "INDETERMINATE") # a time beside a 429 is not a reading
  expect_error(rd(1, "whatever"), "state")
})

test_that("structural checks: no path outside the prefix, no path twice, one accepted copy per shard, no folder of 10,000 entries; a Hub listing that cannot be read is INDETERMINATE", {
  pre <- "sector/s0098"
  paths <- paste0(pre, "/a1/cam3-ccd2/cadences/shard-", sprintf("%05d", 1:5), ".parquet")
  acc <- data.frame(job = 1:5)
  chk <- function(planned = paths, accepted = acc, jobs = 1:5, listing = data.frame(path = planned)) {
    sector_structural_checks(planned, pre, accepted, jobs, listing, vc())
  }
  ok <- chk()
  expect_identical(ok$outcome, "PASS")
  expect_identical(unname(ok$checks), rep("PASS", 4L))
  expect_identical(chk(planned = c(paths, "elsewhere/other/file.parquet"))$checks[["inside_prefix"]], "FAIL")
  expect_identical(chk(planned = c(paths, paths[1]))$checks[["unique_paths"]], "FAIL")
  expect_identical(chk(accepted = data.frame(job = c(1:5, 3L)))$checks[["one_accepted_copy"]], "FAIL")
  expect_identical(chk(accepted = data.frame(job = 1:4))$checks[["one_accepted_copy"]], "FAIL") # a shard with none
  lim <- CONFIG_SECTOR$sector_hf_folder_max_entries
  many <- function(n) data.frame(path = paste0(pre, "/a1/cam3-ccd2/cadences/f", seq_len(n), ".parquet"))
  expect_identical(chk(listing = many(lim - 1L))$checks[["folder_entries"]], "PASS")
  big <- chk(listing = many(lim))
  expect_identical(big$checks[["folder_entries"]], "FAIL") # 10,000 entries is not fewer than 10,000
  expect_identical(big$outcome, "FAIL")
  # entries are the folder's direct children, files and sub-folders, not every file below it
  deep <- data.frame(path = paste0(pre, "/a1/cam3-ccd2/cadences/f", seq_len(lim - 1L), ".parquet"))
  expect_identical(chk(listing = rbind(deep, data.frame(path = paste0(pre, "/a1/cam3-ccd2/cadences/f1.parquet/x"))))$checks[["folder_entries"]], "PASS")
  none <- chk(listing = NULL)
  expect_identical(none$outcome, "INDETERMINATE")
  expect_identical(none$checks[["folder_entries"]], "INDETERMINATE")
  expect_identical(none$checks[["inside_prefix"]], "PASS") # the checks that need no listing are still made
  expect_identical(chk(planned = c(paths, paths[1]), listing = NULL)$outcome, "FAIL") # FAIL outranks INDETERMINATE
})

test_that("the one-camera gate: the same rules as the one-detector gate, item 1 recomputed, item 3 with a partial reading left out of the PASS test; item 5 is not named", {
  g <- function(chunk = reading(), s = size(), i1 = item1b(w = 5), i3 = list(outcome = "PARTIAL", reason_class = "partial")) sector_gate_one_camera(chunk, s, i1, i3)
  expect_identical(g()$outcome, "PASS") # a partial reading of item 3 is not a PASS and not a blocker
  expect_identical(g(i1 = item1b(w = 4))$outcome, "FAIL")
  expect_identical(g(i3 = list(outcome = "FAIL", reason_class = "x"))$outcome, "FAIL")
  expect_identical(g(i3 = list(outcome = "INDETERMINATE", reason_class = "x"))$outcome, "INDETERMINATE")
  expect_identical(g(i1 = item1b(held = NA_real_))$outcome, "INDETERMINATE")
  expect_identical(g(chunk = reading(tab(3L)))$outcome, "INDETERMINATE")
  expect_identical(g(chunk = reading(tab(3L)), i1 = item1b(w = 4))$outcome, "FAIL")
  expect_identical(g(s = size(stars_left = 1e7))$outcome, "FAIL")
  expect_false(any(grepl("item5", g()$parts$part)))
})

manifest_ok <- function() data.frame(tic_id = 1:6, job_done = TRUE)
test_that("manifest completeness over accepted copies: one row per star is PASS; a star with two rows or with none although its job reported is FAIL; with its job unreported, INDETERMINATE", {
  expect_identical(outcome(sector_manifest_check(1:6, manifest_ok())), "PASS")
  expect_identical(outcome(sector_manifest_check(c(1:6, 3L), manifest_ok())), "FAIL")
  expect_identical(outcome(sector_manifest_check(1:5, manifest_ok())), "FAIL") # star 6 has no row and its shard job reported done
  unreported <- manifest_ok()
  unreported$job_done[6] <- FALSE
  expect_identical(outcome(sector_manifest_check(1:5, unreported)), "INDETERMINATE")
  expect_identical(outcome(sector_manifest_check(c(1:5, 3L), unreported)), "FAIL") # FAIL outranks
  expect_identical(outcome(sector_manifest_check(integer(), manifest_ok()[0, ])), "INDETERMINATE") # nothing to check is not a pass
  expect_identical(outcome(sector_manifest_check(c(1:6, 99L), manifest_ok())), "FAIL") # a row for a star that is not in the list
})

test_that("the rest-of-sector gate: every chunk, items 3 and 4 over measured bytes, manifest, non-ok share, search errors and the search accounting; FAIL outranks INDETERMINATE", {
  chunks <- list(reading(), reading())
  c3 <- list(outcome = "PASS", reason_class = "ok")
  gc <- function(chunks = list(reading(), reading()), i3 = c3, s = size(stars_left = 0, shards_left = 0), man = sector_manifest_check(1:6, manifest_ok()),
                 nonok = sector_nonok_share(tab(), 4L, vc()), serr = sector_search_errors(tab(), 4L, vc()), acct = sector_search_accounting(tab(), 4L)) {
    sector_gate_rest_of_sector(chunks, i3, s, man, nonok, serr, acct)
  }
  expect_identical(gc()$outcome, "PASS")
  expect_identical(gc(chunks = list(reading(), reading(tab(peak_rss_bytes = 3e9))))$outcome, "FAIL")
  expect_identical(gc(chunks = list(reading(), reading(tab(3L))))$outcome, "INDETERMINATE")
  expect_identical(gc(i3 = list(outcome = "FAIL", reason_class = "x"))$outcome, "FAIL")
  expect_identical(gc(i3 = list(outcome = "INDETERMINATE", reason_class = "x"))$outcome, "INDETERMINATE")
  expect_identical(gc(s = size(stars_left = 1e7))$outcome, "FAIL")
  expect_identical(gc(man = sector_manifest_check(c(1:6, 2L), manifest_ok()))$outcome, "FAIL")
  expect_identical(gc(nonok = sector_nonok_share(tab(n_ok = 200L), 4L, vc()))$outcome, "FAIL") # 20 % not ok
  expect_identical(gc(serr = sector_search_errors(tab(n_search_error = 20L), 4L, vc()))$outcome, "FAIL")
  expect_identical(gc(acct = sector_search_accounting(tab(n_usable = 201L), 4L))$outcome, "FAIL")
  expect_identical(gc(acct = sector_search_accounting(tab(3L), 4L))$outcome, "INDETERMINATE")
  expect_identical(gc(acct = sector_search_accounting(tab(3L), 4L), man = sector_manifest_check(c(1:6, 2L), manifest_ok()))$outcome, "FAIL")
  expect_error(gc(i3 = list(outcome = "PARTIAL", reason_class = "x")), "outcome") # a partial reading has no place at the rest-of-sector gate
  expect_error(gc(chunks = list()), "chunk")
})

test_that("the non-ok share: PASS under the bound, FAIL at it, INDETERMINATE when a job is missing and the share is under it", {
  expect_identical(outcome(sector_nonok_share(tab(), 4L, vc())), "PASS")
  expect_identical(outcome(sector_nonok_share(tab(n_ok = c(231L, 250L, 250L, 250L)), 4L, vc())), "PASS") # 19 of 1,000 stars
  expect_identical(outcome(sector_nonok_share(tab(n_ok = c(230L, 250L, 250L, 250L)), 4L, vc())), "FAIL") # 20 of 1,000 is exactly 2 %
  expect_identical(outcome(sector_nonok_share(tab(3L), 4L, vc())), "INDETERMINATE")
  expect_identical(outcome(sector_nonok_share(tab(3L, n_ok = 100L), 4L, vc())), "FAIL")
})

# ---- gate 1 ---------------------------------------------------------------------------------------------------------------------------
run_rec <- function(file, failed = 0L, error = 0L, skipped = 0L, passed = 5L) data.frame(file = file, passed = passed, failed = failed, skipped = skipped, error = error)
test_that("gate 1: PASS when every new test file passes and was seen failing first; FAIL on a failure or a file never seen red; INDETERMINATE when the record is missing", {
  red <- rbind(run_rec("a", failed = 2L, passed = 0L), run_rec("b", error = 3L, passed = 0L))
  green <- rbind(run_rec("a"), run_rec("b"))
  expect_identical(sector_gate1(red, green)$outcome, "PASS")
  expect_identical(sector_gate1(red, rbind(run_rec("a"), run_rec("b", failed = 1L)))$outcome, "FAIL") # a test fails
  expect_identical(sector_gate1(red, rbind(run_rec("a"), run_rec("b", error = 1L)))$outcome, "FAIL")
  never_red <- rbind(run_rec("a", failed = 2L, passed = 0L), run_rec("b")) # the red run of b had no failure: a check that could not go red
  r <- sector_gate1(never_red, green)
  expect_identical(r$outcome, "FAIL")
  expect_match(r$reason_class, "never_seen_red", fixed = TRUE)
  expect_identical(sector_gate1(red[1, ], green)$outcome, "INDETERMINATE") # b has no red record
  expect_identical(sector_gate1(NULL, green)$outcome, "INDETERMINATE")
  expect_identical(sector_gate1(red, NULL)$outcome, "INDETERMINATE")
  expect_identical(sector_gate1(red, green[, c("file", "passed")])$outcome, "INDETERMINATE") # unreadable record
  expect_identical(sector_gate1(red, rbind(run_rec("a", passed = 0L), run_rec("b")))$outcome, "INDETERMINATE") # a green file that ran no test
  expect_identical(sector_gate1(never_red, rbind(run_rec("a"), run_rec("b", failed = 1L)))$outcome, "FAIL")
  expect_identical(sector_gate1(red[0, ], green[0, ])$outcome, "INDETERMINATE") # no test file at all
})

# ---- the job-time projection the item rules lean on is the pilot's, from the committed tables -------------------------------------------
test_that("the baseline the gates compare with is derived from the committed tables (fetch median of the laptop run, job median of the pilot), not typed", {
  b <- sector_baseline(utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_branches)),
                       utils::read.csv(file.path(project_root, "plans", "actions_pilot_verdict.csv")))
  expect_equal(b$job_seconds, 1314.8085)
  expect_equal(b$job_seconds, s1_num(s1_plan_grab("median job of one shard on a runner \\| ([0-9,.]+) s")))
  expect_equal(b$fetch_seconds, stats::median(utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_baseline_branches))$seconds))
  expect_error(sector_baseline(data.frame(x = 1), utils::read.csv(file.path(project_root, "plans", "actions_pilot_verdict.csv"))), "seconds")
})

# ---- plan 0053: a runner job of several units; the results rule; item 4 on uploaded bytes and the current layers ----------------------------
# A unit's own seconds here are 5 + 400 + 10 + 600 + 30 + 1 + 5 = 1,051; a runner job of ten units adds the job's setup of 100 s: 10,610 s.
bt <- function(units = 10L, batch = 1L, first = 1L, setup = 100, ...) {
  d <- tab(units, setup_seconds = 5)
  d$job <- first - 1L + seq_len(units)
  d$runner_job <- paste("batch", batch)
  d$batch_setup_seconds <- setup
  d$upload_bytes <- 6e6
  d$layers <- "cadences_10min,cadences_30min,status,search"
  d$unit_state <- "reported"
  counts <- as.list(stats::setNames(rep(0L, length(SECTOR_RESULT_COUNTS)), SECTOR_RESULT_COUNTS))
  counts[c("n_assigned", "n_usable", "n_searched")] <- list(250L, 200L, 200L)
  for (k in names(counts)) d[[paste0("results_", k)]] <- counts[[k]]
  ch <- list(...)
  for (nm in names(ch)) d[[nm]] <- ch[[nm]]
  d
}

test_that("the runner jobs of a table: the units of each, the start-up of the job once, and its seconds = the job's setup plus all its units", {
  r <- sector_runner_jobs(bt())
  expect_identical(r$runner_job, "batch 1")
  expect_identical(r$n_units, 10L)
  expect_equal(r$job_seconds, 100 + 10 * 1051)
  expect_equal(r$startup_seconds, 63)
  two <- sector_runner_jobs(rbind(bt(10L), bt(10L, batch = 2L, first = 11L, setup = 200)))
  expect_identical(two$runner_job, c("batch 1", "batch 2"))
  expect_equal(two$job_seconds, c(10610, 10710))
  # old one-unit jobs: each row is its own runner job, and its seconds are the row's own (as before)
  old <- sector_runner_jobs(tab())
  expect_identical(old$runner_job, paste("shard", 1:4))
  expect_equal(old$job_seconds, rep(1136, 4L))
  expect_equal(old$startup_seconds, rep(63, 4L))
  # a unit that did not report makes the job's seconds unknown, never smaller
  gap <- bt(units = 10L)
  gap$fetch_seconds[10L] <- NA
  expect_true(is.na(sector_runner_jobs(gap)$job_seconds))
  nosetup <- bt(batch_setup_seconds = NA_real_)
  expect_true(is.na(sector_runner_jobs(nosetup)$job_seconds))
})

test_that("item 7 per runner job: the start-up is counted once against the whole job, and the old per-unit reading would have failed it", {
  expect_identical(outcome(sector_item7_gate(bt(restore_seconds = 200), vc())), "PASS") # 223 s of 10,610 s
  expect_identical(outcome(sector_item7_gate(tab(restore_seconds = 200, setup_seconds = 5), vc())), "FAIL") # the same table read as ten one-unit jobs
  expect_identical(outcome(sector_item7_gate(bt(restore_seconds = 1100), vc())), "FAIL") # 1,123 s is over a tenth of 10,610 s
  half <- vc(sector_nix_start_max_share = 0.5) # exact in binary floating point: 5,305 s
  expect_identical(outcome(sector_item7_gate(bt(restore_seconds = 5282), half)), "PASS")
  expect_identical(outcome(sector_item7_gate(bt(restore_seconds = 5283), half)), "FAIL")
  r <- sector_item7_gate(bt(restore_seconds = 200), vc())
  expect_equal(r$startup_seconds, 223)
  expect_equal(r$job_seconds, 10610)
  expect_identical(outcome(sector_item7_gate(bt(batch_setup_seconds = NA_real_), vc())), "INDETERMINATE") # a job whose setup is unknown has no seconds
  expect_identical(outcome(sector_item7_gate(bt(queue_seconds = NA_real_), vc())), "INDETERMINATE")
})

test_that("item 8 per runner job: the job's seconds divided by its units, the median over the jobs, against the pilot's job", {
  r <- sector_item8(bt(), 848, vc())
  expect_equal(r$reported$ratio, 1061 / 848) # 10,610 s over ten units
  expect_identical(r$outcome, "INDETERMINATE") # over 1.25, at most 2
  expect_identical(outcome(sector_item8(tab(setup_seconds = 5), 848, vc())), "PASS") # the same table as one-unit jobs: 1,051 s, ratio 1.24
  expect_identical(outcome(sector_item8(bt(), 1061, vc())), "PASS")
  expect_identical(outcome(sector_item8(bt(), 500, vc())), "FAIL") # 2.12 times
  med <- sector_item8(rbind(bt(10L), bt(10L, batch = 2L, first = 11L, setup = 200)), 848, vc())
  expect_equal(med$reported$ratio, 1066 / 848) # the median of 1,061 and 1,071
  expect_identical(outcome(sector_item8(bt(batch_setup_seconds = NA_real_), 848, vc())), "INDETERMINATE")
  # the old table (no runner column) reads exactly as it did: the median of the rows' seconds
  expect_equal(sector_item8(tab(), 1136, vc())$reported$ratio, 1)
})

test_that("the results rule: PASS when every unit's counts are zero, FAIL on any count, INDETERMINATE on an unknown or a unit that did not report, FAIL outranks", {
  expect_identical(sector_results_check(bt(), 10L)$outcome, "PASS")
  for (k in SECTOR_RESULT_FAIL_COUNTS) {
    d <- bt()
    d[[paste0("results_", k)]][4L] <- 1L
    r <- sector_results_check(d, 10L)
    expect_identical(r$outcome, "FAIL", info = k)
    expect_match(r$reason_class, k, fixed = TRUE)
  }
  unknown <- bt(results_search_missing = c(NA, rep(0L, 9L)))
  expect_identical(sector_results_check(unknown, 10L)$outcome, "INDETERMINATE")
  expect_identical(sector_results_check(bt(unit_state = c(rep("reported", 9L), "not_reported"), results_status_missing = c(rep(0L, 9L), NA)), 10L)$outcome, "INDETERMINATE")
  expect_identical(sector_results_check(bt(), 11L)$outcome, "INDETERMINATE") # a unit is missing from the table
  both <- bt(results_search_missing = c(NA, rep(0L, 9L)), results_status_duplicate = c(0L, 1L, rep(0L, 8L)))
  expect_identical(sector_results_check(both, 10L)$outcome, "FAIL")
  expect_identical(sector_results_check(bt()[0L, ], 10L)$outcome, "INDETERMINATE")
  # the informational counts do not decide: a unit with no usable star has zeros there
  expect_identical(sector_results_check(bt(results_n_usable = 0L, results_n_searched = 0L), 10L)$outcome, "PASS")
})

test_that("the chunk reading holds the results part for a table that carries the counts, and stays seven parts for a table that does not (stage 1 as recorded)", {
  old <- sector_chunk_results(tab(), 1:4, BASE, vc())
  expect_identical(names(old), c("item6_mast", "item4_commits", "item7_nix_start", "item8_job_seconds", "memory", "completeness", "search_errors"))
  new <- sector_chunk_results(bt(), 1:10, list(fetch_seconds = 410, job_seconds = 1136), vc())
  expect_identical(names(new), c(names(old), "results"))
  expect_identical(new$results$outcome, "PASS")
  bad <- sector_chunk_reading(bt(results_rows_mismatch = c(2L, rep(0L, 9L))), 1:10, list(fetch_seconds = 410, job_seconds = 1136), vc())
  expect_identical(bad$outcome, "FAIL")
  expect_match(bad$reason_class, "results", fixed = TRUE)
  expect_identical(sector_chunk_reading(tab(), 1:4, BASE, vc())$parts$part, names(old)) # the old reading is untouched
})

test_that("item 4 size from the current layers: the rate comes only from copies stored with them; with none the rule is INDETERMINATE unless the known part is over", {
  sz2 <- function(rate, cfg = vc(), stars_left = 1e5, ...) {
    sector_item4_size(1e9, 1e4, 40, stars_left, 400, 0, 0, 5e9, cfg, rate = rate, ...)
  }
  ok <- sz2(list(bytes = 2e8, stars = 4000, shards = 16))
  expect_identical(ok$outcome, "PASS")
  expect_equal(ok$total_bytes, 1e9 + 2e8 / 4000 * 1e5 + 5e9) # the rate of the current layers, not accepted_bytes / accepted_stars
  expect_equal(ok$total_bytes, size(accepted_bytes = 1e9, accepted_stars = 1e4)$total_bytes - 1e5 * (1e9 / 1e4) + 1e5 * (2e8 / 4000))
  none <- sz2(list(bytes = 0, stars = 0, shards = 0))
  expect_identical(none$outcome, "INDETERMINATE")
  expect_match(none$reason_class, "bytes_per_star_unknown", fixed = TRUE)
  expect_identical(sz2(NULL)$total_bytes, size()$total_bytes) # no rate argument: the old rule
  over <- sz2(list(bytes = 0, stars = 0, shards = 0), stars_left = 1e5, cfg = vc(sector_hf_free_private_gb = 5))
  expect_identical(over$outcome, "FAIL") # the known part (1e9 + 5e9) is over 5 GB
  nothing_left <- sector_item4_size(1e9, 1e4, 40, 0, 0, 0, 0, 5e9, vc(), rate = list(bytes = 0, stars = 0, shards = 0))
  expect_identical(nothing_left$outcome, "PASS") # no stars left: no rate needed
  repeat_rate <- sector_item4_size(1e9, 1e4, 40, 1e5, 400, 0, 0.1, 5e9, vc(), rate = list(bytes = 2e8, stars = 4000, shards = 16))
  expect_equal(repeat_rate$total_bytes, ok$total_bytes + 0.1 * (2e8 / 16) * 400) # repeats use the current layers' bytes per shard
})

# ---- review round: re-runs, the runner jobs of two labels, the start-up without the wait, a unit the fill could not decide ----------------
# A unit that crashed in a first run has a row of unknowns (not reported); the re-run of that unit under a new label has its own row.
crashed_first <- function(units = 10L, bad = units) {
  d <- bt(units)
  at <- which(d$job %in% bad)
  d$unit_state[at] <- "not_reported"
  for (nm in c("n_stars", "n_ok", "n_usable", "rows_kept", "bytes", "fetch_seconds", "write_seconds", "search_seconds", "n_search_ok", "n_search_error",
               "upload_status", "upload_seconds", "verify_seconds", "readback_state", "readback_seconds", "upload_bytes", "layers",
               paste0("results_", SECTOR_RESULT_COUNTS))) {
    d[[nm]][at] <- NA
  }
  d
}
rerun_of <- function(unit, ...) {
  d <- bt(1L, batch = 1L, first = unit, ...)
  d$label <- "a2"
  d$readback_finished_utc <- "2026-12-31T10:22:00Z"
  d
}

test_that("the results rule judges the accepted attempt of each unit: a unit that crashed and was run again alone is cured, the first attempt stays on record", {
  first <- crashed_first()
  expect_identical(sector_results_check(first, 10L)$outcome, "INDETERMINATE") # the first run alone: unit 10 did not report
  both <- rbind(first, rerun_of(10L))
  expect_identical(nrow(both), 11L) # the earlier attempt is still a row of the table
  r <- sector_results_check(both, 10L)
  expect_identical(r$outcome, "PASS", info = r$reason_class)
  # a first attempt with a failing count that was uploaded and read back, cured by a later clean attempt
  bad_first <- bt(results_rows_mismatch = c(rep(0L, 9L), 3L))
  expect_identical(sector_results_check(bad_first, 10L)$outcome, "FAIL")
  expect_identical(sector_results_check(rbind(bad_first, rerun_of(10L)), 10L)$outcome, "PASS")
  # the accepted attempt is the newest one that passed: a later attempt that fails its counts is the one judged
  worse <- rerun_of(10L, results_rows_mismatch = 2L)
  expect_identical(sector_results_check(rbind(bt(), worse), 10L)$outcome, "FAIL")
  # a unit with no accepted attempt is still undecided or failed, never passed
  nothing <- rerun_of(10L)
  nothing$unit_state <- "not_reported"
  nothing$results_status_missing <- NA
  expect_identical(sector_results_check(rbind(first, nothing), 10L)$outcome, "INDETERMINATE")
  failed_up <- bt(upload_status = c(rep("uploaded", 9L), "upload_failed"), readback_state = c(rep("PASS", 9L), NA), results_rows_mismatch = c(rep(0L, 9L), 4L))
  expect_identical(sector_results_check(failed_up, 10L)$outcome, "FAIL")
  # a table with no re-run is read as before
  expect_identical(sector_results_check(bt(), 10L)$outcome, "PASS")
})

test_that("the runner jobs are grouped by label and runner job: two labels that each have a batch 1 are two jobs with their own seconds", {
  a <- bt(10L, batch = 1L, setup = 100)
  b <- bt(10L, batch = 1L, first = 11L, setup = 200, queue_seconds = 9)
  b$label <- "a2"
  r <- sector_runner_jobs(rbind(a, b))
  expect_identical(nrow(r), 2L)
  expect_identical(r$runner_job, c("batch 1", "batch 1"))
  expect_identical(r$label, c("a1", "a2"))
  expect_equal(r$job_seconds, c(10610, 10710))
  expect_equal(r$startup_seconds, c(63, 69)) # the re-run's own start-up is not lost
  expect_equal(r$n_units, c(10L, 10L))
  expect_equal(sector_runner_jobs(a)$job_seconds, 10610) # a single label gives what it gave
})

test_that("items 7 and 8 read a chunk whose crashed unit was run again: the first run's job counts the units it did report, and neither item is left unknown", {
  both <- rbind(crashed_first(), rerun_of(10L))
  r7 <- sector_item7_gate(both, vc())
  expect_identical(r7$outcome, "PASS", info = r7$reason_class)
  r8 <- sector_item8(both, 1061, vc())
  expect_false(identical(r8$outcome, "INDETERMINATE") && identical(r8$reason_class, "job_seconds_missing"))
  expect_equal(sector_runner_jobs(both)$job_seconds[1L], 100 + 9 * 1051) # the nine units the first run reported
  expect_identical(sector_item7_gate(crashed_first(), vc())$outcome, "INDETERMINATE") # without the re-run it stays unknown
  # a unit that is not in any runner job (a log no one could read) is its own unknown job, never a zero
  gap <- both
  gap$runner_job[1L] <- NA
  expect_true(anyNA(sector_runner_jobs(gap)$job_seconds))
})

test_that("the start-up without the wait is the median over runner jobs, against the median job: the start-up is paid once for ten units", {
  r <- sector_runner_jobs(bt())
  expect_equal(r$startup_no_wait_seconds, 60) # restore 40 + build 20, no queue
  nw <- sector_item7_without_wait(bt())
  expect_equal(nw$seconds, 60)
  expect_equal(nw$share, 60 / 10610) # not 60 / 1051, the seconds of one unit
  old <- sector_item7_without_wait(tab())
  expect_equal(old$seconds, 60)
  expect_equal(old$share, 60 / 1136) # old one-unit tables give what they gave
  expect_true(is.na(sector_item7_without_wait(bt(batch_setup_seconds = NA_real_))$share))
})

test_that("a unit the fill could not decide (a star fetched again was not ok) makes the results rule INDETERMINATE with its own reason; a FAIL elsewhere outranks it", {
  d <- bt(fill_state = c(rep("ok", 9L), "indeterminate"), results_status_missing = c(rep(0L, 9L), NA), unit_state = "reported")
  for (k in setdiff(SECTOR_RESULT_COUNTS, "status_missing")) d[[paste0("results_", k)]][10L] <- NA
  r <- sector_results_check(d, 10L)
  expect_identical(r$outcome, "INDETERMINATE")
  expect_match(r$reason_class, "refetch_not_ok", fixed = TRUE)
  d$results_rows_mismatch[2L] <- 1L
  expect_identical(sector_results_check(d, 10L)$outcome, "FAIL")
  ok <- bt(fill_state = "ok")
  expect_identical(sector_results_check(ok, 10L)$outcome, "PASS")
})

test_that("item 4 size accepts extra reasons it could not decide, and a known part over the bound still outranks them", {
  base <- sector_item4_size(1e9, 1e4, 40, 1e5, 400, 0, 0, 5e9, vc(), rate = list(bytes = 2e8, stars = 4000, shards = 16))
  expect_identical(base$outcome, "PASS")
  x <- sector_item4_size(1e9, 1e4, 40, 1e5, 400, 0, 0, 5e9, vc(), rate = list(bytes = 2e8, stars = 4000, shards = 16), extra_unsure = "earlier_chunk_not_recorded")
  expect_identical(x$outcome, "INDETERMINATE")
  expect_match(x$reason_class, "earlier_chunk_not_recorded", fixed = TRUE)
  expect_equal(x$lower_bound_bytes, base$lower_bound_bytes)
  expect_true(is.na(x$total_bytes)) # the total is not known while a part is not
  over <- sector_item4_size(1e9, 1e4, 40, 1e5, 400, 0, 0, 5e9, vc(sector_hf_free_private_gb = 5), rate = list(bytes = 2e8, stars = 4000, shards = 16),
                            extra_unsure = "earlier_chunk_not_recorded")
  expect_identical(over$outcome, "FAIL")
})

# ---- last review round: item 8's two reported figures come from the accepted attempts, as its ratio does ----------------------------------
test_that("item 8 reports the stars searched per job and the search seconds per star from the accepted attempts: a crashed first attempt does not make them unknown", {
  both <- rbind(crashed_first(), rerun_of(10L)) # the first attempt of unit 10 has no counts and no seconds; its re-run is the accepted attempt
  r <- sector_item8(both, 1061, vc())
  expect_equal(r$reported$stars_searched_per_job, 200)
  expect_equal(r$reported$search_seconds_per_star, 600 / 200)
  # every unit failed its upload in the first run and was run again under a new label: the figures are the re-run's, not a median over both
  first <- bt(upload_status = "upload_failed", readback_state = NA, n_search_ok = 10L, search_seconds = 50)
  again <- bt()
  again$label <- "a2"
  again$readback_finished_utc <- "2026-12-31T10:22:00Z"
  r2 <- sector_item8(rbind(first, again), 1061, vc())
  expect_equal(r2$reported$stars_searched_per_job, 200)
  expect_equal(r2$reported$search_seconds_per_star, 600 / 200)
  # an old table of one-unit jobs gives what it gave
  old <- sector_item8(tab(), 1136, vc())
  expect_equal(old$reported$stars_searched_per_job, 200)
  expect_equal(old$reported$search_seconds_per_star, 3)
})

# ---- review 18928: the search accounting of a table of batches reads each unit's accepted attempt ----------------------------------------
test_that("search accounting of a table of batches reads each unit's accepted attempt: a first attempt that never uploaded is cured by its re-run", {
  # the first attempt has a compute line but its upload failed, so it has no results line: results_n_searched is unknown
  first <- bt(1L, upload_status = "upload_failed", readback_state = NA, results_n_searched = NA_integer_)
  again <- rerun_of(1L)
  expect_identical(outcome(sector_search_accounting(rbind(first, again), 1L)), "PASS")
  # a unit with no accepted attempt and unknown counts stays INDETERMINATE
  expect_identical(outcome(sector_search_accounting(first, 1L)), "INDETERMINATE")
  # a real mismatch in the accepted attempt stays FAIL, also beside a first attempt with unknown counts
  expect_identical(outcome(sector_search_accounting(rbind(first, rerun_of(1L, results_n_searched = 199L)), 1L)), "FAIL")
  # a mismatch in an attempt that was not accepted is cured with it
  bad_first <- bt(1L, upload_status = "upload_failed", readback_state = NA, results_n_searched = 150L)
  expect_identical(outcome(sector_search_accounting(rbind(bad_first, again), 1L)), "PASS")
})

# ---- plan 0054: the readings table (item 3 by five rounds), and item 1 by starts and rounds -----------------------------------------------
# The readings table is made by rd_rows(), rd_struct() and rd_table() of helper-sector.R (the shared format, made-up values).

test_that("the five rounds of a reading: PASS only if all five are under the target; any round at or over it, or a failed read, is FAIL; otherwise INDETERMINATE", {
  tgt <- CONFIG_SECTOR$sector_index_read_target_s
  five <- function(...) sector_index_five_rounds(rd_rows(...), vc())
  expect_identical(outcome(five()), "PASS")
  expect_identical(outcome(five(seconds = c(0.4, 0.4, 0.4, 0.4, tgt - 0.001))), "PASS")
  at <- five(seconds = c(0.4, 0.4, 0.4, 0.4, tgt)) # exactly the target is not under it
  expect_identical(at$outcome, "FAIL")
  expect_identical(at$reason_class, "index_read_over_target")
  # a read that errors while the Hub answered, and a count that is not the star's: failed reads
  expect_identical(outcome(five(seconds = c(0.4, NA, 0.4, 0.4, 0.4), state = c("read", "read_error", rep("read", 3L)))), "FAIL")
  few <- five(n_points = c(100, 100, 99, 100, 100)) # the reader returned one row too few in one round
  expect_identical(few$outcome, "FAIL")
  expect_identical(few$reason_class, "index_points_mismatch")
  expect_identical(outcome(five(n_points = c(100, 100, 101, 100, 100))), "FAIL") # one too many is a mismatch as well
  # a Hub that could not be reached, or answered 429, in one round of five: not decided
  for (st in c("hub_unreachable", "hub_429", "not_built")) {
    r <- five(seconds = c(0.4, NA, 0.4, 0.4, 0.4), state = c("read", st, rep("read", 3L)))
    expect_identical(r$outcome, "INDETERMINATE", info = st)
    expect_identical(r$reason_class, paste0("index_", st), info = st)
  }
  # exactly the target in one round FAILs even beside an unreachable round: FAIL outranks INDETERMINATE
  both <- five(seconds = c(tgt, NA, 0.4, 0.4, 0.4), state = c("read", "hub_unreachable", rep("read", 3L)))
  expect_identical(both$outcome, "FAIL")
  expect_identical(five(seconds = c(tgt, NA, 0.4, 0.4, 0.4), state = c("read", "hub_429", rep("read", 3L)))$outcome, "FAIL")
  # a read with no count to compare is not a pass
  expect_identical(outcome(five(n_points = c(100, NA, 100, 100, 100))), "INDETERMINATE")
  expect_identical(outcome(five(seconds = c(0.4, NA, 0.4, 0.4, 0.4))), "INDETERMINATE") # a read with no time
})

test_that("fewer or more than five rounds, or a round numbered twice, is INDETERMINATE; a round over the target still FAILs", {
  r5 <- rd_rows()
  four <- sector_index_five_rounds(r5[1:4, ], vc())
  expect_identical(four$outcome, "INDETERMINATE")
  expect_identical(four$reason_class, "rounds_not_five")
  six <- rbind(r5, transform(r5[1L, ], round = 6L))
  expect_identical(outcome(sector_index_five_rounds(six, vc())), "INDETERMINATE")
  twice <- r5
  twice$round[5L] <- 4L
  expect_identical(outcome(sector_index_five_rounds(twice, vc())), "INDETERMINATE")
  slow4 <- r5[1:4, ]
  slow4$seconds[2L] <- 5
  expect_identical(outcome(sector_index_five_rounds(slow4, vc())), "FAIL") # a measured failure is not hidden by a missing round
  expect_identical(outcome(sector_index_five_rounds(r5[0L, ], vc())), "INDETERMINATE")
  expect_identical(outcome(sector_index_five_rounds(data.frame(x = 1), vc())), "INDETERMINATE") # not a readings table
})

test_that("the number of rounds is the setting sector_index_rounds, passed through cfg: it has no second home", {
  expect_false(exists("SECTOR_INDEX_ROUNDS")) # the setting is the one home
  expect_identical(CONFIG_SECTOR$sector_index_rounds, 5L)
  three <- rd_rows(seconds = rep(0.4, 3L), state = rep("read", 3L), n_points = rep(100, 3L), n_expected = rep(100, 3L))
  expect_identical(outcome(sector_index_five_rounds(three, vc(sector_index_rounds = 3L))), "PASS")
  expect_identical(sector_index_five_rounds(three, vc())$reason_class, "rounds_not_five") # five are asked for by the setting as it is
  expect_identical(outcome(sector_index_five_rounds(rd_rows(), vc(sector_index_rounds = 3L))), "INDETERMINATE")
})

test_that("when all ten rounds were read they must be of ten different units: a unit twice is INDETERMINATE with a reason of its own, a measured FAIL still wins", {
  same <- rbind(rd_rows("index"), transform(rd_rows("size_test"), unit = rd_rows("index")$unit))
  j <- sector_judge_readings(rbind(same, rd_struct()), "one_camera", vc())
  expect_identical(c(j$index$outcome, j$size_test$outcome), rep("INDETERMINATE", 2L))
  expect_match(j$index$reason_class, "readings_units_not_distinct", fixed = TRUE)
  expect_match(j$size_test$reason_class, "readings_units_not_distinct", fixed = TRUE)
  expect_identical(sector_judge_readings(rbind(rd_table()), "one_camera", vc())$index$outcome, "PASS") # ten different units
  # one round was not read: the rule asks nothing of the units
  not_all <- same
  not_all$state[2L] <- "hub_429"
  not_all$seconds[2L] <- NA_real_
  j2 <- sector_judge_readings(rbind(not_all, rd_struct()), "one_camera", vc())
  expect_false(grepl("readings_units_not_distinct", j2$index$reason_class, fixed = TRUE))
  expect_identical(j2$index$outcome, "INDETERMINATE") # the 429
  # a unit that is not recorded on a round that was read is not a different unit
  blank <- rbind(rd_rows("index"), rd_rows("size_test"))
  blank$unit[3L] <- NA_integer_
  expect_match(sector_judge_readings(rbind(blank, rd_struct()), "one_camera", vc())$index$reason_class, "readings_units_not_distinct", fixed = TRUE)
  # a round at the target is a FAIL whatever the units are
  slow <- same
  slow$seconds[1L] <- CONFIG_SECTOR$sector_index_read_target_s
  expect_identical(sector_judge_readings(rbind(slow, rd_struct()), "one_camera", vc())$index$outcome, "FAIL")
})

test_that("the readings table is judged: reading 1, reading 2 and the structure rows; the structure rows give the structural outcome", {
  j <- sector_judge_readings(rd_table(), "one_camera", vc())
  expect_identical(c(j$structural$outcome, j$index$outcome, j$size_test$outcome), rep("PASS", 3L))
  i3 <- sector_item3("one_camera", j$structural, j$index, j$size_test, stages = CONFIG_SECTOR$sector_stage_keys)
  expect_identical(i3$outcome, "PARTIAL") # never a PASS at this gate
  slow <- rbind(rd_rows("index"), rd_rows("size_test", seconds = c(0.4, 0.4, 3, 0.4, 0.4)), rd_struct())
  expect_identical(sector_judge_readings(slow, "one_camera", vc())$size_test$outcome, "FAIL")
  expect_identical(sector_item3("one_camera", sector_judge_readings(slow, "one_camera", vc())$structural,
                                sector_judge_readings(slow, "one_camera", vc())$index, sector_judge_readings(slow, "one_camera", vc())$size_test,
                                stages = CONFIG_SECTOR$sector_stage_keys)$outcome, "FAIL")
  bad <- sector_judge_readings(rbind(rd_rows("index"), rd_rows("size_test"), rd_struct(c(inside_prefix = "PASS", unique_paths = "FAIL", one_accepted_copy = "PASS", folder_entries = "PASS"))), "one_camera", vc())
  expect_identical(bad$structural$outcome, "FAIL")
  expect_match(bad$structural$reason_class, "unique_paths", fixed = TRUE)
  unsure <- sector_judge_readings(rbind(rd_rows("index"), rd_rows("size_test"), rd_struct(c(inside_prefix = "PASS", unique_paths = "PASS", one_accepted_copy = "PASS", folder_entries = "INDETERMINATE"))), "one_camera", vc())
  expect_identical(unsure$structural$outcome, "INDETERMINATE")
  # FAIL outranks INDETERMINATE among the structure checks
  both <- sector_judge_readings(rbind(rd_rows("index"), rd_rows("size_test"), rd_struct(c(inside_prefix = "FAIL", unique_paths = "PASS", one_accepted_copy = "PASS", folder_entries = "INDETERMINATE"))), "one_camera", vc())
  expect_identical(both$structural$outcome, "FAIL")
  # a check that has no row, or two rows, or a value that is not an outcome, is not a pass
  missing <- sector_judge_readings(rbind(rd_rows("index"), rd_rows("size_test"), rd_struct()[-4L, ]), "one_camera", vc())
  expect_identical(missing$structural$outcome, "INDETERMINATE")
  twice <- sector_judge_readings(rbind(rd_rows("index"), rd_rows("size_test"), rd_struct(), rd_struct()[1L, ]), "one_camera", vc())
  expect_identical(twice$structural$outcome, "INDETERMINATE")
  odd <- rd_struct()
  odd$value[2L] <- "OK"
  expect_identical(sector_judge_readings(rbind(rd_rows("index"), rd_rows("size_test"), odd), "one_camera", vc())$structural$outcome, "INDETERMINATE")
  # a reading that has no rows at all was not made
  none <- sector_judge_readings(rbind(rd_rows("index"), rd_struct()), "one_camera", vc())
  expect_identical(none$size_test$outcome, "INDETERMINATE")
  expect_identical(none$index$outcome, "PASS")
  # rows of another stage are not this stage's
  other <- sector_judge_readings(rbind(rd_rows("index", stage = "one_detector"), rd_rows("size_test", stage = "one_detector"), rd_struct(stage = "one_detector")), "one_camera", vc())
  expect_identical(c(other$structural$outcome, other$index$outcome, other$size_test$outcome), rep("INDETERMINATE", 3L))
  expect_identical(sector_judge_readings(rd_table(), "one_camera", vc())$index$outcome, "PASS")
})

test_that("a readings table that is absent or not in the shared format is INDETERMINATE for every reading, with a reason class of its own", {
  none <- sector_judge_readings(NULL, "one_camera", vc())
  expect_identical(c(none$structural$outcome, none$index$outcome, none$size_test$outcome), rep("INDETERMINATE", 3L))
  expect_identical(none$index$reason_class, "readings_not_recorded")
  odd <- sector_judge_readings(rd_table()[, c("stage", "reading", "round")], "one_camera", vc())
  expect_identical(odd$index$outcome, "INDETERMINATE")
  expect_identical(odd$index$reason_class, "readings_unreadable")
  badstate <- rd_table()
  badstate$state[1L] <- "whatever"
  r <- sector_judge_readings(badstate, "one_camera", vc())
  expect_identical(r$index$outcome, "INDETERMINATE") # an unknown state is not decided, and no error stops the closing
})

# ---- item 1: the runner jobs of the first runs ------------------------------------------------------------------------------------------
# Times of a table row that are all later than bt()'s own (which are 2026-12-30): a re-run label.
later <- function(...) {
  bt(..., started_utc = "2026-12-31T10:00:00Z", finished_utc = "2026-12-31T10:20:00Z", upload_finished_utc = "2026-12-31T10:21:00Z",
     readback_finished_utc = "2026-12-31T10:22:00Z")
}
# Three full first runs of ten units (10,610 s, 10,710 s and 10,810 s of job, 60 s of start-up each) and a short last job of four units.
first_runs <- function() {
  rbind(bt(10L, 1L, 1L, 100, label = "c1"), bt(10L, 2L, 11L, 200, label = "c1"), bt(10L, 3L, 21L, 300, label = "c1"), bt(4L, 4L, 31L, 100, label = "c1"))
}
# Re-runs under a later label: unit 15 alone (it is in the first run's batch 2) and a full job of units 21 to 30 with far fewer seconds.
reruns <- function() rbind(later(1L, 1L, 15L, 50, label = "c2"), later(10L, 2L, 21L, 10, label = "c2"))

test_that("the runner jobs of a table can be read without judging: a unit that was run again still counts in the job that first ran it", {
  all <- rbind(first_runs(), reruns())
  judged <- sector_runner_jobs(all)
  whole <- sector_runner_jobs(all, judged = FALSE)
  expect_equal(whole$job_seconds[1:3], c(10610, 10710, 10810)) # unit 15 and units 21 to 30 stay in their first jobs
  expect_identical(whole$n_units[1:3], c(10L, 10L, 10L))
  expect_equal(judged$job_seconds[2L], 200 + 9 * 1051) # judged: unit 15's seconds are the re-run's and leave the first job
  expect_identical(judged$n_units[2L], 9L)
  expect_identical(nrow(whole), 6L) # c1: four jobs, c2: two
  expect_identical(sector_runner_jobs(first_runs())$job_seconds, sector_runner_jobs(first_runs(), judged = FALSE)$job_seconds) # no re-run: the same
})

test_that("the first runs of full runner jobs: a re-run label's jobs and a short last job are left out, and how a first run is known is the first label of its units, by time", {
  j <- sector_first_run_jobs(rbind(first_runs(), reruns()), 10L)
  expect_identical(j$label, c("c1", "c1", "c1", "c1", "c2", "c2"))
  expect_identical(j$first, c(TRUE, TRUE, TRUE, TRUE, FALSE, FALSE))
  expect_identical(j$full, c(TRUE, TRUE, TRUE, FALSE, FALSE, TRUE)) # the short job has four units; a re-run of ten units is full and not first
  r <- sector_item1_round_seconds(rbind(first_runs(), reruns()), 10L)
  expect_identical(r$reason_class, "ok")
  expect_identical(r$n_jobs, 3L)
  # (10,610 + 63), (10,710 + 63) and (10,810 + 63): the median job plus its start-up of 63 s (wait 3, restore 40, build 20; plan 0053 item 7:
  # the start-up includes the wait in the queue)
  expect_equal(r$seconds, 10773)
  expect_equal(sector_item1_round_seconds(first_runs(), 10L)$seconds, 10773) # the re-runs and the short job do not move it
  expect_equal(sector_item1_round_seconds(first_runs()[1:20, ], 10L)$seconds, (10673 + 10773) / 2) # two jobs: the mean of the two middle ones
  # read as the judged rows (the re-run units dropped from their first jobs) the second job would have had 9 units: 9,659 + 63 = 9,722 s
  expect_equal(sector_runner_jobs(rbind(first_runs(), reruns()))$job_seconds[2L] + 63, 9722)
})

test_that("item 1's round includes the wait for a runner in the start-up, and a wait that is not recorded leaves it undecided", {
  # one full job of ten units: 10,610 s of job; wait 300 + restore 40 + build 20 = 360 s of start-up
  waited <- bt(10L, 1L, 1L, 100, label = "c1", queue_seconds = 300)
  expect_equal(sector_item1_round_seconds(waited, 10L)$seconds, 10610 + 360)
  expect_false(isTRUE(all.equal(sector_item1_round_seconds(waited, 10L)$seconds, 10610 + 60))) # not the start-up without the wait
  # no queue time recorded: the start-up is not known, so the round is not decided
  unknown <- sector_item1_round_seconds(bt(10L, 1L, 1L, 100, label = "c1", queue_seconds = NA_real_), 10L)
  expect_true(is.na(unknown$seconds))
  expect_identical(unknown$reason_class, "startup_not_recorded")
})

test_that("item 1's median job is INDETERMINATE, with a reason of its own, when a full first job has no known seconds or start-up, no first run is known, or there is none", {
  expect_identical(sector_item1_round_seconds(bt(10L, 1L, 1L, 100, label = "c1", search_seconds = c(NA, rep(600, 9L))), 10L)$reason_class, "job_seconds_missing")
  expect_identical(sector_item1_round_seconds(bt(10L, 1L, 1L, 100, label = "c1", restore_seconds = NA_real_), 10L)$reason_class, "startup_not_recorded")
  expect_identical(sector_item1_round_seconds(bt(4L, 1L, 1L, 100, label = "c1"), 10L)$reason_class, "no_full_first_job") # only a short job
  expect_identical(sector_item1_round_seconds(tab(), 10L)$reason_class, "not_batch_table") # a table of one-unit jobs has no runner jobs of several units
  expect_identical(sector_item1_round_seconds(NULL, 10L)$reason_class, "not_batch_table")
  # the order of two labels that have no time is not known: a tie is not an order, and a missing time is not an early one
  a <- bt(10L, 1L, 1L, 100, label = "c1")
  tie <- rbind(a, bt(10L, 1L, 1L, 100, label = "c2"))
  expect_identical(sector_item1_round_seconds(tie, 10L)$reason_class, "first_run_not_known")
  blank <- rbind(a, bt(10L, 1L, 1L, 100, label = "c2", started_utc = NA, finished_utc = NA, upload_finished_utc = NA, readback_finished_utc = NA))
  expect_identical(sector_item1_round_seconds(blank, 10L)$reason_class, "first_run_not_known")
  expect_true(is.na(sector_item1_round_seconds(blank, 10L)$seconds))
  # the same two labels with their times known (c2 later) have a first run
  expect_identical(sector_item1_round_seconds(rbind(a, later(10L, 1L, 1L, 100, label = "c2")), 10L)$reason_class, "ok")
  # a failed attempt's unknown seconds stay in the first job: the reading cannot be decided, not made smaller
  crashed <- rbind(crashed_first(), rerun_of(10L))
  crashed$label[crashed$label == "a1"] <- "c1"
  crashed$label[crashed$label == "a2"] <- "c2"
  crashed$runner_job[crashed$label == "c2"] <- "batch 2"
  crashed[crashed$label == "c2", c("started_utc", "finished_utc", "upload_finished_utc")] <- "2026-12-31T10:00:00Z"
  expect_identical(sector_item1_round_seconds(crashed, 10L)$reason_class, "job_seconds_missing")
})

test_that("the starts of item 1 are the chunks of the job list over all three stages, each with its runner jobs", {
  jl <- data.frame(stage = rep(c("a", "b"), c(110L, 25L)), chunk = c(rep(1L, 100L), rep(2L, 10L), rep(1L, 25L)))
  s <- sector_item1_starts(jl, 10L)
  expect_identical(s$stage, c("a", "a", "b"))
  expect_identical(s$units, c(100L, 10L, 25L))
  expect_identical(s$runner_jobs, c(10L, 1L, 3L)) # ceiling(25 / 10) = 3: a short last job
  # the real job list, cut as the recorder cuts it: stages of 110, 436 and 1,977 units in chunks of 80 (10 runner jobs of 8), as plan 0053 counts since 2026-12-30: 2 + 6 + 25 = 33 starts
  real <- sector_item1_starts(s1_jobs(max_jobs = CONFIG_SECTOR$sector_chunk_units), CONFIG_SECTOR$sector_shards_per_job)
  expect_identical(nrow(real), 33L)
  expect_identical(sum(real$units), nrow(s1_jobs()))
  expect_identical(as.vector(tapply(real$units, factor(real$stage, levels = CONFIG_SECTOR$sector_stage_keys), sum)), c(110L, 436L, 1977L))
  expect_identical(real$runner_jobs[1:2], c(10L, 4L)) # 80 units in 10 jobs of 8, then 30 units in ceiling(30 / 8) = 4 jobs
  expect_error(sector_item1_starts(data.frame(x = 1), 10L), "stage")
})

test_that("the hours the starts of stage 2 took: from the first job's start to the last job's end, summed over the starts, from public time columns only", {
  a <- bt(2L, 1L, 1L, 100, label = "c1") # starts 10:00:00 and ends 10:22:00
  b <- bt(2L, 2L, 3L, 100, label = "c1", started_utc = "2026-12-30T10:05:00Z", finished_utc = "2026-12-30T10:38:00Z",
          upload_finished_utc = "2026-12-30T10:39:00Z", readback_finished_utc = "2026-12-30T10:40:00Z")
  d <- later(1L, 1L, 7L, 100, label = "c2")
  # a job starts its units 100 s of setup and 63 s of start-up (wait 3, restore 40, build 20) after it was created
  # c1: first job created 09:57:17, last job ended 10:40:00 = 2,563 s; c2: 10:00:00 - 163 s to 10:22:00 = 1,483 s
  s <- sector_start_spans(rbind(a, b, d))
  expect_equal(s$hours, (2563 + 1483) / 3600)
  expect_identical(s$basis, "started_utc")
  # no start time: the job's own seconds and start-up give it, counted back from its end: 100 + 2 x 1,051 + 63 = 2,265 s
  nostart <- sector_start_spans(bt(2L, 1L, 1L, 100, label = "c1", started_utc = NA))
  expect_equal(nostart$hours, 2265 / 3600)
  expect_identical(nostart$basis, "job_seconds")
  # neither start nor seconds: the earliest time the table holds (10:20:00 to 10:22:00), which is later than the start, and it is named
  least <- sector_start_spans(bt(2L, 1L, 1L, 100, label = "c1", started_utc = NA, search_seconds = NA_real_))
  expect_equal(least$hours, 120 / 3600)
  expect_identical(least$basis, "first_time")
  expect_identical(sector_start_spans(rbind(a, bt(2L, 1L, 1L, 100, label = "c3", started_utc = NA, search_seconds = NA_real_)))$basis, "first_time") # the least exact one named
  # no time at all: not known
  blank <- bt(2L, 1L, 1L, 100, label = "c1", started_utc = NA, finished_utc = NA, upload_finished_utc = NA, readback_finished_utc = NA)
  expect_true(is.na(sector_start_spans(blank)$hours))
  expect_true(is.na(sector_start_spans(tab())$hours)) # a table of one-unit jobs has no runner job
})
