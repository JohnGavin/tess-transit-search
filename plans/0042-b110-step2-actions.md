# 0042: run plan 0032 step 2 on GitHub Actions (refs #11)

Written before the code. No Sector 110 data had been fetched, and nothing about Sector 110 light curves had been seen.

## Question

Can plan 0032 step 2 (the 8000 null stars, the two stratum cutoffs, the evidence files and the pre-registration file)
run on GitHub-hosted runners, so that the laptop does not have to stay on?

Plan 0032's settings, rules and code (`R/b110.R`, `R/confirm*.R`, `R/signal_b.R`, `_targets.R`) are not changed.

## Design

- One workflow, `.github/workflows/b110-step2.yml`, started by hand only. No schedule, no commit, no push,
  `contents: read`, no secrets.
- Four jobs: `preflight` (checks and the Sector 110 QLP target list), `fetch` (a matrix of shards), `stats` (the same
  shards) and `combine`. The statistics need draws over all candidate stars (plan 0032, dated note item 2), so every
  `fetch` job must finish before any `stats` job starts.
- No job holds all 8000 light curves. A `stats` job holds its own shard's light curves and every shard's small table.
- The R code calls the same functions, with the same arguments, as the `_targets.R` step-2 targets. A test runs the
  target commands and the sharded phases on the same synthetic stars and compares the written tables. `tar_make()` is
  not used on the runners, because one job cannot fill a target's branches from other jobs.
- The job's own settings are `CONFIG_B110_STEP2` in `config.R`. They are outside `CONFIG`, so no target sees them.
- The person who runs it downloads the `b110-evidence` artifact and commits the files under `plans/` in a pull request.

## Time estimate (against the 6 hour job limit)

Measured on hosted runners in plan 0038 (`plans/actions_pilot_shards.csv`, `plans/actions_pilot_verdict.csv`): 250
fetches took 305 to 521 s in sequence (1.2 to 2.1 s each), and the search ran 6.4 times slower than on the laptop.
Plan 0032 expects 2.5 minutes per 1000 stars of statistics on 8 laptop workers.

With 8 shards of 1000 stars and 4 workers: fetch about 5 to 9 minutes a shard; statistics about 5 minutes at laptop
speed, about 32 minutes at 6.4 times slower. A cold Nix build adds up to 68 minutes to every job. So each job stays
under 2 hours and the timeout is 150 minutes. One single job would be about 4 to 6 hours, too close to the limit.

## Stop rules

The job ends INDETERMINATE (exit 3, red) and writes no cutoff table and no pre-registration when any of these holds:

- the Sector 110 QLP target list cannot be downloaded or holds too few stars (before any light curve is fetched);
- free disk is under plan 0032's 20 GB;
- the first 50 timed fetches of a shard project the whole sample past `b110_fetch_max_hours`;
- the fetch failure share or the missing magnitude share is over `b110_fetch_max_fail_share`;
- any shard or any star is missing, repeated or returned no result;
- `b110_step3` is TRUE, or the step 2 files already exist in `plans/`.

The fourth differs from a `tar_make()` run, which would write INDETERMINATE cutoff rows: here nothing is frozen on a
fetch that failed, so a person can look and run again. A cutoff whose check fails is a result, not a stop: the files
and the pre-registration are written, and plan 0032 makes B in that stratum INDETERMINATE.

A failed shard can be run again alone ("Re-run failed jobs"); finished shards keep their artifacts.

## What is uncertain

- MAST's speed and rate limits from GitHub runners for 32 parallel fetches (plan 0038 measured 4).
- Sector 110's cadence, file size and file format. Nobody has seen one.
- Whether the target list is complete on the day it appears. A list still being filled would give a different sample;
  the run records its row count and SHA-256, and the person committing should check both.
- Whether a standard runner has 20 GB free after the Nix shell. If not, the preflight stops and says how much it has.
- The statistics time: the 6.4 ratio was measured on the full search, not on this statistic.
- Whether `plans/` tests need the new files registered when they are committed.

## Done when

- This pull request: the plan, the code, offline tests seen red then green, the workflow. No run is started.
- Later: the owner starts the run once the target list exists, and a second pull request commits the evidence.

## Dated notes

Nothing above this heading is edited. Each note is dated and only appended.

### 2026-12-13: code and tests, no run

Tests in `tests/testthat/test-b110-step2.R` were run first with no code (9 errors), then green, then red again with planted faults
(TIC guard off, shard rounding changed, exit code 1 for 3, disk check off, time projection off, missing-star check off,
a `confirm_gate` symbol in the step-2 code, a `push` trigger). The files were restored byte for byte. The comparison with
the `_targets.R` commands agrees on every column except the statistic's run time `seconds`.
`tar_outdated()` was not measured against a store; no existing target command, `R/` file or `CONFIG` stage changed.

### 2026-12-13: runner disk gate, fetch jobs checked, no cancel on a second start

No run was started and nothing was fetched. No setting or rule of plan 0032 changes.

1. **The disk gate on a runner is not plan 0032's 20 GB.** The stop rule and the uncertainty above name 20 GB. Plan 0032
   set that figure for a `tar_make()` on the laptop: it guards a machine that keeps a store and other work. A hosted
   runner is thrown away after its job and holds one shard, and GitHub documents 14 GB of SSD for a standard one, so
   the laptop figure would likely stop every run. `b110_step2_min_free_gib()` now derives the figure: the stars of one
   shard (`b110_n` over `b110_step2_shards`), times `file_bytes_mean` of `plans/ccd_slice_run.csv` (the downloaded FITS
   file of one star, plan 0019), times `b110_step2_disk_copies` of `CONFIG_B110_STEP2` (the items file and one staged
   copy of it). That is about 2.7 GiB. It is a generous bound: the reduced light curves a job keeps are a part of each
   file, and plan 0032 expected about 0.6 MB a file at 200 s. The size of a Sector 110 file is not known.
2. **Every fetch job checks its own disk**, not only the preflight's runner.
3. **A second start waits.** The workflow cancelled a running run when a second one was started, losing its finished
   shards. `cancel-in-progress` is now false. `tests/testthat/helper-ci-budget.R` allows that only for a workflow started
   by hand, with a concurrency group and a `# no-cancel-ok: <reason>` line.

The real free space on a runner after the Nix restore is still not measured; the first run prints it.

### 2026-12-14: the run is started automatically

The design above says "started by hand only", and "Done when" says the owner starts the run. The owner now wants GitHub
to start it. No setting, rule or code of plan 0032 changes, and `b110-step2.yml` keeps `workflow_dispatch` as its only
trigger.

- `.github/workflows/b110-autostart.yml` runs daily (and by hand) with `contents: read`, `actions: write`,
  `issues: write`. It runs `scripts/b110_autostart.R` (rules in `R/b110_autostart.R`, settings in
  `CONFIG_B110_AUTOSTART`), which needs only base R, `curl` and `gh`.
- Target list answers HTTP 404: nothing is done. Any other answer than 200, or a query that fails or cannot be read:
  INDETERMINATE (exit 3).
- Nothing is started when step-2 files are under `plans/`, or a run is queued, in progress or successful.
- An earlier run that got past preflight and did not succeed is never restarted (exit 1): the stop rules above are not
  retried silently. A run stopped at preflight other than by failing (cancelled, timed out) is treated the same way.
- Runs that failed at preflight do not block. So while the list is published and the preflight keeps failing (for
  example a list still being filled), one new run is started each day.
- A start opens one issue (none when an open one has the same title). The evidence still goes into a pull request by
  hand: nothing is committed or pushed by either workflow.
- Not observed: no autostart run has happened and nothing was dispatched. That `GITHUB_TOKEN` can start a
  `workflow_dispatch` run is from GitHub's documentation.

2026-12-17: one scheduled run ended INDETERMINATE on a brief HTTP 503 from the archive. The target list query (only that
one) is now asked again on a transient answer: curl failing, HTTP 5xx or 429. Tries and waits are in
`CONFIG_B110_AUTOSTART`. A failure through every try is still INDETERMINATE (exit 3). The `gh` queries and the start are
not retried, since a retried start could start two runs.
