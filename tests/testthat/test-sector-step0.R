# Step 0 of plan 0049 (GitHub #85): the reads, the owner's decisions and the pre-run gate (the recorded part is gate0). Offline. Nothing runs on GitHub Actions.
# The account's concurrent-job number and the reserve of jobs are private (owner decision 2026-12-24): they live in one
# untracked file, and only the gate outcome and the comparison of the wall times with W are committed. Every number the
# tests plant below (limits, reserves) is made up for the test.
testthat::local_edition(3)

# ---- fixtures -----------------------------------------------------------------------------------------------------
iso <- function(t0, plus) format(as.POSIXct(t0, format = "%Y-%m-%dT%H:%M:%SZ", tz = "UTC") + plus, "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")

# One job record shaped like the API's: created, started, then the steps back to back.
fake_job <- function(name, created = "2026-12-05T15:02:24Z", queue = 3, restore = 40, build = 20, drop_restore = FALSE) {
  started <- iso(created, queue)
  durs <- c("Set up job" = 1, "Check out the repository" = 2, "Install Nix" = 4, "Restore the Nix store cache" = restore,
            "Build the Nix shell" = build, "Fetch, reduce, write and search the shard" = 900)
  steps <- list()
  t <- started
  for (nm in names(durs)) {
    end <- iso(t, durs[[nm]])
    if (!(drop_restore && nm == "Restore the Nix store cache")) {
      steps[[length(steps) + 1L]] <- list(name = nm, status = "completed", conclusion = "success", started_at = t, completed_at = end)
    }
    t <- end
  }
  list(name = name, created_at = created, started_at = started, completed_at = t, steps = steps)
}
jobs_json <- function(jobs) as.character(jsonlite::toJSON(list(total_count = length(jobs), jobs = jobs), auto_unbox = TRUE))

# A private-input record as the loader returns it.
priv <- function(limit = NA_real_, reserve = NA_real_, state = "ok", limit_incomplete = FALSE) {
  list(state = state, limit = limit, reserve = reserve, limit_incomplete = limit_incomplete)
}

tables <- function() {
  list(verdict = utils::read.csv(file.path(project_root, "plans", "actions_pilot_verdict.csv")),
       shards = utils::read.csv(file.path(project_root, "plans", "actions_pilot_shards.csv")),
       full_run = utils::read.csv(file.path(project_root, "plans", "ccd_full_run.csv")),
       selection = utils::read.csv(file.path(project_root, CONFIG_PILOT$pilot_selection_csv)))
}
plan_text <- function() readLines(file.path(project_root, "plans", "0049-sector-scale.md"), warn = FALSE, encoding = "UTF-8")
num_in <- function(x) as.numeric(gsub(",", "", x))

# ---- the log of jobs: start-up seconds -------------------------------------------------------------------------------
test_that("sector_parse_jobs reads queue, restore and build seconds of each job, and an absent step is NA", {
  txt <- jobs_json(list(fake_job("preflight"), fake_job("shard 1", queue = 3, restore = 49, build = 19),
                        fake_job("shard 2", queue = 4, restore = 31, build = 20, drop_restore = TRUE)))
  d <- sector_parse_jobs(txt)
  expect_identical(d$job, c("preflight", "shard 1", "shard 2"))
  expect_identical(d$kind, c("other", "shard", "shard"))
  expect_equal(d$queue_seconds, c(3, 3, 4))
  expect_equal(d$restore_seconds, c(40, 49, NA))
  expect_equal(d$build_seconds, c(20, 19, 20))
  expect_equal(d$startup_seconds, c(63, 71, NA)) # queue + restore + build; NA when a part is unknown
  expect_error(sector_parse_jobs("not json"), "jobs")
  expect_error(sector_parse_jobs(jobs_json(list())), "no job")
})

test_that("the start-up read uses shard jobs only, takes the median, and is NA (not a guess) when any shard job lacks a part", {
  txt <- jobs_json(list(fake_job("preflight", restore = 400), fake_job("shard 1", restore = 49, build = 19),
                        fake_job("shard 2", restore = 31, build = 20), fake_job("shard 3", restore = 60, build = 10)))
  r <- sector_startup_read(sector_parse_jobs(txt), job_seconds_median = 1000)
  expect_equal(r$n_shard_jobs, 3L)
  expect_equal(r$restore_seconds, 49) # median of 49, 31, 60
  expect_equal(r$build_seconds, 19)
  expect_equal(r$queue_seconds, 3)
  expect_equal(r$startup_seconds, 71) # median of 71, 54, 73
  expect_equal(r$share_of_job, 0.071)
  gap <- jobs_json(list(fake_job("shard 1"), fake_job("shard 2", drop_restore = TRUE)))
  expect_true(is.na(sector_startup_read(sector_parse_jobs(gap), 1000)$startup_seconds))
  expect_true(is.na(sector_startup_read(sector_parse_jobs(jobs_json(list(fake_job("preflight")))), 1000)$startup_seconds))
})

test_that("the committed run record still gives the pilot's start-up numbers when parsed (the step names are those of the workflow)", {
  wf <- yaml::read_yaml(file.path(project_root, ".github", "workflows", "shard-pilot.yml"))
  step_names <- unique(unlist(lapply(wf$jobs, function(j) vapply(j$steps, function(s) s$name %||% "", character(1)))))
  expect_true(SECTOR_RESTORE_STEP %in% step_names)
  expect_true(SECTOR_BUILD_STEP %in% step_names)
})

# ---- the cache, retention and the documentation sentence ---------------------------------------------------------
test_that("sector_cache_summary counts entries, adds bytes and finds the last access; an empty list is a measured zero", {
  one <- '[{"id":1,"key":"nix-Linux-a","ref":"refs/heads/main","sizeInBytes":1000,"createdAt":"2026-11-29T19:08:38.6Z","lastAccessedAt":"2026-12-24T20:21:50.5Z"},
           {"id":2,"key":"nix-Linux-b","ref":"refs/heads/main","sizeInBytes":24,"createdAt":"2026-11-30T19:08:38.6Z","lastAccessedAt":"2026-12-25T01:00:00.0Z"}]'
  r <- sector_cache_summary(one)
  expect_identical(r$entries, 2L)
  expect_equal(r$bytes, 1024)
  expect_identical(r$last_accessed, "2026-12-25T01:00:00.0Z")
  z <- sector_cache_summary("[]")
  expect_identical(z$entries, 0L)
  expect_equal(z$bytes, 0)
  expect_true(is.na(z$last_accessed))
  expect_error(sector_cache_summary("[{\"key\":\"x\"}]"), "sizeInBytes")
  expect_error(sector_cache_summary("oops"), "cache list")
})

test_that("the Nix cache key is hashFiles of one file (SHA-256 of its SHA-256 digest), and a hit is an exact key match", {
  d <- withr::local_tempdir()
  a <- file.path(d, "a.nix")
  b <- file.path(d, "b.nix")
  writeLines("{ x = 1; }", a)
  writeLines("{ x = 1; }", b)
  k <- sector_nix_cache_key(a)
  expect_match(k, "^nix-Linux-[0-9a-f]{64}$")
  expect_identical(sector_nix_cache_key(b), k) # same content, same key
  writeLines("{ x = 2; }", b)
  expect_false(identical(sector_nix_cache_key(b), k))
  # an independent route to the digest: R's own sha256sum, then the second hash over the bytes
  once <- unname(tools::sha256sum(a))
  bytes <- as.raw(strtoi(substring(once, seq(1L, 63L, 2L), seq(2L, 64L, 2L)), 16L))
  expect_identical(k, paste0("nix-Linux-", digest::digest(bytes, algo = "sha256", serialize = FALSE)))
  expect_false(identical(k, paste0("nix-Linux-", once))) # the single hash is not the key
  expect_identical(sector_nix_cache_key(a, os = "macOS"), sub("Linux", "macOS", k))
  lst <- sprintf('[{"key":"%s","sizeInBytes":1},{"key":"nix-Linux-other","sizeInBytes":1}]', k)
  expect_true(sector_cache_has_key(lst, k))
  expect_false(sector_cache_has_key(lst, sector_nix_cache_key(b))) # another file's key is a miss
  expect_false(sector_cache_has_key("[]", k))
  expect_false(sector_cache_has_key('[{"key":"nix-Linux-other"}]', "nix-Linux-"), info = "a prefix is not a hit")
  expect_error(sector_cache_has_key("oops", k), "cache list")
})

test_that("sector_retention_days reads the setting and refuses a response without it", {
  expect_equal(sector_retention_days('{"days":90,"maximum_allowed_days":90}'), 90)
  expect_error(sector_retention_days('{"message":"Not Found"}'), "days")
  expect_error(sector_retention_days("<html>"), "days")
})

test_that("sector_maxparallel_sentence finds the sentence under the heading, not the contents list, and is NA when it is absent", {
  html <- paste0("<ul><li>jobs.&lt;job_id&gt;.strategy.max-parallel</li><li>jobs.&lt;job_id&gt;.continue-on-error</li></ul>",
                 "<script>var max-parallel = By default, a script.</script>",
                 "<h3>jobs.&lt;job_id&gt;.strategy.max-parallel</h3><p>By default, GitHub will maximize the number of jobs run in parallel ",
                 "depending on runner availability.</p><h3>next</h3><p>Other text. More.</p>")
  expect_identical(sector_maxparallel_sentence(html),
                   "By default, GitHub will maximize the number of jobs run in parallel depending on runner availability.")
  expect_true(is.na(sector_maxparallel_sentence("<h3>jobs.x.strategy.max-parallel</h3><p>Nothing here.</p>")))
  expect_true(is.na(sector_maxparallel_sentence("")))
})

test_that("sector_log_timing_lines counts the PILOT_TIMING lines that carry a JSON object", {
  lines <- c("2026-12-05T15:21:13Z noise", paste0("x PILOT_TIMING {\"phase\":\"compute\"}"), paste0("y PILOT_TIMING {\"phase\":\"upload\"}"),
             "z PILOT_TIMING not-json")
  expect_identical(sector_log_timing_lines(lines), 2L)
  expect_identical(sector_log_timing_lines(character()), 0L)
})

# ---- tables: bytes already hosted, scenarios, wall time ----------------------------------------------------------------
test_that("the bytes already hosted are recomputed from the two committed tables and equal the figure the plan gives", {
  t <- tables()
  want <- num_in(regmatches(paste(plan_text(), collapse = " "), regexpr("[0-9]{1,3}(,[0-9]{3}){3}(?= bytes \\(5,397,923,564)", paste(plan_text(), collapse = " "), perl = TRUE)))
  expect_length(want, 1L)
  got <- sector_hosted_bytes(t$full_run, t$shards)
  expect_equal(got$total, want)
  expect_equal(got$production, sum(t$full_run$shard_bytes))
  expect_equal(got$pilot, sum(t$shards$bytes))
})

test_that("GB means 10^9 bytes, the plan's own convention: 53.5 and 152.6 GB are reproduced from the tables", {
  t <- tables()
  stars <- sum(t$selection$n_stars)
  prod_gb <- sum(t$full_run$shard_bytes) / sum(t$full_run$n_stars) * stars / PILOT_BYTES_PER_GB
  pilot_gb <- sum(t$shards$bytes) / sum(t$shards$n_stars) * stars / PILOT_BYTES_PER_GB
  expect_equal(round(prod_gb, 1), 53.5)
  expect_equal(round(pilot_gb, 1), 152.6)
  expect_true(any(grepl("53.5 GB", plan_text(), fixed = TRUE)) && any(grepl("152.6 GB", plan_text(), fixed = TRUE)))
  expect_equal(sector_budget_bytes(list(sector_hf_free_private_gb = 100)), 100 * 1e9)
  expect_equal(sector_budget_bytes(list(sector_hf_free_private_gb = 7.5)), 7.5 * 1e9) # derived from the recorded figure, not typed
  expect_error(sector_budget_bytes(list(sector_hf_free_private_gb = NA)), "budget")
  expect_error(sector_budget_bytes(list(sector_hf_free_private_gb = 0)), "budget")
  expect_error(sector_budget_bytes(list()), "budget")
})

# ---- B is the free plan's one stated figure; the room it leaves; the two projections against that room ----------------
test_that("B is the recorded free-plan private-storage figure over the whole account, and the room is B minus the bytes already hosted", {
  t <- tables()
  expect_identical(CONFIG_SECTOR$sector_hf_free_private_gb, 100) # the page's row "Free user or org", column "Private storage"
  expect_false("sector_storage_budget_gb" %in% names(CONFIG_SECTOR)) # no second typed copy of B
  expect_equal(sector_budget_bytes(CONFIG_SECTOR), CONFIG_SECTOR$sector_hf_free_private_gb * PILOT_BYTES_PER_GB)
  expect_identical(CONFIG_SECTOR$sector_storage_counts, "whole_account")
  hosted <- sector_hosted_bytes(t$full_run, t$shards)
  room <- sector_room_bytes(CONFIG_SECTOR, hosted)
  expect_equal(room, sector_budget_bytes(CONFIG_SECTOR) - hosted$total)
  expect_gt(room, 0)
  expect_lt(room, sector_budget_bytes(CONFIG_SECTOR))
  expect_equal(sector_room_bytes(list(sector_hf_free_private_gb = 1), list(total = 4e8)), 6e8) # a made-up case
})

test_that("the free plan's figure is recorded once with the page address and the date it was read (plan 0043)", {
  expect_match(CONFIG_SECTOR$sector_hf_storage_url, "^https://huggingface\\.co/docs/hub/storage-limits\\.md$")
  expect_identical(CONFIG_SECTOR$sector_hf_storage_read, "2026-12-24")
  expect_identical(CONFIG_SECTOR$sector_hf_free_public_text, "Best-effort") # the page states no size for public storage
  src <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  line <- grep("^  sector_hf_free_private_gb = ", src, value = TRUE)
  expect_length(line, 1L)
  expect_match(line, "MANUAL, WAIVER (2026-12-24, #85)", fixed = TRUE)
  expect_match(line, "https://huggingface.co/docs/hub/storage-limits.md", fixed = TRUE)
})

test_that("the two public size projections are recomputed from the tables, and each is WITHIN or OVER the room", {
  t <- tables()
  p <- sector_size_projections(t$full_run, t$shards, t$selection)
  expect_identical(names(p), c("production_rate", "pilot_rate"))
  expect_equal(round(p[["production_rate"]] / PILOT_BYTES_PER_GB, 1), 53.5) # the plan's two figures
  expect_equal(round(p[["pilot_rate"]] / PILOT_BYTES_PER_GB, 1), 152.6)
  room <- sector_room_bytes(CONFIG_SECTOR, sector_hosted_bytes(t$full_run, t$shards))
  v <- sector_size_vs_room(p, room)
  expect_identical(names(v), names(p))
  expect_identical(unname(v), c("WITHIN", "OVER")) # by arithmetic: 53.5 fits the room, 152.6 does not
  # made-up numbers: the boundary is WITHIN, one byte more is OVER, and a room that is not a number is an error
  expect_identical(unname(sector_size_vs_room(c(a = 10, b = 11), 10)), c("WITHIN", "OVER"))
  expect_identical(unname(sector_size_vs_room(c(a = 1), -5)), "OVER")
  expect_error(sector_size_vs_room(c(a = 1), NA_real_), "room")
  expect_error(sector_size_projections(t$full_run[, "n_stars", drop = FALSE], t$shards, t$selection), "shard_bytes")
})

test_that("the storage rows of the committed reads table are exactly what the code gives from the config and the tables", {
  t <- tables()
  hosted <- sector_hosted_bytes(t$full_run, t$shards)
  rows <- sector_storage_reads(CONFIG_SECTOR, hosted, sector_size_projections(t$full_run, t$shards, t$selection), "2026-12-24")
  expect_identical(names(rows), c("read", "item", "value", "unit", "source", "date_read", "status", "note"))
  expect_identical(rows$read, c("hf_free_public_storage_text", "hf_free_private_storage_gb", "storage_budget_bytes", "storage_headroom_bytes",
                                "projected_bytes_production_rate", "projected_bytes_pilot_rate", "projection_production_rate_vs_headroom",
                                "projection_pilot_rate_vs_headroom"))
  expect_identical(rows$value[rows$read == "hf_free_public_storage_text"], "Best-effort")
  expect_identical(rows$value[rows$read == "hf_free_private_storage_gb"], "100")
  expect_identical(rows$value[rows$read == "storage_budget_bytes"], "100000000000")
  expect_identical(rows$value[rows$read == "storage_headroom_bytes"], format(1e11 - hosted$total, scientific = FALSE, trim = TRUE))
  expect_identical(rows$value[grepl("_vs_headroom$", rows$read)], c("WITHIN", "OVER"))
  expect_true(all(grepl(CONFIG_SECTOR$sector_hf_storage_url, rows$source[rows$read %in% c("hf_free_public_storage_text", "hf_free_private_storage_gb")], fixed = TRUE)))
  expect_identical(sector_reads_check(rows)$outcome, "PASS") # each has a value, a source and a date
  reads_p <- file.path(project_root, "plans", "sector_step0_reads.csv")
  r <- utils::read.csv(reads_p, stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
  got <- r[match(rows$read, r$read), ]
  expect_false(anyNA(got$read))
  expect_identical(unname(as.list(got)), unname(as.list(rows)))
  expect_false("200000000000" %in% r$value) # the earlier ceiling is not in the table
})

test_that("the two job-time scenarios are derived from the tables and match the plan's figures", {
  t <- tables()
  s <- sector_scenarios(t$verdict, t$shards, t$full_run, CONFIG_CCD_FULL$shard_size)
  expect_equal(s$higher_s, t$verdict$value[t$verdict$check == "job_seconds_median"])
  expect_equal(s$higher_s, 1314.8085)
  expect_lt(abs(s$lower_s - 1005.03), 0.05) # the plan rounds the share to 4 places; the code does not
  n <- pilot_sector_shards(t$selection, CONFIG_CCD_FULL$shard_size)
  expect_equal(n, 2523)
  expect_equal(round(sector_wall_hours(n, 20, s$lower_s), 1), 35.5)
  expect_equal(sector_wall_hours(n, 20, s$higher_s), t$verdict$value[t$verdict$check == "projected_sector_hours_at_20_jobs"])
  expect_equal(round(sector_wall_hours(n, 40, s$higher_s), 2), 23.37)
  expect_equal(round(sector_wall_hours(n, 60, s$higher_s), 2), 15.70)
  expect_error(sector_wall_hours(n, 0, s$higher_s), "jobs")
})

# ---- the private inputs file ---------------------------------------------------------------------------------------------
write_inputs <- function(lines) {
  p <- file.path(withr::local_tempdir(.local_envir = parent.frame()), "inputs.csv")
  writeLines(lines, p)
  p
}
HDR <- "input,value,status,source,date_read"

test_that("sector_read_inputs: absent file, not-read limit, a read limit, an incomplete read and malformed files", {
  expect_identical(sector_read_inputs(file.path(withr::local_tempdir(), "none.csv"))$state, "absent")
  nr <- sector_read_inputs(write_inputs(c(HDR, "concurrent_job_limit,,NOT READ,the page was not opened,2026-12-24", "job_reserve,7,DECIDED,owner,2026-12-24")))
  expect_identical(nr$state, "ok")
  expect_true(is.na(nr$limit))
  expect_equal(nr$reserve, 7)
  expect_false(nr$limit_incomplete)
  ok <- sector_read_inputs(write_inputs(c(HDR, "concurrent_job_limit,47,READ,the plans page,2026-12-24", "job_reserve,7,DECIDED,owner,2026-12-24")))
  expect_equal(ok$limit, 47)
  inc <- sector_read_inputs(write_inputs(c(HDR, "concurrent_job_limit,47,READ,,2026-12-24", "job_reserve,7,DECIDED,owner,2026-12-24")))
  expect_true(is.na(inc$limit)) # a read with no source is not a recorded read
  expect_true(inc$limit_incomplete)
  noreserve <- sector_read_inputs(write_inputs(c(HDR, "concurrent_job_limit,47,READ,the plans page,2026-12-24")))
  expect_true(is.na(noreserve$reserve))
  for (bad in list(c("a,b", "1,2"), c(HDR, "other_input,1,READ,s,2026-12-24"), c(HDR, "job_reserve,x,DECIDED,s,2026-12-24"),
                   c(HDR, "job_reserve,7,DECIDED,s,2026-12-24", "job_reserve,8,DECIDED,s,2026-12-24"),
                   c(HDR, "concurrent_job_limit,5,NOT READ,s,2026-12-24"), c(HDR, "concurrent_job_limit,5,MAYBE,s,2026-12-24"))) {
    expect_identical(sector_read_inputs(write_inputs(bad))$state, "unreadable", info = paste(bad, collapse = " / "))
  }
})

# ---- the account's plan, read with gh, and the number it maps to ------------------------------------------------------------
# The plan names and numbers below are made up for the test; the real table is CONFIG_SECTOR$sector_gh_plan_caps.
test_that("sector_plan_job_cap maps a plan name through the table, ignoring case and spaces, and gives NA with a reason otherwise", {
  tab <- c(aaa = 11, bbb = 22)
  a <- sector_plan_job_cap("Aaa", tab)
  expect_equal(a$limit, 11)
  expect_identical(a$reason, "ok")
  expect_equal(sector_plan_job_cap(" bbb\n", tab)$limit, 22)
  u <- sector_plan_job_cap("zzz", tab)
  expect_true(is.na(u$limit))
  expect_identical(u$reason, "plan_name_not_in_table")
  expect_false(grepl("zzz", u$reason)) # the reason never repeats the name
  for (bad in list(NULL, NA_character_, "", "null")) {
    x <- sector_plan_job_cap(bad, tab)
    expect_true(is.na(x$limit))
    expect_identical(x$reason, "no_plan_field")
  }
  expect_error(sector_plan_job_cap("aaa", c(11, 22)), "table")
  expect_error(sector_plan_job_cap("aaa", c(aaa = 0)), "table")
})

test_that("the public table in config.R is the one the plan cites, with its page and read date", {
  caps <- CONFIG_SECTOR$sector_gh_plan_caps
  m <- regmatches(paste(plan_text(), collapse = " "), regexec("Free ([0-9]+), Pro ([0-9]+), Team ([0-9]+), Enterprise ([0-9]+)", paste(plan_text(), collapse = " ")))[[1L]]
  expect_length(m, 5L)
  expect_identical(names(caps), c("free", "pro", "team", "enterprise"))
  expect_equal(unname(caps), as.numeric(m[-1L]))
  expect_match(CONFIG_SECTOR$sector_gh_plan_caps_url, "^https://docs\\.github\\.com/en/actions/reference/limits$")
  expect_match(CONFIG_SECTOR$sector_gh_plan_caps_read, "^2026-12-23$")
})

test_that("sector_plan_from_output reads what `gh api user --jq .plan.name` printed: a name, or NA with a reason that holds no output", {
  ok <- sector_plan_from_output("planted\n", 0L)
  expect_identical(ok$name, "planted")
  expect_identical(ok$reason, "ok")
  fail <- sector_plan_from_output("HTTP 401: secret-looking text", 1L)
  expect_true(is.na(fail$name))
  expect_identical(fail$reason, "gh_failed")
  for (out in list(character(), "", "null", "  ")) {
    x <- sector_plan_from_output(out, 0L)
    expect_true(is.na(x$name))
    expect_identical(x$reason, "no_plan_field")
  }
  expect_identical(sector_plan_from_output(c("a", "b"), 0L)$reason, "no_plan_field") # one name or none
})

test_that("sector_record_limit writes the limit row of the private file, keeps the reserve row, and the loader reads it back", {
  p <- write_inputs(c(HDR, "concurrent_job_limit,,NOT READ,earlier,2026-12-23", "job_reserve,3,DECIDED,owner,2026-12-24"))
  sector_record_limit(p, 31, "the command and the page", "2026-12-24")
  r <- sector_read_inputs(p)
  expect_identical(r$state, "ok")
  expect_equal(r$limit, 31)
  expect_equal(r$reserve, 3) # untouched
  sector_record_limit(p, NA_real_, "not read: no_plan_field", "2026-12-24")
  r2 <- sector_read_inputs(p)
  expect_identical(r2$state, "ok")
  expect_true(is.na(r2$limit))
  expect_false(r2$limit_incomplete)
  expect_equal(r2$reserve, 3)
  # no file yet: only the limit row is written, so the reserve is still not recorded
  q <- file.path(withr::local_tempdir(), "sub", "new.csv")
  sector_record_limit(q, 31, "src", "2026-12-24")
  r3 <- sector_read_inputs(q)
  expect_equal(r3$limit, 31)
  expect_true(is.na(r3$reserve))
  # a malformed file is not overwritten
  bad <- write_inputs(c("a,b", "1,2"))
  expect_error(sector_record_limit(bad, 31, "src", "2026-12-24"), "malformed|readable")
  expect_identical(readLines(bad), c("a,b", "1,2"))
})

# ---- item 1 and the pre-run gate ----------------------------------------------------------------------------------------------------
sc <- function() sector_scenarios(tables()$verdict, tables()$shards, tables()$full_run, CONFIG_CCD_FULL$shard_size)
item1 <- function(private, w = 72, shards = 2523) {
  s <- sc()
  sector_item1(private, list(sector_wall_budget_hours = w), shards, s$lower_s, s$higher_s)
}

test_that("item 1: a missing, unreadable or incomplete private input is INDETERMINATE with its own reason, never FAIL or PASS", {
  a <- item1(priv(state = "absent"))
  expect_identical(a$outcome, "INDETERMINATE")
  expect_identical(a$reason_class, "private_input_absent")
  expect_identical(c(a$lower_vs_W, a$higher_vs_W), c("NOT_DECIDED", "NOT_DECIDED"))
  expect_identical(item1(priv(state = "unreadable"))$reason_class, "private_input_unreadable")
  expect_identical(item1(priv(limit = NA, reserve = 7))$reason_class, "limit_not_read")
  expect_identical(item1(priv(limit = NA, reserve = 7, limit_incomplete = TRUE))$reason_class, "limit_incomplete")
  expect_identical(item1(priv(limit = 47, reserve = NA))$reason_class, "reserve_not_recorded")
  expect_identical(item1(priv(limit = 47, reserve = 7), w = NA)$reason_class, "budget_not_recorded")
  expect_identical(item1(priv(limit = 47, reserve = 7), w = 0)$reason_class, "budget_not_recorded")
  expect_identical(item1(priv(limit = 7, reserve = 7))$reason_class, "usable_jobs_below_one")
  expect_identical(item1(priv(limit = NA, reserve = NA))$reason_class, "limit_not_read+reserve_not_recorded")
})

test_that("item 1: a W below the lower scenario's time is FAIL; the boundary is not; the band between is INDETERMINATE; at or above the higher is PASS", {
  p <- priv(limit = 47, reserve = 7) # J = 40 in this made-up case
  s <- sc()
  lo <- sector_wall_hours(2523, 40, s$lower_s)
  hi <- sector_wall_hours(2523, 40, s$higher_s)
  expect_lt(lo, hi)
  f <- item1(p, w = lo - 0.01)
  expect_identical(f$outcome, "FAIL")
  expect_identical(f$reason_class, "lower_scenario_above_W")
  expect_identical(c(f$lower_vs_W, f$higher_vs_W), c("ABOVE_W", "ABOVE_W"))
  b <- item1(p, w = lo) # exactly W: at most W, so not a FAIL
  expect_identical(b$outcome, "INDETERMINATE")
  expect_identical(b$reason_class, "middle_band")
  expect_identical(c(b$lower_vs_W, b$higher_vs_W), c("AT_MOST_W", "ABOVE_W"))
  m <- item1(p, w = (lo + hi) / 2)
  expect_identical(m$outcome, "INDETERMINATE")
  expect_identical(m$reason_class, "middle_band")
  g <- item1(p, w = hi) # exactly the higher time: at most W, so PASS
  expect_identical(g$outcome, "PASS")
  expect_identical(g$reason_class, "ok")
  expect_identical(c(g$lower_vs_W, g$higher_vs_W), c("AT_MOST_W", "AT_MOST_W"))
  expect_identical(item1(p, w = hi * 10)$outcome, "PASS")
})

test_that("item 1: a FAIL needs the limit and the reserve; with either unknown the answer is INDETERMINATE even for a tiny W", {
  expect_identical(item1(priv(limit = NA, reserve = 7), w = 0.001)$outcome, "INDETERMINATE")
  expect_identical(item1(priv(limit = 47, reserve = NA), w = 0.001)$outcome, "INDETERMINATE")
})

complete_reads <- function() {
  data.frame(read = c("a", "b"), item = c("1", "7"), value = c("x", "3"), unit = c("", "s"), source = c("cmd one", "cmd two"),
             date_read = "2026-12-24", status = c("READ", "DERIVED"), note = "", stringsAsFactors = FALSE)
}
test_that("the reads check: complete is PASS; a missing value, source or date, or a NOT READ row, is INDETERMINATE; empty is INDETERMINATE", {
  expect_identical(sector_reads_check(complete_reads())$outcome, "PASS")
  expect_identical(sector_reads_check(complete_reads())$reason_class, "ok")
  for (col in c("source", "date_read", "value")) {
    r <- complete_reads()
    r[[col]][2] <- ""
    x <- sector_reads_check(r)
    expect_identical(x$outcome, "INDETERMINATE", info = col)
    expect_identical(x$reason_class, "read_incomplete", info = col)
  }
  r <- complete_reads()
  r$source[1] <- NA
  expect_identical(sector_reads_check(r)$reason_class, "read_incomplete")
  nr <- complete_reads()
  nr$status[1] <- "NOT READ"
  nr$value[1] <- ""
  expect_identical(sector_reads_check(nr)$outcome, "INDETERMINATE")
  expect_identical(sector_reads_check(nr)$reason_class, "not_read")
  expect_identical(sector_reads_check(complete_reads()[0, ])$reason_class, "no_reads")
  pv <- complete_reads()
  pv$status[1] <- "READ_KEPT_OUT"
  pv$value[1] <- ""
  expect_identical(sector_reads_check(pv)$outcome, "PASS") # the value is kept out on purpose; source and date are still needed
  pv$value[1] <- "47"
  expect_error(sector_reads_check(pv), "READ_KEPT_OUT")
  expect_error(sector_reads_check(complete_reads()[, c("read", "value")]), "column")
})

test_that("the pre-run gate precedence: FAIL outranks INDETERMINATE, INDETERMINATE outranks PASS, and PASS needs both parts PASS", {
  mk <- function(o, r = "ok") list(outcome = o, reason_class = r)
  g <- function(a, b) sector_pre_run_gate(mk(a, if (a == "FAIL") "lower_scenario_above_W" else if (a == "INDETERMINATE") "middle_band" else "ok"),
                                  mk(b, if (b == "INDETERMINATE") "not_read" else "ok"))
  expect_identical(g("FAIL", "INDETERMINATE")$outcome, "FAIL") # the measured negative is not hidden by an open read
  expect_identical(g("FAIL", "PASS")$outcome, "FAIL")
  expect_identical(g("INDETERMINATE", "PASS")$outcome, "INDETERMINATE")
  expect_identical(g("PASS", "INDETERMINATE")$outcome, "INDETERMINATE")
  expect_identical(g("INDETERMINATE", "INDETERMINATE")$reason_class, "middle_band+not_read")
  expect_identical(g("PASS", "PASS")$outcome, "PASS")
  expect_identical(g("PASS", "PASS")$reason_class, "ok")
  expect_identical(g("FAIL", "INDETERMINATE")$reason_class, "lower_scenario_above_W") # only the deciding part is named
  expect_error(sector_pre_run_gate(mk("MAYBE"), mk("PASS")), "outcome")
})

test_that("the pre-run gate does not depend on B: item 1 and the pre-run gate are the same whatever the storage figure is", {
  s <- sc()
  a <- sector_item1(priv(limit = 47, reserve = 7), list(sector_wall_budget_hours = 72, sector_hf_free_private_gb = 100), 2523, s$lower_s, s$higher_s)
  b <- sector_item1(priv(limit = 47, reserve = 7), list(sector_wall_budget_hours = 72, sector_hf_free_private_gb = 1), 2523, s$lower_s, s$higher_s)
  expect_identical(a, b)
  rc <- sector_reads_check(complete_reads())
  expect_identical(sector_pre_run_gate(a, rc), sector_pre_run_gate(b, rc))
})

test_that("the outcome table has three columns, five parts, and nothing but outcome words and reason classes", {
  i1 <- item1(priv(limit = 47, reserve = 7), w = 1)
  rc <- sector_reads_check(complete_reads())
  o <- sector_outcome_table(i1, rc, sector_pre_run_gate(i1, rc))
  expect_identical(names(o), c("part", "outcome", "reason_class"))
  expect_identical(o$part, c("item1_wall_time", "step0_reads", "gate0", "lower_scenario_vs_W", "higher_scenario_vs_W"))
  expect_identical(o$outcome[o$part == "gate0"], "FAIL")
  expect_identical(o$outcome[o$part %in% c("lower_scenario_vs_W", "higher_scenario_vs_W")], c("ABOVE_W", "ABOVE_W"))
  expect_false(any(grepl("[0-9]", unlist(o[c("outcome", "reason_class")])))) # an outcome and a reason class never carry a number
})

# ---- the leak scan ---------------------------------------------------------------------------------------------------------------
test_that("the leak scan finds a private value next to its key, in any wording, and nothing else", {
  d <- withr::local_tempdir()
  writeLines(c("The reserve of jobs is 7 here.", "reserve_jobs = 7", "the number 7 alone", "reserve, then 17 jobs", "reserve 7.5 hours",
               "concurrent job limit: 47", "usable jobs = 40", "The limit of 20 jobs is public.", "The reserve is 7.", "reserve 7,000 jobs"),
             file.path(d, "a.md"))
  hits <- sector_held_leaks(d, "a.md", c(job_reserve = 7, concurrent_job_limit = 47, usable_jobs = 40))
  expect_identical(hits, c("a.md:1", "a.md:2", "a.md:9", "a.md:6", "a.md:7")) # a sentence-final period is a leak; 7,000 and 7.5 are other numbers
  expect_identical(sector_held_leaks(d, "a.md", c(job_reserve = 9)), character(0))
  expect_identical(sector_held_leaks(d, "a.md", numeric()), character(0))
  expect_error(sector_held_leaks(d, "missing.md", c(job_reserve = 7)), "missing.md")
})

test_that("sector_held_values lists only what is known, with the usable number derived", {
  expect_identical(sector_held_values(priv(limit = 47, reserve = 7)), c(concurrent_job_limit = 47, job_reserve = 7, usable_jobs = 40))
  expect_identical(sector_held_values(priv(limit = NA, reserve = 7)), c(job_reserve = 7))
  expect_identical(sector_held_values(priv(state = "absent")), numeric())
})

private_path <- function() file.path(project_root, CONFIG_SECTOR$sector_inputs_path)

test_that("no tracked file holds the private values (the scan is able to fail: a value planted in a copy is found)", {
  p <- sector_read_inputs(private_path())
  have <- identical(p$state, "ok") # the file is untracked, so a checkout without it has nothing to scan for
  skip_if(!have, "private inputs file is not in this checkout")
  vals <- sector_held_values(p)
  expect_gt(length(vals), 0L) # a scan with no value to look for is not a clean result
  files <- system2("git", c("-C", shQuote(project_root), "ls-files"), stdout = TRUE)
  expect_gt(length(files), 100L)
  expect_identical(sector_held_leaks(project_root, files, vals), character(0))
  # the plant: a copy of a tracked file with the value written beside its key is found
  d <- withr::local_tempdir()
  txt <- readLines(file.path(project_root, "plans", "0049-sector-scale.md"), warn = FALSE)
  writeLines(txt, file.path(d, "plan.md"))
  expect_identical(sector_held_leaks(d, "plan.md", vals), character(0))
  writeLines(c(txt, paste0("The reserve of jobs is ", vals[["job_reserve"]], ".")), file.path(d, "plan.md"))
  expect_identical(sector_held_leaks(d, "plan.md", vals), paste0("plan.md:", length(txt) + 1L))
})

# ---- where the private file sits, and what config.R holds -----------------------------------------------------------------
test_that("the private folder is ignored by one rule, nothing under raw/ is tracked, and the inputs path sits under it", {
  gi <- readLines(file.path(project_root, ".gitignore"), warn = FALSE)
  expect_identical(sum(gi == "raw/private/"), 1L)
  expect_true(startsWith(CONFIG_SECTOR$sector_inputs_path, "raw/private/"))
  status <- system2("git", c("-C", shQuote(project_root), "check-ignore", "-q", shQuote(CONFIG_SECTOR$sector_inputs_path)))
  expect_identical(status, 0L)
  expect_identical(system2("git", c("-C", shQuote(project_root), "ls-files", "raw"), stdout = TRUE), character(0))
})

test_that("config.R holds the decisions with a date and an issue, and never the account's number or the reserve", {
  expect_identical(CONFIG_SECTOR$sector_wall_budget_hours, 130) # 72 until 2026-12-30, when the owner raised it
  expect_identical(CONFIG_SECTOR$sector_hf_free_private_gb, 100)
  expect_identical(CONFIG_SECTOR$sector_storage_counts, "whole_account")
  expect_identical(CONFIG_SECTOR$sector_filter_bound, "none")
  expect_identical(CONFIG_SECTOR$sector_hf_plan, "free") # the owner's statement of 2026-12-24
  expect_identical(CONFIG_SECTOR$sector_hf_hosting, "new_dataset_free_public_best_effort_one_detector_one_camera") # unchanged by the plan statement; stages renamed 2026-12-25
  expect_false(any(grepl("reserve|usable|concurrent|job_limit", names(CONFIG_SECTOR))))
  src <- readLines(file.path(project_root, "config.R"), warn = FALSE)
  from <- grep("^CONFIG_SECTOR <- list\\(", src)
  expect_length(from, 1L)
  to <- from + which(grepl("^\\)", src[-seq_len(from)]))[1L]
  block <- src[from:to]
  keyed <- grep("^  sector_", block, value = TRUE)
  typed <- keyed[!grepl("CONFIG_PILOT\\$|CONFIG_CCD", keyed)]
  expect_gt(length(typed), 8L)
  expect_true(all(grepl("2026-12-24", typed) | grepl("plans/0049|plans/0038|plans/0053", typed)), info = paste(typed[!grepl("2026-12-24", typed)], collapse = "\n"))
})

test_that("the decisions in the plan's Step 0 results read back equal config.R (W and B are not typed twice unchecked)", {
  txt <- plan_text()
  from <- grep("^### Step 0 \\(2026-12-24\\)", txt)
  expect_length(from, 1L)
  rest <- txt[-seq_len(from)]
  to <- grep("^##", rest)
  sec <- paste(if (length(to)) rest[seq_len(to[1] - 1L)] else rest, collapse = "\n")
  w <- regmatches(sec, regexpr("W \\(wall-time budget\\): [0-9]+ hours", sec))
  b <- regmatches(sec, regexpr("B \\(storage budget\\): [0-9]+ GB", sec))
  expect_length(w, 1L)
  expect_length(b, 1L)
  # Step 0 records the first W (72 hours, not edited afterwards); a later dated section of the plan may record a new one in the same words.
  # The last W the plan records is the one config.R holds.
  expect_equal(as.numeric(gsub("[^0-9]", "", w)), 72)
  all_w <- unlist(regmatches(paste(txt, collapse = "\n"), gregexpr("W \\(wall-time budget\\): [0-9]+ hours", paste(txt, collapse = "\n"))))
  expect_gte(length(all_w), 1L)
  expect_equal(as.numeric(gsub("[^0-9]", "", utils::tail(all_w, 1L))), CONFIG_SECTOR$sector_wall_budget_hours)
  expect_equal(as.numeric(gsub("[^0-9]", "", b)), CONFIG_SECTOR$sector_hf_free_private_gb)
  # the section says the numbers are kept out, and it states no wall time of the owner's limit
  expect_match(sec, "kept out", fixed = TRUE)
})

step0_section <- function() {
  txt <- plan_text()
  from <- grep("^### Step 0 \\(2026-12-24\\)", txt)
  rest <- txt[-seq_len(from)]
  to <- grep("^##", rest)
  paste(if (length(to)) rest[seq_len(to[1] - 1L)] else rest, collapse = "\n")
}

test_that("the plan's Step 0 results state the pre-run gate outcome the committed table holds, and the Hugging Face plan config.R holds", {
  sec <- step0_section()
  g <- utils::read.csv(file.path(project_root, "plans", "sector_step0_gate0.csv"), stringsAsFactors = FALSE, colClasses = "character")
  gate <- g$outcome[g$part == "gate0"]
  expect_length(gate, 1L)
  hit <- regmatches(sec, regexpr("\\*\\*Gate 0: [A-Z]+\\.\\*\\*", sec))
  expect_length(hit, 1L)
  expect_identical(hit, paste0("**Gate 0: ", gate, ".**"))
  # the Hugging Face plan: the statement, its date, and the two facts of item 4 with no number typed here
  expect_identical(CONFIG_SECTOR$sector_hf_plan, "free")
  expect_match(sec, "free plan", fixed = TRUE)
  expect_match(sec, "2026-12-24", fixed = TRUE)
  expect_match(sec, "best-effort", fixed = TRUE)
  expect_match(sec, "the free plan's one stated figure", fixed = TRUE) # B, and that it is a recommendation, not a size the host grants
  expect_match(sec, "not a size the host grants", fixed = TRUE)
  expect_match(sec, "\"Best-effort\"", fixed = TRUE)
  expect_match(sec, CONFIG_SECTOR$sector_hf_storage_url, fixed = TRUE)
  expect_match(sec, "replaced on the same day, before any run", fixed = TRUE) # the earlier ceiling is named once, as replaced
  room_txt <- regmatches(sec, regexpr("room is [0-9]{1,3}(,[0-9]{3})+ bytes", sec)) # the room is typed once in prose: it must equal the code's
  expect_length(room_txt, 1L)
  tb <- tables()
  expect_equal(num_in(sub(" bytes$", "", sub("^room is ", "", room_txt))), sector_room_bytes(CONFIG_SECTOR, sector_hosted_bytes(tb$full_run, tb$shards)))
  expect_match(sec, "within the room", fixed = TRUE)
  expect_match(sec, "over the room", fixed = TRUE)
  expect_match(sec, "paid plan", fixed = TRUE)
  expect_match(sec, "gate B", fixed = TRUE)
  expect_false(grepl("The Hugging Face plan of the account is not recorded", sec, fixed = TRUE))
})

test_that("the frozen part of the plan above Results is unchanged by step 0 (the Results heading and what follows is where it is appended)", {
  txt <- plan_text()
  res <- grep("^## Results$", txt)
  expect_length(res, 1L)
  expect_identical(txt[res + 2L], "Not yet run.")
})

# ---- the committed tables ----------------------------------------------------------------------------------------------------------
test_that("the committed step-0 tables have the agreed columns and no private value, wall time or account number", {
  reads_p <- file.path(project_root, "plans", "sector_step0_reads.csv")
  gate_p <- file.path(project_root, "plans", "sector_step0_gate0.csv")
  if (!expect_tracked(c(reads_p, gate_p))) {
    return(invisible())
  }
  expect_identical(plan_csv_problems(reads_p), character(0))
  expect_identical(plan_csv_problems(gate_p), character(0))
  r <- utils::read.csv(reads_p, stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
  g <- utils::read.csv(gate_p, stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
  expect_identical(names(r), c("read", "item", "value", "unit", "source", "date_read", "status", "note"))
  expect_identical(names(g), c("part", "outcome", "reason_class"))
  expect_true(all(r$status %in% c("READ", "READ_KEPT_OUT", "NOT READ", "DERIVED")))
  expect_true(all(r$date_read == "2026-12-24"))
  # the account's number: its row has no value in this public table
  lim <- r[r$read == "concurrent_job_limit", ]
  expect_identical(nrow(lim), 1L)
  expect_identical(lim$value, "")
  expect_true(lim$status %in% c("NOT READ", "READ_KEPT_OUT"))
  # nothing like a wall time of the sector, a job count or a reserve
  expect_false(any(grepl("reserve|usable|wall", c(r$read, r$value, r$note, r$unit), ignore.case = TRUE)))
  expect_false(any(grepl("wall", names(g)))) # no wall-time column
  expect_true(all(g$outcome %in% c("PASS", "FAIL", "INDETERMINATE", "AT_MOST_W", "ABOVE_W", "NOT_DECIDED")))
  expect_true(all(grepl("^[A-Za-z_+]+$", g$reason_class)))
  expect_identical(g$part, c("item1_wall_time", "step0_reads", "gate0", "lower_scenario_vs_W", "higher_scenario_vs_W"))
  # the gate is what its parts say (the precedence rule), read back from the committed rows
  parts <- g$outcome[g$part %in% c("item1_wall_time", "step0_reads")]
  want <- if ("FAIL" %in% g$outcome[g$part == "item1_wall_time"]) "FAIL" else if (any(parts != "PASS")) "INDETERMINATE" else "PASS"
  expect_identical(g$outcome[g$part == "gate0"], want)
})

test_that("the committed reads cite the pilot run, and the retention is the number the setting call returned", {
  r <- utils::read.csv(file.path(project_root, "plans", "sector_step0_reads.csv"), stringsAsFactors = FALSE, colClasses = "character", na.strings = character())
  expect_true(all(grepl(CONFIG_SECTOR$sector_pilot_run_id, r$source[r$read %in% c("pilot_nix_restore_seconds_median", "pilot_nix_build_seconds_median")], fixed = TRUE)))
  expect_identical(r$value[r$read == "log_retention_days"], "90")
  expect_match(r$source[r$read == "log_retention_days"], "artifact-and-log-retention", fixed = TRUE)
  expect_identical(r$value[r$read == "hosted_bytes_floor"], "5640646265")
  expect_identical(r$value[r$read == "nix_cache_key_hit"], "TRUE")
  expect_match(r$source[r$read == "max_parallel_default_text"], "https://docs.github.com/", fixed = TRUE)
})

# ---- the writer --------------------------------------------------------------------------------------------------------------------------
test_that("the tables are written once and never overwritten", {
  d <- withr::local_tempdir()
  i1 <- item1(priv(limit = 47, reserve = 7), w = 1)
  rc <- sector_reads_check(complete_reads())
  o <- sector_outcome_table(i1, rc, sector_pre_run_gate(i1, rc))
  paths <- sector_write_tables(complete_reads(), o, d)
  expect_identical(basename(paths), c("sector_step0_reads.csv", "sector_step0_gate0.csv"))
  expect_true(all(file.exists(paths)))
  expect_error(sector_write_tables(complete_reads(), o, d), "Refusing")
})
