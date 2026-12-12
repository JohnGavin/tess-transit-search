# 0039: what is outstanding for Sector 110 scoring: GitHub #60 (resolved by PR #61) and #11 (blocked on public data)

Plan only, no code (2026-12-12, branch `fix/s110-watch-60`, PR #61). Read: PR #61 (3 commits), issue #60, issue #11, plans 0026, 0032,
0036, 0037, `scripts/s110_watch_ci.sh`, `plans/s110_watch_log.csv`. No network download was made; the only MAST evidence used is the
repo's own probe record.

## Goal

State which items of #60 are done, and what remains before #11 can be closed, split into what we can do now and what waits for
external data.

## Premise check: #60

| Item of #60 | Verdict | Evidence |
|---|---|---|
| 1. Missing cycle on the epoch row: INDETERMINATE, not an error (`s110_score()`, `s110_reweight()`) | RESOLVED | commit 4067baab; tests in `tests/testthat/test-s110-score.R` (+23 lines); PR falsifications: NA guard removed gives 3 failed (score), 1 failed (sensitivity) |
| 2. Wrapper exits 3, not 1, when `mkdir`, `rm -f` or `mktemp` fails | RESOLVED | commit 48100b9e; tests in `test-s110-watch.R`, one falsification each (3 breaks, 1 failed each); read-only-folder test skips as root |
| Plan 0037 dated line recording the gap | RESOLVED | note 2026-12-10 items 3 and 4 in `plans/0037-s110-scoring.md` |
| Smaller: test for empty `RUNNER_TEMP` | RESOLVED | commit 48100b9e |
| Smaller: workflow comment on the exit-0 status-file cross-check | RESOLVED | `.github/workflows/s110-watch.yml` lines 13-14 |
| Smaller: `GITHUB_ACTIONS` guard "is not a security control" comment | RESOLVED | workflow line 16; `scripts/s110_watch_ci.sh` lines 101-102 |
| Beyond #60: 30-minute limit and staleness check (2026-12-08 run cancelled) | RESOLVED in the PR, not yet proven in production | commit d7c9a587; the first real test is the scheduled run of 2026-12-15 |

PR #61: mergeable. The `tests` check was RED at head 719771c: adding this plan file raised the `plans/` file count, and the README
structure test failed (`plans/  (320 files)` vs `plans/  (321 files)`, test-readme-structure.R:29). Fixed by re-rendering README.md
from README.qmd (version 0.1.8); it is green only once the checks on the new head finish. Merge class C (touches `.github/workflows`): needs the owner's "merge". #60 closes on
merge (`Fixes #60`). Nothing else is left on #60.

## Premise check: #11

Done: plan 0037 (scoring rule, frozen before data), its code (`R/s110_score.R`, switch `s110_score` FALSE), the weekly watch, the
staleness check (PR #61), plan 0032 step 1 (code and tests on synthetic data), plan 0036 (post hoc B forecast, frozen).

Blocked on external data: the probe record `plans/s110_watch_log.csv` has ONE row, 2026-12-03: MAST lists 0 QLP light curves of
TIC 4206066 in sector 110, target-list HTTP 404, outcome `absent`. There is no later row, so from the repo's own record Sector 110
is NOT public and its release date is unknown. (The 2026-12-08 scheduled run was cancelled before probing, so a week is
unobserved.) The only date in the record is 2027-02-28, by which a QLP file is expected (plan 0037, INDETERMINATE after it).

## Steps (in order; each step names its gate)

1. **Now, owner:** say "merge" for PR #61. Then the staleness check is red (exit 3, then possibly 1) until the scheduled run of
   2026-12-15 succeeds. That red is expected, not a regression.
2. **2026-12-15 onward, automatic:** weekly watch. Each run either stays green (absent) or opens ONE issue (present). Red means
   INDETERMINATE or a missed week.
3. **On "present" (a session, one PR):** run `Rscript --vanilla scripts/s110_watch.R`, commit the appended row. After merge, a
   second PR sets `s110_score` TRUE in `config.R` (the fetch gate reads the last committed log row, plan 0037 note 2026-12-04).
4. **Scoring run (plan 0037, no new plan needed):** run the unchanged pipeline; commit `plans/<s110_stem>_scores.csv`, the alias
   reweight, the sigma_obs sensitivity. Our outcome will be INDETERMINATE (too wide) by design; the informative parts are the log
   score per source and the reweight. Disable BOTH the `s110-watch` workflow and the daily `s110-watch-staleness` workflow in this PR: the staleness check has no
   handling for a disabled watch and would go red every day.
5. **Plan 0032 step 2 (after QLP target list exists):** null fetch, cutoff table, pre-registration file, committed and pushed.
   Needs the 8000-star QLP fetch, so it must run on a remote service, not the laptop (owner rule).
6. **Plan 0032 step 3, after steps 4 and 5 are committed:** set `b110_step3` TRUE in its own commit; fetch B's light curve; write
   `plans/b110_result.csv` once. Then, and only then, the post hoc B scoring of plan 0036 behind `s110_b_posthoc_score`.
7. **Close #11** when item 1 is scored (step 4) and item 2 has an outcome (step 6 result, or deferred with a reason after
   2027-02-28).

## Tests that must fail first (for any code this plan triggers)

There is no new code now. Future code or switch changes carry these, each seen red first:
- Setting `s110_score` TRUE with a last log row that is not `present`: fetch still returns INDETERMINATE (existing test; re-run
  after the log row is added, and falsify by editing the row to `absent`).
- A stale or never-run watch: staleness check exits 1 or 3, never 0 (PR #61 tests, falsified).
- `b110_step3` TRUE with no step-2 commit: step-3 targets refuse (plan 0032 test 2).

## Exit-code convention

0 = decided yes (present / fresh / PASS), 1 = decided no (absent / stale / FAIL), 3 = could not decide (INDETERMINATE: failed
reply, cancelled run, young watch, data missing). A missing Sector 110 file is INDETERMINATE, never FAIL. Exit 1 is never reached
through an error path.

## Risks

- The watch misses a release between weekly runs; harmless (the data stays public), but a missed run is now red.
- Hosted-runner flakiness repeats the 2026-12-08 cancel; the 30-minute limit and the staleness check are the guards.
- The product of record is QLP only (plan 0037). If a SPOC 2-minute light curve appears first, we wait or the owner changes the
  plan; the pre-registration's own primary run is SPOC (Appendix G.2).
- The unjudged probe log has no row between 2026-12-03 and now; do not read "absent" for the unobserved week.

## What needs the owner

1. "merge" for PR #61 (workflow files).
2. Whether to wait for QLP only, or add a SPOC-based score when SPOC appears first (changes plan 0037, so a dated note and a new
   decision).
3. Whether step 5 (the 8000-star null fetch) runs on GitHub Actions; no laptop run.
4. What to do if nothing is public by 2027-02-28 (plan 0037 says #11 item 1 ends INDETERMINATE and a new plan is needed).

No hand-entered constants are introduced by this plan (nothing needs `# MANUAL: no source`).
