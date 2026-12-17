# Plan 0043: every hand-entered constant has a source or a recorded waiver (#51)

Written 2026-12-16.

## Premise (checked on `origin/main` at 47124f4)

`git grep "# MANUAL"` finds seven markers in `config.R` and one in `controls/article_claims.csv`.

| Marker | Listed in #51 | State |
|---|---|---|
| Four-outcome rule constants (`s110_prereg_*`) | yes | waiver recorded |
| `pilot_projection_jobs` | yes | waiver recorded |
| `min_events_single`, `min_events_stays` | no | no waiver, no issue reference |
| `variable_flag_leave`, `variable_flag_stay` | no | no waiver, no issue reference |
| `signal_b_period_d` | no | no waiver, no issue reference |
| `pixel_arcsec` | no | no waiver, no issue reference |
| `v_minus_t` | no | no waiver, no issue reference |
| `controls/article_claims.csv` | no | names local issue #9 of the frozen `ISSUES.md` |

The two items #51 lists are done. The others have the same defect and are not tracked.

## Change

No value changes. Comments, tests and documents only.

1. For each unlisted `config.R` marker, in this order of preference:
   a. read the value from a machine-readable source already committed or already fetched by the pipeline, if one holds it
      b. else, where the value is a copy of a committed plan (`min_events_*`, `variable_flag_*`, `signal_b_period_d` from plan 0026), add a test that reads it
      back from that plan file, and record a waiver naming the plan;
   c. else record a waiver in the form #62 used: `# MANUAL, WAIVER (date, #51): ... Source: ... Reason: ...`.
      A waiver cites only a source that was actually read; if none was, it says so. The `v_minus_t`
      waiver names the source plan 0022 gives (VizieR J/ApJS/236/47), says it was not read, and why the value stays.
2. A test that fails when a `# MANUAL` marker in `config.R` or a tracked data file names no GitHub issue.
   It must be seen to fail on an unmarked fixture.
   It scans `config.R` and the tracked `controls/*.csv`, and asserts that set is non-empty. A GitHub issue is
   written `#N` in a `MANUAL, WAIVER` comment; `controls/article_claims.csv` is on an allow-list in the test, with
   its reason (its `#9` is the old local number; tracked under GitHub #51).
3. `controls/article_claims.csv` stays byte-identical: its hash is recorded in
   `plans/forecast_history_sources.csv`, so any edit would add a forecast-history row with no input changed.

## Must not change

- Any value, any `_targets` result, any frozen or pre-registered file, any file under `plans/` that records a
  pre-registration.
- Step 2 and the auto-start of signal B (`R/b110_*`, `.github/workflows/b110-*`).

## Stop conditions

- A comment edit to `config.R` changes a recorded hash or a frozen-file check: stop and report.
- A value disagrees with the plan it was copied from: stop and report; do not correct it.

## Done

Tests pass, one pull request, and a comment-ready list for #51. Closing #51 needs the owner's "close".

Revised 2026-12-16 after one plan review (findings F1 to F5 taken).
