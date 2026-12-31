# Step 1 of plan 0049 (GitHub #85): the sector job list, the layout and its guard. Offline; nothing is fetched, uploaded or
# started. The plan's own figures (2,523 shards, 110 / 546 / 1,977, the chunks of 256 and 180, the number of dispatches) are read
# back from the plan text, so each is typed once, in the plan.
testthat::local_edition(3)

# ---- the job list reproduces the plan's figures ------------------------------------------------------------------------------
test_that("the job list reproduces the plan's shard counts, read from the plan text", {
  jobs <- s1_jobs()
  total <- s1_num(s1_plan_grab("\\| shards in the sector \\([^)]*\\) \\| ([0-9,]+) \\|"))
  one_det <- s1_num(s1_plan_grab("\\| shards in the smallest detector \\([^)]*\\) \\| ([0-9,]+) \\|"))
  one_cam <- s1_num(s1_plan_grab("\\| shards in the smallest camera \\(camera [0-9]\\) \\| ([0-9,]+) \\|"))
  rest_c <- s1_num(s1_plan_grab("Stage C: the other ([0-9,]+) shards"))
  rest_b <- s1_num(s1_plan_grab("stage B ([0-9,]+) new shards [0-9]+ chunks"))
  expect_equal(nrow(jobs), total)
  expect_equal(sum(jobs$stage == "one_detector"), one_det)
  expect_equal(sum(jobs$stage %in% c("one_detector", "one_camera")), one_cam) # the plan's 546 includes the one-detector stage
  expect_equal(sum(jobs$stage == "one_camera"), rest_b)
  expect_equal(sum(jobs$stage == "rest_of_sector"), rest_c)
  expect_equal(sum(jobs$stage == "rest_of_sector"), total - one_cam)
  # the same figure by the plan's own formula over the committed table
  expect_equal(nrow(jobs), sum(ceiling(s1_selection()$n_stars / CONFIG_CCD_FULL$shard_size)))
  expect_equal(nrow(jobs), pilot_sector_shards(s1_selection(), CONFIG_CCD_FULL$shard_size))
})

test_that("the one-detector stage is the smallest detector by n_stars and is chosen by rank, not by name (the plan says camera 3, CCD 2)", {
  want <- s1_plan_grab("ties broken by the label in the selection table: camera ([0-9]+), CCD ([0-9]+), ([0-9,]+) stars, ([0-9]+) shards")
  jobs <- s1_jobs()
  a <- unique(jobs[jobs$stage == "one_detector", c("camera", "ccd", "detector")])
  expect_identical(nrow(a), 1L)
  expect_equal(c(a$camera, a$ccd), as.numeric(want[1:2]))
  expect_equal(s1_selection()$n_stars[s1_selection()$label == a$detector], s1_num(want[3]))
  expect_equal(sum(jobs$stage == "one_detector"), s1_num(want[4]))
  # the stage follows the table, not a typed label: a made-up table with another smallest detector moves the one-detector stage
  sel <- s1_selection()
  sel$n_stars[sel$label == "1-1"] <- 10L
  moved <- sector_job_list(sel, CONFIG_CCD_FULL$shard_size, CONFIG_SECTOR$sector_matrix_max_jobs, CONFIG_SECTOR$sector_stage_keys)
  expect_identical(unique(moved$detector[moved$stage == "one_detector"]), "1-1")
})

test_that("a tie in n_stars is broken by the label in the selection table", {
  sel <- data.frame(label = c("2-2", "1-4", "3-1"), camera = c(2L, 1L, 3L), ccd = c(2L, 4L, 1L), n_stars = c(100L, 100L, 500L),
                    stringsAsFactors = FALSE)
  j <- sector_job_list(sel, 250L, 256L, CONFIG_SECTOR$sector_stage_keys)
  expect_identical(unique(j$detector[j$stage == "one_detector"]), "1-4") # "1-4" sorts before "2-2"
  expect_identical(sector_detector_order(sel)$label, c("1-4", "2-2", "3-1"))
})

test_that("the one-camera stage is the rest of the smallest camera and the rest-of-sector stage is the rest of the sector", {
  jobs <- s1_jobs()
  sel <- s1_selection()
  cams <- tapply(sel$n_stars, sel$camera, sum)
  small <- as.integer(names(cams)[which.min(cams)])
  per_cam <- tapply(ceiling(sel$n_stars / CONFIG_CCD_FULL$shard_size), sel$camera, sum)
  want_cams <- s1_num(s1_plan_grab("\\(cameras 1, 2, 3, 4: ([0-9]+), ([0-9]+), ([0-9]+), ([0-9]+)\\)"))
  expect_equal(as.numeric(per_cam), want_cams)
  expect_true(all(jobs$camera[jobs$stage %in% c("one_detector", "one_camera")] == small))
  expect_false(any(jobs$camera[jobs$stage == "rest_of_sector"] == small))
  # the smallest camera's stars, read from the plan
  stars <- s1_num(s1_plan_grab("([0-9,]+) of [0-9,]+ stars \\(27,283"))
  expect_equal(unname(cams[as.character(small)]), stars)
})

test_that("the chunks reproduce the plan: the one-camera stage in two chunks of 256 and 180, the rest-of-sector stage in 8, and the number of dispatches", {
  jobs <- s1_jobs()
  b <- as.numeric(table(jobs$chunk[jobs$stage == "one_camera"]))
  want_b <- s1_num(s1_plan_grab("each its own dispatch with its own new label: ([0-9]+) and ([0-9]+) shards"))
  expect_equal(b, want_b)
  c_plan <- s1_num(s1_plan_grab("\\(([0-9]+) chunks: ([0-9]+) x ([0-9]+) \\+ ([0-9]+) = [0-9,]+\\)"))
  cc <- as.numeric(table(jobs$chunk[jobs$stage == "rest_of_sector"]))
  expect_equal(length(cc), c_plan[1L])
  expect_equal(cc, c(rep(c_plan[3L], c_plan[2L]), c_plan[4L]))
  expect_equal(sum(jobs$stage == "one_detector"), as.numeric(table(jobs$chunk[jobs$stage == "one_detector"])))
  stage_counts <- s1_num(s1_plan_grab("stage B [0-9,]+ new shards ([0-9]+) chunks, stage C [0-9,]+ shards ([0-9]+) chunks: ([0-9]+) in all"))
  expect_equal(nrow(sector_chunks(jobs)), stage_counts[3L])
  expect_equal(sector_dispatch_count(jobs), stage_counts[3L])
  expect_equal(stage_counts[1L], length(b))
  # the lower bound of the plan: one flat list needs ceiling(2,523 / 256) runs
  flat <- s1_num(s1_plan_grab("ceiling\\(([0-9,]+) / ([0-9]+)\\) = ([0-9]+)"))
  expect_equal(ceiling(nrow(jobs) / CONFIG_SECTOR$sector_matrix_max_jobs), flat[3L])
  expect_gte(sector_dispatch_count(jobs), flat[3L])
  # no chunk is over the matrix limit, and the limit is the plan's
  expect_equal(CONFIG_SECTOR$sector_matrix_max_jobs, s1_num(s1_plan_grab("at most ([0-9]+) jobs per workflow run")))
  expect_lte(max(table(paste(jobs$stage, jobs$chunk))), CONFIG_SECTOR$sector_matrix_max_jobs)
})

test_that("the configured stage keys are the owner's descriptive names, in order, and the job table's stage values are exactly those keys", {
  expect_identical(CONFIG_SECTOR$sector_stage_keys, c("one_detector", "one_camera", "rest_of_sector"))
  jobs <- s1_jobs()
  expect_identical(unique(jobs$stage), CONFIG_SECTOR$sector_stage_keys) # in the configured order, nothing else
  expect_setequal(jobs$stage, CONFIG_SECTOR$sector_stage_keys)
  expect_identical(unique(sector_chunks(jobs)$stage), CONFIG_SECTOR$sector_stage_keys)
})

test_that("no live sector file labels a stage or a gate by a letter (the names are the keys and the prose names)", {
  files <- c(list.files(file.path(project_root, "R"), pattern = "^sector_.*\\.R$", full.names = TRUE),
             # an explicit set: a bare "sector" match would pull in the unrelated sector-6 analysis scripts
             file.path(project_root, "scripts", c("sector_preflight.R", "sector_shard.R", "sector_cache_check.R",
                                                  "record_sector_step0.R", "read_sector_account_limit.R")),
             file.path(project_root, ".github", "workflows", "sector-run.yml"))
  expect_true(all(file.exists(files)))
  expect_gte(length(files), 6L) # the scan found the live files; an empty list would pass anything
  # "gate0" is kept as the recorded part name of plans/sector_step0_gate0.csv (a committed file whose rows are not rewritten);
  # the recorded text of plans/sector_step0_reads.csv rows is kept as committed (a test compares the code's rows with the file)
  keep <- c("gate0", "gate 0 does not use B", "judged at gates A, B and C against measured bytes", "judges the stage's own jobs at gate A)")
  pat <- "(?i)(stages?[ _-]?[abc]([^a-z]|$)|stages[ _-]?a[ _-]?(and|or|,)[ _-]?b|gates?[ _-]?[0abc]([^a-z0-9]|$)|stages_a_b|A, B or C|gates A, B and C)"
  for (f in files) {
    txt <- readLines(f, warn = FALSE)
    for (k in keep) txt <- gsub(k, "", txt, fixed = TRUE)
    hit <- grep(pat, txt, perl = TRUE, value = TRUE)
    expect_identical(hit, character(0), info = basename(f))
  }
  # the check can fail: a line that labels a stage by a letter is found
  expect_length(grep(pat, c("stage A needs the owner", "gate C is next", "the one-detector stage"), perl = TRUE), 2L)
})

test_that("jobs are numbered once, in the configured stage order, and every shard of every detector appears exactly once", {
  jobs <- s1_jobs()
  expect_identical(jobs$job, seq_len(nrow(jobs)))
  expect_identical(jobs$stage, jobs$stage[order(match(jobs$stage, c("one_detector", "one_camera", "rest_of_sector")), seq_len(nrow(jobs)))])
  expect_identical(anyDuplicated(paste(jobs$detector, jobs$shard)), 0L)
  per_det <- tapply(jobs$shard, jobs$detector, max)
  sel <- s1_selection()
  expect_equal(as.numeric(per_det[sel$label]), ceiling(sel$n_stars / CONFIG_CCD_FULL$shard_size))
  expect_match(unique(jobs$chunk_label), "^(one-detector|one-camera|rest-of-sector)-[0-9]+$")
  expect_true(all(vapply(unique(jobs$chunk_label), pilot_label_ok, logical(1)))) # a default chunk label passes the label rule
  r <- sector_job_row(jobs, 111L)
  expect_identical(r$job, 111L)
  expect_error(sector_job_row(jobs, nrow(jobs) + 1L), "job")
  expect_error(sector_job_row(jobs, NA_integer_), "job")
})

test_that("the job list refuses a selection table it cannot read, a shard size that is not a whole number, and a limit below one", {
  sel <- s1_selection()
  expect_error(sector_job_list(sel[, c("label", "camera")], 250L, 256L, CONFIG_SECTOR$sector_stage_keys), "n_stars")
  expect_error(sector_job_list(sel, 0L, 256L, CONFIG_SECTOR$sector_stage_keys), "shard_size")
  expect_error(sector_job_list(sel, 250L, 0L, CONFIG_SECTOR$sector_stage_keys), "max_jobs")
  expect_error(sector_job_list(sel[0, ], 250L, 256L, CONFIG_SECTOR$sector_stage_keys), "no detector")
  expect_error(sector_job_list(sel, 250L, 256L, c("A", "B", "C")), "stages") # letters are not stage names
  expect_error(sector_job_list(sel, 250L, 256L, c("one_detector", "one_camera")), "stages")
  bad <- sel
  bad$n_stars[2] <- NA
  expect_error(sector_job_list(bad, 250L, 256L, CONFIG_SECTOR$sector_stage_keys), "n_stars")
})

# ---- the job list check (item 2): FAIL outranks INDETERMINATE -------------------------------------------------------------------
check_cfg <- function() CONFIG_SECTOR
test_that("item 2: the built job list is PASS", {
  r <- sector_job_list_check(s1_jobs(), s1_selection(), CONFIG_CCD_FULL$shard_size, check_cfg(), job_seconds = 1314.8085)
  expect_identical(r$outcome, "PASS")
  expect_identical(r$reason_class, "ok")
})

test_that("item 2: a chunk over the matrix limit, a shard listed twice, a shard in no chunk and a job over two thirds of 6 h are each FAIL", {
  jobs <- s1_jobs()
  sel <- s1_selection()
  size <- CONFIG_CCD_FULL$shard_size
  chk <- function(j, secs = 1314.8085) sector_job_list_check(j, sel, size, check_cfg(), job_seconds = secs)
  over <- jobs
  over$chunk[over$stage == "rest_of_sector"] <- 1L # all of the rest-of-sector stage in one chunk of 1,977
  r <- chk(over)
  expect_identical(r$outcome, "FAIL")
  expect_match(r$reason_class, "chunk_over_limit", fixed = TRUE)
  twice <- rbind(jobs, jobs[5, ])
  expect_match(chk(twice)$reason_class, "shard_listed_twice", fixed = TRUE)
  expect_identical(chk(twice)$outcome, "FAIL")
  gone <- jobs[-7, ]
  expect_match(chk(gone)$reason_class, "shard_in_no_chunk", fixed = TRUE)
  expect_identical(chk(gone)$outcome, "FAIL")
  limit_s <- check_cfg()$sector_job_hours_limit * 3600 * check_cfg()$sector_job_share_max
  expect_identical(chk(jobs, secs = limit_s)$outcome, "PASS") # exactly two thirds of 6 h is not over it
  slow <- chk(jobs, secs = limit_s + 1)
  expect_identical(slow$outcome, "FAIL")
  expect_match(slow$reason_class, "job_over_time", fixed = TRUE)
  # a made-up limit on the number of jobs in a chunk: a chunk of 3 against a limit of 2
  small <- sector_job_list(sel, size, 3L, CONFIG_SECTOR$sector_stage_keys)
  expect_identical(sector_job_list_check(small, sel, size, utils::modifyList(check_cfg(), list(sector_matrix_max_jobs = 2L)), 1)$outcome, "FAIL")
})

test_that("item 2: an unreadable selection or list is INDETERMINATE, a missing job time is INDETERMINATE, and FAIL outranks both", {
  jobs <- s1_jobs()
  sel <- s1_selection()
  size <- CONFIG_CCD_FULL$shard_size
  a <- sector_job_list_check(NULL, sel, size, check_cfg(), 1314.8085)
  expect_identical(a$outcome, "INDETERMINATE")
  expect_identical(a$reason_class, "job_list_not_built")
  b <- sector_job_list_check(jobs, NULL, size, check_cfg(), 1314.8085)
  expect_identical(b$outcome, "INDETERMINATE")
  expect_identical(b$reason_class, "selection_unreadable")
  c <- sector_job_list_check(jobs, sel, size, check_cfg(), job_seconds = NA_real_)
  expect_identical(c$outcome, "INDETERMINATE")
  expect_identical(c$reason_class, "job_seconds_missing")
  # a measured failure is not hidden by the missing job time
  twice <- rbind(jobs, jobs[5, ])
  d <- sector_job_list_check(twice, sel, size, check_cfg(), job_seconds = NA_real_)
  expect_identical(d$outcome, "FAIL")
  expect_match(d$reason_class, "shard_listed_twice", fixed = TRUE)
})

# ---- the layout ---------------------------------------------------------------------------------------------------------------
test_that("the layout is <sector prefix>/<stage label>/cam<c>-ccd<d>/<layer>/shard-NNNNN.<ext>, with the layers of the production shards", {
  cfg <- s1_cfg_with_repo()
  p <- sector_shard_paths(cfg$sector_prefix_root, 98L, "a1", camera = 3L, ccd = 2L, shard = 7L)
  expect_identical(names(p), names(SHARD_LAYERS))
  expect_identical(unname(p), paste0(cfg$sector_prefix_root, "/s0098/a1/cam3-ccd2/", names(SHARD_LAYERS), "/shard-00007.", unname(SHARD_LAYERS)))
  expect_identical(sector_prefix(cfg$sector_prefix_root, 98L), paste0(cfg$sector_prefix_root, "/s0098"))
  expect_identical(sector_stage_prefix(cfg$sector_prefix_root, 98L, "a1"), paste0(cfg$sector_prefix_root, "/s0098/a1"))
  expect_error(sector_stage_prefix(cfg$sector_prefix_root, 98L, "Bad Label"), "label")
  expect_error(sector_shard_paths(cfg$sector_prefix_root, 98L, "a1", 3L, 2L, 0L), "shard")
})

test_that("index files sit under their own index label: one per detector and one for the sector", {
  cfg <- s1_cfg_with_repo()
  det <- c("3-2", "3-3")
  ix <- sector_index_paths(cfg$sector_prefix_root, 98L, "ix1", det)
  expect_identical(ix$sector, paste0(cfg$sector_prefix_root, "/s0098/ix1/star_index.parquet"))
  expect_identical(unname(ix$detector), paste0(cfg$sector_prefix_root, "/s0098/ix1/cam3-ccd", c(2, 3), "/star_index.parquet"))
  expect_identical(names(ix$detector), det)
  expect_error(sector_index_paths(cfg$sector_prefix_root, 98L, "ix 1", det), "label")
})

# ---- the guard ----------------------------------------------------------------------------------------------------------------
guard <- function(cfg = s1_cfg_with_repo(), label = "a1", used = character(), mode = "shard", hub_fn = NULL) {
  sector_guard_check(cfg, 98L, label, used, s1_all_configs(), file.path(project_root, c("R", "scripts")), mode = mode, hub_fn = hub_fn)
}

test_that("the sector dataset name is one config value: one owner/name string, set on 2026-12-25 by the owner", {
  expect_true("sector_hf_repo" %in% names(CONFIG_SECTOR))
  repo <- CONFIG_SECTOR$sector_hf_repo
  expect_true(is.character(repo) && length(repo) == 1L && !is.na(repo))
  expect_match(repo, "^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$")
  expect_identical(repo, "JohnGavin/tess-sector98-search") # the dataset the owner created and named
  src <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  expect_length(grep("sector_hf_repo", src), 1L) # one line holds it, so there is one place to change
  # the name appears in no other tracked R, script or workflow file: config.R is its one home
  files <- c(list.files(file.path(project_root, c("R", "scripts", ".github/workflows")), full.names = TRUE, recursive = TRUE))
  hits <- files[vapply(files, function(f) any(grepl(repo, readLines(f, warn = FALSE), fixed = TRUE)), logical(1))]
  expect_identical(hits, character())
})

test_that("the sector dataset differs from every other dataset name in the configs, so a sector write cannot land in the production or pilot dataset", {
  repo <- CONFIG_SECTOR$sector_hf_repo
  others <- sector_production_repos(s1_all_configs())
  expect_gt(length(others), 0L) # the production and pilot names are really collected
  expect_true(all(c(CONFIG$hf_repo, CONFIG_PILOT$pilot_hf_repo) %in% others))
  expect_false(repo %in% others)
  expect_false(identical(repo, CONFIG$hf_repo))
  expect_false(identical(repo, CONFIG_PILOT$pilot_hf_repo))
  # the live configuration passes the guard for a new label, and the same guard refuses each existing dataset in its place
  expect_identical(guard(CONFIG_SECTOR)$state, "PASS")
  expect_identical(guard(CONFIG_SECTOR, mode = "preflight", hub_fn = s1_hub())$state, "PASS")
  for (other in others) {
    r <- guard(s1_cfg_with_repo(other))
    expect_identical(r$reason_class, "production_dataset", info = other)
  }
})

test_that("an empty dataset name is refused with its own reason class, not a crash and not a pass", {
  for (empty in list("", NA_character_, NULL)) {
    cfg <- CONFIG_SECTOR
    cfg["sector_hf_repo"] <- list(empty)
    r <- guard(cfg)
    expect_identical(r$state, "REFUSE")
    expect_identical(r$reason_class, "dataset_not_set")
  }
  cfg <- CONFIG_SECTOR
  cfg$sector_hf_repo <- NULL
  expect_identical(guard(cfg)$reason_class, "dataset_not_set")
  empty_cfg <- utils::modifyList(CONFIG_SECTOR, list(sector_hf_repo = ""))
  expect_identical(guard(empty_cfg, mode = "preflight", hub_fn = s1_hub())$state, "REFUSE") # the Hub being up does not help
  # distinguishable from another refusal
  expect_false(identical(guard(s1_cfg_with_repo(CONFIG_PILOT$pilot_hf_repo))$reason_class, "dataset_not_set"))
})

test_that("a good name and a new label pass; a malformed name, a used label and a bad label are refused with their own classes", {
  expect_identical(guard()$state, "PASS")
  expect_identical(guard()$reason_class, character())
  expect_identical(guard(s1_cfg_with_repo("no-slash"))$reason_class, "dataset_malformed")
  expect_identical(guard(s1_cfg_with_repo("a/b/c"))$reason_class, "dataset_malformed")
  u <- guard(used = c("a1", "b1"))
  expect_identical(u$state, "REFUSE")
  expect_identical(u$reason_class, "label_used")
  for (bad in c("", "A1", "a b", "-a", strrep("a", 25L), "a/b", NA_character_)) {
    expect_identical(guard(label = bad)$reason_class, "label_invalid", info = bad)
  }
  expect_identical(guard(label = strrep("a", 24L))$state, "PASS") # 24 is the limit
})

test_that("it never writes to the production dataset or the pilot dataset, whatever the prefix", {
  for (repo in c(CONFIG$hf_repo, CONFIG_CCD_FULL$hf_repo, CONFIG_PILOT$pilot_hf_repo)) {
    r <- guard(s1_cfg_with_repo(repo))
    expect_identical(r$state, "REFUSE", info = repo)
    expect_identical(r$reason_class, "production_dataset", info = repo)
  }
})

test_that("it refuses a prefix that equals, contains or lies inside a folder the project already publishes or reads", {
  pub <- pilot_published_prefixes(s1_all_configs(), file.path(project_root, c("R", "scripts")))
  expect_gt(length(pub), 0L)
  # the sector root is not a published folder, so the real configuration passes
  expect_identical(guard()$state, "PASS")
  # a made-up root that is a published folder, so the stage folder lies inside it: refused
  cfg <- s1_cfg_with_repo()
  cfg$sector_prefix_root <- CONFIG_CCD_FULL$hf_prefix
  r <- guard(cfg)
  expect_identical(r$state, "REFUSE")
  expect_true("prefix_published" %in% r$reason_class)
  for (bad in c("", "/x", "x/", "x//y", "X", "a b", "..", NA_character_)) {
    cfg$sector_prefix_root <- bad
    expect_true("prefix_invalid" %in% guard(cfg)$reason_class, info = bad)
  }
})

test_that("preflight asks the Hub: a missing dataset and a used folder are refused, an unreadable Hub is INDETERMINATE, a refusal outranks it", {
  expect_identical(guard(mode = "preflight", hub_fn = s1_hub())$state, "PASS")
  d <- guard(mode = "preflight", hub_fn = s1_hub(repo = 404L))
  expect_identical(d$state, "REFUSE")
  expect_identical(d$reason_class, "dataset_missing")
  p <- guard(mode = "preflight", hub_fn = s1_hub(prefix = 200L))
  expect_identical(p$state, "REFUSE")
  expect_identical(p$reason_class, "prefix_on_hub")
  i <- guard(mode = "preflight", hub_fn = s1_hub(repo = NA_integer_))
  expect_identical(i$state, "INDETERMINATE")
  expect_identical(i$reason_class, "hub_unreadable")
  expect_identical(guard(mode = "preflight", hub_fn = s1_hub(repo = 429L))$state, "INDETERMINATE")
  expect_identical(guard(mode = "preflight", hub_fn = NULL)$state, "INDETERMINATE")
  expect_identical(guard(label = "A", mode = "preflight", hub_fn = s1_hub(repo = NA_integer_))$state, "REFUSE") # REFUSE outranks INDETERMINATE
})

# ---- every function that would write refuses while the dataset is empty ---------------------------------------------------------
write_plan <- function(cfg, label = "a1", jobs = sector_chunk_jobs(s1_jobs(), "one_detector", 1L), used = character()) {
  sector_write_plan(cfg, 98L, label, jobs, used, s1_all_configs(), file.path(project_root, c("R", "scripts")))
}

test_that("the write plan refuses while the dataset name is empty: no paths, its own class", {
  r <- write_plan(utils::modifyList(CONFIG_SECTOR, list(sector_hf_repo = "")))
  expect_identical(r$state, "REFUSE")
  expect_identical(r$reason_class, "dataset_not_set")
  expect_null(r$paths)
})

test_that("with a dataset set, the write plan lists four layer files for every job of the chunk, all under the sector prefix", {
  cfg <- s1_cfg_with_repo()
  r <- write_plan(cfg)
  expect_identical(r$state, "PASS")
  jobs <- sector_chunk_jobs(s1_jobs(), "one_detector", 1L)
  expect_equal(nrow(r$paths), nrow(jobs) * length(SHARD_LAYERS))
  expect_true(all(startsWith(r$paths$path, paste0(sector_stage_prefix(cfg$sector_prefix_root, 98L, "a1"), "/"))))
  expect_identical(anyDuplicated(r$paths$path), 0L)
  expect_false(any(grepl("^ccd/", r$paths$path))) # never a production folder
  # a refusal of the guard gives no paths either
  expect_null(write_plan(cfg, used = "a1")$paths)
  expect_identical(write_plan(cfg, used = "a1")$reason_class, "label_used")
})

test_that("the functions that name a hosted path are all behind the guard, and no function of the sector files deletes anything", {
  fns <- c(ls(pattern = "^sector_", envir = globalenv()))
  fns <- fns[vapply(fns, function(n) is.function(get(n, envir = globalenv())), logical(1))]
  expect_gt(length(fns), 10L)
  deleting <- c("unlink", "file.remove", "file.rename", "delete_file", "rm", "system", "system2", "delete_repo", "hf_delete")
  for (n in grep("^sector_(job|stage|index|shard|prefix|write|guard|next|accepted|copy|paths|detector|chunk)", fns, value = TRUE)) {
    used <- all.names(body(get(n, envir = globalenv())))
    expect_identical(intersect(used, deleting), character(0), info = n)
  }
})

# ---- a re-run uses a new label and never collides with the append-mode refusal of existing paths --------------------------
test_that("a re-run of a failed shard gets a new label, its paths are all new, and the same label would collide on every path", {
  cfg <- s1_cfg_with_repo()
  first <- write_plan(cfg, label = "a1")
  failed <- sector_job_row(s1_jobs(), 12L)
  new_label <- sector_next_label("a1", used = "a1")
  expect_false(identical(new_label, "a1"))
  expect_true(pilot_label_ok(new_label))
  rerun <- sector_write_plan(cfg, 98L, new_label, failed, "a1", s1_all_configs(), file.path(project_root, c("R", "scripts")))
  expect_identical(rerun$state, "PASS")
  expect_identical(sector_paths_collide(first$paths$path, rerun$paths$path), character(0))
  # the control: the old label again would collide on every one of the four paths of that shard, and the guard refuses it first
  same <- sector_write_plan(cfg, 98L, "a1", failed, character(), s1_all_configs(), file.path(project_root, c("R", "scripts")))
  expect_identical(same$state, "PASS") # nothing marks the label used yet ...
  expect_equal(length(sector_paths_collide(first$paths$path, same$paths$path)), length(SHARD_LAYERS)) # ... but the paths exist
  expect_identical(sector_write_plan(cfg, 98L, "a1", failed, "a1", s1_all_configs(), file.path(project_root, c("R", "scripts")))$reason_class, "label_used")
})

test_that("the next label is new on every call, keeps the label rule, counts its re-runs, and stops rather than cut a label to fit", {
  expect_identical(sector_next_label("a1", used = "a1"), "a1-r1")
  expect_identical(sector_next_label("a1", used = c("a1", "a1-r1")), "a1-r2")
  expect_identical(sector_next_label("a1-r1", used = c("a1", "a1-r1")), "a1-r2") # the re-run of a re-run does not stack suffixes
  expect_identical(sector_next_label("b2", used = character()), "b2-r1")
  expect_error(sector_next_label(strrep("a", 22L), used = character()), "label")
  expect_error(sector_next_label("A", used = character()), "label")
})

# ---- accepted copies and orphans ------------------------------------------------------------------------------------------------
copies <- function() {
  data.frame(
    job = c(1L, 1L, 2L, 3L, 3L, 3L), label = c("a1", "a1-r1", "a1", "a1", "a1-r1", "a1-r2"),
    camera = 3L, ccd = 2L, shard = c(1L, 1L, 2L, 3L, 3L, 3L),
    ok = c(FALSE, TRUE, TRUE, TRUE, TRUE, FALSE),
    finished_utc = c("2026-12-30T10:00:00Z", "2026-12-30T11:00:00Z", "2026-12-30T10:05:00Z", "2026-12-30T10:10:00Z",
                     "2026-12-30T12:00:00Z", "2026-12-30T13:00:00Z"),
    bytes = c(10, 20, 30, 40, 50, 60), stringsAsFactors = FALSE)
}

test_that("one accepted copy per shard: the newest that passed its checks; every other copy is an orphan with its bytes", {
  r <- sector_accepted_copies(copies(), "sector/s0098")
  expect_identical(nrow(r$accepted), 3L)
  expect_identical(r$accepted$label[order(r$accepted$job)], c("a1-r1", "a1", "a1-r1"))
  expect_identical(anyDuplicated(r$accepted$job), 0L)
  expect_identical(names(r$orphans), c("path", "bytes"))
  expect_equal(sort(r$orphans$bytes), c(10, 40, 60)) # the failed first copy, the superseded copy and the failed re-run
  expect_equal(sum(r$orphans$bytes) + sum(r$accepted$bytes), sum(copies()$bytes)) # every hosted byte is on one list
  expect_true(all(startsWith(r$orphans$path, "sector/s0098/")))
  expect_identical(anyDuplicated(r$orphans$path), 0L)
})

test_that("a shard with no copy that passed has no accepted copy, and its copies are all orphans", {
  cp <- copies()
  cp$ok[cp$job == 2L] <- FALSE
  r <- sector_accepted_copies(cp, "sector/s0098")
  expect_false(2L %in% r$accepted$job)
  expect_true(sum(r$orphans$bytes[grepl("shard-00002", r$orphans$path)]) == 30)
  # an empty table is an empty answer, not an error and not a pass of anything
  e <- sector_accepted_copies(cp[0, ], "sector/s0098")
  expect_identical(nrow(e$accepted), 0L)
  expect_identical(nrow(e$orphans), 0L)
  expect_error(sector_accepted_copies(cp[, c("job", "label")], "sector/s0098"), "column")
})

# ---- the detector check of the shard job -----------------------------------------------------------------------------------------
test_that("the live detector check refuses a count that differs from the committed table, and a detector the table does not have", {
  sel <- s1_selection()
  live <- sel[, c("label", "camera", "ccd", "n_stars")]
  ok <- sector_detector_check(live, sel, "3-2")
  expect_identical(ok$label, "3-2")
  expect_equal(ok$n_stars, sel$n_stars[sel$label == "3-2"])
  expect_equal(c(ok$camera, ok$ccd), c(3, 2))
  changed <- live
  changed$n_stars[changed$label == "3-2"] <- changed$n_stars[changed$label == "3-2"] + 1L
  expect_error(sector_detector_check(changed, sel, "3-2"), "differs")
  expect_error(sector_detector_check(live[live$label != "3-2", ], sel, "3-2"), "live")
  expect_error(sector_detector_check(live, sel, "9-9"), "committed")
})

# ---- plan 0053: ten units per runner job, ten runner jobs per dispatch ---------------------------------------------------------------
# The plan's own figures (chunks per stage) are read back from plan 0053 so they are not typed a second time.
p53_flat <- function() {
  paste(gsub("[[:space:]]+", " ", readLines(file.path(project_root, "plans", "0053-sector-results-fewer-jobs.md"), warn = FALSE, encoding = "UTF-8")), collapse = " ")
}
# The LAST match: the plan's text of 2026-12-27 is not edited afterwards, and a later dated section (2026-12-30, 8 units per job) states the
# chunks per stage again in the same words; the last statement is the one that holds.
p53_grab <- function(pattern) {
  hits <- regmatches(p53_flat(), gregexpr(pattern, p53_flat(), perl = TRUE))[[1L]]
  m <- if (length(hits)) regmatches(utils::tail(hits, 1L), regexec(pattern, utils::tail(hits, 1L), perl = TRUE))[[1L]] else character()
  if (length(m) < 2L) stop("plan 0053 has no text matching: ", pattern)
  as.numeric(m[-1L])
}

test_that("a chunk is at most the cap of runner jobs times the units per job; the plan's chunks per stage follow, and units keep their numbers and order", {
  chunk <- CONFIG_SECTOR$sector_chunk_units
  expect_equal(chunk, CONFIG_SECTOR$sector_max_runner_jobs * CONFIG_SECTOR$sector_shards_per_job)
  jobs <- s1_jobs(max_jobs = chunk)
  per_stage <- vapply(CONFIG_SECTOR$sector_stage_keys, function(s) max(jobs$chunk[jobs$stage == s]), numeric(1))
  expect_equal(unname(per_stage), p53_grab("Stage 1 has ([0-9]+) chunks, stage 2 has ([0-9]+), stage 3 has ([0-9]+)"))
  expect_lte(max(table(paste(jobs$stage, jobs$chunk))), chunk)
  old <- s1_jobs()
  expect_identical(jobs$job, old$job) # the numbers and their order do not change
  expect_identical(jobs[, c("camera", "ccd", "shard", "stage")], old[, c("camera", "ccd", "shard", "stage")])
  expect_equal(sector_dispatch_count(jobs), sum(per_stage))
})

test_that("the units of a dispatch are grouped into at most the cap of runner jobs, in runs of the units per job, and more is refused", {
  b <- sector_batches(1:100, 10L, 10L)
  expect_null(b$usage_error)
  expect_identical(nrow(b$batches), 10L)
  expect_identical(b$batches$batch, 1:10)
  expect_identical(b$batches$units[1L], paste(1:10, collapse = ","))
  expect_identical(b$batches$units[10L], paste(91:100, collapse = ","))
  expect_identical(b$batches$n_units, rep(10L, 10L))
  # a chunk of 101 units needs 11 runner jobs: refused, naming both numbers
  over <- sector_batches(1:101, 10L, 10L)
  expect_null(over$batches)
  expect_match(over$usage_error, "11")
  expect_match(over$usage_error, "10")
  # 11 jobs of one unit each is the same refusal; 10 jobs of one unit is fine
  expect_false(is.null(sector_batches(1:11, 1L, 10L)$usage_error))
  expect_null(sector_batches(1:10, 1L, 10L)$usage_error)
  # a re-run of named units: grouped the same way; the last job may hold fewer
  r <- sector_batches(c(3L, 8L, 40L), 10L, 10L)
  expect_identical(r$batches$units, "3,8,40")
  expect_identical(sector_batches(1:25, 10L, 10L)$batches$n_units, c(10L, 10L, 5L))
  expect_false(is.null(sector_batches(integer(), 10L, 10L)$usage_error)) # nothing to run is not a plan
  expect_false(is.null(sector_batches(c(1L, 1L), 10L, 10L)$usage_error)) # a unit once
  expect_false(is.null(sector_batches(1:3, 0L, 10L)$usage_error))
})

test_that("a dispatch of a chunk of the job list is allowed up to the cap, and a chunk built bigger than the cap is refused by the plan of the dispatch", {
  chunk <- CONFIG_SECTOR$sector_chunk_units
  jobs <- s1_jobs(max_jobs = chunk)
  p <- sector_dispatch_plan(jobs, "rest_of_sector", "1")
  expect_null(p$usage_error)
  b <- sector_batches(p$jobs, CONFIG_SECTOR$sector_shards_per_job, CONFIG_SECTOR$sector_max_runner_jobs)
  expect_null(b$usage_error)
  expect_identical(nrow(b$batches), 10L)
  big <- s1_jobs(max_jobs = chunk + 1L) # 101 units in one chunk
  pb <- sector_dispatch_plan(big, "rest_of_sector", "1")
  expect_false(is.null(sector_batches(pb$jobs, CONFIG_SECTOR$sector_shards_per_job, CONFIG_SECTOR$sector_max_runner_jobs)$usage_error))
})

test_that("the fill is one dispatch of the 110 units of stage 1 in jobs of the fill's units per job, within the same cap", {
  jobs <- s1_jobs(max_jobs = CONFIG_SECTOR$sector_chunk_units)
  f <- sector_fill_plan(jobs, CONFIG_SECTOR$sector_stage_keys, CONFIG_SECTOR$sector_fill_units_per_job, CONFIG_SECTOR$sector_max_runner_jobs)
  expect_null(f$usage_error)
  expect_identical(f$jobs, jobs$job[jobs$stage == "one_detector"])
  expect_identical(length(f$jobs), 110L)
  expect_identical(nrow(f$batches), 10L)
  expect_identical(f$batches$n_units, rep(11L, 10L))
  expect_false(is.null(sector_fill_plan(jobs, CONFIG_SECTOR$sector_stage_keys, 10L, 10L)$usage_error)) # jobs of 10 would need 11
})

test_that("the matrix the workflow reads is a JSON list of batches, each with its number and its units", {
  b <- sector_batches(1:25, 10L, 10L)$batches
  json <- sector_batch_matrix_json(b)
  x <- jsonlite::fromJSON(json, simplifyVector = FALSE)
  expect_length(x, 3L)
  expect_identical(x[[1L]]$n, 1L)
  expect_identical(x[[1L]]$units, paste(1:10, collapse = ","))
  expect_identical(x[[3L]]$units, paste(21:25, collapse = ","))
  expect_match(json, "^\\[\\{") # an array even for one batch
  expect_match(sector_batch_matrix_json(sector_batches(1:3, 10L, 10L)$batches), "^\\[\\{")
  expect_true(all(grepl("^[0-9,]+$", vapply(x, function(e) e$units, character(1))))) # digits and commas only: safe in an environment variable
})

test_that("the paths a dispatch would write follow the layers it stores: the averages and the two result files for stage 2 and 3, never the full file", {
  p <- sector_shard_paths("sector", 98L, "rest-of-sector-1", 1L, 2L, 7L)
  expect_identical(names(p), names(SHARD_LAYERS)) # the default is the four layers of the production shard, as before
  layers <- c(CONFIG_SECTOR$sector_stored_layers, SECTOR_RESULT_LAYERS)
  q <- sector_shard_paths("sector", 98L, "rest-of-sector-1", 1L, 2L, 7L, layers = layers)
  expect_identical(names(q), layers)
  expect_match(q[["status"]], "cam1-ccd2/status/shard-00007.parquet$")
  expect_match(q[["search"]], "cam1-ccd2/search/shard-00007.parquet$")
  expect_false(any(grepl("/cadences/|/by_star/", q))) # the per-star file of the averages (by_star_10min) is stored since 2026-12-30
  cfg <- s1_cfg_with_repo()
  jobs <- sector_chunk_jobs(s1_jobs(max_jobs = CONFIG_SECTOR$sector_chunk_units), "rest_of_sector", 1L)
  wp <- sector_write_plan(cfg, 98L, "rest-of-sector-1", jobs, character(), s1_all_configs(), character(), layers = layers)
  expect_identical(wp$state, "PASS")
  expect_setequal(unique(wp$paths$layer), layers)
  expect_identical(nrow(wp$paths), nrow(jobs) * length(layers))
})

# ---- review round: a unit of the fill may be run again whichever chunk of stage 1 it is in ---------------------------------------------------
test_that("with the whole stage as the pool, `only` accepts any unit of the stage, and still refuses a unit of another stage, a repeat and a bad number", {
  jobs <- s1_jobs(max_jobs = CONFIG_SECTOR$sector_chunk_units) # the chunks the workflow dispatches
  n1 <- sum(jobs$stage == CONFIG_SECTOR$sector_stage_keys[1L])
  expect_gt(n1, CONFIG_SECTOR$sector_chunk_units) # stage 1 is more than one chunk, so unit 105 is not in chunk 1
  st1 <- CONFIG_SECTOR$sector_stage_keys[1L]
  expect_false(is.null(sector_dispatch_plan(jobs, st1, "1", only = "105")$usage_error)) # the chunk reading, as for the ordinary stage
  p <- sector_dispatch_plan(jobs, st1, "1", only = "105", whole_stage = TRUE)
  expect_null(p$usage_error)
  expect_identical(p$jobs, 105L)
  expect_identical(sector_dispatch_plan(jobs, st1, "1", only = "110,3,50", whole_stage = TRUE)$jobs, c(3L, 50L, 110L))
  for (bad in c("111", "105,105", "0", "x", "3,", paste0(n1 + 1L))) {
    expect_false(is.null(sector_dispatch_plan(jobs, st1, "1", only = bad, whole_stage = TRUE)$usage_error), info = bad)
  }
  expect_false(is.null(sector_dispatch_plan(jobs, st1, "1", only = as.character(jobs$job[jobs$stage != st1][1L]), whole_stage = TRUE)$usage_error))
  # with no `only` the whole stage is the pool too; the default (no whole_stage) is the chunk, as before
  expect_identical(sector_dispatch_plan(jobs, st1, "1", whole_stage = TRUE)$jobs, jobs$job[jobs$stage == st1])
  expect_identical(sector_dispatch_plan(jobs, st1, "1")$jobs, jobs$job[jobs$stage == st1 & jobs$chunk == 1L])
})
