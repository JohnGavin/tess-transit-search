# Plan 0049: run the search over a whole sector (GitHub #85)

- **What:** search 628,730 stars (Sector 98 of the TESS space telescope) for the repeating dips in brightness that a planet makes when it crosses its star. It runs on GitHub's computers.
- **Status, 2026-12-27:** stage 1 of 3 ran without errors but failed its check. The owner accepted the three changes below. They are built, and stage 1's missing search results are now saved and complete ([plan 0053](0053-sector-results-fewer-jobs.md)).
- **Stage 2 approved, 2026-12-30** ([issue #85](https://github.com/JohnGavin/tess-transit-search/issues/85)): the owner gave the go-ahead after both failures below were set out (last fold). It starts once the 130-hour limit, the per-star test and the per-star file code are merged. About time, decided 2026-12-30: at 10 jobs at a time the other two stages take about 120 hours, so the limit is raised from 72 to 130 hours, with 8 units a job.
- **Failure 1, waiting:** half of the jobs took 2 hours or more to start, for about 22 minutes of work each. The limit is 10 % of the work time. The cause is the queue: 110 jobs, 10 at a time.
- **Failure 2, size:** the whole sector would take 173 GB. The limit is 100 GB.
- **Also found:** the jobs saved each star's brightness over time, but not its search result or fetch status.

**The three changes, accepted 2026-12-27**

1. Save every star's search result and fetch status, and check that they are there. Run the stage 1 searches again, and fetch again the few stars that have no saved data.
2. For the remaining stars, store only the 10-minute and 30-minute averages: about 47 GB for the whole sector. The full data can be fetched again from the archive.
3. Give each job several batches of stars and start at most 10 jobs at a time, so that no job queues.

| Stage | Stars it adds | State |
|---|---|---|
| 1. One detector (one camera chip) | 27,279 | ran 2026-12-25, check failed; search results added 2026-12-27 |
| 2. The rest of that camera | 108,681 | approved 2026-12-30, not started: waits for three merges |
| 3. The rest of the sector | 492,770 | not started, waits for stage 2 |

The full record is folded below; the evidence for this summary is in the last fold. The rules were fixed before the run, so their wording is unchanged.

<details>
<summary>How and when this plan was written</summary>

Written 2026-12-23, BEFORE any code, workflow, setting or run for it exists. A plan only: nothing was built, run or
fetched from MAST or uploaded to Hugging Face to write it, and no star was analysed. Files and rows were read at
origin/main cf8f3a3 (`VERSION` 0.1.25). Public documentation pages were fetched with `curl` on 2026-12-23; each is cited
where it is used. The predictions, decision rules and proposed thresholds below are not edited afterwards; results go in
a separate commit, under "Results". The exceptions are the revision after review round 1 (2026-12-23) and the one after
review round 2 (2026-12-24), both made before any stage ran and listed finding by finding in "Review round 1
(2026-12-23)" and "Review round 2 (2026-12-24)" at the end.

</details>

<details>
<summary>Terms used: the words in this plan</summary>

This list replaces three paragraphs that the reviews below call "Terms used".

**The sky and the telescope**

- **TESS:** the Transiting Exoplanet Survey Satellite, a space telescope that watches the sky in strips.
- **Sector:** one of those strips. This project works on Sector 98.
- **Detector:** one camera-and-CCD pair. A CCD (charge-coupled device) is a light-sensing chip. A sector has 4 cameras with 4 CCDs each, so 16 detectors ([`ccd_slice_selection.csv`](ccd_slice_selection.csv) has 16 rows).
- **TIC number:** a star's name in the TESS Input Catalog.
- **TESS magnitude:** a star's brightness in the TESS band. A smaller number is brighter.
- **TESSMAG:** the keyword in the header of a fetched QLP file that holds the TESS magnitude ([`R/fetch.R`](../R/fetch.R), line 29).
- **R.A. and Dec.:** right ascension and declination, a star's two sky coordinates, like longitude and latitude.
- **Light curve:** a star's brightness against time.
- **Cadence:** one time sample of a light curve (one exposure).

**Where the data come from and go**

- **QLP:** the Quick-Look Pipeline, the team at MIT (the Massachusetts Institute of Technology) whose light curves we read.
- **MAST:** the Mikulski Archive for Space Telescopes, where those files are fetched from.
- **HF, the Hub:** Hugging Face and its hosting service, where the derived tables are stored.
- **Commit on HF:** one upload action to a dataset.
- **Squash:** merging a Hugging Face repository's whole history into one commit, so old versions stop counting toward storage. It "cannot be undone" (item 5).
- **HTTP 429:** a server's "too many requests" answer.
- **IP address:** the network address a server sees a request come from.

**The search**

- **BLS:** box least squares, the search for a repeating flat-bottomed dip in a light curve (astropy's implementation, plan 0007).
- **Period grid:** the list of trial repeat times the search tries.
- **SNR:** signal-to-noise ratio.
- **Flipped search:** the same search on the light curve turned upside down, so anything it finds is noise. Its tail sets the noise cutoff (plan 0021).
- **Injection-recovery:** adding fake transits to real light curves and counting how many the search finds again.
- **Detection efficiency:** the share of those it finds.
- **False-alarm rate:** how often noise alone gives a result as strong as a candidate.

**The files**

- **Shard:** 250 stars processed as one unit (plan 0020).
- **Parquet:** a column-oriented file format. **DuckDB** is the query engine that reads it.
- **Glob:** a file-name pattern with wildcards (for example `shard-*.parquet`) that reads many files at once.
- **Manifest row:** the one row per star, in the manifest table, that records whether its file was fetched.
- **Synthetic index:** a table with the real columns and made-up values, used only to time a read. It holds no real star.

**The machines**

- **GitHub Actions:** GitHub's job runner. A **runner** is the machine one job runs on.
- **Matrix:** starts one job per value of a list (here, per shard).
- **Dispatch:** one manual start of a GitHub Actions workflow run.
- **Chunk:** the set of at most 256 shards that one dispatch starts.
- **Stage A, B, C:** the older names of stages 1, 2 and 3 in the table at the top.
- **Gate:** the check that ends a stage. The next stage starts only on a pass, or on the owner's written go-ahead.
- **Preflight:** a check run before anything starts.
- **Concurrent-job number:** how many Actions jobs the account may run at the same time.
- **Nix:** the package manager that builds this project's R and Python environment.
- **Cold start:** a job that has to build that environment because no saved copy (cache) of it is available.
- **RSS:** resident set size, the memory a running job holds in RAM.
- **Lower and higher scenario:** the two job times that bracket the projection (1,005 s and 1,314.8 s).

</details>

<details>
<summary>The question, and why the laptop does not run this</summary>

## Question

Plans 0020, 0021 and 0038 showed that one detector can be fetched, reduced, hosted and searched in shards, and that a
shard can run as one job of a GitHub Actions matrix (plan 0038 verdict GO, run 47533762038). Issue #85 asks for the plan
for a whole sector, and the charter's "Done (prototype)" line (GitHub #5) needs one:

**Can Sector 98 be fetched, reduced, hosted and searched end to end on GitHub Actions, within the limits of GitHub, MAST
and Hugging Face, in a wall time and a hosted size the owner accepts, and with what filter if it cannot?**

This plan does not run anything. It fixes, before any code, what is already measured, what must be read or measured, the
rule that decides each open item, the stages with a gate between them, and what the owner decides.

## Premise check (done before writing)

- `git log --all --oneline --grep "#85"` and `git branch -a --list "*sector*"`: nothing but this branch. `plans/` holds no
  file numbered 0049; the plans that mention a whole-sector run (0019, 0038, 0041) list it as left open.
- `gh pr list --state all --search "sector-scale OR 0049 OR #85"`: no pull request for it.
- Verdict: **OPEN**. Nothing was found that does this plan. Issue #10 (the storage prototype) is already closed;
  its open rows were moved to #85 (plan 0041, Step 1).

## The laptop does not run the sector

The laptop runs short jobs only. The sector fetch alone was projected at about 42.7 h at 8 workers on the laptop (plan
0020, "Sector extrapolation"), and a sector run must also not depend on the laptop being on. So every stage below that
fetches, searches or uploads runs on GitHub Actions. The laptop only does short work: reading pages, writing this plan,
running tests, and parsing a finished run's logs into committed tables.

</details>

<details>
<summary>What was already measured, and the projections from it</summary>

## What is already measured (the inputs of every projection below)

| Quantity | Value | Source |
|---|---|---|
| stars in the Sector 98 target list | 628,730 | `plans/ccd_slice_selection.csv`, column `n_stars` summed over 16 rows |
| shards in the sector (each detector cut into runs of 250 stars) | 2,523 | the same table, `sum(ceiling(n_stars / 250))`; equals the `bound` of the `projected_sector_hours_*` rows of `plans/actions_pilot_verdict.csv` |
| shards in the smallest detector (camera 3, CCD 2, 27,279 stars) | 110 | the same table, same formula |
| shards in the smallest camera (camera 3) | 546 | the same table, same formula, summed by `camera` (cameras 1, 2, 3, 4: 711, 575, 546, 691) |
| median job of one shard on a runner | 1,314.8085 s | `plans/actions_pilot_verdict.csv`, row `job_seconds_median` (setup, fetch, write, search, upload, listing, read back; NOT the runner start or the Nix restore) |
| the parts of that job (medians of 4 shards) | setup 90.431 s; fetch plus write 471.521 s; search 715.664 s; upload 29.607 s; read back 5.053 s | `plans/actions_pilot_shards.csv`, columns `setup_seconds`, `fetch_seconds` + `write_seconds`, `search_seconds`, `upload_seconds`, `readback_seconds` (the medians do not add to the job median exactly) |
| search is the largest part of a job | 715.664 / 1,314.8085 = 0.544 | the two rows above |
| peak memory of a job | 975,130,624 bytes (limit 2 x 10^9) | `plans/actions_pilot_verdict.csv`, row `peak_rss_bytes` |
| MAST failures on HTTP 429 in the pilot | 0 stars (4 concurrent jobs) | the same file, row `mast_failed_429_stars`; a lower bound only, plan 0038 Amendment A3 |
| hosted bytes of the pilot shards | 242,722,701 bytes for 1,000 stars (4 shards, 4 files each, 16 files) | `plans/actions_pilot_shards.csv`, column `bytes` summed |
| hosted bytes of the production detector | 5,397,923,564 bytes for 63,412 stars (254 shards, 4 layers each) | `plans/ccd_full_run.csv`, column `shard_bytes`, and `n_stars` |
| share of each hosted layer (5,000-star slice) | full cadences 40.3 %, per-star file 38.2 %, 10-minute bins 15.8 %, 30-minute bins 5.7 % | `plans/run_log.csv`, rows with `run` = `ccd-5k`, `stage` = `1c-hf-stage`, steps `file:cadences.parquet`, `file:cadences_by_star.bin`, `file:cadences_10min.parquet`, `file:cadences_30min.parquet`, column `bytes_out` |
| search seconds per star, laptop | 0.7564 s (median over 254 shards of `search_seconds / n_ok`); 0.836 s (median per star) | `plans/ccd_search_shards.csv`; `plans/ccd_search_measured.csv`, row `median search_one seconds per star` |
| search seconds per star, runner | 2.9380 s (median over 4 shards of `search_seconds / n_search_ok`) | `plans/actions_pilot_shards.csv` |
| search ratio, runner to laptop | 6.36 per shard (715.664 / 112.5425); 3.88 per star (2.9380 / 0.7564) | `plans/actions_pilot_verdict.csv`, row `search_ratio`; the two rows above |
| usable share and rows per usable star | pilot detector (median over its 4 shards) 0.976 and 12,062; laptop detector aggregate share 0.5526 (35,039 / 63,412) and aggregate rows per usable star 7,839.5 (274,686,647 / 35,039); laptop detector median over shards 0.576 and 7,892.3 | `plans/actions_pilot_verdict.csv`, rows `usable_share`, `rows_per_usable_star` (the pilot value and the laptop median); `plans/ccd_full_run.csv`, columns `n_usable`, `rows_kept`, `n_stars` (the aggregates) |
| reads across many shard files | filter by `tic_id` over 254 files 17.446 s; the same filter on the one shard file the index names 1.332 s; full scan of the flux column 316.773 s with HTTP retries | `plans/run_log.csv`, rows `ccd_full_read:glob_pruned:prune_vs_scan`, `ccd_full_read:shard_pruned:prune_vs_scan`, `ccd_full_read:baseline:prune_vs_scan` |
| Nix cold build, Nix store cache | a cold build took 57 to 68 minutes; one cache is about 1.86 GB | `.github/workflows/tests.yml`, header comment (a recorded comment, not a table) |

**Three cautions that apply to every projection.** (1) The pilot's 1,000 stars are the lowest `tic_id`s of one detector,
not a random sample (plan 0038), and its usable share and rows per usable star differ from the production detector's
(row above). So the pilot's job time and bytes per star are one detector's, and the sector's other 15 detectors are
unmeasured. (2) The runner-to-laptop search ratio mixes the machine with the stars (more rows per star means a longer
baseline and a larger period grid, plan 0021); the pilot did not separate them. (3) A star's detector is predicted, not
read. `R/ccd_slice.R` (lines 1-7) labels each target-list star by its nearest labelled neighbours on the sky, because the
QLP target list holds no camera or CCD; `plans/ccd_slice_selection.csv` has a column `n_unanimous` for the stars whose
neighbours agree. So every `n_stars` count, every shard count, every `cam<c>-ccd<d>` folder and filter (b) of item 9 rest
on predicted labels. The fetched file's own header gives the camera and CCD (`R/fetch.R`, lines 30-31); how often the two
disagree is TO BE MEASURED on each stage's detectors (item 3), not assumed.

## Projections, derived by arithmetic from the table above

All derived values are computed by code from the cited tables when the sector job list is built (step 1); the values here
were computed once with DuckDB from the same files and are the numbers the later code must reproduce.

**Wall time.** With one shard per job, J jobs running at once and the pilot's median job, wall time is
`ceiling(shards / J) x 1,314.8085 s`. These are approximate, not bounds. They leave out the runner start and the Nix
restore, which are not in the 1,314.8085 s (TO BE MEASURED, item 7), so they read low. They count whole rounds, so they
read high for a partial last round (stage A at J = 20 is 2.19 h by rounds and 2.01 h as a queue,
`110 x 1,314.8085 / 20 / 3,600`; stage B 10.23 h by rounds, 9.97 h as a queue; stage C 46.38 h by rounds, 46.07 h as a
queue). And the pilot's mean job, 1,353.2 s (mean of the four shards' seven timing columns in
`plans/actions_pilot_shards.csv`: 1,069.816, 996.508, 1,786.539, 1,559.801), is above the median used.

| Stage (shards) | J = 20 | J = 40 | J = 60 |
|---|---|---|---|
| A: the smallest detector (110) | 6 rounds, 2.19 h | 3 rounds, 1.10 h | 2 rounds, 0.73 h |
| B: the smallest camera (546; includes A) | 28 rounds, 10.23 h | 14 rounds, 5.11 h | 10 rounds, 3.65 h |
| C: the whole sector (2,523) | 127 rounds, 46.38 h | 64 rounds, 23.37 h | 43 rounds, 15.70 h |

The 20, 40 and 60 are the concurrent-job limits of the GitHub Free, Pro and Team plans on standard hosted runners,
read from <https://docs.github.com/en/actions/reference/limits> on 2026-12-23 ("Job concurrency limits for GitHub-hosted
runners": Free 20, Pro 40, Team 60, Enterprise 500). Which one applies to the owner's account is TO BE READ (item 1). The
20-job, whole-sector value, 46.38 h, equals the `projected_sector_hours_at_20_jobs` row of
`plans/actions_pilot_verdict.csv` (46.3835), which checks the arithmetic. Total work is `2,523 x 1,314.8085 s = 921.5
job-hours`.

**Scenario with the production detector's usable share.** If the sector's usable share is 0.5526 (the production
detector's) instead of the pilot's 0.976, a shard has 0.5526 x 250 usable stars to search, and the search part becomes
`2.9380 s x 0.5526 x 250 = 406 s` instead of 715.664 s (0.5526 is the aggregate share of the production detector, see
the table), so the job is `1,314.8085 - 715.664 + 406 = 1,005 s` (1,005.03 s unrounded). Whole
sector: 127 x 1,005.03 s = 127,639 s = 35.5 h at J = 20 (an earlier draft said 35.4 h; 127 x 1,005.03 / 3,600 = 35.455); 64 rounds = 17.9 h at 40; 43 rounds = 12.0 h at 60. The true sector value lies
between the two scenarios only if the other detectors lie between these two detectors; that is not known until stage B.

**Hosted size.** Bytes per star: production detector 5,397,923,564 / 63,412 = 85,125; pilot detector 242,722,701 / 1,000 =
242,723. Times 628,730 stars: **53.5 GB** at the production rate and **152.6 GB** at the pilot rate. The two rates differ
by the usable share and the rows per usable star (0.976 / 0.5526 = 1.77; 12,062 / 7,892 = 1.53; 1.77 x 1.53 = 2.7, and
242,723 / 85,125 = 2.85), so size follows how many stars have usable rows, which only stages A and B measure. The 53 GB of
plan 0020 is the lower of the two.

**Files.** 4 files per shard (plan 0020 layers; 16 files for 4 shards in the pilot, `n_files` column of
`plans/actions_pilot_shards.csv`): 4 x 2,523 = 10,092 shard files, plus a few top-level tables.

**Matrix runs.** A job matrix can generate at most 256 jobs per workflow run (same limits page, "Job Matrix"). With one
shard per job the sector needs `ceiling(2,523 / 256) = 10` workflow runs. With 10 shards per job it needs 253 jobs (one
run). A 10-shard job lasts `90.431 + 10 x (1,314.8085 - 90.431) = 12,334 s = 3.43 h`, under the 6-hour job limit of the
same page ("Job execution time", all GitHub-hosted runners). Plan 0038 kept a third of margin under its timeout, so a job
should not exceed two thirds of 6 h = 4 h, which allows at most 11 shards per job
(`(14,400 - 90.431) / (1,314.8085 - 90.431) = 11.69`, rounded down). The whole sector with 10 shards per job: 44.54 h at
J = 20, 23.98 h at 40, 17.13 h at 60 (`ceiling(253 / J)` rounds of 12,334 s). The saving over one shard per job is small
(44.54 h against 46.38 h at J = 20) and a longer job gives coarser rounds (17.13 h against 15.70 h at J = 60); what it
changes is the number of Nix restores, setup downloads and HF commits (items 2, 4 and 7).

**HF commits.** One commit per shard job is 2,523 commits for the sector, against 32 batch commits for the production
detector (plan 0020, `plans/ccd_full_upload_log.csv`). 253 commits with 10 shards per job.

</details>

<details>
<summary>The nine open questions, each with the rule that decides it</summary>

## The nine open items

Each item gives what is measured, what must be read or measured before the run, the rule fixed now (PASS, FAIL or
INDETERMINATE), and what the owner decides. INDETERMINATE is never counted as a pass.

<details>
<summary>1. How many jobs can run at once, and so how long it takes</summary>

### 1. Concurrent Actions jobs, and so the wall time

- **Measured.** Nothing for the owner's account. The 20 in `config.R` (`CONFIG_PILOT$pilot_projection_jobs`) is a MANUAL
  figure with a waiver (page read 2026-12-12, issue 51).
- **Read now.** The page above lists a limit per plan (Free 20, Pro 40, Team 60, Enterprise 500) and says GitHub Support can
  raise it. Standard hosted runners are free in public repositories; larger runners are billed even there
  (<https://docs.github.com/en/billing/concepts/product-billing/github-actions>, read 2026-12-23). The page that explains
  `max-parallel` (a setting that caps how many matrix jobs run at once) is TO BE READ (workflow syntax page).
- **To read.** The number of jobs the account may run at once, from the account's own billing and plans page. Record only
  that number, with its source (the page) and the date read. The plan's name is not recorded in this public repository.
  The number of concurrent jobs already used by other workflows of the account (`tests.yml` runs on every change) is TO BE
  MEASURED, so the sector run leaves room for them.
- **Rule.** J is the confirmed limit minus a reserve the owner sets. Whole-sector wall time at J is computed from the
  table above in two scenarios: the higher (1,314.8085 s a job, the pilot's) and the lower (1,005.03 s a job, the
  production detector's usable share). Outcomes, exhaustive and exclusive, in this order: INDETERMINATE if J, W or the
  reserve is not recorded; FAIL if the lower scenario's time is above W (above W even at the lower job time, so item 9's
  filter applies before any run); PASS if the higher scenario's time is at most W; otherwise (lower at most W, higher above
  W) INDETERMINATE, the declared middle band, and the owner decides. PASS uses the higher scenario, so a PASS does not
  depend on the sector being kinder than the pilot.
- **At gate B** the time is recomputed, not carried over: `ceiling(jobs / J) x (median measured job seconds of stage B +
  median measured start-up seconds per job, item 7)`, with the same outcomes (PASS at most W; FAIL above W; INDETERMINATE
  if stage B's job seconds or start-up seconds were not recorded). Here `jobs` is 2,523, the whole sector, so the figure
  is comparable with W as at gate 0. The time still to run is reported next to it with `jobs` = 1,977 (2,523 - 546, the
  shards left for stage C), and is not compared with W. Stage B is one camera, so this is an estimate of the sector and is
  reported as one.
- **Owner decides.** The reserve and W, and whether to ask GitHub Support to raise the limit. No default is proposed
  for W: it is a wish, not a measurement. W, the reserve and B are set in step 0, after the projections above (which are
  from the already measured pilot) and before any run; they are recorded in a dated commit and not changed after a stage
  result is seen. **Disclosure, an owner decision.** This repository is public, and the mapping above (20, 40 and 60 to
  three plan names) is public too, so a recorded concurrent-job number, or a J derived from it, tells a reader which
  account plan the owner has. The owner decides, before step 0, one of two: (i) accept this knowingly and record the
  number in the repository; or (ii) keep the number and the reserve outside this public repository and commit only what is
  derived from them (the gate outcome and the wall times as compared with W). The plan proposes neither.

</details>

<details>
<summary>2. Cutting the sector into jobs</summary>

### 2. Cutting a sector into jobs

- **Measured.** One shard per job works (plan 0038). Jobs of several shards do not exist yet.
- **Read now.** At most 256 matrix jobs per run, 6 hours per job, 35 days per workflow run including waiting (limits page,
  2026-12-23). Jobs beyond J wait in the queue.
- **Rule.** Default: one shard per job, the sector in chunks of at most 256 shards, so at least 10 dispatches (stage A 110 shards
  is 1 chunk, stage B 436 new shards 2 chunks, stage C 1,977 shards 8 chunks: 11 in all, by `ceiling`; 1,977 = 7 x 256 +
  185), the chunks taken from a job list written by code from `plans/ccd_slice_selection.csv`, never typed. Switch to jobs of S shards
  (S at most 11 as above, code change needed, its own tests first) only if stage A shows setup plus Nix restore above the
  threshold in item 7, or HF commits failing in item 4. FAIL: a chunk with more than 256 jobs, a job whose projected
  seconds exceed two thirds of 6 h, or a shard listed twice or in no chunk (checked by code on the job list). PASS: the
  job list is built and none of those holds. INDETERMINATE: the job list cannot be built (the selection table is
  unreadable). FAIL outranks INDETERMINATE: if the list is built and any check fails, the result is FAIL.
- **Workflow note.** The pilot workflow's `concurrency` group cancels an in-progress run when another starts
  (`.github/workflows/shard-pilot.yml`). A sector workflow with several dispatches must key the group on the run label so
  chunks do not cancel each other; `tests/testthat/test-ci-budget.R` still requires a timeout and a cancelling group.
- **Owner decides.** Who starts the chunks (by hand, one dispatch each, is assumed); whether jobs of several shards are
  worth a code change if stage A asks for it.

</details>

<details>
<summary>3. Folders, and the index of stars</summary>

### 3. Layout: per-detector folders and a sector index

- **Measured.** Production layout: four layer folders, one file per shard each (plan 0020). Plan 0020 "What would need to
  change" asks for sub-folders per detector and a sector index.
- **Read now.** HF recommends fewer than 100k files per repo and fewer than 10k entries per folder
  (<https://huggingface.co/docs/hub/storage-limits>, read 2026-12-23). The sector's 10,092 shard files are under 100k.
  A flat layer folder would hold 2,523 entries (4 layers x 2,523), under 10k, so the folder limit alone does not force
  per-detector folders; plan 0020's reason is the other one: a scan of 254 files already met HTTP 429 (3,515 requests,
  plan 0020 notes), so a reader of one detector should not list the sector.
- **Proposed layout (a design, to be checked by the rule).**
  `<sector prefix>/<stage label>/cam<c>-ccd<d>/<layer>/shard-NNNNN.<ext>`. The stage label (the pilot guard's new label for
  that dispatch or re-run, item 4) is the folder directly under the sector prefix, so each stage, chunk or re-run writes to
  its own new path and the guard's refusal of a used prefix holds. There is one index table per detector (as plan 0020's
  `star_index.parquet`), and one sector index `star_index.parquet` over all detectors (tic_id, detector, shard, offset,
  bytes, rows, stage label, header detector). Both kinds are derived tables, written by code from the committed
  accepted-copy table, under their own new label (an index label, so the guard's refusal of a used prefix holds):
  `<sector prefix>/<index label>/cam<c>-ccd<d>/star_index.parquet` for each detector and
  `<sector prefix>/<index label>/star_index.parquet` for the sector. A detector's shards may sit under several stage labels
  (a re-run has its own), so its index is not stored beside them; each of its rows names the stage label of the accepted
  copy. **Which detector the column holds.** The `detector` column holds the predicted label, the one the star was sliced
  under, which is also the folder its shard sits in (caution 3). The `header detector` column holds the camera and CCD
  read from the fetched file's own header; it is TO BE READ per star at each stage. The share of stars where the two
  differ is reported per detector at gates A and B (a report, not a judged value); a mismatch moves no file. The sector index is written by code at the end of stage C from a committed table, written by
  code from the job logs, that names ONE accepted copy per shard (the newest copy that passed the commit and Hub listing
  checks). A superseded copy (from a failed or repeated job) stays hosted but is not in the sector index and is listed in a
  second committed table of orphans (path, bytes). Deleting a hosted file is an owner decision and is never automatic. A
  reader therefore follows the index, never a glob over the sector. Plan 0020 projected about 5.1 MB for the sector index,
  but that figure is for its **lean** index (`plans/0020-shard-stream.md`, line 198; the lean index's columns are tic_id,
  shard, cad_offset, cad_bytes, cad_rows, line 46). The index proposed here adds the detector, stage label and header
  detector columns, so it will be larger than 5.1 MB, by an amount TO BE MEASURED (the new columns repeat a few values,
  so they may compress well; that is not assumed). Every "about 5.1 MB" below is therefore a floor, not an estimate of the
  proposed index. Its read time at that size is TO BE MEASURED (plan 0020 priced 2.4 MB at +0.07 to +0.3 s, i.e. 0.03 to 0.14 s per MB,
  which would be about 0.15 to 0.71 s for 5.1 MB; a derived range, not a measurement).
- **Where the full-size index can be built.** The 628,730-row list is NOT committed. `plans/ccd_slice_selection.csv` holds
  only per-detector counts (16 rows), and the QLP target list is a download that holds only TIC ID, R.A. and Dec. (QLP
  page, <https://archive.stsci.edu/hlsp/qlp>, read 2026-12-23); the detector of a star is not known until its file is read
  (`R/ccd_slice.R`, header comment). So a full-size index cannot be built from committed files without a fetch. Gate B
  therefore reads only the stage-B index: camera 3, 135,960 of 628,730 stars (27,283 + 27,279 + 40,726 + 40,672, from
  `plans/ccd_slice_selection.csv`; 135,960 / 628,730 = 0.2162), which is about 5.1 MB x 0.2162 = 1.1 MB at plan 0020's
  rate. That reading is partial. The full-size reading is made at gate C.
- **A cheaper, earlier size test (separate from the gate C reading).** Gate C is the first time a full-size index is read,
  after the whole sector is hosted. A read over 2 s is not a point of no return (the index is derived and the fallback is
  the lean per-detector index, plan 0020 D5), but it would leave gate C at FAIL late. So at gate B, as step 1's tested code
  allows, a **synthetic index** of 628,730 rows is built with the real schema (row counts per detector from `n_stars` in
  `plans/ccd_slice_selection.csv`; made-up tic ids, shard numbers and offsets, no real star), uploaded to a scratch index
  label of its own (its bytes go into the orphan table, item 4), and read by the first-star reader. It is reported as a **size test** and never as the gate C reading;
  it cannot supply item 3's PASS. Its caveat is stated with it: made-up values compress differently from real ones, so
  its file size and read time are an estimate of the real index's, which gate C measures. It has its own three outcomes
  (below).
- **Rule.** Four structural checks by code on the job list and the Hub listing: no path outside the sector prefix; no two
  shards with one path; exactly one accepted copy per shard in the sector index; no folder with 10,000 or more entries
  (limit as read today). A structural check is PASS or FAIL, and INDETERMINATE only when the Hub listing cannot be read.
  Then up to three **index readings**, each by the first-star reader against the one-star target
  `CONFIG$read_one_star_target_s` (`config.R`, line 572, value 2 s; plan 0020 D5 says "under"): the partial reading of the
  stage-B index (gate B), the size test on the synthetic index (gate B) and the full-size reading of the real index (gate
  C). Each reading, with its own outcome: **PASS** if the read took under 2 s; **FAIL** if it took 2 s or more (exactly 2 s
  is FAIL, so the 2 s is not met), or if the read raised an error while the Hub answered and the file was listed (a read
  that errors is a failed read, not a time); **INDETERMINATE** if the index could not be built, uploaded or timed, or the
  read failed because the Hub could not be reached or answered HTTP 429, or the time was not recorded. A bigger index
  cannot read faster, so a FAIL of any reading means the lean per-detector index becomes the entry point (plan 0020 D5)
  and the owner decides. The item's outcome by gate: **gate B**: FAIL if any structural check FAILs or the partial reading
  or the size test FAILs; otherwise INDETERMINATE if any of them is INDETERMINATE; otherwise the item is a **partial
  reading** (the third state, no FAIL and no INDETERMINATE): it cannot supply a PASS and gate B's PASS test leaves it out.
  **Gate C**: FAIL if any structural check or the full-size reading FAILs; otherwise INDETERMINATE if any is
  INDETERMINATE; otherwise PASS (the structural checks pass and the full-size reading is under 2 s). FAIL outranks
  INDETERMINATE. Also reported at each stage, not judged: the share of stars whose predicted detector differs from the
  header detector, per detector.
- **Owner decides.** Where the sector is hosted: a new dataset, or a new prefix in the production dataset (a separate
  prefix, so nothing already published is touched, as in plan 0038's guard).

</details>

<details>
<summary>4. Storage: how much, and how many files</summary>

### 4. Hugging Face storage, file limits and commits

- **Measured.** Production detector hosted 5.40 GB in 1,016 shard files; 32 commits without a rate limit (plan 0020).
  The pilot ran 4 concurrent uploads to one prefix, each at its first attempt (`upload_attempts_max` 1, 0 HTTP 429 in the
  upload output, a reported-only count).
- **Read now (the 2026-11-03 reading of plan 0019 is replaced).** On
  <https://huggingface.co/docs/hub/storage-limits> (2026-12-23): a free user's public storage is "best-effort", with no
  number; private storage on a free account is 100 GB; a paid plan has numbers. There is no per-repo size limit for
  datasets, but uploads count against the account's storage. Storage used includes previous versions that the history still
  references. A single file under 200 GB is recommended and 500 GB is the hard limit. "The user experience on the Hub
  starts to degrade after a few thousand commits"; a commit is best kept to around 50 to 100 files, which `hf upload`
  splits itself. Rate limits are per 5-minute window and per request class; the numbers for repo commits are not
  documented (<https://huggingface.co/docs/hub/rate-limits>, 2026-12-23: "We don't currently document the rate limits for
  those specific actions"). Resolver (file download) limits per 5 minutes there: anonymous user per IP address 3,000, free
  user 5,000 (the page marks both as subject to change).
- **To measure.** HF's actual behaviour for J concurrent commits from data-centre addresses (stage A), and the sector's
  hosted size (stage B: bytes per star on a whole camera against the 85,125 to 242,723 range above).
- **Rule.** Size: the hosted total is the accepted bytes plus the repeat and orphan bytes. Accepted = the accepted bytes
  measured so far plus the accepted bytes per star so far (stage B's, at gate B) times the stars still to run (the
  running projection, below). Orphan = the measured bytes of superseded copies (item 3's orphan table) to date, plus the
  share of shard jobs that were repeated in stages A and B (TO BE MEASURED) times the accepted bytes per shard times the
  shards still to run. **What B counts.** The owner records in step 0 whether B is a budget for this sector alone or for
  the whole account. If it is an account budget, the hosted total also includes the bytes already hosted on the same
  account that count against it: the production detector's 5,397,923,564 bytes (`plans/ccd_full_run.csv`, `shard_bytes`
  summed) and the pilot's 242,722,701 bytes (`plans/actions_pilot_shards.csv`, `bytes` summed), if they sit on that
  account (TO BE READ), together 5,640,646,265 bytes (5,397,923,564 + 242,722,701), a floor, since other datasets may
  also count. **At gate C no projection is left:** every shard has run, so Accepted is the measured bytes of the accepted
  copies, from the Hub listing, and Orphan is the measured bytes of the orphan table; neither uses stage B's bytes per
  star times 628,730. At gates A and B, and after each chunk (stages B and C, see "Between chunks" under Stages), Accepted
  is the running projection: the accepted bytes so far, plus the accepted bytes per star so far times the stars still to
  run (from the job list). Outcomes: FAIL: the hosted total is above the owner's storage budget B. PASS: it is at most B
  and the owner has recorded which HF plan hosts it and what B counts. INDETERMINATE: B, what it counts, or the plan not recorded, or no measured bytes yet, or the orphan
  bytes unreadable (and not FAIL even with the orphan term at zero). FAIL outranks INDETERMINATE. Commits: PASS iff every
  shard job uploaded within `CONFIG_PILOT$pilot_upload_tries` attempts (3, plan 0038) and the Hub listing check of every
  job passed; FAIL: a job did not upload within the tries although the Hub was readable, or a job uploaded but its Hub listing check
  failed (a file missing or of another size) while the Hub was readable; INDETERMINATE: the Hub could not be read, so a
  listing check could not be made, and no FAIL holds. FAIL outranks INDETERMINATE. A repeat uses a new label, which is a new folder under the sector prefix (item 3; the pilot guard refuses a used
  one).
- **Owner decides.** Whether any superseded copy is ever deleted (this plan proposes no deletion, automatic or not), B and
  the plan that hosts the data: free "best-effort" public storage has no stated size, so staying
  on it is a risk the owner accepts or declines in writing; a paid plan has numbers (the page lists them). The plan
  recommends none.

</details>

<details>
<summary>5. Merging the small files into larger ones</summary>

### 5. Compaction of the hosted shards

- **Measured.** A `tic_id` filter across 254 shard files took 17.446 s against 1.332 s for the one shard file the index
  names (13.1 times); a full scan of the flux column took 316.773 s and needed DuckDB retries after HTTP 429 (plan 0020
  results; `plans/run_log.csv` rows above). Plan 0020's rule: compaction is recommended if the all-shards filter is more
  than 10 times the one-shard read AND a reader needs it; no one-star path needs it.
- **Read now.** On HF, storage counts previous versions that the history still references, so merging files into larger
  ones and deleting the old ones does not free space until the history is squashed, which "cannot be undone" (storage
  limits page, 2026-12-23). A compacted copy therefore adds to the 53.5 to 152.6 GB, at least until a squash the owner
  approves.
- **To measure.** The filter and scan times over the sector's files (stage B, 546 files per layer, 2,184 in all across four
  layers; and the sector index, which removes the need for the glob in the one-star path).
- **Rule.** Compaction is NOT built in this plan. The outcomes are RECOMMENDED, NOT RECOMMENDED or INDETERMINATE (no PASS or
  FAIL is given to an unbuilt step). NOT RECOMMENDED: (a) the measured all-shards filter is at most 10 times the one-shard
  read, or the owner has recorded that no reader needs it. RECOMMENDED: (a) the all-shards filter is over 10 times the
  one-shard read (already true on one detector) AND (b) a reader is named by the owner as needed for the charter's Done
  line. INDETERMINATE: otherwise, that is, the stage-B reads did not complete (for example a read that failed on HTTP 429
  is a failed read, never a measured ratio) or the owner has not yet named a reader or recorded none. If (a) is measured
  false the result is NOT RECOMMENDED even when other inputs are open.
- **Owner decides.** Whether any reader (for example a whole-sector cross-star table) needs it, and whether a squash of
  history is acceptable.

</details>

<details>
<summary>6. The archive's tolerance of many requests</summary>

### 6. MAST under many clients

- **Measured.** 8 laptop workers over 4.31 h: 0 non-ok of 63,412 (plan 0020); 4 runner jobs: 0 stars failed on 429 (a
  lower bound; retries that succeeded are not recorded, plan 0038 A3). Nothing at J concurrent clients.
- **Read now.** The MAST API pages (<https://mast.stsci.edu/api/v0/pages.html> and `/_services.html`) and the QLP page
  (<https://archive.stsci.edu/hlsp/qlp>), all read 2026-12-23, state no limit on simultaneous connections or request
  rates. Absence on those pages is not a statement that there is none. The QLP page also offers bulk-download shell
  scripts for whole sectors (an idea to compare with the per-star fetch, not used here) and says the target lists should be
  downloaded first. The fetch code (`R/fetch.R`) is protected and retries 3 times with a short wait.
- **To measure.** Stage A with J concurrent jobs, stage B at the same J. The data-centre addresses may share few IPs; that
  is not visible from here (TO BE MEASURED as the share of 429 and of non-ok stars).
- **Rule (reuses plan 0038's thresholds by their `CONFIG_PILOT` keys; no new copy of a value).** PASS iff stars failed on a
  429 are under `pilot_429_max_share` (1 %), non-ok stars under `pilot_nonok_max_share` (2 %), and the median of (fetch +
  write seconds) over the stage's jobs is at most `pilot_fetch_ratio_go` (2) times the laptop median of
  `plans/ccd_full_branches.csv` (`seconds`). FAIL: 429 share at or over 1 %, non-ok at or over 2 %, or the fetch ratio over
  `pilot_fetch_ratio_nogo` (4). INDETERMINATE: fewer jobs reported than were started, or the fetch ratio above 2 and at
  most 4. Precedence: FAIL outranks INDETERMINATE, so when jobs are missing and the 429 share (or non-ok share) over the
  jobs that did report is already 1 % (2 %) or more, the result is FAIL, because missing jobs can only add failures to the
  counted ones; when jobs are missing and the shares reported so far are under their limits, it is INDETERMINATE.
  After a FAIL on 429 the next attempt uses half the concurrency, once, and needs a recorded owner GO first, because it
  hits the archive again after a rate-limit failure; if that fails the owner decides.
- **No stage may raise J above the highest J that passed the gate before it.**
- **Owner decides.** Whether to ask MAST (the archive's help desk) about a rate before stage B; the plan does not.

</details>

<details>
<summary>7. The start-up time of each job</summary>

### 7. Nix cold start on every job

- **Measured.** Nothing for the runner start or the restore: `job_seconds_median` excludes both (verdict row note). The
  header comment of `.github/workflows/tests.yml` records a cold build of 57 to 68 minutes, a cache of about 1.86 GB,
  and a public repository's Actions cache storage of 10 GB.
- **Read now.** GitHub Actions cache: entries not used for over 7 days are removed; the default limit is 10 GB per
  repository, beyond which the oldest-used entries are evicted; `workflow_dispatch` may create or overwrite a cache on the
  default branch (<https://docs.github.com/en/actions/reference/workflows-and-actions/dependency-caching>, read 2026-12-23).
  Cache downloads are limited to 1,500 a minute per repository and uploads to 200 a minute (limits page, same date).
  The sector workflow restores the cache and never saves it (as the pilot), so 2,523 jobs cannot race to save.
- **To read.** Step timings of the pilot run 47533762038: the "Restore the Nix store cache" and "Build the Nix shell" steps
  of each job (read from the run's job records with `gh api`, then written to a committed table by tested code). GitHub keeps
  run logs for a limited time that is TO BE READ; the run is from 2026-12-05, so this read comes first (step 0).
- **To measure.** Runner start plus restore plus shell build seconds per job at J concurrent jobs (stage A).
- **Rule.** Preflight checks that the cache key (`nix-<os>-<hash of default.nix>`) has a hit. A miss is a measured
  negative: the preflight ends **FAIL** (exit 1, nothing started), because otherwise J jobs would each start a 57 to 68
  minute build. If the cache could not be queried (the call failed or was refused), it ends **INDETERMINATE** (exit 3,
  nothing started). A hit is PASS and lets the dispatch go on. At the stage gate: PASS iff the
  median of (runner start + restore + shell build) is at most 10 % of the median job seconds of the same stage. This 10 %
  is a **proposed threshold**, a choice and not a measurement. It is fixed in this plan, before step 0 reads the pilot's
  Nix timings; the owner may change it only in a dated commit made before that read, never after. FAIL: over 10 %, then
  item 2's multi-shard job is the remedy (more shards per job amortise it). INDETERMINATE: the step timings were not
  recorded or could not be read. FAIL outranks INDETERMINATE.
- **Owner decides.** The proposed 10 %, before step 0's read.

</details>

<details>
<summary>8. Search speed on GitHub against the laptop</summary>

### 8. Search seconds per star on a runner against the laptop

- **Measured.** Table above: 2.9380 s a star on a 4-core hosted runner (4 shards of one detector) against 0.7564 s on the
  laptop (254 shards); 6.36 times per shard, 3.88 times per star. They differ in the stars (usable share, rows per star) as
  well as the machine.
- **To measure.** Stage A and stage B give the runner's search seconds per star on 110 and 546 shards of detectors that
  are not the pilot's. The same stars are not re-run on the laptop (that is a long job); the laptop figure stays plan
  0021's, and the plan says so wherever it compares.
- **Rule.** The projection of items 1 and 2 stands if the stage's median job seconds is at most 1.25 times 1,314.8085 s
  (a **proposed threshold**, fixed here before step 0 reads anything: PASS), and is rejected if it is over 2 times (FAIL; 2
  is also plan 0038's go bound for the fetch ratio, `pilot_fetch_ratio_go`); above 1.25 and at most 2 times is
  INDETERMINATE and the owner decides, as plan 0038 does for a slower rate; job seconds not recorded is INDETERMINATE. The number of
  stars searched per job and the search seconds per star are reported next to it, never judged.
- **Owner decides.** Accept a slower sector; or a larger runner (billed even in a public repository, billing page above);
  or the filter of item 9. The plan recommends none.

</details>

<details>
<summary>9. Which stars to leave out, if the limits need it</summary>

### 9. The filter that keeps a sector within the measured limits

- **Measured.** Issue #10's "Then" paragraph and the charter (#5) ask for a filter that is recorded in the charter if the
  limits need one. No filter exists today: plan 0020 searched every star of one detector, and the target list of 628,730 is
  already limited by QLP to TESS magnitude under 13.5 ("a magnitude limited (TESS magnitude < 13.5) set", QLP page, read
  2026-12-23). The target list itself holds no magnitude: the QLP page says its files "contain the TIC ID, R.A. (J2000,
  deg), and Dec. (J2000, deg)" (read 2026-12-23). So no sector-wide magnitude count exists before a run, and this plan
  adopts no catalogue query for one (that would be a fetch not yet planned or parsed; a candidate download found on
  2026-12-24 is named below, not adopted). The only committed magnitude source
  is the hosted `stars.parquet` of one detector (63,412 of 628,730 stars, 10.1 %, which this plan calls unrepresentative).
  Whether the 628,730 covers the QLP limit fully is TO BE READ at stage B, from the magnitude column of stage B's
  `stars.parquet` (camera 3, 135,960 stars; one camera, so it too is not the sector).
- **Candidates, and which job parts each removes (none chosen).** A job has these parts (medians, table above): setup
  90.431 s; fetch plus write 471.521 s; search 715.664 s; upload 29.607 s; read back 5.053 s. The star's magnitude can be
  read only after its file is fetched (the TESSMAG header keyword, `R/fetch.R`, line 29; the target list has none).
  - (a) **A magnitude cut.** Applied after the fetch, it removes the search, the upload and the hosted bytes of the stars
    it cuts. It removes **no** fetch or write seconds and **no** archive request, because the star was already fetched
    to learn its magnitude. So it can shorten item 1 only by the search and upload share of a job, not by the share of
    stars (a share-of-stars calculation would overstate the saving: stars cut x the whole job time is wrong; it is stars
    cut x (search + upload seconds)); it can lower item 4's bytes; and it is **not a remedy for an item 6 FAIL**, since
    the number of archive requests is unchanged. The share of stars and of rows per magnitude bin is TO BE READ at stage B
    from stage B's `stars.parquet` (columns include the magnitude, plan 0020); step 0 cannot size it.
  - (b) **A sky region**, a subset of detectors (by predicted label, caution 3). It removes whole shards, so every part
    of the job: fetch, search, upload, bytes and archive requests. It is a remedy for items 1, 4 and 6. Its shard counts
    are in the committed selection table, so gate 0 can size it.
  - (c) **Dropping a hosted layer** (full cadences 40.3 %, per-star file 38.2 %, table above; the search itself needs full
    cadences). It removes hosted bytes and the upload, and part of the write (the write is not timed apart from the fetch,
    471.521 s together), but no fetch and no search. It is a remedy for item 4 only, and not for items 1 or 6.
  - (d) Binned cadence only is a search change and out of scope here.
  - **A pre-fetch magnitude source, named only as a candidate.** One public source found today (not a survey of every source) that lists a TESS
    magnitude outside a fetched file is a download on <https://archive.stsci.edu/tess/tic_ctl.html> (fetched 2026-12-24,
    HTTP 200): "the Exoplanet CTL (the "xCTL", v08.01) cross-matched with the TIC v8.1", 9.5 GB, whose header file
    (<https://archive.stsci.edu/missions/tess/catalogs/xctl/exo_CTL_08.01xTIC_v8.1_header.csv>, fetched 2026-12-24) lists a
    column `Tmag`. That file is the exoplanet candidate target list (CTL) cross-matched with the TIC; the two pages do not
    say whether it holds every one of the 628,730 QLP targets, so whether it can supply a pre-fetch cut is TO BE
    MEASURED by a join, as its own planned, parsed and tested fetch on GitHub Actions (9.5 GB, never the laptop). It is not
    adopted by this plan. Until it is read and shown to cover the target list, (a) is the post-fetch cut above. If it did
    cover it, (a) could remove fetch seconds and archive requests too, and the rule below would be re-read for that case
    by the owner, in a dated commit made before the stage it affects.
- **Rule.** The unfiltered sector is the default. A filter is added only if item 1 (wall time), item 4 (bytes) or item 6
  (MAST) is FAIL at the stage gates, and then the smallest filter that brings the projected value of **each failing item**
  within its budget is used, computed from the tables above using only the job parts that filter removes (list above), and
  recorded in the charter text with its date. A filter that does not remove the failing item's cost cannot cure it: (a)
  cannot cure item 6, and cures item 1 only by its search and upload share; (c) cures item 4 alone. The acceptance bound
  is fixed before stage A, not after results: in step 0 the owner records the strongest filter they would accept (for
  example the smallest share of the sector's stars that may be dropped), as a value TO BE RECORDED, with the date.
  Outcomes, in this order: if items 1, 4 and 6 are all PASS at the gates reached so far, PASS (no filter is needed). If
  any of them is FAIL at a gate and the acceptance bound was recorded in step 0: FAIL when, for some failing item, the
  projection still exceeds its budget with the filter at the recorded bound, and PASS (with that filter) when for every
  failing item a filter at the recorded bound brings it within budget and none of the three items is INDETERMINATE (if one
  is, INDETERMINATE, naming it). If any of them is FAIL and **no acceptance bound
  was recorded**: INDETERMINATE (a missing input, not a measured negative). The bound cannot then be set after the result
  without breaking the rule that thresholds come before data, so the owner's later choice is recorded as a deviation,
  with its date, and the item's outcome stays INDETERMINATE. Otherwise (none FAIL and at least one INDETERMINATE or
  unmeasured) INDETERMINATE, naming which of items 1, 4 and 6 is open: no filter is chosen from an unmeasured item.
  INDETERMINATE also when the filter needed is a magnitude cut and stage B's magnitude table is not yet read. FAIL
  outranks INDETERMINATE, except that the missing bound above is never turned into a FAIL.
- **Owner decides.** Whether to filter at all, which filter, and the wording recorded in the charter (the charter is the
  owner's text).

</details>

</details>

<details>
<summary>The stages, and the check that ends each one</summary>

## Stages, each ending in a gate

No stage starts without the owner's recorded GO for the one before it. A GO given after an INDETERMINATE gate is allowed
only if it says so; it never turns the gate into a PASS. Every stage is its own dispatch, with its own new label and its
own new prefix (the pilot's guard rule: a used label is refused); the label is the folder under the sector prefix (item
3). Stages B and C are cut into chunks (at most 256 jobs), and each chunk is its own dispatch with its own new label too.
Every stage appends its step timings and file sizes to `plans/run_log.csv`.

**Precedence for every gate (stated once).** Each gate is built from the item rules it names. Each item rule has
exclusive outcomes, and a measured negative is FAIL while an unmeasured, unreadable or missing input is INDETERMINATE;
the two never share an outcome. A gate is **FAIL** if any item rule it names is FAIL. Otherwise it is **INDETERMINATE**
if any named item rule is INDETERMINATE or any named input is missing. Otherwise it is **PASS**. FAIL outranks
INDETERMINATE. INDETERMINATE is never counted as PASS.

**Step 0. Reads (short, on the laptop, no run, no fetch).** Read the number of concurrent jobs the account may run (item
1; the number only, with its source and date), the pilot run's Nix step timings and the log retention period (item 7),
the `max-parallel` page (item 1), the cache state (item 7). The magnitude counts are NOT read here (item 9: no
sector-wide magnitude source exists before a run; they are read at stage B). The owner records the budgets W (wall time),
B (hosted bytes) and what B counts (this sector alone, or the whole account, item 4), the reserve, the acceptance bound
for a filter (item 9), and which way to handle the public record of the concurrent-job number (item 1, disclosure). Thresholds (10 % in item 7, 1.25 times in
item 8) are already fixed in this plan before any of these reads. Values typed into `config.R` carry a page URL and date
or a waiver, as `config.R:1122` does (plan 0043).
*Gate 0.* Named rules: item 1's rule (the two scenarios, as projected from the pilot with no start-up time) and the list
of step-0 reads. FAIL: item 1 is FAIL (the whole-sector time at J is over W even in the lower scenario, 1,005.03 s a job):
item 9's filter, sized from filter (b) only (filter (c) cannot shorten wall time, and (a) cannot be sized before stage
B), is decided first. INDETERMINATE: no FAIL, and any step-0 read has no
value, source and date, or item 1 is in its middle band. PASS: no FAIL, every step-0 read has a value, a source and a date,
and item 1 is PASS.

**Step 1. Code and tests, in a separate pull request (tests written first, each seen failing before the code).** The sector job list
from the selection table, the layout and its guard (a sector analogue of `R/pilot_guard.R`), the workflow wiring, the
parser of the job logs, and the verdict function with the thresholds read from `CONFIG_PILOT` and the proposed ones in
one place. Protected files stay unedited. Nothing runs.
*Gate 1.* FAIL: a test fails, or a test was never seen failing first (a check that could not go red is not a check).
INDETERMINATE: the test results or the record of the failing-first runs are missing or unreadable. PASS: the tests pass
and each was seen failing first. This plan does not itself write any of it.

**Step 2. Stage A: one detector (the smallest by `n_stars`, ties broken by the label in the selection table: camera 3, CCD
2, 27,279 stars, 110 shards; chosen by that rank from `plans/ccd_slice_selection.csv`, not named by hand) at J.** Ranking
by shard count alone is a tie: camera 3 CCD 2 (27,279 stars) and camera 3 CCD 3 (27,283 stars) both have 110 shards. It
measures items 1, 4, 6, 7 and 8 at scale for the first time.
*Gate A.* Named rules and their FAIL / INDETERMINATE / PASS conditions: item 6's rule; item 4's commit rule and, as the running projection, its size rule; item 7's 10 %
rule; item 8's 1.25 rule; memory (PASS: peak RSS at most `pilot_rss_max_gb`, 2 GB, in every job; FAIL: over it in any
job; INDETERMINATE: not recorded for a job); completeness (PASS: every shard job reported, uploaded, with its Hub listing
check and read-back PASS, plan 0038 P1; FAIL: a job reported a failed upload, listing check or read-back; INDETERMINATE:
a job did not report); and **search errors**, the share of stars whose search raised an error, of the stars it handled, against
`CONFIG_PILOT$pilot_search_error_max_share` (`config.R`, line 1115, value 0.02, "Amendment 1" in plan 0038; the pilot's
verdict row is `search_error_share`, value 0 against bound 0.02, PASS, `plans/actions_pilot_verdict.csv`, line 5)
(PASS: every job reported its search counts and the share is under the bound; FAIL: the share over the jobs that
reported is at or over the bound, even when some jobs have not reported, since missing jobs can only add errors to the
counted ones; INDETERMINATE: a job did not report its search counts and the share over those that did is under the
bound). The gate follows the precedence above, so an item 7 FAIL, an item 8 FAIL or a missing step timing
is decided by the precedence (the first two FAIL; the third INDETERMINATE), never silently INDETERMINATE. A failed or lost
shard job is re-run alone with a new label; its half-written prefix is not reused and the superseded copy is an orphan
(item 3); a re-run must not collide with the append-mode refusal of existing paths (design requirement, with a test).
After a re-run, the chunk's completeness reading and gate C's are computed over accepted copies: a shard whose re-run
was accepted counts as reported and uploaded, and its first failure stays on record in the run log and the orphan table.
The other rules (item 6's shares, search errors, memory) still count every job that ran, the failed one included.

**Step 3. Stage B: the rest of the smallest camera (camera 3, 546 shards in all, so 436 more; camera 3 is also the
smallest by `n_stars`, 135,960 stars against 143,508, 172,074 and 177,188 for cameras 2, 4 and 1) at J.** 436 jobs are
over the 256-job matrix limit, so stage B is **two chunks**, each its own dispatch with its own new label: 256 and 180
shards (256 + 180 = 436). Its time is for the 436 new shards, not the table's 10.23 h, which also counts stage A's 110
shards (546 in all). As a queue at J = 20 it is `436 x 1,314.8085 / 20 / 3,600 = 573,256.5 / 20 / 3,600 = 7.96 h`
(7.96 at J = 20, 3.98 at 40, 2.65 at 60); by whole rounds, chunk by chunk, it is `(ceiling(256 / J) + ceiling(180 / J)) x
1,314.8085 s`: 22 rounds, 8.03 h at J = 20; 12 rounds, 4.38 h at 40; 8 rounds, 2.92 h at 60. Both are approximate in the
same way as the table (no runner start or Nix restore). It measures item 4's bytes per star over four detectors, item 5's
sector-scale reads, a partial reading and a size test of item 3's index, and item 9's magnitude counts (camera 3 only).
*Gate B.* The same named rules as gate A on stage B's jobs, plus item 4's size rule against B (accepted, repeat and
orphan bytes), item 1 recomputed from stage B's measured job and start-up seconds, and item 3's structural checks, partial
reading and size test (which can FAIL the gate but leave it out of the PASS test, see item 3). The chunk rules below
apply between its two chunks. Item 5 is reported, not gated.
Gate B's reading of item 3 is partial, because stage B's index covers 135,960 of 628,730 stars. If item 1, 4 or 6 is FAIL
here, item 9's filter is decided before stage C, with its magnitude table now read.

**Between chunks (stages B and C).** After each chunk, before the next is dispatched, code computes the chunk reading
and the running size projection, and the result is recorded. (1) The **chunk reading** is the gate A rules applied to
that chunk's jobs (item 6, item 4's commit rule, item 7, item 8, memory, completeness, search errors). (2) The **running
size projection** is item 4's size rule with Accepted = the accepted bytes measured so far + (accepted bytes per star so
far) x (stars still to run, from the job list), Orphan as in item 4, compared with B. It is an estimate from the
detectors run so far and is reported as one (stage B's detectors are not the sector's; the pilot's two detectors differ
2.85 times per star, table above). Outcomes of the pair, exclusive: **FAIL** if the chunk reading is FAIL or the projected
total is above B (for example a 429 share at or over 1 %, `pilot_429_max_share`, is FAIL); otherwise **INDETERMINATE** if
either is INDETERMINATE (a job did not report, B not recorded, bytes unreadable); otherwise **PASS**. FAIL outranks
INDETERMINATE. After PASS the next chunk may be dispatched under the GO already recorded for the stage. After
INDETERMINATE it needs a recorded owner GO that names the INDETERMINATE. After FAIL, or when the projected total is above
B, **no next chunk is dispatched without a recorded owner GO** that names the failing reading and the date; the GO does
not turn the reading into PASS, and a FAIL on 429 keeps item 6's own rule (half the concurrency once, and J never
raised). Nothing here deletes any hosted file: if the total is above B the owner decides (item 4).

**Step 4. Stage C: the other 1,977 shards (2,523 - 546) in chunks of at most 256 jobs at J** (8 chunks: 7 x 256 + 185 =
1,977). The gate A rules and the between-chunks rule apply to each chunk.
*Gate C.* Named rules: each chunk's reading (gate A rules and the running size projection); item 3's full-size index (all
stars, built from the stage outputs by code, read against 2 s) and structural checks; item 4's size rule over the whole
sector, using **measured** hosted bytes (accepted and orphan, from the Hub listing and the orphan table), not stage B's
bytes per star times 628,730; manifest completeness, counted over **accepted copies only** (a superseded copy that stays
hosted may carry its own manifest row; it is listed in the orphan table and not counted); non-ok share; and the **search
rule** over the whole sector. FAIL: any chunk FAIL, or item 3 or item 4 FAIL, or a star with two manifest rows among the
accepted copies, or a star with no manifest row among them although its shard job reported done, or non-ok stars at or
over `pilot_nonok_max_share` (2 %), or the sector-wide search-error share at or over `pilot_search_error_max_share`
(0.02, `config.R`, line 1115; share over the jobs that reported), or a usable star that has neither a search row nor a
recorded search error (usable stars not equal to search rows plus search-error stars). INDETERMINATE (no FAIL): a chunk
INDETERMINATE, a shard job not reported (so a star's row is unknown), search counts not reported for a job, or an input
not recorded. PASS: every chunk passes, every one of the 628,730 target-list stars (or every star of the filter) has
exactly one manifest row among the accepted copies, non-ok stars are under `pilot_nonok_max_share`, the sector-wide
search-error share is under `pilot_search_error_max_share`, every usable star has a search row or a recorded search
error, and items 3 and 4 PASS.

**Step 5. Sector results.** Search results for every usable star, the sector noise cutoff from the flipped values of all
detectors with `threshold_table()` (plan 0021; the same code as the main pipeline), the sector index, and the written
verdict. The result is a ranked list of candidate signals with their false-alarm rate; **it claims no detection and adds
no analysis of any single star.** Any single-star work stays under the charter's bounded side study.

</details>

<details>
<summary>Predictions, when this plan is done, and what the owner decides</summary>

## Predictions (judgement, written before any stage; each names what would settle it)

| Prediction | Settled by |
|---|---|
| Stage A's median job seconds fall between 1,005 s and 1,315 s times 1.25 | stage A's job table |
| No MAST 429 and no HF upload retry at J = 20 | stage A's verdict rows |
| Hosted bytes per star over camera 3 are between 85,125 and 242,723 | stage B's size table |
| The Nix restore costs under 10 % of the job | stage A's step timings |

## Done when

The charter's Done (prototype) line (GitHub #5) reads: "One sector processed end to end; injection-recovery gives
detection efficiency and false-alarm rate; dashboard shows the hierarchy in #5" (the "#5" there is the dashboard issue,
GitHub #9, per plan 0041). This plan is done when:

1. **One sector end to end.** Gate C PASS: every star of the sector (or of the owner's recorded filter) has a manifest row;
   every usable star one search row or one recorded search error, with the search-error share under
   `pilot_search_error_max_share` (gate C); hosted files verified against the Hub listing; the verdict computed by code and
   committed.
2. **False-alarm rate.** The sector noise cutoff is computed from the flipped searches of the whole sector and written
   by code to a committed table, with the stars above it counted.
3. **Detection efficiency.** Plans 0007, 0018 and 0021 give injection-recovery for sampled stars and one detector
   (plan 0041, Step 1, charter rows). Whether a sector-scale injection run is also required is an **owner decision**; it
   repeats the search per injected signal (plan 0041 notes the calibrate stage repeats the search), and its cost is TO BE
   MEASURED by one injection batch on a runner before the owner decides. This plan does not assume it.
4. **Dashboard hierarchy.** Out of this plan; it stays with GitHub #9. This plan delivers the sector index and the results
   tables in the hosted layout, and checks that the dashboard's loader can read the index within the one-star target.
5. The owner records the result in the charter and closes #85 and, with the Sector 110 scoring, #5. This plan closes
   nothing.

## What the owner decides (collected)

1. Whether to ask GitHub Support to raise the account's concurrent-job limit (item 1). Only the limit's number is recorded.
2. The reserve of jobs left for other workflows, the wall budget W, the storage budget B and what B counts (this sector
   alone, or the whole account, item 4), and the strongest filter the owner would accept (items 1, 4, 9), all recorded in
   step 0 before any run; and whether a superseded hosted copy is ever
   deleted (item 4).
3. Who starts the dispatches of stage C (item 2), and whether jobs of several shards are worth a code change.
4. Where the sector is hosted, and on which Hugging Face plan; whether "best-effort" public storage is acceptable (items 3, 4).
5. Whether any reader needs compaction, and whether a history squash is acceptable (item 5).
6. The proposed thresholds: 10 % for the Nix start (item 7), 1.25 times for the job time (item 8); any change is a dated
   commit before step 0's reads.
   Also a recorded GO for the one allowed retry at half the concurrency after a 429 FAIL (item 6).
7. Larger runners (billed) or a filter if the sector is too slow (items 8, 9), and the charter wording of any filter.
8. Whether a sector-scale injection run is required for Done (Done when, item 3).
9. A GO or NO-GO after each gate, in writing, with a date; and, between chunks of stages B and C, a recorded GO after
   any chunk FAIL, after a projected hosted total above B, and after an INDETERMINATE chunk (Stages, "Between chunks").
10. Disclosure of the account plan (item 1): accept that a recorded concurrent-job number reveals it in this public
    repository, or keep the number and the reserve outside it and commit only what is derived. Decided before step 0.
11. Whether a pre-fetch magnitude source (item 9: the xCTL cross-matched with the TIC, a 9.5 GB download) is worth its own
    planned, parsed fetch on GitHub Actions; the plan does not adopt it.
12. If the index size test or the full-size reading is a FAIL (item 3): that the lean per-detector index becomes the entry
    point.

## Values to be read or measured (none is typed from memory in this plan)

| Value | Item | Step that reads or measures it |
|---|---|---|
| The number of concurrent jobs the account may run (number, source, date; no plan name) | 1 | step 0 |
| Other workflows' share of that limit | 1 | step 0 / stage A |
| The `max-parallel` setting | 1 | step 0 (workflow syntax page) |
| Retention of the pilot run's logs | 7 | step 0 |
| Runner start, Nix restore and shell build seconds per job | 7 | step 0 (pilot run), then stage A |
| Cache hit of the current `default.nix` key | 7 | step 0, then every preflight |
| Magnitude and row shares by magnitude bin; whether 628,730 covers the QLP magnitude limit (camera 3 only) | 9 | stage B |
| Index read time, partial (about 1.1 MB at plan 0020's lean rate, camera 3; the proposed index is larger) | 3 | gate B |
| Index read time and file size, synthetic full-size index (628,730 rows, real schema, made-up values), a size test only | 3 | gate B |
| Index read time, full size (a floor of about 5.1 MB, all stars; the proposed index is larger) | 3 | gate C |
| Share of stars whose predicted detector differs from the header detector, per detector | 3 | stages A, B, C |
| Search-error share (`pilot_search_error_max_share`) per chunk and over the sector | gates A, B, C | each chunk, gate C |
| Running size projection after each chunk | 4 | between chunks |
| Bytes already hosted on the same account (if B is an account budget) | 4 | step 0 |
| Whether the xCTL x TIC file covers the 628,730 targets (candidate only) | 9 | only if the owner decides to plan its fetch |
| Repeat share of shard jobs, and orphan bytes | 4 | stages A, B, C |
| Sector hosted bytes and the usable share of the 15 other detectors | 4 | stages A, B |
| HF behaviour under J concurrent commits | 4 | stage A |
| MAST behaviour at J concurrent clients | 6 | stages A, B |
| Glob filter and scan times across the sector's files | 5 | stage B |
| Runner search seconds per star on other detectors | 8 | stages A, B |
| Cost of a sector-scale injection batch | Done 3 | one batch, before the owner decides |

## Reproduce (for the numbers in this plan; short, no network)

    duckdb -c "SELECT sum(n_stars), sum(ceil(n_stars/250.0)) FROM read_csv('plans/ccd_slice_selection.csv')"
    duckdb -c "SELECT * FROM read_csv('plans/actions_pilot_verdict.csv')"

</details>

<details>
<summary>The three reviews of this plan, finding by finding</summary>

## Review round 1 (2026-12-23)

A reviewer read the plan at head 040c0dd and returned 5 major and 9 minor findings (review round 1, 2026-12-23). Each
premise was checked against the plan and the cited file before any change. One line each:

- F1 (major), changed: gate precedence stated once ("Precedence for every gate"): any FAIL gives FAIL, then any
  INDETERMINATE, then PASS; gate A's item 7, item 8 and missing-timing cases now resolve by it.
- F2 (major), changed: item 1 names the higher scenario (1,314.8 s) for PASS, the lower (1,005.03 s) for FAIL, and makes the
  band between INDETERMINATE; gate B recomputes the time from stage B's measured job and start-up seconds.
- F3 (major), changed, second option: the 628,730-row list is not committed (only 16 per-detector counts in
  `plans/ccd_slice_selection.csv`; the QLP list is a download with TIC ID, R.A. and Dec. only, and the detector is unknown
  until a file is read), so a full-size index needs a fetch. Gate B's reading is partial (camera 3, 135,960 stars, about
  1.1 MB); the full-size reading moves to gate C.
- F4 (major), changed: the stage label is the folder under the sector prefix; the sector index names one accepted copy per
  shard; superseded copies are listed as orphans; item 4's size rule adds repeat and orphan bytes. No deletion is proposed.
- F5 (major), changed, second option: no sector-wide magnitude source exists before a run, and none is invented. The
  magnitude read moves to stage B (camera 3 only); gate 0 sizes only filters (b) and (c). QLP page re-read 2026-12-23
  (<https://archive.stsci.edu/hlsp/qlp>): the target list files hold TIC ID, R.A. and Dec. only.
- F6 (minor), changed: 35.4 h corrected to 35.5 h (127 x 1,005.03 s / 3,600 = 35.455).
- F7 (minor), changed: the wall-time table is called approximate; queue figures and the pilot mean job (1,353.2 s) given
  beside it.
- F8 (minor), changed: stage A is ranked by `n_stars` (camera 3 CCD 2, 27,279), since two detectors tie at 110 shards.
- F9 (minor), changed: the 10 % and 1.25 thresholds are fixed before step 0's reads; the filter acceptance bound is recorded
  in step 0 before stage A; W, B and the reserve are set after the projections and before any run, which is stated as
  acceptable.
- F10 (minor), changed: items 2, 5, 6 and 9 and gates 0, A, B and C now have exclusive outcomes with stated precedence;
  item 5 uses RECOMMENDED / NOT RECOMMENDED / INDETERMINATE and treats a read that failed on 429 as no measurement.
- F11 (minor), changed: the one retry at half the concurrency needs a recorded owner GO.
- F12 (minor), changed: RSS, IP address, glob, cadence, manifest row, the Hub, preflight, dispatch, injection-recovery,
  detection efficiency, false-alarm rate, TESS magnitude, period grid and MIT are defined in "Terms used" (second
  paragraph); "546 files in four layers" now reads 546 per layer, 2,184 in all (546 x 4).
- F13 (minor), changed: only the concurrent-job number, its source and date are recorded; no plan name.
- F14 (minor), changed: the usable-share row labels aggregate and median values. Aggregate: share 0.5526, rows per usable
  star 7,839.5 (274,686,647 / 35,039). Median over shards: 0.576 and 7,892.3 (`plans/actions_pilot_verdict.csv`). The
  1,005.03 s scenario uses the aggregate share, as before.

## Review round 2 (2026-12-24)

A reviewer read the plan at head ef44e09 (review round 2, 2026-12-24): all 14 round-1 findings resolved and every number
matched; 3 major and 7 minor new findings. Each was checked against the plan and the cited file before any change. One
line each:

- F15 (major), changed: after each chunk of stages B and C a chunk reading (the gate A rules) and a running size
  projection (measured bytes so far plus bytes per star so far times the stars left, against B) give PASS / FAIL /
  INDETERMINATE, FAIL outranking INDETERMINATE; no next chunk after a FAIL, or a projected total above B, without a
  recorded owner GO (Stages, "Between chunks").
- F16 (major), changed: item 9 states which job parts each filter removes; (a) removes search, upload and bytes only and
  is not a remedy for item 6. A catalogue with a TESS magnitude column was found (xCTL cross-matched with the TIC,
  <https://archive.stsci.edu/tess/tic_ctl.html>, fetched 2026-12-24, header file fetched the same day) but whether it
  covers the target list is unknown, so it is a named candidate only, not adopted.
- F17 (major), changed: gate A (per chunk) and gate C carry a search-error rule by `pilot_search_error_max_share`
  (`config.R`, line 1115, value 0.02; the pilot's verdict row `search_error_share`, `plans/actions_pilot_verdict.csv`,
  line 5), with PASS, FAIL and INDETERMINATE; "Done when" item 1 matches. Confirmed: neither gate had a search rule.
- F18 (minor), changed, one detail corrected: a synthetic-index size test at gate B, with its own three outcomes and kept
  apart from the gate C reading; the 5.1 MB figure is labelled plan 0020's lean index. The review said the proposed index
  adds offset, bytes and rows columns; the lean index already has them (`plans/0020-shard-stream.md`, line 46), so the
  added columns are detector, stage label and header detector.
- F19 (minor), changed: stage B is two chunks (256 and 180); its time for the 436 new shards is shown with arithmetic
  (7.96 h at J = 20 as a queue; 8.03 h by rounds).
- F20 (minor), changed: item 7's preflight: a cache miss is FAIL (exit 1), a cache that could not be queried is
  INDETERMINATE (exit 3).
- F21 (minor), changed: manifest rows counted over accepted copies only; the per-detector index has a fixed location
  under its own index label; gate C's size rule uses measured hosted bytes; B states whether it is a sector or an account
  budget and the already hosted bytes are added if it is an account budget.
- F22 (minor), changed: outcomes added for item 4's "uploaded but listing check failed" (FAIL while the Hub is readable);
  item 9 with no recorded acceptance bound (INDETERMINATE, not FAIL); item 3 at exactly 2 s (FAIL) and for an index read
  that errors; gate 1 (FAIL, INDETERMINATE, PASS); gate B's `jobs` is 2,523, with 1,977 reported beside it.
- F23 (minor), changed: caution 3 states that the detector is predicted from neighbouring stars; the index has a
  `detector` column (the predicted label, the folder) and a `header detector` column (read from the fetched file).
- F24 (minor), changed: disclosure of the account plan is an owner decision (accept, or keep the number out of the public
  repository); R.A., Dec., squash and other terms are defined in "Terms used".

After these edits every gate (0, 1, A, B, C) and every item rule (1 to 9) was re-read: each gives exclusive outcomes with
FAIL ahead of INDETERMINATE (except item 9's missing bound, which is INDETERMINATE by rule), thresholds are stated before
the data they judge, and nothing implies automatic deletion of a hosted file (item 4: an owner decision).

## Review round 3 (2026-12-24)

Round 3 found F15 to F24 resolved, re-derived the figures added in round 2 and recommended that review rounds stop.
It raised one minor finding.

- F25 (minor), changed: the plan did not say whether a successful re-run of a failed shard job cures the chunk's
  reading, so one failed upload could leave gate C at FAIL for good. Gate A now says completeness is computed over
  accepted copies after re-runs, with the first failure kept on record; the other rules still count every job that ran.
  The alternative (a chunk FAIL is final and the owner decides) is the owner's to choose before stage A.

</details>

<details>
<summary>Results: the checks before the run passed (2026-12-24)</summary>

## Results

Not yet run.

### Step 0 (2026-12-24)

Step 0 was done on the laptop on 2026-12-24, in a separate commit from the plan above; nothing above this heading is
edited. Nothing ran: no workflow was started or re-run, nothing was fetched from MAST, nothing was uploaded to or
created on Hugging Face. "Not yet run" above still holds for stages A, B and C. The reads were read-only `gh` calls (a
run's job records, the cache list, a repository setting) and one documentation page fetched with `curl`. Their answers
were parsed by committed, tested code (`R/sector_step0.R`, `tests/testthat/test-sector-step0.R`; recorded by
`scripts/record_sector_step0.R`). Two committed tables hold the result: `plans/sector_step0_reads.csv` (each read with its
value, its source, which is the exact call, and its date) and `plans/sector_step0_gate0.csv` (the gate 0 outcome and a
reason class).

**Owner decisions of 2026-12-24.** These are decisions, not measurements. Their one home is `CONFIG_SECTOR` in
`config.R`, each with "owner decision 2026-12-24" as its source. The numbers are those of "What the owner decides
(collected)".

- Items 1 and 7: GitHub Support is not asked to raise the concurrent-job limit, and no larger (billed) runners are used.
- Item 2: W (wall-time budget): 72 hours of run time. B (storage budget): 100 GB, the free plan's one stated figure
  (item 4 below; an earlier figure of 200 GB was replaced on the same day, before any run). A GB is 10^9 bytes, the unit
  of this plan's own 53.5 GB and 152.6 GB (a test reproduces both from the tables), so B is derived by code from the
  recorded figure, `CONFIG_SECTOR$sector_hf_free_private_gb`, and is not typed a second time. B counts the whole account,
  so the bytes already hosted are subtracted (item 4): the reads table has the floor recomputed by code from the two
  committed tables, `hosted_bytes_floor`, and the room left for the sector, `storage_headroom_bytes`. The strongest
  filter accepted in advance: none; if a gate fails, the owner decides then, with measured numbers (item 9). No
  superseded hosted copy is ever deleted automatically.
- Item 10, disclosure: option (ii). The account's concurrent-job number and the reserve of jobs are kept out of this
  public repository, out of every commit message and out of the pull request. They sit in one untracked file under the
  ignored folder `raw/private/`. Only what is derived from them is committed: the gate outcome, a reason class, and
  whether each of the two whole-sector wall times is at most W or above it. A test scans every tracked file for the held
  values next to their keys, and a value planted in a copy is found.
- Item 3: the orchestrator session starts each dispatch, only after the owner's written GO for the gate before it. One
  shard per job for stage A; jobs of several shards are revisited after gate A.
- Item 4: the sector is hosted in a new, separate dataset (not a prefix of the production one), which is not created and
  not named here. Free public storage is used through stages A and B, whose "best-effort" status the owner accepts in
  writing for those two stages only; the plan for stage C is decided at gate B from measured bytes per star. The owner
  stated on 2026-12-24 that the Hugging Face account is on the free plan (recorded in `CONFIG_SECTOR$sector_hf_plan`, the
  one home). Storage budget, corrected 2026-12-24: the owner asked for the free plan's allowance to be checked and built
  into the limit. The page <https://huggingface.co/docs/hub/storage-limits.md>, fetched on 2026-12-24, gives for the row
  "Free user or org" public storage "Best-effort" (a footnote: beyond the first few gigabytes use it responsibly, and
  upgrade for substantial storage) and private storage "100GB". So the free plan states no size for public storage, and
  the only size it states is 100 GB of private storage. The orchestrator's recommendation, taken under the owner's
  instruction, is B = the free plan's one stated figure, 100 GB, counted over the whole account. It is a ceiling of ours
  tied to the only number the plan states, not a size the host grants for public storage, which stays best-effort. Its
  room is 94,359,353,735 bytes (B minus the bytes already hosted, `storage_headroom_bytes`). The plan's two public size
  projections (`projected_bytes_production_rate` and `projected_bytes_pilot_rate`, recomputed by code): the lower, 53.5 GB
  at the production rate, is within the room; the higher, 152.6 GB at the pilot rate, is over the room. This is
  information for the owner, not a gate, and gate 0 does not use B. If stage B measures bytes per star near the higher
  rate, the whole sector cannot stay under this ceiling on the free plan, and the owner then chooses at gate B between
  a paid plan and a filter (item 9). Whether the whole sector may stay on the free plan is decided at gate B from measured
  bytes per star.
- Item 5: no compaction and no history squash for now.
- Item 6 of the collected list: the proposed thresholds, 10 percent for the Nix start (item 7) and 1.25 times for the job
  time (item 8), are accepted as written.
- Item 8: a sector-scale injection run is deferred until one injection batch has been timed on a runner.
- Item 11: the 9.5 GB catalogue fetch is not made.
- Items 9 and 12: no decision now; they arise at the gates.

**The reads.** Every value is in `plans/sector_step0_reads.csv`; this is what they say, with no number typed a second time.

- The pilot run's job records and logs are still available, 19 days after the run, inside the repository's log retention
  setting (read as 90 days, the maximum the setting allows). So the Nix timings were read and are not NOT READ.
- The pilot's median start-up, runner wait plus cache restore plus shell build, is under 10 percent of its median
  job. It is reported only: the 10 percent rule of item 7 is judged at gate A on a stage's own jobs, and the pilot's
  numbers are whole seconds from 4 jobs.
- The Actions cache holds one entry, last used on the day of the read, and the key the workflows compute from the
  current `default.nix` is an exact hit (`sector_nix_cache_key()` against the cache list).
- The `max-parallel` page, fetched on 2026-12-24, gives one sentence under that heading: GitHub maximises the number of
  jobs run in parallel by default. It states no other rule, so what `max-parallel` can be used for stays as the plan
  has it (an option to hold jobs back, not a measured limit).
- The account's concurrent-job number is READ and kept out of this repository (owner decision 2026-12-24). It was read
  with one read-only call, `gh api user --jq .plan.name`, which the owner approved on 2026-12-24, and mapped to the number by
  `sector_plan_job_cap()` through the public table of `CONFIG_SECTOR$sector_gh_plan_caps` (the page and read date are
  beside it in `config.R`). The call's answer and the number were written only in the untracked file
  (`scripts/read_sector_account_limit.R`). Its row in the reads table has no value and the status `READ_KEPT_OUT`.

**Gate 0: PASS.** Item 1 is PASS (reason class `ok`) and the step-0 reads are PASS (every read has its value, source
and date; the account's number is `READ_KEPT_OUT`). Both comparisons of a wall time with W read AT_MOST_W, and they read
the same whichever row of the public table of plan caps the account is on, so the committed outcome does not say which
row applies; no wall time is committed. This was recomputed by `scripts/record_sector_step0.R` from the committed tables and
the untracked file; before it was committed the outcome was checked for every row of the table by code. Any checkout
without the untracked file computes INDETERMINATE with the reason class `private_input_absent`, which is how CI sees it.
The first recording of this step, made before the number was read, was INDETERMINATE with the reason classes
`limit_not_read` and `not_read` (commit f9310c9 in the history of this file).

**What the owner still owes.** (1) An explicit written GO or NO-GO for stage A, in the owner's own words. The owner has not
written the words "GO for gate 0": the session took the gate 0 GO from the owner's message of 2026-12-24 ("keep going to clear all
issues"), for step 1 only (see "Go for step 1" below); that message is not a GO for stage A. (2) The dataset for the sector,
created by the owner when stage A is to start, and its name. The Hugging Face plan is no longer owed: it is recorded above.

**Notes.** The lower scenario computed by code from the tables is 1,005.007 s a job; the plan's 1,005.03 s used the
production detector's usable share rounded to 4 places. The difference is 0.02 s and the test allows 0.05 s. The pilot's
job records give whole seconds only, so the start-up figures are not finer than that.

**Go for step 1 (2026-12-24).** On 2026-12-24, after gate 0 read PASS, the owner wrote "keep going to clear all issues".
The session takes that as the GO for step 1 only: code and tests, with nothing run, fetched or uploaded. It is NOT a GO
for stage A, which needs its own written GO and a dataset the owner has created.

</details>

<details>
<summary>Stage names, the dataset, and the start of the first stage (2026-12-25)</summary>

## Stage names (2026-12-25)

On 2026-12-25 the owner asked for descriptive names in place of letters. The letters above are kept as written, because a plan is not
rewritten after the fact and the tests read some of its sentences. The code, the workflow, later results and all later text use the
names below; the keys are set once, in `CONFIG_SECTOR$sector_stage_keys` (config.R), and every other use derives from them.

| Letter in this plan | Key (the job table's `stage` value and the workflow's input) | Prose name |
|---|---|---|
| stage A | `one_detector` | the one-detector stage |
| stage B | `one_camera` | the one-camera stage |
| stage C | `rest_of_sector` | the rest-of-sector stage |
| gate A | | the one-detector gate |
| gate B | | the one-camera gate |
| gate C | | the rest-of-sector gate |
| gate 0 | | the pre-run gate |

"Gate 0" in `plans/sector_step0_gate0.csv`, in its rows and in the Step 0 results above is the pre-run gate; the file and its rows
are unchanged. A chunk label now starts with the key written with hyphens (`one-detector-1`, `one-camera-2`, `rest-of-sector-3`),
because a run label allows hyphens and not underscores.

## Dataset created and named (2026-12-25)

On 2026-12-25 the owner created the sector's new public Hugging Face dataset (empty, no licence chosen yet), stored a write token for it as
the repository secret named in `CONFIG_SECTOR$sector_secret_name`. Earlier the same day, asked to "approve stage A", the owner wrote:
"'approve stage A' done but use descriptive labels rather than A B C". The session takes those words as the written GO for the
one-detector stage (110 shards) only, so both items of "What the owner still owes" above are met; they are NOT a GO for the one-camera or
the rest-of-sector stage, each of which stops at its gate. One thing is still open before the dispatch: how many jobs may run at once is
typed as a public input of the run, and the owner has not yet said which number to type. The dataset's
name is set in `CONFIG_SECTOR$sector_hf_repo` (config.R, the one home); it is the dataset that "created by the owner when stage A is to start"
above asked for. Nothing was started by this change: no workflow was dispatched, nothing was fetched from MAST, nothing was uploaded to or
written on Hugging Face, and no token was used. "Not yet run" above still holds for all three stages. The sector run writes no dataset card
(`README.md`) to the new dataset: the card writer, `shard_write_top_level()`, is called only by `scripts/finalise_shards.R`, and neither the
workflow nor `scripts/sector_shard.R` calls it; whether and how the dataset gets a card, and a licence, is open.

## Run started: the one-detector stage (2026-12-25)

The one-detector stage was started on 2026-12-25 as GitHub Actions run 51820618795 of the workflow `sector-run`, from `main` at commit
eef3769 (`VERSION` 0.1.34): stage `one_detector`, chunk 1, label `one-detector-1`, the 110 shard jobs of the smallest detector, with the cap
on the jobs at once typed as the run input `max_parallel`: 10. Its preflight job passed (the guard PASS, the Nix cache key a hit) and the
shard jobs followed. Nothing in the plan above is changed by this section; where it differs from an earlier section, this one supersedes it.

**Owner decisions of 2026-12-25**, in his words, recorded here before any result of the run is read:

- All three stages are approved. Asked whether his earlier message was the go-ahead for the one-detector stage only, the owner wrote "go ahead
  with all stages." Each stage still ends in its gate, and the next stage starts only on a gate PASS. The storage decision is unchanged: free
  public storage is accepted for the one-detector and the one-camera stages, and the storage for the rest-of-sector stage is decided at the
  one-camera gate from the measured bytes per star against the ceiling in `CONFIG_SECTOR`.
- The cap on the jobs at once, which "Dataset created and named" above left open: the owner chose "A round number unrelated to your limit, 10."
  It is typed as the run input for every dispatch of this run, and it is a public number. The account's own limit, the reserve and the usable
  count stay out of this repository, as decided on 2026-12-24 (item 10).
- The start command was refused once by a local safety check (a false positive) and was run with the owner's permission on 2026-12-25.

**What is written before the results.** The results are recorded by `scripts/record_sector_gate.R` (`R/sector_record.R`) in a later commit: it
reads the dispatch's job records and job logs with read-only `gh` calls, parses them with `R/sector_logs.R`, judges them with
`R/sector_verdict.R` and writes `plans/sector_one_detector_jobs.csv` and `plans/sector_one_detector_gate.csv`, plus the run log rows. Nothing in
those tables is typed. One consequence of the cap is stated now, so it is not found after the fact: a job that waits for the cap counts that wait
as "wait for a runner" in item 7, because the plan defines the start-up as the time from the job's creation to the end of the shell build. With 110
jobs and a cap of 10 the later jobs wait for the earlier ones, so item 7 may read FAIL for a reason that is the cap and not the Nix start. The
rule is applied as written. The recorder also reports, not judged, the median of the restore and shell build steps alone and its share of the
median job, so the owner can see the Nix start without the wait for the cap.

**The dataset card.** The sector run still writes no `README.md`. The text of a card (the prototype's licence and citation wording, what the
folders are, the stage table read from the recorded tables) is built by `R/sector_card.R` and written to a local folder by
`scripts/write_sector_card.R`; it uploads nothing. Whether and when the one file is uploaded is the owner's decision.

</details>

<details>
<summary>The dataset's description page: how it is uploaded (2026-12-25)</summary>

## The dataset card: a manual upload (2026-12-25)

On 2026-12-25 the owner asked: "add a manual upload option to the sector workflow", for the dataset card (`README.md`) of the sector's
Hugging Face dataset. The section "Run started" above left open whether and when the card is uploaded; this section is the mechanism. It
changes nothing in the sections above, and it does not start anything: no workflow was dispatched, nothing was read from or written to the
Hub, and no token was used.

**What was added.** The workflow `sector-run` has a fourth choice of the `stage` input, `dataset_card`. It is not a stage of the run, so it
is not in `CONFIG_SECTOR$sector_stage_keys`, and the jobs `preflight` and `shard` do not run for it. A new job, `card`, runs only for it.
`chunk` and `label` became optional inputs, because the card needs neither; for the three real stages the preflight still refuses an empty
one (exit 2). One new optional input, `card_sha256`. The text is built by `R/sector_card.R` as before; the route to the Hub is
`R/sector_card_upload.R` and `scripts/upload_sector_card.R`.

**The approval is of the text.** There are two dispatches, and the owner reads the text between them:

1. `stage` = `dataset_card`, `card_sha256` empty: a dry run. The job builds the card from the settings and the committed tables, prints the
   whole text and its SHA-256, and uploads nothing. No step of a dry run has the token.
2. The same choice with `card_sha256` set to that SHA-256. The job builds the card again and uploads only if the new text has exactly that
   SHA-256. A different text (the tables changed in between, or the code did) uploads nothing and exits 1, naming both digests; a digest that
   is not 64 lower case hexadecimal characters exits 2.

**What it will and will not write.** Exactly one file, `README.md` at the root of `CONFIG_SECTOR$sector_hf_repo`. It refuses (exit 3, the
reason printed, nothing read or written) when that setting is empty or malformed, or equals a production or pilot dataset of any config.
It refuses while no stage has been recorded in `plans/` (`sector_card_records()` has no hosted job): the card would show every stage as "not yet recorded"
although shards may be hosted. (A stage that is running but not recorded reads "not yet recorded", not "not yet run"; the intro says the
table shows the stages recorded so far and that files of a stage in progress may already be hosted.) That is the state of the repository today, so an upload is refused until the one-detector stage is recorded; the dry run
still prints the text and says so. A `README.md` that is already hosted may be replaced (the card is updated after each stage, and the Hub
keeps the history); its SHA-256 is printed first, or that there is none (HTTP 404), and a hosted copy equal to the new text is left alone
(exit 0). A Hub that cannot be read is exit 3 and nothing is uploaded. `scripts/upload_hf.sh` is not used, because its manifest would also
land in the dataset root; the job runs one `hf upload` of one file.

**The token.** `ASTRO_SECTOR_HF_TOKEN`, as `HF_TOKEN`, is now in exactly two steps of the workflow, one in each job: the shard upload and the
card upload, and the card upload step is skipped in a dry run. The build, the check of the `hf` shell and the read back have no token. After
an upload, a separate step reads the hosted `README.md` back anonymously (the dataset is public) and compares its SHA-256 with the digest:
equal is 0, different 1, unreadable 3, with a few reads a few seconds apart (`CONFIG_SECTOR$sector_card_hub_tries`,
`sector_card_hub_wait_s`) because a copy served just after an upload may be the old one.

**What is not yet shown.** The workflow was parsed and evaluated by tests, never run: that a skipped `preflight` skips `shard` is also stated
by an explicit `if` on `shard`, because it is not known from a run whether a skipped `needs` alone is enough for a job whose matrix reads the
skipped job's outputs. The first real dispatch of the card is the test of the upload path.

</details>

<details>
<summary>Results: the first stage failed its check (2026-12-26)</summary>

## Results: the one-detector gate is FAIL (2026-12-26)

Recorded by `scripts/record_sector_gate.R` from the job records and logs of GitHub Actions run 51820618795, in
`plans/sector_one_detector_gate.csv` (one row per rule) and `plans/sector_one_detector_jobs.csv` (one row per job). `--check` recomputes
both from the saved logs and they are equal. All 110 jobs finished and every shard was hosted and read back.

**Owner decision before the read (2026-12-26).** The session had suggested judging item 7 without the wait for the cap. The owner wrote
"queue wait counts as start-up time", so item 7 stays as written. The suggestion was also not open: item 7 allows a change only before
step 0's read of the pilot's timings, which was made on 2026-12-24.

| Rule | Outcome | What was measured |
|---|---|---|
| Archive refusals (item 6), commits (item 4), memory, completeness, search errors, logs | PASS | no refused request, no failed upload, no search error |
| Job time (item 8, at most 1.25 times the pilot) | PASS | 1.02 times |
| Start-up at most 10 % of the job (item 7) | FAIL | median start-up 7,341 s against a median job of 1,343 s |
| Size of the whole sector (item 4, at most 100 GB) | FAIL | projected 173.4 GB, including the 5.6 GB already hosted |

**Item 7 fails because of the cap, as this plan said it could** ("What is written before the results", above). With 110 jobs and 10 at once,
the later jobs wait for the earlier ones. Restoring the cache and building the shell alone took a median of 53 s, 3.9 % of the job. That is
reported, not judged, and does not turn the FAIL into a PASS.

**The size FAIL is a real one.** This detector needs 266,801 bytes a star, above the 85,125 to 242,723 range of the two earlier detectors,
so the prediction about bytes per star is likely to miss too; it is settled at the one-camera stage. The public file listing of the dataset, read on 2026-12-26 (names and
sizes; its total equals the recorded bytes), splits the bytes as: full cadences 39.9 %, per-star file 38.8 %, 10-minute averages 15.7 %,
30-minute averages 5.6 %. By the gate's own projection, leaving out one of the two large layers for the stars still to run is not enough (109 or 111 GB);
leaving out both is (47 GB). These figures are for the decision; a rule will be judged only on numbers computed by committed code.

**Found while recording: the run does not keep its search results.** Each job searches its stars and reports only how many searches succeeded
and how long they took. The per-star search rows, and the per-star status rows of the fetch (the manifest), are neither uploaded nor
saved with the run. The rest-of-sector gate and step 5 of this plan need both. No gate rule of the one-detector stage looks for them, so
the PASS on "search errors" says that the searches ran, not that their results exist. The hosted light curves of this stage are complete, so its
searches can be run again from them, without the archive.

**What follows.** The gate is FAIL, so the one-camera stage does not start. By this plan it needs a recorded owner GO that names the
failing readings. Proposed, for the owner to accept or change:

1. Host each shard's search rows and status rows, and add a gate rule at every stage, in the terms of the rest-of-sector gate: every star has exactly
   one status row, and every usable star has a hosted search row or a recorded search error. A shard with all its status rows and no search row
   reads FAIL. Run the one-detector searches again from the hosted light curves to fill the gap. The status row of a star with no hosted
   light curve cannot be rebuilt that way, because the reason it has none was not kept; those few stars need a new fetch.
2. For the stars still to run, host the two averaged layers only (item 9, option (c)). The full cadences can be fetched again from the
   archive. The first detector stays hosted in full.
3. Put several shards in one job (item 2) and start at most 10 jobs in one dispatch, so that no job waits for the cap and item 7 can be met as written.

</details>

<details>
<summary>Owner decision: the three changes are accepted (2026-12-27)</summary>

## The three changes are accepted (2026-12-27)

Asked "do you accept the three changes at the top of the plan?", the owner wrote "yes to all three" on 2026-12-27. The changes are the three
of "What follows" above. How each is built, and how items 7 and 8 read a job of several shards, is fixed in
[plan 0053](0053-sector-results-fewer-jobs.md) before any code or run.

- These words accept the changes. They are not the written go-ahead for the one-camera stage, which names the failing readings and is still owed.
- The one-detector gate stays FAIL as recorded.
- Found while planning: with 10 jobs at a time the whole sector takes about 96 hours, over W (72 hours, item 1). The owner decides before the
  one-camera stage.

</details>

<details>
<summary>Owner decision: the limit is raised to 130 hours, 8 units a job (2026-12-30)</summary>

## The limit is raised to 130 hours (2026-12-30)

Asked "Raise the sector run's limit from 72 to 130 hours?", the owner answered "y" on 2026-12-30, after agreeing in principle on 2026-12-29. This replaces item 2 of the decisions of 2026-12-24. Nothing above this heading is edited, except the summary at the top.

- W (wall-time budget): 130 hours of run time, in place of 72. Its one home stays `CONFIG_SECTOR$sector_wall_budget_hours` in `config.R`, with "owner decision 2026-12-30" as its source.
- Each runner job gets 8 units instead of 10 (`sector_shards_per_job`, proposed in [plan 0053](0053-sector-results-fewer-jobs.md), first fold: a job of 10 units does not fit on a slow machine). The cap of 10 runner jobs in one dispatch stays, so a dispatch covers at most 80 units, not 100.
- Reason (judgement; what would settle it is the hours of the starts of stage 2, recorded by the recorder): at 10 jobs of 8 units, stages 2 and 3 need about 120 hours (median of 1,500 draws of [`sector_time_estimate.csv`](sector_time_estimate.csv); 5 % to 95 % range 117 to 122), and about 10 hours are left for pauses between starts and for failed units.
- This is not the go-ahead for stage 2. That is still owed, in writing, and nothing was started.

</details>

<details>
<summary>Owner decision: the go-ahead for stage 2 (2026-12-30)</summary>

## The go-ahead for stage 2 (2026-12-30)

On 2026-12-30 the session listed both failing readings of stage 1 to the owner: failure 1, waiting (half of the jobs took 2 hours or more to start, for about 22 minutes of work each; the limit is 10 % of the work time), and failure 2, size (173 GB for the whole sector; the limit is 100 GB). The owner first wrote "the stage 2 go-ahead naming both stage 1 failures", and then, after the two were set out again, "go ahead". The session takes these words together as the written go-ahead for stage 2. Nothing above this heading is edited, except the summary at the top.

Override: plan rule "a written go-ahead that names both failures" because the owner named the go-ahead for both failures and then wrote "go ahead" directly after the two failures were listed to them.

- Stage 2 does not start yet. First: [PR #109](https://github.com/JohnGavin/tess-transit-search/pull/109) (the 130-hour limit) and [PR #110](https://github.com/JohnGavin/tess-transit-search/pull/110) (the per-star test) are merged, each on the owner's "merge"; and the code that writes the per-star file for stages 2 and 3 (approved the same day, [plan 0054](0054-stage-2-check.md)) is built, tested and merged.
- The stage 2 dispatch is then started by the session, under the rules above, with no further go-ahead.

</details>

<details>
<summary>The chunk chain: what records a chunk and starts the next (written 2026-12-31, before its code)</summary>

## The chunk chain: what records a chunk and starts the next (written 2026-12-31, before its code)

- **Summary:** a new GitHub workflow, `sector-chain`, starts when a dispatch of `sector-run` finishes. For a chunk of stage 2 it records the chunk with the recorder that already exists, puts the tables on one branch (`sector-records`, never `main`) and in one pull request, and, only when the gate is PASS and a next chunk exists, starts the next chunk. Everything else stops and opens or updates one issue. Nothing above this heading is edited.

On 2026-12-31 the owner asked: "Build a GitHub job that records each chunk and starts the next one by itself." The laptop is not on all day, so a session cannot be relied on to record and start each of the six chunks of stage 2. This fold writes the rule before the code. It adds no rule: it is "Between chunks" (step 3 above) run by a job instead of by a person.

**What the rule is.** After a chunk of stage 2: PASS and a next chunk exists: the next chunk is started, under the go-ahead already recorded for stage 2 (the last fold above). INDETERMINATE or FAIL: nothing is started and an issue says so, because those need a recorded owner GO. PASS on the last chunk: nothing is started and the issue says that the check that ends the stage ([plan 0054](0054-stage-2-check.md)) and stage 3 need the session and the owner. Stage 3 has no go-ahead, so the chain acts on stage 2 only; adding stage 3 is an edit of one setting, `CONFIG_SECTOR$sector_chain_stages`, and is the owner's decision.

**How it learns which chunk finished.** The event of a finished run carries no inputs. The preflight job of a chunk prints one line, `stage: <stage>  chunk: <n>  label: <label>`, and one line `jobs: <count> ( <first> to <last> )`; the chain reads them from the preflight job's log. It acts only when (a) the run is a dispatch of `sector-run` on `main`, (b) the preflight job ran and printed exactly one such pair, (c) the stage is in the allow-list, (d) the label is the label the job list gives that chunk, and (e) the jobs line is the whole chunk (the first job, the last job and the count). A run that fails any of (b), (d) or (e) is INDETERMINATE: the chain does nothing and says so. A run that is not a stage chunk at all (a dataset card, a star index, the fill, a stage not in the allow-list, a run on another branch) is ignored without a word.

**How it records.** It calls `scripts/record_sector_gate.R` for the stage, chunk and the run, unchanged, in the project's Nix shell, restored from the cache as `sector-run` does. It does not judge anything itself: the verdict is the recorder's, read back from the committed gate table (row `gate`) and compared with the recorder's exit status; a difference is INDETERMINATE. The recorder refuses to overwrite a table, so a second chain run for the same chunk reads the tables already there (after checking that their jobs table holds this run's id) and makes no second record. After the recorder the chain checks that the only changed files are the two tables of that chunk and `plans/run_log.csv`; any other change stops it before a commit.

**Where the records go.** Commits by the Actions bot to the branch `sector-records` (made from `main` when it does not exist, and made again from `main` when no pull request from it is open, because then everything on it was merged or dropped), never to `main`. One pull request from that branch to `main` is opened once; later chunks add commits to it, so the owner merges once for the stage. A pull request opened with the workflow's own token does not start the test workflow, and the repository setting that lets Actions open pull requests is off: if the pull request cannot be opened, the records are still pushed, the chain goes on, and the issue says that the pull request has to be opened by hand.

**What starts the next chunk.** A separate job, with the one permission to start workflows and none to write contents, runs `sector-run` on `main` with the stage, the next chunk and the label the job list gives that chunk (`one-camera-<n + 1>`), with no cap and no `only`. It runs only after the records are pushed. The token for Hugging Face is never given to this workflow; `sector-run` has it, as before.

**What stops it, each shown by a test:**
- the kill switch: the repository variable `SECTOR_CHAIN_ENABLED`. Unset or `true`: the chain acts. Any other value (`false`, a typo): it does nothing, at the start and again before it starts a chunk. A variable, not a setting in `config.R`, so the owner can stop it in one click, with no merge. Its name is in `config.R`.
- the stage is not in the allow-list; the run is not a dispatch on `main`.
- the gate is FAIL or INDETERMINATE, a log is missing, the recorder and the table disagree, or the run cannot be identified.
- another `sector-run` is not finished, or one was started after this one (one chunk at a time is the cap of 10 runner jobs): the chain starts nothing and says so.
- the next chunk is already recorded or its label is already in the run log: nothing is started twice.
- any error in a step: the job ends red, nothing is started, and an issue says so.
- two chain runs never overlap (one concurrency group, nothing cancelled).

**What it does not do.** It does not run the end check of stage 2, the star index, the card or any re-run of failed units (a re-run label is not the chunk's label, so it is INDETERMINATE and a person decides). It does not pass the cap `max_parallel`: the recorder is told no cap, as for any chunk started without one. It never deletes anything.

**Not tested here, and so not known (UNVERIFIED):** GitHub limits chains of `workflow_run` to three levels. Whether a run started by `workflow_dispatch` from a chain run counts as a new start or as a fourth level cannot be known without starting runs, and none is started by this change. The test is the first automatic start: if chunk 3 is not recorded and nothing starts chunk 4, the limit is the cause; the chain can be started again by hand with the run's id (the `workflow_dispatch` of `sector-chain`), and the design changes to a job inside `sector-run`.

**Tests, each seen failing before the code:** the decision (PASS with a next chunk starts it, with the right label; the last chunk, INDETERMINATE, FAIL, a stage not in the allow-list, the switch off, a label already used, a chunk already recorded, a run that cannot be identified); the reading of the preflight lines; the check of the changed files; the verdict read back; the workflow file (its triggers, the permission of each job, no Hugging Face token, pinned actions, the concurrency group, no push to `main`); and the test of hosted-minute rules, changed on purpose to allow `workflow_run` only with a stated reason, as for `schedule`.

**Note, 2026-12-31 (changes after the review of the pull request, roborev job 19484; the text above is not edited, and where it differs this note governs):**
- **The records branch is never rebuilt on a guess.** "Made again from `main` when no pull request from it is open" is withdrawn: Actions cannot open the pull request, so "none open" does not mean "merged". The branch is rebuilt from `main` only when every file it changed since its merge base with `main` is on `main` with the same content (a squash merge counts; for the run log, every row the branch added is on `main`). Otherwise the job continues from the remote branch and merges `main` into it. A rebuilt branch is pushed with a lease on the old tip; a continued one with an ordinary push. The rules are `sector_chain_prepare_branch()` in `R/sector_chain.R`, run by `scripts/sector_chain_branch.R`.
- **The run log merges as a union.** `.gitattributes` has `plans/run_log.csv merge=union`, so rows appended on both sides stay, with the one header. A conflict in any other file stops the step and a person decides.
- **The issue says what happened.** "Stopped before it could decide" only when the job that records failed or was cancelled; when only the pull request failed, the issue says the records were pushed and the pull request is opened by hand; the last line always says whether the next chunk was started, from the decision and the outcome of the step that starts it, never "the chain went on". A failed start of the next chunk now writes the issue too, naming the chunk and the label. A clean success writes none.

</details>

<details>
<summary>The chunk chain hand-off: the chain did not follow a chunk the chain started (2027-01-01)</summary>

## The chunk chain hand-off (2027-01-01)

- **Summary:** the chain continued one automatic hop and stopped. The last job of `sector-run`, `handoff`, now starts `sector-chain` by `workflow_dispatch`, which the repository's own token may do. The chain waits for the run to finish, and a second chain run for the same run does nothing. No new credential. Nothing above this heading is edited; where it differs, this fold governs.

**What was seen.** Chunk 2 (run 53025210996, started by the owner) ended; `workflow_run` started `sector-chain` (run 53056483677), which recorded chunk 2 and started chunk 3 (run 53056657861, actor `github-actions[bot]`, event `workflow_dispatch`, with the repository's own token). Chunk 3 ended on 2027-01-01 with success 10/10 and no run of `sector-chain` followed: its runs are 53056483677 and then 53129593015, started by hand with the number of run 53056657861 (read with `gh api`, read only).

**The cause, as far as it is known.** GitHub's documentation (as recalled, not fetched in this change) says an event caused by the repository's `GITHUB_TOKEN` creates no new workflow run, except `workflow_dispatch` and `repository_dispatch`. Chunk 3 was started by that token, so its end most likely raised no `workflow_run` for `sector-chain`. The other candidate, the limit of three levels of `workflow_run` (the documented example, A to F, runs B, C and D and not E and F), fits less well: chunk 2 is A, `sector-chain` B, chunk 3 C, so the end of chunk 3 would start D. The data cannot tell them apart and no control run was made (none may be started by this change), so the cause is best supported, not proved, and the "UNVERIFIED: three levels" note of the fold above is answered only in that sense: the chain cannot continue past one automatic hop by this route. The fix does not depend on which it is.

**The fix.**
- `sector-run.yml` gets a last job, `handoff` (needs `preflight` and `batch`, `if: always()`, for a stage in `CONFIG_SECTOR$sector_chain_stages` only, and only while the kill switch `SECTOR_CHAIN_ENABLED` is on). Its one permission is `actions: write`; it has no checkout, no Nix and no secret; it runs `gh workflow run sector-chain.yml --ref main -f run_id=<this run>` and nothing else. Its name is not `batch <n>` or `shard <n>`, and the recorder reads those jobs only, so the hand-off job is never part of the gate; a test fetches a run with the job in it and sees that its log is never asked for.
- The hand-off job is the last job of its run, so the chain starts while the run is still going. `scripts/sector_chain.R --phase=identify` waits for the run to complete, bounded by `CONFIG_SECTOR$sector_chain_wait_limit_s` (600 seconds: twice the hand-off job's own limit of 5 minutes, `sector_chain_handoff_timeout_minutes`) and polls every `sector_chain_wait_poll_s` (15 seconds). Past the limit, or when the run cannot be read, the answer is INDETERMINATE: nothing is started and the one notice issue is written.
- A chunk a person starts still raises `workflow_run` and now also has the hand-off job, so two chain runs follow it. They run one at a time (the one concurrency group, kept: it also keeps two pushes to the records branch from racing; a group keyed on the run number would allow two chunks to be recorded at once). The second finds the chunk recorded and the next chunk already started, and does nothing, with no notice. "Already started" is read from data: the runs of `sector-run` now carry `run-name: sector-run <stage> <label>`, and the run list is searched for the next chunk's label as a whole word (`sector_chain_runs_state()`, `next_started`). A later run of the old kind has no label in its title, is not matched, and holds the chain with a notice as before, so a chunk is never started twice.

**What it does not do.** It starts no credential of its own. A chunk already running when this is merged was started by the old `sector-run.yml`, has no `handoff` job, and so its end will not start the chain: start `sector-chain` by hand for it once, with its run number.

**Tests, each seen failing before the code** (`tests/testthat/test-sector-chain-handoff.R`, new; two expectations in `test-sector-workflow.R` changed): the job, its `needs`, its `if` for every stage and switch value, its permission, its single command; the job is not part of the gate; the wait (running, then completed: PASS; never completed: INDETERMINATE; unreadable: INDETERMINATE); the second chain run does nothing, and one that cannot tell is INDETERMINATE. Mutations made to fail on purpose: the already-started check dropped, the hand-off job named `batch 99` (counted in the gate), the wait that accepts a run that has not completed.

**One exception, accepted (code review 19541, 2027-01-01).** The second chain run is silent only after a PASS with a next chunk. After a FAIL, an INDETERMINATE or the last chunk of a chunk a person started, both runs post the same notice, so the notice issue gets it twice. A repeated notice misleads no one and follows only a chunk a person started, so it is kept rather than adding a check of the issue's comments.

</details>
