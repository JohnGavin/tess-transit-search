# Plan 0049: run the search over a whole sector (GitHub #85)

Written 2026-12-23, BEFORE any code, workflow, setting or run for it exists. A plan only: nothing was built, run or
fetched from MAST or uploaded to Hugging Face to write it, and no star was analysed. Files and rows were read at
origin/main cf8f3a3 (`VERSION` 0.1.25). Public documentation pages were fetched with `curl` on 2026-12-23; each is cited
where it is used. The predictions, decision rules and proposed thresholds below are not edited afterwards; results go in
a separate commit, under "Results". The one exception is the revision after review round 1 (2026-12-23), made before
any stage ran and listed finding by finding in "Review round 1 (2026-12-23)" at the end.

Terms used. TESS is the Transiting Exoplanet Survey Satellite, a space telescope that watches the sky in strips called
sectors; this project works on Sector 98. A sector is imaged by 4 cameras, each with 4 CCDs (charge-coupled devices, the
light-sensing chips); one camera-and-CCD pair is a "detector", so a sector has 16 detectors
(`plans/ccd_slice_selection.csv` has 16 rows). QLP is the Quick-Look Pipeline, the team at MIT (the Massachusetts Institute of Technology) whose light curves (a star's
brightness against time) we read. MAST is the Mikulski Archive for Space Telescopes, where those files are fetched from.
A TIC number names a star in the TESS Input Catalog. BLS is box least squares, the search for a repeating flat-bottomed
dip in a light curve (astropy's implementation, plan 0007). SNR is signal-to-noise ratio. The flipped search runs the
same search on the light curve turned upside down, so anything it finds is noise; its tail sets the noise cutoff (plan
0021). A shard is 250 stars processed as one unit (plan 0020). Parquet is a column-oriented file format and DuckDB is the
query engine that reads it. HF is Hugging Face, where the derived tables are hosted. GitHub Actions is GitHub's job
runner; a runner is the machine one job runs on; a matrix starts one job per value of a list (here per shard). Nix is the
package manager that builds this project's R and Python environment; a cold start is a job that has to build that
environment because no saved copy (cache) of it is available. A commit on HF is one upload action to a dataset. HTTP 429
is a server's "too many requests" answer.

More terms, defined where this plan first needs them. RSS (resident set size) is the memory a running job holds in RAM.
An IP address is the network address a server sees a request come from. A glob is a file-name pattern with wildcards
(for example `shard-*.parquet`) that reads many files at once. A cadence is one time sample of a light curve (one
exposure). A manifest row is the one row per star, in the manifest table, that records whether its file was fetched. The
Hub is Hugging Face's hosting service. A preflight is a check run before anything starts. A dispatch is one manual
start of a GitHub Actions workflow run. Injection-recovery means adding fake transits to real light curves and counting
how many the search finds again; the detection efficiency is the share it finds. The false-alarm rate is how often noise
alone produces a result as strong as a candidate. TESS magnitude is a star's brightness in the TESS band (a smaller
number is brighter). The period grid is the list of trial repeat times the search tries. A "lower scenario" and a "higher scenario" below are the two job times that bracket the
projection (1,005 s and 1,314.8 s).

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

**Two cautions that apply to every projection.** (1) The pilot's 1,000 stars are the lowest `tic_id`s of one detector,
not a random sample (plan 0038), and its usable share and rows per usable star differ from the production detector's
(row above). So the pilot's job time and bytes per star are one detector's, and the sector's other 15 detectors are
unmeasured. (2) The runner-to-laptop search ratio mixes the machine with the stars (more rows per star means a longer
baseline and a larger period grid, plan 0021); the pilot did not separate them.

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

## The nine open items

Each item gives what is measured, what must be read or measured before the run, the rule fixed now (PASS, FAIL or
INDETERMINATE), and what the owner decides. INDETERMINATE is never counted as a pass.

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
  if stage B's job seconds or start-up seconds were not recorded). Stage B is one camera, so this is an estimate of the
  sector and is reported as one.
- **Owner decides.** The reserve and W, and whether to ask GitHub Support to raise the limit. No default is proposed
  for W: it is a wish, not a measurement. W, the reserve and B are set in step 0, after the projections above (which are
  from the already measured pilot) and before any run; they are recorded in a dated commit and not changed after a stage
  result is seen.

### 2. Cutting a sector into jobs

- **Measured.** One shard per job works (plan 0038). Jobs of several shards do not exist yet.
- **Read now.** At most 256 matrix jobs per run, 6 hours per job, 35 days per workflow run including waiting (limits page,
  2026-12-23). Jobs beyond J wait in the queue.
- **Rule.** Default: one shard per job, the sector in chunks of at most 256 shards, so at least 10 dispatches, the chunks
  taken from a job list written by code from `plans/ccd_slice_selection.csv`, never typed. Switch to jobs of S shards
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
  bytes, rows, stage label). The sector index is written by code at the end of stage C from a committed table, written by
  code from the job logs, that names ONE accepted copy per shard (the newest copy that passed the commit and Hub listing
  checks). A superseded copy (from a failed or repeated job) stays hosted but is not in the sector index and is listed in a
  second committed table of orphans (path, bytes). Deleting a hosted file is an owner decision and is never automatic. A
  reader therefore follows the index, never a glob over the sector. Plan 0020 projected about 5.1 MB for the sector index;
  its read time at that size is TO BE MEASURED (plan 0020 priced 2.4 MB at +0.07 to +0.3 s, i.e. 0.03 to 0.14 s per MB,
  which would be about 0.15 to 0.71 s for 5.1 MB; a derived range, not a measurement).
- **Where the full-size index can be built.** The 628,730-row list is NOT committed. `plans/ccd_slice_selection.csv` holds
  only per-detector counts (16 rows), and the QLP target list is a download that holds only TIC ID, R.A. and Dec. (QLP
  page, <https://archive.stsci.edu/hlsp/qlp>, read 2026-12-23); the detector of a star is not known until its file is read
  (`R/ccd_slice.R`, header comment). So a full-size index cannot be built from committed files without a fetch. Gate B
  therefore reads only the stage-B index: camera 3, 135,960 of 628,730 stars (27,283 + 27,279 + 40,726 + 40,672, from
  `plans/ccd_slice_selection.csv`; 135,960 / 628,730 = 0.2162), which is about 5.1 MB x 0.2162 = 1.1 MB at plan 0020's
  rate. That reading is partial. The full-size reading is made at gate C.
- **Rule.** Four structural checks by code on the job list and the Hub listing: no path outside the sector prefix; no two
  shards with one path; exactly one accepted copy per shard in the sector index; no folder with 10,000 or more entries
  (limit as read today). Then the index read by the first-star reader against the one-star target
  `CONFIG$read_one_star_target_s` (2 s, plan 0020 D5). FAIL: any structural check fails, or any index read, even the
  partial one, is over 2 s (a bigger index cannot read faster, then the lean per-detector index is the entry point, as in
  plan 0020 D5). INDETERMINATE: the Hub listing cannot be read. PASS only at gate C: the structural checks pass and the
  full-size index read is under 2 s. At gate B, with the structural checks passed and the partial read under 2 s, the
  item is reported as a **partial reading**, not as an outcome: it can FAIL gate B but cannot supply a PASS, and gate B's
  PASS test leaves it out (gate C requires its full PASS). FAIL outranks INDETERMINATE.
- **Owner decides.** Where the sector is hosted: a new dataset, or a new prefix in the production dataset (a separate
  prefix, so nothing already published is touched, as in plan 0038's guard).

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
- **Rule.** Size: the hosted total is the accepted bytes plus the repeat and orphan bytes. Accepted = stage B's accepted
  bytes per star times 628,730. Orphan = the measured bytes of superseded copies (item 3's orphan table) to date, plus the
  share of shard jobs that were repeated in stages A and B (TO BE MEASURED) times the accepted bytes per shard times the
  shards still to run. FAIL: the hosted total is above the owner's storage budget B. PASS: it is at most B and the owner
  has recorded which HF plan hosts it. INDETERMINATE: B or the plan not recorded, or no stage-B bytes, or the orphan
  bytes unreadable (and not FAIL even with the orphan term at zero). FAIL outranks INDETERMINATE. Commits: PASS iff every
  shard job uploaded within `CONFIG_PILOT$pilot_upload_tries` attempts (3, plan 0038) and the Hub listing check of every
  job passed; FAIL: a job did not upload within the tries although the Hub was readable; INDETERMINATE: the Hub could not
  be read. A repeat uses a new label, which is a new folder under the sector prefix (item 3; the pilot guard refuses a used
  one).
- **Owner decides.** Whether any superseded copy is ever deleted (this plan proposes no deletion, automatic or not), B and
  the plan that hosts the data: free "best-effort" public storage has no stated size, so staying
  on it is a risk the owner accepts or declines in writing; a paid plan has numbers (the page lists them). The plan
  recommends none.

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
- **Rule.** Preflight checks that the cache key (`nix-<os>-<hash of default.nix>`) has a hit, and ends INDETERMINATE (exit
  3, nothing started) if not: otherwise J jobs would each start a 57 to 68 minute build. At the stage gate: PASS iff the
  median of (runner start + restore + shell build) is at most 10 % of the median job seconds of the same stage. This 10 %
  is a **proposed threshold**, a choice and not a measurement. It is fixed in this plan, before step 0 reads the pilot's
  Nix timings; the owner may change it only in a dated commit made before that read, never after. FAIL: over 10 %, then
  item 2's multi-shard job is the remedy (more shards per job amortise it). INDETERMINATE: the step timings were not
  recorded or could not be read. FAIL outranks INDETERMINATE.
- **Owner decides.** The proposed 10 %, before step 0's read.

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

### 9. The filter that keeps a sector within the measured limits

- **Measured.** Issue #10's "Then" paragraph and the charter (#5) ask for a filter that is recorded in the charter if the
  limits need one. No filter exists today: plan 0020 searched every star of one detector, and the target list of 628,730 is
  already limited by QLP to TESS magnitude under 13.5 ("a magnitude limited (TESS magnitude < 13.5) set", QLP page, read
  2026-12-23). The target list itself holds no magnitude: the QLP page says its files "contain the TIC ID, R.A. (J2000,
  deg), and Dec. (J2000, deg)" (read 2026-12-23). So no sector-wide magnitude count exists before a run, and this plan
  names no catalogue query for one (that would be a fetch not yet planned or parsed). The only committed magnitude source
  is the hosted `stars.parquet` of one detector (63,412 of 628,730 stars, 10.1 %, which this plan calls unrepresentative).
  Whether the 628,730 covers the QLP limit fully is TO BE READ at stage B, from the magnitude column of stage B's
  `stars.parquet` (camera 3, 135,960 stars; one camera, so it too is not the sector).
- **Candidates and how each effect is computed (none chosen).** (a) A magnitude cut: the share of stars and of rows per
  magnitude bin is TO BE READ at stage B from stage B's `stars.parquet` (columns include the magnitude, plan 0020), as a
  table written by code; step 0 cannot size it. Gate 0 therefore sizes only filters (b) and (c). (b) A sky region: a subset of detectors, whose shard counts are in the committed
  selection table. (c) Dropping a hosted layer: the layer shares above (full cadences 40.3 %, per-star file 38.2 %) show the
  size effect; the search itself needs full cadences. (d) Binned cadence only is a search change and out of scope here.
- **Rule.** The unfiltered sector is the default. A filter is added only if item 1 (wall time), item 4 (bytes) or item 6
  (MAST) is FAIL at the stage gates, and then the smallest filter that brings the projected value within the owner's budget
  is used, computed from the tables above and recorded in the charter text with its date. The acceptance bound is fixed
  before stage A, not after results: in step 0 the owner records the strongest filter they would accept (for example the
  smallest share of the sector's stars that may be dropped), as a value TO BE RECORDED, with the date. Outcomes, in this
  order: if items 1, 4 and 6 are all PASS at the gates reached so far, PASS (no filter is needed). If any of them is FAIL
  at a gate, FAIL when the projection still exceeds its budget with the filter at the recorded bound, and PASS (with that
  filter) when the filter at the recorded bound brings it within budget. Otherwise (none FAIL and at least one
  INDETERMINATE or unmeasured) INDETERMINATE, naming which of items 1, 4 and 6 is open: no filter is chosen from an
  unmeasured item. INDETERMINATE also when the filter needed is a magnitude cut and stage B's magnitude table is not yet
  read. FAIL outranks INDETERMINATE.
- **Owner decides.** Whether to filter at all, which filter, and the wording recorded in the charter (the charter is the
  owner's text).

## Stages, each ending in a gate

No stage starts without the owner's recorded GO for the one before it. A GO given after an INDETERMINATE gate is allowed
only if it says so; it never turns the gate into a PASS. Every stage is its own dispatch, with its own new label and its
own new prefix (the pilot's guard rule: a used label is refused); the label is the folder under the sector prefix (item
3). Every stage appends its step timings and file sizes to `plans/run_log.csv`.

**Precedence for every gate (stated once).** Each gate is built from the item rules it names. Each item rule has
exclusive outcomes, and a measured negative is FAIL while an unmeasured, unreadable or missing input is INDETERMINATE;
the two never share an outcome. A gate is **FAIL** if any item rule it names is FAIL. Otherwise it is **INDETERMINATE**
if any named item rule is INDETERMINATE or any named input is missing. Otherwise it is **PASS**. FAIL outranks
INDETERMINATE. INDETERMINATE is never counted as PASS.

**Step 0. Reads (short, on the laptop, no run, no fetch).** Read the number of concurrent jobs the account may run (item
1; the number only, with its source and date), the pilot run's Nix step timings and the log retention period (item 7),
the `max-parallel` page (item 1), the cache state (item 7). The magnitude counts are NOT read here (item 9: no
sector-wide magnitude source exists before a run; they are read at stage B). The owner records the budgets W (wall time),
B (hosted bytes), the reserve, and the acceptance bound for a filter (item 9). Thresholds (10 % in item 7, 1.25 times in
item 8) are already fixed in this plan before any of these reads. Values typed into `config.R` carry a page URL and date
or a waiver, as `config.R:1122` does (plan 0043).
*Gate 0.* Named rules: item 1's rule (the two scenarios, as projected from the pilot with no start-up time) and the list
of step-0 reads. FAIL: item 1 is FAIL (the whole-sector time at J is over W even in the lower scenario, 1,005.03 s a job):
item 9's filter, sized from filters (b) and (c) only, is decided first. INDETERMINATE: no FAIL, and any step-0 read has no
value, source and date, or item 1 is in its middle band. PASS: no FAIL, every step-0 read has a value, a source and a date,
and item 1 is PASS.

**Step 1. Code and tests, in a separate pull request (tests written first, each seen failing before the code).** The sector job list
from the selection table, the layout and its guard (a sector analogue of `R/pilot_guard.R`), the workflow wiring, the
parser of the job logs, and the verdict function with the thresholds read from `CONFIG_PILOT` and the proposed ones in
one place. Protected files stay unedited. Nothing runs.
*Gate 1.* PASS: the tests pass and each was seen failing first. This plan does not itself write any of it.

**Step 2. Stage A: one detector (the smallest by `n_stars`, ties broken by the label in the selection table: camera 3, CCD
2, 27,279 stars, 110 shards; chosen by that rank from `plans/ccd_slice_selection.csv`, not named by hand) at J.** Ranking
by shard count alone is a tie: camera 3 CCD 2 (27,279 stars) and camera 3 CCD 3 (27,283 stars) both have 110 shards. It
measures items 1, 4, 6, 7 and 8 at scale for the first time.
*Gate A.* Named rules and their FAIL / INDETERMINATE / PASS conditions: item 6's rule; item 4's commit rule; item 7's 10 %
rule; item 8's 1.25 rule; memory (PASS: peak RSS at most `pilot_rss_max_gb`, 2 GB, in every job; FAIL: over it in any
job; INDETERMINATE: not recorded for a job); completeness (PASS: every shard job reported, uploaded, with its Hub listing
check and read-back PASS, plan 0038 P1; FAIL: a job reported a failed upload, listing check or read-back; INDETERMINATE:
a job did not report). The gate follows the precedence above, so an item 7 FAIL, an item 8 FAIL or a missing step timing
is decided by the precedence (the first two FAIL; the third INDETERMINATE), never silently INDETERMINATE. A failed or lost
shard job is re-run alone with a new label; its half-written prefix is not reused and the superseded copy is an orphan
(item 3); a re-run must not collide with the append-mode refusal of existing paths (design requirement, with a test).

**Step 3. Stage B: the rest of the smallest camera (camera 3, 546 shards in all, so 436 more; camera 3 is also the
smallest by `n_stars`, 135,960 stars against 143,508, 172,074 and 177,188 for cameras 2, 4 and 1) at J.** It measures
item 4's bytes per star over four detectors, item 5's sector-scale reads, a partial reading of item 3's index, and item
9's magnitude counts (camera 3 only).
*Gate B.* The same named rules as gate A on stage B's jobs, plus item 4's size rule against B (accepted, repeat and
orphan bytes), item 1 recomputed from stage B's measured job and start-up seconds, and item 3's structural checks and
partial reading (which can FAIL the gate but leave it out of the PASS test, see item 3). Item 5 is reported, not gated.
Gate B's reading of item 3 is partial, because stage B's index covers 135,960 of 628,730 stars. If item 1, 4 or 6 is FAIL
here, item 9's filter is decided before stage C, with its magnitude table now read.

**Step 4. Stage C: the other 1,977 shards (2,523 - 546) in chunks of at most 256 jobs at J.** The gate A rules per chunk.
*Gate C.* Named rules: each chunk's gate A rules; item 3's full-size index (all stars, built from the stage outputs by
code, read against 2 s) and structural checks; item 4's size rule over the whole sector; manifest completeness; non-ok
share. FAIL: any chunk FAIL, or item 3 or item 4 FAIL, or a star with two manifest rows, or a star with no manifest row
although its shard job reported done, or non-ok stars at or over `pilot_nonok_max_share` (2 %). INDETERMINATE (no FAIL):
a chunk INDETERMINATE, a shard job not reported (so a star's row is unknown), or an input not recorded. PASS: every chunk
passes, every one of the 628,730 target-list stars (or every star of the filter) has exactly one manifest row, non-ok
stars are under `pilot_nonok_max_share`, and items 3 and 4 PASS.

**Step 5. Sector results.** Search results for every usable star, the sector noise cutoff from the flipped values of all
detectors with `threshold_table()` (plan 0021; the same code as the main pipeline), the sector index, and the written
verdict. The result is a ranked list of candidate signals with their false-alarm rate; **it claims no detection and adds
no analysis of any single star.** Any single-star work stays under the charter's bounded side study.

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
   every usable star one search row; hosted files verified against the Hub listing; the verdict computed by code and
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
2. The reserve of jobs left for other workflows, the wall budget W, the storage budget B, and the strongest filter the
   owner would accept (items 1, 4, 9), all recorded in step 0 before any run; and whether a superseded hosted copy is ever
   deleted (item 4).
3. Who starts the dispatches of stage C (item 2), and whether jobs of several shards are worth a code change.
4. Where the sector is hosted, and on which Hugging Face plan; whether "best-effort" public storage is acceptable (items 3, 4).
5. Whether any reader needs compaction, and whether a history squash is acceptable (item 5).
6. The proposed thresholds: 10 % for the Nix start (item 7), 1.25 times for the job time (item 8); any change is a dated
   commit before step 0's reads.
   Also a recorded GO for the one allowed retry at half the concurrency after a 429 FAIL (item 6).
7. Larger runners (billed) or a filter if the sector is too slow (items 8, 9), and the charter wording of any filter.
8. Whether a sector-scale injection run is required for Done (Done when, item 3).
9. A GO or NO-GO after each gate, in writing, with a date.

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
| Index read time, partial (about 1.1 MB, camera 3) | 3 | gate B |
| Index read time, full size (about 5.1 MB, all stars) | 3 | gate C |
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

## Results

Not yet run.
