# 0047: the evidence for `min_binned_points` (GitHub #77), and three wording fixes on the Models page

Written before any code (2026-12-20), from the owner's request to "plan measuring the 200-point minimum in issue 77 and
to fix two repeated-unit phrases". A plan only: nothing was built, committed or fetched to write it. Files and lines were
read at origin/main 3f174e2 (v0.1.20). The numbers in "What a first look found" come from read-only queries of local,
gitignored pipeline outputs. They decide what to measure; they are not the evidence. The build regenerates every number by
committed code.

## The question

`min_binned_points = 200L` (`config.R:21`) has been in config since the first commit (2744134, stage 1a) with no recorded
reason. `search_one()` (`R/search.R:43`) skips a star whose prepared, binned light curve has fewer points, with status
`too_few_points`. The same setting is read by `confirm.R:303`, `confirm_fresh.R:153, 295`, `b110.R:203, 377, 490`,
`transit_timing.R:374` and `vetting.R:42`.

Issue #77 asks for the reason to be recorded, or for the value to be accepted as it stands. This plan measures what the
value does, so the owner can accept it with evidence. **No value changes.**

## What a first look found (read-only, not yet committed)

| Run | Stars that reached the check | Excluded by the minimum | Fewest binned points among searched stars |
|---|---|---|---|
| Stage 1c, sector 98 (`data/stars.parquet`; the same in `data/hf_stage/stars.parquet`) | 821 (179 more had no good rows and stopped earlier) | 0 | 930 |
| CCD search (`data/ccd_search/search_results.parquet`) | 35,039 | 0 | 919 |
| Control star, other years (`plans/control_other_years.csv`) | 2 sectors | 1 (sector 6, 2018, 1800 s cadence, settings unscaled) | not recorded: the summary stores `NA` for an excluded star |

So in both sector-98 runs the minimum never excluded a star. Every value from 1 up to the fewest searched count would have
searched the same stars, and therefore produced the same results. This is the same kind of argument as `seg_min_points`,
where any value in a range drops the same segments (`config.R:32-35`). The one case where it excluded a star is the
2018 control sector, where the segment minimum was not scaled to the 1800 s cadence (plans 0011 and 0032), so the
segment rule had already removed most of the data.

## Measurements (all by committed code, from existing outputs; nothing is fetched)

1. **M1, sector-98 runs.** A tested function, `min_binned_evidence()` in a new `R/min_binned.R`, reads a run's per-star
   summary (`search_status`, `n_binned`) and returns:
   - the run, its stage and source file;
   - stars reaching the check (status `ok` or `too_few_points`) and stars stopped before it, by status;
   - stars excluded by the minimum;
   - the fewest, 1st percentile and median of `n_binned` among searched stars.

   From these it derives the range of values that leave the searched set unchanged: 1 to the fewest searched count,
   inclusive. Rows: stage 1c (`data/hf_stage/stars.parquet`, the published copy) and the CCD search
   (`data/ccd_search/search_results.parquet`).
2. **M2, the excluded control sector.** `n_binned` for the control star in sector 6 is recomputed with
   `prepare_binned()` from the committed control cadences, if `data/control_cadences.parquet` holds sector 6. Two
   settings are used: as configured, and with the segment minimum scaled (`scale_search_cfg()`, `R/other_years.R:190`).
   That shows whether the 200 minimum or the segment minimum did the excluding. If sector 6's cadences are not in that
   file, M2 is INDETERMINATE: the table says so, and the page states the case without a count. Nothing is fetched.
3. **M3, what 200 means in time.** Derived from config, not typed: `min_binned_points * bin_minutes` in days, which is
   1.39 days at the 10-minute bin. The share of a full sector's binned points is also computed from the fewest and median
   counts in M1. This describes the value; it is not offered as the reason.

Output: `plans/min_binned_points.csv`, one row per run, plus a `basis` column. It is written by
`scripts/record_min_binned.R`, which takes the input paths as arguments and refuses (exit 2) when an input is missing. The
table is added to `FROZEN_EVIDENCE` (`config.R:736`), since no target writes it, and to `CONFIG_MODELS$models$search_prep`
`tables` and `basis`, with stage and plan.

## What changes on the Models page

The entry "What is the fewest points a star needs?" (`models/models.yml:654-665`) replaces the "no reason is recorded"
paragraph with:

- what the value means in time (M3);
- that in the sector-98 runs no star was excluded, with the fewest searched count, so any value up to it gives the same
  search (M1);
- the one excluded case (M2), and why;
- that no plan records why 200 was first chosen, and that the owner accepted it on this evidence. This line is written
  only after the owner says so. Until then it reads "the owner has been asked", as now.

Every number is read from `plans/min_binned_points.csv` or config through the existing `{{...}}` placeholders. The
typed-number scan in `R/models.R` must pass.

`config.R:21` gains a comment pointing to the table and this plan. It is a comment-only edit: the value and the CONFIG
object are unchanged, so no target is invalidated.

## The wording fixes (found in the published page, version 6)

1. `models.yml:618`: "fewer [cadences] than {{setting:seg_min_points}}" renders as "fewer cadences than 720 cadences".
   Change it to "fewer than {{setting:seg_min_points}}", keeping the cadence glossary link in that sentence.
2. `models.yml:657`: "fewer binned points than {{setting:min_binned_points}}" renders as "fewer binned points than 200
   binned points". Change it to "fewer than {{setting:min_binned_points}}".
3. `models.yml:650`: "{{setting:seg_edge_trim_days}}: The check ..." puts a capital after a colon. Change it to a full stop.

**A check so these cannot return.** A new word check in `R/models.R` fails when the rendered text holds a setting's unit
both just before "than" and again right after the value: "<unit> than <value> <unit>". It is built from each setting's
`unit` field, not typed. Red first: run it on the page as built on main, where it must find exactly the two phrases above.
A capital letter after a colon inside a sentence is not checked mechanically (headings and labels use colons legitimately);
fix 3 is a one-off.

## Tests (written first, each seen red)

1. `min_binned_evidence()` on fixtures:
   - no star excluded: the range runs to the fewest count;
   - one excluded star: it is counted, and the range is empty above the configured value;
   - all stars stopped before the check: INDETERMINATE, not a pass;
   - a missing `n_binned` column: an error.
2. The committed table agrees with `min_binned_evidence()` run on the local inputs; skipped with a stated reason when the
   gitignored inputs are absent (as on CI). A storeless check reads the committed table's shape and its basis rows.
3. The page entry reads every number from the table or config. Propagation: changing `min_binned_points` in a scratch
   config to a value above the fewest count changes the page, and flips the "same search" statement to a "would exclude"
   statement.
4. The repeated-unit check is red on main's page text and green after fixes 1 and 2. A planted "days than 0.5 days" in a
   scratch yml is red.
5. `scripts/build_models.R --check` and the slice-1 and slice-2 tests pass unedited, apart from the asteroid guard
   fixture, which this change does not touch.

## Out of scope

- Changing `min_binned_points`, or any function an existing target runs.
- Re-running a search at other values. It is not needed: when no star is excluded, a lower value searches the same stars,
  so it gives the same result.
- Fetching sector 6 again for M2.
- Publishing the dashboard (a separate owner decision).
- Closing #77. The PR says "Refs #77"; the owner closes it after accepting the value.

## Merge class

Touches `models/models.yml` and the rendered `dashboard/_models.md`, so it is a live public surface: Class C, needing the
owner's "merge". VERSION 0.1.20 to 0.1.21 (patch).

## Open points for the reviewer

- **R1.** Is "no star excluded in two runs, so any value up to the fewest count gives the same search" sound enough to
  accept the value, or does it need a run on a sector with shorter coverage?
- **R2.** Should M2 be attempted at all, given it may be INDETERMINATE?
- **R3.** Is a repeated-unit check worth adding for two phrases, or is the one-off fix enough (subtractive-first)?
- **R4.** One table for both runs, or one per run?

## Review

Round 1 by the `plan-reviewer` agent: revise once, then build (see the dated note).

## Dated notes

Nothing above this heading is edited except by a dated revision section. Each note is dated and only appended.

### Revision after review round 1 (2026-12-20)

Round 1 was run by the `plan-reviewer` agent. Verdict: revise once, then build, with no further round. It made one major
and eight minor findings, all accepted below. Where this note and a section above disagree, this note wins.

I re-ran one check myself before accepting F3. In `plans/confirm_fresh_fetch.csv`, sector 6 has 998 eligible stars, the
fewest with 381 binned points and a median of 761. Sector 32 has 999, the fewest with 2319. The 3 ineligible stars all
have "fetch ok but no cadence left after reduction".

**F1 (major): the time meaning depends on the cadence.** `bin_lightcurve()` keeps one row per non-empty bin
(`R/bin.R:77-93`). So when the cadence is longer than the bin, each binned point is one cadence. M3 becomes
`min_binned_points * max(bin width, exposure time)`, computed for each cadence in the measured runs: 200 s and 600 s give
1.39 days; 1800 s gives 4.17 days. The page also says the minimum is not rescaled by cadence: `scale_search_cfg()`
(`R/other_years.R:186`) rescales only `seg_min_points`.

**F2: M2's source.** M2 is computed from `data/other_years.parquet` (sector 6, `too_few_points`) and
`data/other_years_scaled.parquet` (sector 6, `ok`, 761 binned points). If needed, it also uses `other_fetched` in the
targets store, read as `scripts/fold_sector6.R` does. `data/control_cadences.parquet` does not hold sector 6. The build
measures by code whether the unscaled segment rule left zero points; the reviewer's inference that it did is not written
until the code shows it. INDETERMINATE stays for when the inputs are absent.

**F3: the fresh-sector run joins M1.** Rows for sectors 6 (1800 s, scaled) and 32 are read from the committed
`plans/confirm_fresh_fetch.csv`, which `R/confirm_fresh.R:153` gates with the same setting. The page states the unchanged
range per run and across all runs, which is 1 to 381 if the build confirms it. The Sector 110 (b110) outputs are checked
too, if present locally; if not, the table says they were not checked.

**F4: frozen-table names.**
- The table is `plans/min_binned_evidence.csv`, a stem that is not a config key.
- `scripts/record_min_binned.R` takes its output path as an argument, as well as its inputs.
- A test asserts that `models_frozen_problems()` stays PASS.

**F5: what changes, stated correctly.** No search or data target is invalidated. The Models page targets (`models_md`,
`models_code_in`) are, as intended, because `models_prep_values()` reads the new table and `config.R` gains a comment.

**F6: an excluded star.**
- When a run has any excluded star, the unchanged range's lower end is INDETERMINATE, because an excluded star's
  `n_binned` is `NA` (`R/search.R:13`). The upper end is the fewest searched count.
- A `search_error` row counts as could-not-decide, not as reached or stopped.

**F7: one doubled-unit check.** Extend `tests/testthat/test-unit-wording.R` instead of adding a mechanism to `R/models.R`:
- add `dashboard/_models.md` to the text it scans;
- match "<unit> than <value> <unit>" using the registry's `unit` fields, plus the existing word list;
- prove red on main's page first (exactly the two phrases), then green after the fixes.

**F8: the stage has one home.** The stage lives only in the table's rows. Config `basis` names the plan and gives the
stage as "per row". A test ties the page's stated stages to the CSV.

**F9: input checksums.** Each row records the sha256 of the file it was computed from. The line cite is corrected to
`R/other_years.R:186`.

**R1-R4, as the reviewer answered and accepted:** no new search run (R1); M2 from the other-years outputs (R2); the check
extends the existing test (R3); one table, one row per run, with the stage in the rows (R4).

### Build note (2026-12-20)

Built test-first. Commands are `nix-shell default.nix --run "Rscript --vanilla scripts/run_tests.R '<regex>'"` in the worktree.

**Red runs (each for the plan's reason).**
- `'unit-wording'`, with the new test of the built Models page and the page as on main: `TOTALS failed=1 error=0 skipped=0 passed=22`. The failure at `test-unit-wording.R:79:3` named exactly the two phrases, `"cadences than 720 cadences"` and `"binned points than 200 binned points"` (F7). After fixes 1 and 2 (and fix 3, the full stop) it is green.
- `'min-binned'`, before `R/min_binned.R` existed: `TOTALS failed=5 error=13 skipped=1 passed=5`, the errors being `could not find function "min_binned_evidence"` (and `min_binned_fresh_summary`, `min_binned_control_row`, `min_binned_prepare`); the table, frozen-evidence and script tests failed because the table, the config entries and the script did not exist.
- `'min-binned-page'`, run against main's `models/models.yml` (restored straight after) with the code in place: `TOTALS failed=8 error=0 skipped=0 passed=43`: the entry did not say the minimum is "not rescaled by cadence", had no alternative sentences, and kept "no reason is recorded". The page tests were written after the functions they read; the red run is therefore against the old words, not against absent code.
- Scratch mutations inside the tests (each red, then green on the real files): an excluded star in a run of many (INDETERMINATE, never a pass); every star stopped before the check; a `search_error` row and an unknown status; a searched star with fewer points than the minimum; a missing column; a stored row the recompute does not reproduce (status, and a count off by one); the table missing (the build stops with INDETERMINATE); a code file that names the table (`models_frozen_problems()` fails); the table removed from `FROZEN_EVIDENCE`; a configured value above the fewest searched count (the page flips to "would exclude"); the planted `days than 0.5 days` and `minutes than 10 minutes`.

**What was measured (by `scripts/record_min_binned.R`, from the main checkout's gitignored data and targets store, nothing fetched).**
- Stage 1c: 821 of 1,000 stars reached the check, 179 stopped before it, 0 excluded, fewest searched 930. CCD search: 35,039 of 35,039, 0 excluded, fewest 919. Fresh sector 6 (1800 s): 998 of 1,000, 0 excluded, fewest 381. Fresh sector 32 (600 s): 999 of 1,000, 0 excluded, fewest 2,319. So the range that gives the same search is 1 to 381 across the runs, as the plan expected; the premise held.
- The control star, sector 6 (2018): with the settings unchanged the code measured 0 cadences left after the segment rule and 0 binned points, so the star was excluded at any positive value; the segment minimum removed it, not this setting. With the segment minimum scaled, 824 cadences and 761 binned points are left, the stored count. The inference of the reviewer is now measured, not assumed.
- Sector 110: no output of that run was present locally; the row says "not checked".
- Time meaning (F1): 200 binned points are 1.39 days at a cadence up to the 10-minute bin, 4.17 days at 1800 s.

**Deviations, with the reason.**
1. `tests/expected_skips.csv` gained one row, for `test-min-binned.R` 4b (the comparison with the gitignored inputs): the inputs are absent in CI and on a fresh clone, so the skip is expected. `MIN_BINNED_DATA_DIR` points the test at a checkout's `data/` (run that way here: `skipped=0`, 179 passed in `'min-binned|unit-wording'`).
2. `n_too_few` was dropped from the table: it equals `n_excluded`, and a second copy of a value is a defect (one home per value).
3. Reader rules for `R/min_binned.R` and `scripts/record_min_binned.R` were added to the `readers:` block of `models/models.yml`, because both read registered keys; the page's "read at these places" list shows them.
4. The plan said the table's rows give the cadence; the rows of stage 1c and the CCD search take it from `CONFIG$confirm_ref_exptime_s` (the cadence the settings were written for), and say so in `note`, because those runs' summaries do not record a cadence.
5. The page words "the owner has been asked to record a reason or to accept the value" stay: the owner has not answered.
6. The page lists the control-star measure `measured_cadences` / `measured_binned` from the targets store, which is not committed; the table's `note` says so. Everything else in the table can be recomputed from the committed `plans/confirm_fresh_fetch.csv` and the gitignored inputs by test 4b.

**Verification.** `run_tests.R 'min-binned|models|unit-wording|frozen|quiz|faq|glossary'` (final): `TOTALS failed=0 error=0 skipped=7 passed=2459`, exit 3 only for the two skips that need a targets store (`test-faq-values.R`, `test-glossary.R`; not on the allow-list for a local run, as known). `scripts/build_models.R --check` exit 0; `scripts/build_quiz.R --check` exit 0; `r_code_check.sh R/min_binned.R`: no violations.
