# 0051: the expanded FAQ, fourth slice: injection-recovery, the test of what the search can find (GitHub #73)

Written before any code (2026-12-24), after slice 3 (plan 0048, PR #86) and the owner's acceptance of its nine defaults (#87) merged.
A plan only: nothing was built, run or fetched to write it, and no star was analysed. Files and lines were read at origin/main
f2adc02 (`VERSION` 0.1.28). Every number below is cited to a file, or marked TO BE READ by the build.

**Charter limit, unchanged from 0045, 0046 and 0048.** The page explains settings and models already used. It adds no analysis,
fetches nothing, changes no setting's value and does not change any function an existing target runs. The single-star
forecasting strand is not touched (issue 5, amendment of 2026-11-14).

## Premise check (done before writing)

- `plans/` has no plan after 0050 that names a Models slice 4. `git log --all --oneline --grep "slice 4"` and
  `--grep "fourth slice"` (case-insensitive) return nothing. The newest Models work is plan 0048 and the #87 acceptance (dfabd23).
- `models/models.yml` holds three model blocks: the asteroid limit (top level), `search_prep` (`:349`) and `box_search` (`:755`).
  Searching it for "injection", "inj_" and "injected" finds only: a reader rule (`:410`), a stage note (`:834`), a top-n call
  (`:860`) and the caption of the recovery plot of slice 3 (`:1199-1203`). No entry explains how an injected signal is made.
- Verdict: **OPEN**. Nothing was found that does this slice.
- Plan 0048 (`Out of scope`, first bullet) named the two vetting rules as "slice 4". This plan chooses another model. Why, and
  what the owner may override, is in "Choice of model" and Q1.

## How the existing code decides coverage (the measurable rule)

Issue 73 asks that "a setting with no entry should be detectable by a test". What exists at f2adc02, read from the code:

- **Per model, yes.** Each model's registry classes every formal argument of its functions (`models_formal_problems()`,
  `R/models.R:44`; `models_prep_formal_problems()`, `R/models_prep.R:68`), and every `cfg$<key>` read by its functions
  (`models_prep_cfg_problems()`, `R/models_prep.R:157`). A reader of a registered key that no rule classes fails
  (`models_prep_reader_problems()`, `:289`).
- **Across models, no.** No test compares the keys of `CONFIG` with the keys the three registries hold. A stage nobody has
  written up is invisible to every test. `grep -n -i "uncovered\|every CONFIG\|not yet cover" tests/testthat/test-models-*.R
  R/models*.R` finds nothing.
- **What can be used.** `tests/testthat/test-config-deps.R` already forces every `CONFIG` key into a stage list of
  `CONFIG_STAGES` (`config.R:606-736`) or into `CONFIG_NOT_IN_TARGETS` (`config.R:766`). So "which settings exist" and "which stage
  each belongs to" are already one tested list. A coverage rule needs only one more table: for each stage, covered by which
  model, or not covered yet and why.

This slice adds that table (the "coverage ledger", see "Checks"), so that the next slice is chosen from a computed list.

## Uncovered stages, as read at f2adc02

Counts are the length of each stage's key list in `CONFIG_STAGES` (`config.R:606-736`), counted by reading; a key shared by two
stages is counted in each. The build's ledger recomputes them. "Strand": **pipeline** is the search of many stars and the
checks on it; **single star** names a stage whose inputs name the one target star (`control_claims_file`, `followup_tic_id`,
`signal_b_*`, the Sector 110 pre-registered record); **infrastructure** is fetching, sampling, the FAQ and quiz and the output
folders.

| Stage (`CONFIG_STAGES`) | Keys | Plans | Results tables | Strand |
|---|---|---|---|---|
| `search` | 15 | 0009, 0010, 0018 | (slices 2 and 3) | pipeline, **covered** |
| `threshold` | 1 | 0007 | (slice 2) | pipeline, **covered** |
| `inject_design` + `calibrate` (the nine `inj_*` keys) | 4 + 9 | 0007, 0018 | `twopass_injection`, `twopass_design`, `twopass_recovery`, `period_grid_injection`, `period_grid_recovery`, `edge_trim_recovery`, `segment_recovery`, `ccd_search_controls` | pipeline, **chosen** |
| `vet` (+ `min_events_report`, `variable_flag_report`) | 3 (+ 3, 9) | 0013, 0015 | `min_events_*` (7 files), `variable_flag_*` (7 files) | pipeline; both rules are switched off (`config.R:116`, `:137`) |
| `inspect` (+ `eb_reproduction`) | 23 (+ 2) | 0014, 0023 | `eb_vetting_*` (4), `inspect_six_*` (8) | pipeline |
| `confirm`, `confirm_fresh` | 19, 8 | 0030, 0031 | `confirm_*` (4), `confirm_fresh_*` (6), `confirm_posthoc_*`, `null_fap_*` | pipeline method, built for one named period of the target star |
| `timing`, `timing_prediction`, `timing_epoch`, `timing_epoch_prediction` | 19, 7, 5, 4 | 0024, 0025 | `transit_*` | single star |
| `forecast`, `forecast_history` | 30, 2 | 0026, 0029 | `forecast_*` (frozen, hashed) | single star |
| `signal_b`, `b_posthoc`, `b110`, `s110`, `exofop` | 11, 7, 15, 11, 16 | 0026, 0027, 0032, 0036, 0037 | `signal_b_*`, `forecast_s110_*`, `exofop_*` | single star |
| `control`, `prereg`, `prereg_zip`, `prereg_radius`, `other_years`, `followup` | 9, 5, 17, 8, 4, 15 | 0011, 0016, 0028 | `control_*`, `prereg_*`, `tic_713222452_*` | single star |
| `list_file`, `sample`, `fetch`, `faq`, `quiz`, `output`, `plans`, `plan_files`, `plan_run_log`, `quality_findings` | 2, 3, 5, 13, 10, 1, 1, 1, 2, 8 | 0033, 0035 | (none or other pages) | infrastructure |

Not a separate row, with the reason:

- **The flipped (noise-only twin) search** has no keys of its own: it runs the `search` stage on the upside-down curve
  (`R/search.R:46-48`), so its settings are slice 2 and 3's. Its false-alarm use is the `confirm` row above.
- **Peak picking and signal scoring** are covered by slice 3 (`pick_peaks`, `bls_top_n`, `peak_mask_frac`, `bls_objective`).
- **The positive control** (plan 0011) has four keys of its own in the `control` row; its injection step is `run_injection()`,
  which is this slice's model.
- **`CONFIG_FLIPPED_TAIL`** (`config.R:1176`) is not in `CONFIG_STAGES`; slice 1 registers seven of its settings. How many
  `ft_*` keys remain unregistered: TO BE READ by the build (the ledger covers it with `CONFIG_STAGES_FLIPPED_TAIL`, `config.R:1342`).

## Choice of model

**Chosen: injection-recovery**, the test that plants a box-shaped dip of known depth and period in a real light curve, runs the
search, and asks whether the planted period comes back (`R/calibrate.R:5-167`, `R/bin.R:102-107`). The dashboard's Calibration page
(`dashboard/calibration.qmd:12`) names it and shows no explanation.

The rule, in three steps, each checkable:

1. **Scope.** Take only uncovered stages of the pipeline strand. This removes timing, forecast, signal B, Sector 110, ExoFOP,
   the pre-registration and follow-up stages. Injection-recovery is run on random searched stars (`injection_design()`,
   `R/calibrate.R:112-129`); its positive control star is the quietest searched star (`pick_control_star()`, `:61-67`), not the
   target star. It does not touch the single-star strand.
2. **Rank by readers.** Count the files of `R/`, the targets files and the non-archived `scripts/` that read a key of the stage
   as `$key` (the scan the page already uses, `models_readers()`, `R/models_prep.R:208`). Measured at f2adc02 by a
   grep of the same pattern (read-only): the nine injection keys are read in **11** files; the `confirm_*` keys in 9; the
   vetting keys in 4; the `inspect_*` keys in 2. The build replaces this grep by `models_readers()` and records the result in the
   ledger. The margin over `confirm` is two files, so step 3 decides if the build's scan changes the order.
3. **Results already on a page without explanation.** Slice 3's second plot ("Does the faster grid find as many injected
   signals?", `models/models.yml:1199`) shows injection results with no entry for the test that made them. The decisions behind
   three registered settings (`seg_gap_days` and `seg_min_points`, `seg_edge_trim_days`, `bls_period_grid`) cite recovery tables
   (`segment_recovery.csv`, `edge_trim_recovery.csv`, `twopass_recovery.csv`). The build lists, for each registered entry, the
   table it cites and counts those that are recovery tables, so this claim is a count and not a sentence.

**Why not the vetting rules** (the plan-0048 expectation): both are switched off (`min_events = 1` at `config.R:116`,
`variable_flag = FALSE` at `config.R:137`), so no result of the pipeline depends on them today; only their measurement does.
They stay a good slice 5, after this one. The owner may overrule (Q1).

**Forecast model: out**, as the charter says. It is single-star work, its records are frozen and hashed, and no part of this slice
needs it.

## What this slice covers

1. **The injection**: `inject_box()` multiplies the flux by one minus the depth inside a periodic flat-bottomed box (`R/bin.R:102-107`).
   It runs after normalisation and edge trim, so the box is not rescaled and is not put where the search has no data (comment
   `R/calibrate.R:81-84`), with its first transit 0.5 d after the first kept cadence (`:76`).
2. **The two controls** (`run_injection()`, `R/calibrate.R:102-108`): a positive control at `inj_period` whose depth is `inj_depth_sigma`
   times the scatter of the binned flux, and a negative control with depth 0 (`:156-157`).
3. **The design** (`injection_design()`, `:112-129`): `inj_n_stars` searched stars drawn without replacement with `inj_seed`, each
   crossed with every `inj_depths` value, each pair given a period drawn uniformly from `inj_period_range`.
4. **The verdict** (`recovered()`, `recovered_alias()`, `injection_outcome()`, `:5-37`): recovered when the found period is
   within `inj_tolerance` (a share) of the planted one; a recovered alias when it is within the tolerance of half or double (the
   `inj_alias_factors`) and not recovered; missed otherwise. The three outcomes are exclusive and counted per depth by
   `injection_counts()` (`:44-58`).
5. **What it does not model**, said on the page in plain words: a real transit has curved edges and dims toward its rim; the box has
   neither. The injected signal repeats at one exact period; real signals may not. The page states these limits and gives no
   claim about real planets.

Left for later slices: the vetting rules (slice 5, Q1), the EB checks, the confirmation cutoff, and every single-star stage. The
noise cutoff itself and the preparation steps are slice 2's; this slice links them.

## Settings in this slice

Nine, all written once in `CONFIG` (`config.R:3`). The four that design the run are in `CONFIG_STAGES$inject_design`
(`config.R:612`, target `cfg_inject_design`, read by `injection_design()` at `_targets.R:175`); the nine are in
`CONFIG_STAGES$calibrate` (`config.R:613-615`, target `cfg_calibrate`, read by `run_injection_row()` and `calibration_table()` at
`_targets.R:183,188`). "Reason recorded" is my reading of `config.R`, `plans/0007-precompute-and-host.md` and
`plans/0018-period-grid.md`; the build confirms or corrects each by reading them again, and a setting for which no reason is found
is shown on the page as a gap, never given an invented one.

| Setting | Home | Read by | Reason recorded? |
|---|---|---|---|
| `inj_period` | `config.R:88` | `run_injection()`, `R/calibrate.R:106` | **Use only.** Plan 0007 `:192` and `:224-226` use a 3.18 d control. Whether it was chosen to equal the published signal's period: TO BE READ (`controls/article_claims.csv`, plan 0007 "Calibrate"). |
| `inj_duration` | `config.R:89` | `injected_binned()`, `R/calibrate.R:76`; two duplicates in the protected `R/confirm.R:311-312`, `R/confirm_fresh.R:302-303` | **Constraint only.** The comment says "on the BLS duration grid". The page states the constraint, which a check tests (below), and no reason for 0.08 d. |
| `inj_depth_sigma` | `config.R:90` | `calibration_table()`, `R/calibrate.R:156`; `R/ccd_search.R:319` | **Description only.** Plan 0007 `:192` describes "2 times the binned point scatter". No reason found. |
| `inj_tolerance` | `config.R:91` | `inject_and_search()`, `R/calibrate.R:93-94`; and by other models: `R/control.R:271,322`, `R/other_years.R:268`, `_targets.R:567-1049` (timing, forecast, Sector 110), `R/plan_render.R` | **Relation only.** Plan 0007 `:323` defines "recovered = period within 1%". Plan 0018 `:80` notes the grid's resolution is ten times finer than this tolerance. Why one percent: none found. One entry, read by other models (as `bin_minutes` was). |
| `inj_alias_factors` | `config.R:96` | `recovered_alias()`, `R/calibrate.R:94-95` | **Recorded.** Owner decision 2026-11-03, plan 0018 amendment 2 (`config.R:92-95`; plan 0018 `:533`). |
| `inj_seed` | `config.R:99` | `injection_design()`, `R/calibrate.R:116` | **None found.** A seed has no scientific reason; the page says it fixes the draw and that a different seed gives a different set of stars. Whether the page may call it "arbitrary" is Q6. |
| `inj_n_stars` | `config.R:100` | `injection_design()`, `R/calibrate.R:114` | **Share only.** Comment: "~10% of the ~840 searched stars (1b: 10)"; plan 0007 `:721` records the step from 10 to 100. Why a tenth: none found. See "Gaps": the comment's count differs from the one at `config.R:28`. |
| `inj_depths` | `config.R:101` | `injection_design()`, `R/calibrate.R:119`; duplicates in `R/confirm.R:311`, `R/confirm_fresh.R:302` | **None found.** Plan 0007 `:323` names "3 depths", not why these. |
| `inj_period_range` | `config.R:102` | `injection_design()`, `R/calibrate.R:121-122` | **None found.** Comment: "days, uniform". Plan 0007 `:323`: "1 to 10 d". |

**Accepted defaults.** The project has one mechanism for a value with no recorded reason: `recorded: false`, then `accepted: true`
once the owner accepts it, with the date in one place (`accepted_on`) and the issue address in one place (`rationale_issue`) in the
model's entry of `CONFIG_MODELS` (`config.R:913-914`), enforced by `models_box_rationale_problems()` (`R/models_box.R:324-343`). The
build reuses that function unchanged; it does not invent another. Until the owner decides, each such item has `recorded: false` and
no `accepted`, which makes the page build fail, so the build opens the issue listing them first (as #77 and #87 were) and the entries
carry `accepted: true` only after the owner's reply (Q5). The build must not mark one accepted on its own.

### Code constants (registered, not moved)

Moving any of these into `config.R` would change a function an existing target runs and the settings hash: out of scope.

| Constant | Place | Reason recorded? |
|---|---|---|
| the first transit 0.5 d after the first kept cadence | `R/calibrate.R:76` | Comment `:81-84` explains injection after trimming; the 0.5 is not explained. None found for the value. |
| the negative control has depth 0 | `R/calibrate.R:157` | A definition of a negative control (comment `:1-3`). |
| the control star is the one with the lowest binned noise | `R/calibrate.R:60-67` | Comment `:60`. |
| the scatter is 1.4826 times the median absolute deviation | `R/bin.R:96-99` (protected: read only) | Comment `R/bin.R:96`. |
| the injection run keeps the best peak only (`top_n = 1L`) | `R/calibrate.R:88` | Already registered by slice 3 (`models/models.yml:860`); this entry links it. |
| the random-number generator kinds fixed for the design | `R/calibrate.R:125-127` | None found. |
| minutes per day (1440) | `R/calibrate.R:78` | Slice 1's constant; link it. |

## The model in words and equations

Each equation is shown with its constants read from the code (as slice 1 does with `models_code_literal()`), never typed:

1. **The box.** Phase `phi = ((t - t0 + P/2) mod P) - P/2`; the flux is `f x (1 - depth)` where `|phi| < duration/2`, else `f`
   (`R/bin.R:102-107`).
2. **The control depth.** `depth = inj_depth_sigma x s`, where `s` is the robust scatter of the binned flux (`R/calibrate.R:102-107`,
   `R/bin.R:97-99`).
3. **Recovered.** `|P_found - P_inj| / P_inj < inj_tolerance` (`R/calibrate.R:5-7`; strict inequality, which the page says).
4. **Recovered alias.** Not recovered, and for some `a` in `inj_alias_factors`, `|P_found - a P_inj| / (a P_inj) < inj_tolerance`
   (`:16-22`).
5. **The design.** `n = min(inj_n_stars, searched stars)` stars; periods `P ~ Uniform(inj_period_range)` (`:112-129`).
6. **What a recovery count means.** A count out of `n` is one draw. The page shows the exact 95% binomial interval (the range of
   true rates the count cannot rule out) computed by `stats::binom.test()` on the committed counts, so the sensitivity of the
   result to `inj_n_stars` is shown by arithmetic on existing numbers and no new run (Q4).

Where results come from external code: the search the injection runs is astropy's through `bls_search()` (slice 3). None of the nine
settings is handed to astropy; they reach `bls_search()` only inside `cfg`, which slice 3 covers. The page links slice 3 for that.

## Worked examples (computed by code from committed tables; no new analysis)

1. **The verdict rule reproduces the stored verdicts.** `plans/twopass_injection.csv` has 1800 data rows, 300 per set and arm
   (read by `wc -l`: 1801 lines; `awk` count by set and arm), with `inj_period`, `best_period`, `recovered`, `recovered_alias`,
   `outcome`. The code calls the project's own `recovered()` and `recovered_alias()` on each row with the tolerance and factors of
   `CONFIG` and compares each with the stored column. Outcomes: PASS (no disagreement), FAIL (the count and the first rows that
   differ), INDETERMINATE (a column missing). `plans/period_grid_injection.csv` (1500 rows, no alias column) is checked for
   `recovered` only. The page says the tables were made at the settings of plan 0018's run (`inj_tolerance = 0.01`, plan 0018
   `:317`), so a later change of the setting shows as FAIL, never silently.
2. **The three outcomes add up and match the summary.** From the rows, recount `n`, `recovered`, `recovered_alias` and `missed` by
   set, arm and depth, and compare with `plans/twopass_recovery.csv` and (recovered and `of` only) `plans/period_grid_recovery.csv`.
   The partition `n = recovered + recovered_alias + missed` is checked on every summary row.
3. **The design is what the settings say.** `plans/twopass_design.csv` (300 rows): each depth is one of `inj_depths`, each period lies
   in `inj_period_range` (read: minimum 1.004, maximum 9.982 at f2adc02, from `awk`; the code reads them again), the number of stars is
   `inj_n_stars` and each star has each depth once. Whether the file is the design of the original set, the fresh set or both:
   TO BE READ (join its rows to those of `twopass_injection.csv` on star, period and depth). The draw itself cannot be recomputed from
   `inj_seed`, because the table of searched stars it samples from is not committed: that step is INDETERMINATE and the page says so.
4. **The two controls.** `plans/ccd_search_controls.csv` (2 rows): the verdict rule applied to its found and planted periods gives its
   `recovered` column, and its `pass` column equals "recovered equals expected". The control depth cannot be recomputed (the scatter is
   not in the table); the page says so. The 2.09e-3 style numbers of plan 0007 are prose and are not parsed.
5. **What the injection test has been used for.** `plans/edge_trim_recovery.csv` and `plans/segment_recovery.csv` (3 depth rows
   each: `old_recovered`, `new_recovered`, `n`): recomputed shares `old_recovered / n`, compared with `old_rate`, and the change.
   These are the support for slice 2's settings; the entry links their entries and adds no second copy.

## Plots (committed tables only, inline SVG, the slice-2 and slice-3 builders)

1. **"What happens to the signals planted at each depth?"** (`twopass_recovery.csv`; the arm is the configured grid, read from
   `bls_period_grid`; one series per set): recovered, recovered-alias and missed counts out of `n` at each depth, as a dot chart (no pie
   charts), with the exact interval of each recovered count.
2. **"Does the planted period decide whether a signal is found?"** (`twopass_injection.csv`, the configured arm): the share
   recovered in each of a few equal-width bins of the injected period, one series per depth. The number of bins has one home, a field
   of the model's entry in `CONFIG_MODELS`, with a reason (so that each cell holds a count the caption states). The caption says
   how few signals a cell holds. No result is predicted for it (Q3).
3. **"What did the preparation changes do to recovery?"** (`edge_trim_recovery.csv`, `segment_recovery.csv`): recovered share by depth
   before and after each change (four series, the four-series builder of slice 3). Optional (Q3).

Each caption is a question, at least three sentences, every number read by code, with its basis (stage, plan, run label) read from the
one home of that table, a field of the model's entry in `CONFIG_MODELS` (plan 0046, F8). Plots 1 and 2 carry alt text with the numbers.
The page says the tables are frozen records of past runs.

## Frozen tables

The frozen-tables list in `config.R` (`config.R:740-764`) gains the tables the page quotes, after the frozen-tables test (`tests/testthat/test-frozen-*.R`) shows no target
writes them: `twopass_injection`, `twopass_design`, `period_grid_injection`, `period_grid_recovery`, `edge_trim_recovery`,
`segment_recovery`, `ccd_search_controls`. A search of `R/`, `scripts/` and the targets files for each name finds a writer only for
`ccd_search_controls` (`scripts/ccd_search_controls.R`, not archived) and, by the prefix it builds, the archived
`scripts/archive/confirm_twopass.R` for `twopass_*`; for `period_grid_*` the archived scripts `scripts/archive/diagnose_grid_loss.R` and
`diagnose_harmonic_tie.R` read the injection table and the writer is TO BE READ. `edge_trim_recovery` and `segment_recovery` have no writer
named in the code: TO BE READ (the archived `scripts/archive/compare_edge_trim.R` and `compare_segments.R` are the likely writers).
Where a writer is runnable, the build records the file hash it read (as slice 3 did), so a rewritten table is noticed; it does not
archive any script (`scripts/ccd_search_controls.R` is a recorded run on hosted data and is kept as it is).

## Gaps the page states, not hides

- The comments at `config.R:100` ("~840 searched stars") and `config.R:28-33` ("821 searched stars") give different counts for what
  reads as the same population; plan 0007 `:721` has a third context (stage 1b). The page reads its count from a table (TO BE READ
  which). A comment-only edit pointing to the table is proposed (Q5); no value changes.
- `inj_tolerance` has a second meaning: `config.R:189-190` says it is also the claimed-period tolerance of the timing stage. The page
  states that one value is read as the injection tolerance and as that other tolerance, and links no model for the second.
- `inj_period` is also the name of a column of result tables (`R/grid_loss.R:84,93`, `R/ccd_search.R:308`). The reader scan will
  find these as reads of the key; they are classed "not a read of the setting" with that reason. The test plants the clash.
- `R/calibrate.R:1-3` says "Minimal calibration at stage 1a"; the file now also holds the stage 1b and 1c design. Not edited; the page
  describes the code as it is.
- Seven of the nine settings (all except `inj_alias_factors` and the use-only `inj_period`, by my reading) have a description, a
  constraint or a share on record but not a reason for the value. The build lists them in one issue and the page says so in the words
  "no recorded reason", as for the box search.

## Protected files (the build reads, never edits)

- `R/bin.R` (holds `inject_box()` and `robust_sd()`), `R/fetch.R`, `R/confirm.R` and `R/confirm_fresh.R`: byte-identical to origin/main,
  checked by `tests/testthat/test-quiz-pages.R` test 18, `test-b110.R:513` and `test-confirm-fresh.R:529`. `R/confirm.R:311-312` and
  `R/confirm_fresh.R:302-303` read `inj_depths` and `inj_duration`; they are classed "duplicate", not changed.
- `R/forecast*.R` and `plans/forecast_s110*` (csv and `.sha256`), `plans/forecast_history*.csv` (prefix rule), `plans/signal_b_outcome.csv`
  and the other frozen records pinned by `test-s110-score.R:818-832`, `test-forecast-history.R:286` and `test-signal-b-posthoc.R:257`.
- `R/signal_b.R`: pinned by hash (`SIGNAL_B_R_SHA256`, `tests/testthat/helper-protected-files.R`). It reads none of the nine keys at f2adc02 (TO BE
  confirmed by the reader scan).
- The commands of `timing_prepared`, `other_plan` and `forecast_fit_all` in `_targets.R` (`test-s110-score.R:738`). This slice edits no
  target.
- The earlier models' page blocks: the asteroid, `search_prep` and `box_search` articles are saved as fixtures in the first commit
  and must stay byte-identical, except the one sentence named in "What must not change".
- `R/calibrate.R` is **not** protected, but this plan does not edit it: the injection functions are read, not changed.

## Checks the build adds (each PASS, FAIL or INDETERMINATE, never a silent pass)

1. **Coverage of the model's functions.** Every formal of every registered function (`recovered`, `recovered_alias`,
   `injection_outcome`, `injection_counts`, `pick_control_star`, `injected_binned`, `inject_and_search`, `run_injection`,
   `injection_design`, `run_injection_row`, `calibration_table`, `inject_box`, `robust_sd`) is classed, and every `cfg$<key>` those
   functions read is a registered setting. `split_injection_lcs` is classed "data splitting, no setting". The file `R/calibrate.R` is
   partitioned: each of its functions is in exactly one model's registry (this one or slice 2's `threshold_table`) or classed with a
   reason (`threshold_by_camera`, `quantile_label`). Red: plant a new `cfg$` read; plant an unclassed function.
2. **The coverage ledger (new, across models).** A table in `CONFIG_MODELS` classes every stage name of `CONFIG_STAGES` as `covered`
   (naming the model) or `not_yet` (naming the strand and the plan), or `infrastructure`. The check fails for an unclassed stage, for a
   `covered` stage some key of which has no registry entry, and for a ledger entry whose stage no longer exists. It is INDETERMINATE when
   `CONFIG_STAGES` cannot be read. The page shows, from the ledger, which stages it covers and which not yet (Q2). Red: add a stage; remove
   a registry entry of a covered key.
3. **Stage membership.** The four design keys are in `CONFIG_STAGES$inject_design` and all nine in `$calibrate`; `injection_design` is
   called with `cfg_inject_design` and `run_injection_row` and `calibration_table` with `cfg_calibrate` (`_targets.R:175,183,188`).
   Red: remove a key from a scratch stage list.
4. **Settings relations that can fail.** `inj_duration` is one of `bls_durations` (the constraint in the comment at `config.R:89`);
   every value of `inj_period_range` lies inside `[bls_min_period, bls_max_period]` and `inj_period` too (a planted period outside the
   search's range cannot be recovered). Stated as facts checked, not as reasons. INDETERMINATE if a value is missing. Red: a scratch
   config with `inj_duration = 0.07`.
5. **Readers.** Every `$<key>` read of the nine keys is classed (this model, another model, duplicate, not a read) with a reason; a rule
   that matches no reader is stale and fails. Red: a scratch file reading `cfg$inj_seed`; the `inj_period` column clash is classed.
6. **What is read back from external code.** `inject_and_search()` reads `period` and `snr` from the result of `bls_search()`; the
   registry names the columns and the check finds them where `bls_search()` builds them (`R/bls.R:42-49`). A rename in R fails; a
   result built dynamically is INDETERMINATE.
7. **Constants at each place.** Each constant above is found at its place(s); a change in one place fails. Red: change the 0.5 in a
   scratch copy.
8. **Worked examples reproduce the committed tables** (the five above), each with three outcomes. Red: a fixture row with a changed
   `best_period`; a fixture design with a depth outside `inj_depths`; a missing table is INDETERMINATE and stops the build.
9. **Frozen tables.** Every quoted table is in the frozen-tables list of `config.R`, no target writes it, and the recorded hash equals the table's.
10. **Rationale.** `models_box_rationale_problems()` is called for this model (a `recorded: false` item with no `accepted: true` fails;
    an acceptance with no date fails).
11. **Values read, not typed.** The typed-number scan reaches the new block. Change `inj_tolerance` in a scratch config: the page
    changes everywhere and example 1 reports FAIL, as it must.
12. **Unchanged-page guard.** The three earlier models' articles equal fixtures saved from f2adc02 in the first commit, except the one
    sentence in "What must not change", which is its own commit with its fixture updated.
13. **No astropy test is needed**: none of the nine settings is handed to external code. A negative test confirms none is (the
    forwarding check of slice 3 finds no `inj_*` key).

## Tests to write first (each seen red; the red run recorded in a dated note)

One file per area, named as slice 3's: `test-models-inj-registry.R` (checks 1, 3, 4, 5, 6, 7, 10), `test-models-inj-values.R` (8, 11),
`test-models-inj-page.R` (page words, the glossary links, the plots' alt text and captions), `test-models-guard-inj.R` (12, with the
fixtures), `test-models-ledger.R` (2). Check 9 extends the frozen-tables test. The order is: fixtures first (made from the page at
f2adc02), then each test red against the base code, then the implementation, then green. Slice 3's note records that it built the
implementation first and ran the red afterwards; this plan asks for the order to be kept.

## What must not change

- No value in `config.R`, no target's command, no function an existing target runs. The settings hash of every stage is unchanged
  (the build compares `CFG_*` values against origin/main). The new entry in `CONFIG_MODELS` and the ledger are read by the page build
  only, as slice 3's were.
- The frozen tables: bytes unchanged; the build only reads them.
- One sentence of slice 3's recovery caption (`models/models.yml:1203`) gains a pointer to this model ("how a signal is planted is
  explained under the injection model, further down this page"), in its own commit with its fixture updated. In words, not a link,
  because the artifact's router knows pages, not anchors (`tests/testthat/test-faq-pages.R`; slice 3's note, deviation (a)). Q7.
- `dashboard/calibration.qmd` is not edited (Q8).

## Both dashboard builds

The page is generated into `dashboard/_models.md`, which both the site and the artifact include, so one build text feeds both. The build runs
`scripts/build_dashboard.R` (site, with its contrast audit) and `scripts/build_dashboard_artifact.R` (artifact; nothing is published) and
the browser check `scripts/check_artifact_browser.mjs`, and reports the rows for the Models page. Dark mode: SVG colours are classes of
the stylesheet (`config.R:837`), and the dark-contrast script cannot read SVG fills, so the SVG checks and the browser check's computed
contrast stand in, as in slices 2 and 3. Narrow-screen layout is deprioritised by the owner and is not a gate.

## Glossary and links

Every term on the new entries links to the glossary page. Existing terms used (ids read from `glossary/terms.yml`): `injection-recovery`,
`positive-control`, `depth`, `period`, `duration`, `box`, `snr`, `trial-period`, `period-grid`, `harmonic-alias`, `cycle-alias`,
`flipped-light-curve`, `noise-cutoff`, `bin-width`. New terms, each defined in plain English with a link where an authoritative source
exists: negative control, relative tolerance, random seed, robust scatter (median absolute deviation), injection design, uniform draw,
recovery rate, exact binomial interval. Each formula links to a code-computed worked example. Table heads that are not glossary links
go on `glossary/label_allow.json` with a reason each.

## Files the build will touch

New: `R/models_inj.R` (builder and checker, as `R/models_box.R`); `tests/testthat/test-models-inj-registry.R`, `-values.R`, `-page.R`,
`test-models-guard-inj.R`, `test-models-ledger.R`; `tests/testthat/helper-models-inj.R`; `tests/testthat/fixtures/models_*` (earlier blocks);
`plans/` notes appended to this file.
Edited: `config.R` (the new `CONFIG_MODELS$models` entry, the ledger, the frozen-tables list; comment edits only if Q5 is yes); `models/models.yml`
(a new block, and the one caption sentence); `R/models_prep.R` or `R/models.R` only if the ledger and the builder need a hook (as
`models_build_text()` did for slice 3); `R/models_plot.R` only if a builder needs an option (a mark line exists); `glossary/terms.yml` and
`glossary/label_allow.json`; `dashboard/_models.md` (regenerated); the frozen-tables test (`tests/testthat/test-frozen-*.R`); `VERSION` (patch);
`README.qmd` and `README.md` (the structure counts, which this plan file also changes: its `plans/` count is TO BE READ by
`tests/testthat/test-readme-structure.R`); `CHANGELOG.md`; `plans/run_log.csv` (rows appended).
Not edited: any file under "Protected files".

## Estimated size

From slice 3's measured sizes: `R/models_box.R` 604 lines, its `models.yml` block 629 lines (`:755-1383`), its four test files 309 lines.
Expect this slice at about the same order: `R/models_inj.R` 400 to 500 lines, the yml block 500 to 650, tests 350 to 450 lines, the ledger
about 60 lines of config and 80 of check. No pipeline run and no download. Both dashboard builds, one clean build of each with logging on.

## Cost and time tracking

Per the repository rule, every build step appends rows to `plans/run_log.csv` (stage, run, step, seconds, bytes, commit). This plan ran
nothing and adds no rows. The build PR runs both dashboard builds once with logging on, so `scripts/two_builds_cost.R` can state what the
page adds, quoting the log.

## Predictions (written before any build)

| # | Prediction | How it can fail (and is then reported, not hidden) |
|---|---|---|
| P1 | Recomputing `recovered()` on every row of `twopass_injection.csv` and `period_grid_injection.csv` at the configured tolerance gives the stored column, with no disagreement | Any row differs: the table was made at another tolerance or another version of the function; the page reports the count |
| P2 | `recovered_alias()` on the `twopass` rows gives the stored column | Same |
| P3 | Recounting outcomes from rows reproduces `twopass_recovery.csv` exactly, and `period_grid_recovery.csv` for recovered and `of` | A count differs: the summary was made from other rows; both are shown |
| P4 | `twopass_design.csv` has each depth of `inj_depths` once per star and every period inside `inj_period_range`; the number of stars equals `inj_n_stars` | Differs: the file is a later or another design; the page says which |
| P5 | The relations of check 4 hold at today's config | A relation fails: that is a finding, shown, and the owner is asked |
| P6 | The reader scan finds readers of the nine keys only in the files read at f2adc02 (calibrate, ccd_search, control, other_years, plan_render, confirm, confirm_fresh, the targets file, two scripts) plus classed column-name clashes | A new reader is a finding, classed in the build with a reason |
| P7 | The ledger classes every stage of `CONFIG_STAGES` and the injection stages become `covered` | A stage is unclassed: the build fails until it is |
| P8 | The three earlier models' articles stay byte-identical except the one named sentence | A difference is a bug in the build |

## Out of scope

- The vetting rules, the EB checks, the confirmation cutoff and every single-star stage (the ledger lists them as `not_yet`).
- Changing any value, comment (unless Q5), function or target; running the search, the injection, the control or the pipeline;
  recomputing the cutoff; any new analysis of any star; any download from MAST or upload to Hugging Face; any workflow dispatch.
- Choosing or testing other values for a setting with no recorded reason.
- Publishing the dashboard or the artifact (the owner decides separately).

## Merge class

This plan's PR adds a plan file only (with the changelog and version, per the repository habit). The build PR touches `dashboard/`
sources, a live public surface: Class C, the owner's "merge".

## Open questions for the owner (recommended answer first)

- **Q1. Model.** Injection-recovery now, vetting rules as slice 5? *Recommend yes*: the vetting rules are switched off, while injection
  results are already on the page unexplained. Say no if you want the vetting rules first.
- **Q2. Coverage ledger.** Add the cross-model ledger (check 2) in this slice and show on the page which stages are covered and which
  not yet? *Recommend yes*: it makes "every major parameter has an entry" a computed answer, as issue 73 asks, and it adds no analysis.
- **Q3. Plots.** Three plots (outcomes by depth; found share by period bin; effect of the two preparation changes) or two? *Recommend
  all three*; drop the third first if size matters. The second shows results that nobody has looked at in this form, so the caption
  must read its numbers and predict none.
- **Q4. Binomial interval.** Show the exact 95% interval of each recovered count, computed from the committed counts? *Recommend yes*:
  it is the only way the page can show sensitivity to `inj_n_stars` without a new run.
- **Q5. Gaps.** For the settings with no recorded reason: the build opens one issue listing them (as #77 and #87) and the page says "no
  recorded reason"; you then record a reason or accept each as a default. And may the build correct the comments at `config.R:100` (typed
  count that differs from `config.R:28`) by pointing to a table, comment only? *Recommend yes to both*; no experiment is commissioned.
- **Q6. Wording for `inj_seed`.** May the page call the seed arbitrary, that is, chosen only to fix the draw? *Recommend yes*, stated as
  its role and not as a reason found.
- **Q7. Caption pointer.** One added sentence in slice 3's recovery caption pointing to this model, in its own commit? *Recommend yes.*
- **Q8. Calibration page.** Leave `dashboard/calibration.qmd` alone? *Recommend yes*; it is an internals page, and the Models page can
  be linked from it in a later change if you want.

## Review

Not yet reviewed. To be cycled with the plan-reviewer agent, as for plans 0045, 0046 and 0048, before anything is built.

## Dated notes

Nothing above this heading is edited except by a dated revision section. Each note is dated and only appended.
