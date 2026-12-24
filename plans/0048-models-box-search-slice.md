# 0048: the expanded FAQ, third slice: the box search and its period grid (GitHub #73)

Written before any code (2026-12-21), after slice 2 (plan 0046, PR #78) merged. A plan only: nothing was built, run or
fetched to write it, and no star was analysed. Files and lines were read at origin/main 5a67ef9 (`VERSION` 0.1.23).

**Charter limit, unchanged from 0045 and 0046.** The page explains settings and models already used. It adds no analysis,
fetches nothing, changes no setting's value and does not change any function an existing target runs.

## Premise check (done before writing)

- `git log --oneline -20` at 5a67ef9: the newest Models work is slice 2 (3f174e2), the evidence for `min_binned_points`
  (d64253f, de7a75f) and two recordings. No commit, branch or plan names a third slice.
- `models/models.yml` has no entry for any `bls_*` setting or for `peak_mask_frac`. The only mentions of the box search are
  the hand-off sentences of slice 2: `models/models.yml:397` (the `passed_on` entry "the box search and its period grid ...
  are the subject of a later slice"), `:610` and `:708`.
- `dashboard/_models.md`, `R/models*.R` and `CONFIG_MODELS` (`config.R:803-863`) hold the asteroid and search-preparation
  models only.
- Verdict: **OPEN**. Nothing was found that does this slice.

## What this slice covers

Slice 2 ended where `search_one()` hands a prepared light curve to `bls_search()` (`R/search.R:46`, `:48`). This slice
covers what happens next, up to the table of peaks:

1. **The box least squares (BLS) search** (`R/bls.R:27-54`). BLS fits, to a light curve, a flat-bottomed dip (a box) of a
   trial period, start time and width, and scores each fit. The pipeline runs astropy's implementation through `reticulate`
   (`R/bls.R:31-34`): the score is astropy's, computed in Python. R then picks the highest peaks (`pick_peaks()`,
   `R/bls.R:8-21`) and asks astropy for each peak's statistics (`R/bls.R:44`).
2. **The period grid**: which trial periods BLS tries. Three grids exist (`search_periods()`, `R/period_grid.R:119-134`):
   astropy's own ("autoperiod"), one sized by the transit itself after Ofir (2014) ("ofir"), and the two-pass grid
   ("twopass"), which is the configured one.
3. **The peak list**: how many peaks are kept and how far around a chosen period, and its simple multiples, the next peak
   must lie (`R/bls.R:16-17`).

Left for later slices: the two vetting rules (`min_events`, `variable_flag`; plans 0013 and 0015), which were measured and
left switched off; this is slice 4. The settings of the confirmation, fold and timing work, which reuse the grid code with
their own settings, belong to the models that own them (see "Readers").

## Settings in this slice

All ten are written once in `CONFIG` (`config.R:3`) and are in the stage list `SEARCH_KEYS` (`config.R:598-604`), which is
`CONFIG_STAGES$search` (`config.R:610`) and part of `CONFIG_STAGES$calibrate` (`config.R:612`, because the injection runs
repeat the search). `search_one(item, cfg)` receives the whole list (`_targets.R:162`, target `cfg_search` at `_targets.R:75`)
and hands it on to `bls_search()`. This is the `passed_on` entry slice 2 left (`models/models.yml:397`): slice 3 consumes it.

| Setting | Home | Enters | Decision record |
|---|---|---|---|
| `bls_durations` (box widths tried) | `config.R:51` | `bls$power(periods, durations, ...)`, `R/bls.R:28,34`; `autoperiod`, `R/period_grid.R:96`; pass 1 of two-pass, `:113` | Plan 0007 "Stage 1b fixes", section 4 (`plans/0007-precompute-and-host.md:620-674`; `plans/duration_comparison.csv`): longer widths were tried and reverted by the owner (2026-10-24); comment `config.R:48-50`. The five values themselves come from stage 1a (commit 2744134, `config.R` at that commit) and the benchmark (`bench/bls_bench.py:15`; `config.R:20` says the grid matches it). **No rationale found for the choice of these five values.** |
| `bls_min_period` | `config.R:52` | `autoperiod`, `R/period_grid.R:96-97`; `ofir_periods()`, `:103` | Only a constraint is recorded: astropy needs the longest width below the shortest period (`config.R:50`; plan 0007 `:623-626`). Same stage 1a origin as above. **No rationale found for the value.** |
| `bls_max_period` | `config.R:53` | `R/period_grid.R:96-97`, `:103` | Plan 0007 "Stage 1b result", period ceiling (`:244-354`; `plans/ceiling_comparison.csv`; commit fc45734 "raise BLS period ceiling 20 -> 28 d (only change)"; comment `config.R:53`). The run showed the ceiling mattered; it did not choose the new value as an optimum. **No rationale found for why this value and not a neighbour**; plan 0007 `:353-354` says how many transits a long period gives was not measured. |
| `bls_frequency_factor` | `config.R:54` | `autoperiod_periods()`, `R/period_grid.R:95-99`, used by "autoperiod" and by pass 2 of "twopass" (`:114`) | Stage 1a origin; the benchmark uses the same factor (`bench/bls_bench.py:16`). **No rationale found.** The comment `config.R:54` says "autoperiod grid only"; two-pass pass 2 also reads it, so the comment is out of date (see "Gaps"). |
| `bls_period_grid` (which grid) | `config.R:63` | `search_periods()`, `R/period_grid.R:119-134` | Plan 0018 and its Amendment 2 result (`plans/0018-period-grid.md:525-700`; `plans/twopass_decision.csv`): adopted by the plan's pre-written rule. Comment `config.R:55-62`. |
| `bls_grid_oversample` | `config.R:64` | `ofir_periods()`, `R/period_grid.R:103-104`; pass 1 of two-pass | Plan 0018 "Headline values, fixed here before any result" (`:33-36`); `plans/period_grid_sizes.csv` shows what it costs in periods. |
| `bls_grid_density` | `config.R:65` | `ofir_q1()`, `R/period_grid.R:25-29`, via `ofir_periods()` `:104` | Plan 0018 `:33-40`, including its stated limit for denser stars (`:37-40`). |
| `bls_objective` | `config.R:66` | `bls$power(..., objective = ...)`, `R/bls.R:29,34`; `:113` | Plan 0007 section 3 (`:96-105`) names the signal-to-noise ratio (SNR) as what is kept. **No plan compares objectives; no rationale found for the choice.** |
| `bls_top_n` | `config.R:67` | `bls_search(top_n = cfg$bls_top_n)`, `R/bls.R:27,37` | Plan 0007 `:103` ("Keep the top 3 peaks per star"); used by the positive control (`plans/0011-positive-control.md:58,65`). **No rationale found for the count.** |
| `peak_mask_frac` | `config.R:68` | `pick_peaks()`, `R/bls.R:30,37` (`:17`) | Comment `config.R:68` only. **No rationale found.** |

"No rationale found" is stated on the page in those words; the page does not invent a reason. Where a setting rests on
"it was the default of stage 1a and of the benchmark", the entry says that and nothing more.

### Code constants (not settings; registered, not moved)

Moving any of these into `config.R` would change a function an existing target runs and the settings hash, which is out of
scope (charter). Slice 2's kind "code constant at each listed place" is reused.

| Constant | Place | Decision record |
|---|---|---|
| the two-pass window, a relative half-width around each pass-1 peak | `TWOPASS_WINDOW`, `R/period_grid.R:80` | Plan 0018 Amendment 2 "The window is a constant, not a setting" (`:561`) and the comment `R/period_grid.R:78-79` (a setting would change the settings' hash). The "5 %" typed in `config.R:60` is a second copy (see "Gaps"). |
| the three centres of the second pass: the best period, half and twice it | `R/period_grid.R:90` | Plan 0018 amendment 1b and 2 (`:401-523`, `:548-561`): alternate transits falling in data gaps make P and 2P the same data. |
| the harmonic multiples masked around a chosen peak (1, 2, 1/2, 3, 1/3) | `R/bls.R:16` | **No rationale found** beyond the code comment `R/bls.R:5-7`. |
| the astropy algorithm variant ("fast") | `R/bls.R:34`, `R/period_grid.R:113` (also `R/confirm.R:198`, `R/fold_sector.R:23`, `R/grid_loss.R:196,202`) | **No rationale found.** `bench/bls_bench.py:22` takes the method as a variable, so a comparison may exist there; it is not read as a decision. |
| the flipped search keeps one peak | `top_n = 1L` at `R/search.R:48` (also `R/calibrate.R:88`, `R/flipped_tail.R:54`) | The code comment `R/search.R:1-2` ("best peak only, a noise measurement"); plan 0007 `:115-123` does not say it (corrected in the revision, F7). |
| seconds per day, solar GM and radius used by the Ofir grid | `R/period_grid.R:19`; `R/followup.R:25-26` | `R/followup.R` states the IAU 2015 nominal values (read there); slice 1 may already hold the solar radius, in which case the entry links it. |
| the decision rule of plan 0018 as code (`PERIOD_GRID_RULE`) | `R/period_grid.R:140` | Plan 0018 decision rule. Not part of the running search; the page quotes it to say what "adopted" meant. |

## Readers (where each setting is used)

As in slice 2 (plan 0046, F2, F13), "where used" is generated, not typed: a parse-data scan over `R/`, `_targets*.R` and the
non-archived `scripts/` finds every `$<key>` read of a registered key, whatever the list is called. Each reader is classed
this model, another model, a duplicate, or not a read of the setting, with a reason. A reader nobody classed fails the test.
The scan at 5a67ef9 shows these, which the plan already classes:

| Reader | Class |
|---|---|
| `R/bls.R:28-30` (`bls_search`), `R/period_grid.R:96-114` | this model |
| `R/search.R:46,48`, `R/calibrate.R:88` (injection), `R/flipped_tail.R:54`, `R/vetting.R:46` | callers of this model's function (the model is the called function; the caller is another model's step) |
| `R/confirm.R:190,198`, `R/confirm_fresh.R:287`, `R/fold_sector.R:23`, `R/grid_loss.R:196-202`, `scripts/confirm_twopass.R`, `scripts/fold_sector6.R:77` | duplicates (the same grid or search repeated for a different question) |
| `R/signal_b.R:52-53` | another model: it overwrites `bls_min_period` and `bls_max_period` in a copy of the list for its own period range |
| `R/glossary.R:431-432` | not a read for the analysis: the glossary quotes four settings in words |

`scale_search_cfg()` (`R/other_years.R:186-192`) rescales only `seg_min_points` (slice 2), so none of the ten is rescaled for
other sectors; the entry for `bls_durations` says the box widths are in days, not cadences, so they do not depend on the
cadence, while the bin width does (slice 2).

## How the registry handles settings consumed in Python (the new shape)

Slice 2 anticipated this (plan 0046, "its SNR is computed in Python by astropy, so the registry needs another shape").
What is different from the asteroid and preparation models: the equation a setting enters is evaluated by astropy, and R
only forwards the setting and reads the result. The R code is not copied or re-implemented on the page; the page links it.

1. **Kind "forwarded to external code".** A registered key says which R function reads it, which external function it
   reaches (`BoxLeastSquares$power`, `$autoperiod`), and under which argument name (`durations`, `objective`,
   `minimum_period`, `maximum_period`, `frequency_factor`). The check is on parse data: in the named R function there is a
   call to that method whose named argument expression contains `cfg$<key>` (directly, or through one local variable
   assigned from `cfg$<key>` in the same function, as `R/bls.R:28-29` does). A call built with `do.call`, `cfg[[...]]` or a
   reassigned list is INDETERMINATE, not a pass. `bls_min_period` and `bls_max_period` also reach R code
   (`ofir_period_grid`, `R/period_grid.R:103-104`), which the existing "formal" check covers.
2. **Kind "result of external code".** The columns `depth`, `depth_err`, `depth_snr`, `power`, `duration`, `transit_time`
   are read from astropy's result (`R/bls.R:42-49`), and the odd and even depths from `compute_stats` (`R/bls.R:44,57-68`).
   The registry lists each with its words and the name of the astropy result field, and the page says plainly that the value
   is computed in Python and is not recomputed on the page. The registry reads, from `R/bls.R`, that each listed field is
   read there, so a field renamed in R is found.
3. **What can still be recomputed, in R, without Python:** the grid sizes of the Ofir grid (`ofir_grid_size()`,
   `R/period_grid.R:44-59`), the two-pass union (`twopass_union()`, `:85-92`), the peak picking (`pick_peaks()`) and the
   per-event depth and SNR (`transit_events()`, `R/bls.R:74-91`, an R computation of depth over `sd / sqrt(n_in)`). The model
   section shows these equations and links the functions.
4. **The astropy definition of the score** (what the "snr" objective is) is written in words on the page from plan 0007
   section 3 and the glossary entries `bls` and `snr`; the build does not read astropy. A separate test, which needs Python
   through the project's Nix shell, reads the installed astropy's documented description of the objective and checks the
   words agree, recording the astropy version. Without Python it reports INDETERMINATE and says why, never PASS. Whether
   that test belongs in the tests that run in CI is an open question (Q3).
5. **Machinery**: one more entry under `CONFIG_MODELS$models` (key `box_search`) and one more `models:` block in
   `models/models.yml`, as slice 2 did (plan 0046, F3). The asteroid and search-preparation blocks are unchanged and guarded
   by byte-identical fixtures; the "kind" additions are optional fields, so the existing blocks need no edit. The `passed_on`
   entry of `search_one` in the search-preparation block is the one place an existing block changes: its reason sentence
   names a "later slice". It becomes a link to the new model, in its own named commit with its fixture, as slice 2 did for
   the scope sentence.

## Worked examples (computed by code from committed tables; no new analysis)

1. **How many periods a grid tries.** `plans/period_grid_sizes.csv` has, per curve, the baseline in days and the number of
   trial periods of each grid. The code recomputes the Ofir counts from the baseline with `ofir_grid_size()` at the
   configured oversample and density and the configured period range, and the autoperiod count from the documented rule
   (equal steps in frequency of the frequency factor times the shortest width over the baseline squared,
   `R/period_grid.R:3-4`). The Ofir counts must match exactly or within one (the `ceiling`); the autoperiod count is checked
   to a tolerance whose home is a field of `CONFIG_MODELS$models$box_search` with a reason, and a disagreement is reported
   as a number, never hidden. The table's other columns (oversample 1, oversample 10 and the coarse grid) are recomputed
   only if the oversample each column used has a home (the column name or a script); otherwise they are shown unchecked.
   Caveat shown on the page: the table was measured at the settings of plan 0018's run.
2. **What the two-pass grid costs and saves.** `plans/twopass_speed.csv`: periods per grid and the time ratio per curve.
   The code recomputes the median ratio and compares it with `PERIOD_GRID_RULE$min_time_ratio` (`R/period_grid.R:140`); the
   page states, from the table, how many curves fall under the minimum. The load average recorded in the table is quoted as
   a limit of the timing.
3. **Whether the faster grid lost signals.** `plans/twopass_recovery.csv` (fresh set), by depth and arm (recovered, recovered
   as an alias, missed), and `plans/twopass_decision.csv`. The code recomputes the loss against autoperiod at each depth and
   in total and applies the rule's limits (`PERIOD_GRID_RULE`, `R/period_grid.R:140`) with the function `non_inferior_r1()`
   (`:145-151`), then compares the state with the table's. The page says the loss at the smallest depth sits at the limit
   the rule allows (read from the table; plan 0018 `:659`).
4. **Why the longest box width and the period ceiling matter.** `plans/duration_comparison.csv` (stars whose best box is at
   the longest width tried, for each grid; the flipped-noise percentiles) and `plans/ceiling_comparison.csv` (per star: best
   period, whether within 5 % of the ceiling, above 20 d). The code recomputes the counts from the 84 rows and compares them
   with the rows of `duration_comparison.csv`. The edge test's tolerance for "0.2 d comes back as 0.201" has its home in the
   archived script `scripts/archive/compare_ceiling.R`, which is not run; the page recomputes the count with a tolerance that
   has a home in the config entry, and says the plan's counts were made with a 0.005 d tolerance (plan 0007 `:347-348`).
5. **The peak mask.** No committed table holds a per-star spectrum, so the masking has no committed result to cross-check.
   The page shows the rule and the windows it makes around one period of the control signal read from
   `plans/period_grid_control.csv` (the table of the positive control's found periods), computed by `pick_peaks()`'s own
   multiples; it says it is an illustration of the rule on the control's period, not a result.

The per-star SNR and the noise cutoff already have their entries (slice 2, and the entry for the cutoff's value `S` in
slice 1); this slice links them and adds no second copy.

## Plots (committed tables only, inline SVG, the slice-2 builders)

1. **"How many periods does each grid try, and what does the time saving come to?"** (`twopass_speed.csv`): trial periods
   per curve for the three grids on a logarithmic axis (the slice-2 count plot), the median time ratio read in the caption.
2. **"Does the faster grid find as many injected signals?"** (`twopass_recovery.csv`, fresh set): recovered signals against
   injected depth, one series per arm (autoperiod, two-pass, Ofir, coarse Ofir), configured grid marked. The slice-2 line
   builder has three series classes; a fourth (`s-muted`, an existing class, `config.R:826`) is added to its `plot_extra`
   field, and shape differs by series so colour is not the only cue.
3. **"Why does the longest box width, and the period ceiling, matter?"** (`duration_comparison.csv` and
   `ceiling_comparison.csv`): counts of the 84 stars whose best box sits at the longest width of each grid tried, and whose
   best period lies near the ceiling at each ceiling tried.

Each caption is a question, at least three sentences, every number read by code, with its basis (stage, sample, run label)
read from the one home of that table: a field of `CONFIG_MODELS$models$box_search` (plan 0046, F8). The page says these
tables are frozen evidence from a past stage and run.

## Frozen evidence

The tables are written by one-off scripts (`scripts/confirm_twopass.R` for `twopass_*`; archived scripts for
`ceiling_comparison.csv`, `duration_comparison.csv`), not by a target. The build adds the tables it quotes to
`FROZEN_EVIDENCE` (`config.R:739-753`) after `tests/testthat/test-frozen-evidence.R` shows no target writes them. One
difference from slice 2: `scripts/confirm_twopass.R` is not archived and can rewrite `twopass_*` if run, so the page says
"the committed tables of run `twopass-1`" and the build records the file hash it read (as slice 2's `source_sha256`), so a
rewritten table is noticed. Q5 asks whether the script should stay runnable.

## Gaps the page states, not hides

- Seven of the ten settings (all but the grid choice, its oversample and its density) and two of the constants (the mask
  multiples and the astropy method) have no recorded rationale for the value (the tables above). Each entry says so. An
  issue is opened for the owner to record a reason or accept the default (as #77 was for `min_binned_points`). The plan does
  not commission an experiment for any of them.
- `config.R:54` says `bls_frequency_factor` is "used by the autoperiod grid only"; pass 2 of the two-pass grid reads it too
  (`R/period_grid.R:114`, `:95-99`).
- `config.R:60` types "5 %" for the two-pass window, whose home is `TWOPASS_WINDOW` (`R/period_grid.R:80`).
- `config.R:59` says "The two settings after the first are used by 'ofir' (and as pass 1 of 'twopass')"; correct, but the
  configured grid is two-pass, so both are in force; the page says so.
- The glossary entry for the period (`glossary/terms.yml`, term `period`, line 511 at 5a67ef9) states the search range from
  `{{bls_min_period}}` and `{{bls_max_period}}`; it is a second reader, classed "not a read for the analysis".

The build PR fixes the three comments by pointing to the home instead of typing the value or the use (comment-only edits, no
value change; the same F6 pattern as slice 2). If the owner does not want the comment edits, the page still states the
differences (Q4).

## Predictions (written before any build)

| # | Prediction | How it can fail (and is then reported, not hidden) |
|---|---|---|
| P1 | Every Ofir count of `period_grid_sizes.csv` is reproduced by `ofir_grid_size()` within one period, at the configured oversample and density and the configured range | A row differs by more than one: the page states that the table was measured at other settings, and that example is INDETERMINATE (not a pass) |
| P2 | The autoperiod count agrees with the documented rule to within a small relative tolerance on every row | Larger disagreement: the entry says the count is astropy's and the formula is an approximation, with the measured gap |
| P3 | The median of the per-curve time ratios of `twopass_speed.csv` equals the median plan 0018 reports (`:661`) and passes the rule's minimum, with the same two curves under it | Different curves under the minimum: the table, not the plan, is quoted |
| P4 | `non_inferior_r1()` applied to `twopass_recovery.csv` (fresh set) gives the state in `twopass_decision.csv` (PASS), with the loss at the smallest depth equal to the rule's allowed limit | A different state: the page quotes the table's state and the recomputed one side by side |
| P5 | The counts of `ceiling_comparison.csv` at the 5 % and 20 d marks, and of `duration_comparison.csv`, reproduce plan 0007 `:339-345` and `:638-651` | A count differs: the plan's number is stale, and the page says the table is the record |
| P6 | The reader scan finds readers only in the files of the readers table above (plus any new since 5a67ef9); each is classed | A reader found that is not in the table is a finding, not a failure of the plan; it is classed in the build with a reason |
| P7 | The check "forwarded to external code" finds all five forwarded keys at `R/bls.R:34` and `R/period_grid.R:96-98,113` through the local variables of `R/bls.R:28-29`, and reports INDETERMINATE for none | If `durations`, `objective` or the period range reach astropy through code the check cannot follow, it is INDETERMINATE and says where |
| P8 | The astropy-documentation cross-check is INDETERMINATE wherever Python is absent (CI tests without Nix), and agrees with the page's words where it runs | A disagreement is a real finding about the page's words |
| P9 | The page grows by one model, three plots, ten setting entries, seven constant entries and about a dozen glossary terms; the site and artifact builds both pass their checks; build seconds go up by a small amount read from `plans/run_log.csv` | A check fails: the failing row is reported, not the summary |

## Tests (written first; each seen red, the red run recorded in a dated note)

1. **Coverage.** Every `cfg$<key>` read in `bls_search`, `search_periods`, `autoperiod_periods`, `ofir_periods`,
   `twopass_periods`, and every formal of the scalar functions (`pick_peaks`, `odd_even_sigma`, `transit_events`,
   `ofir_q1`, `ofir_grid_size`, `ofir_period_grid`, `twopass_union`, `check_positive`), is classed as a setting with an entry,
   data, derived, or another model with a reason. Red: plant a read of a new key in a scratch copy; plant an unclassed formal.
2. **Forwarding.** Each registered forwarded key reaches its registered external argument. Red: a scratch copy where the
   objective argument is a literal; a scratch copy that builds the call with `do.call` gives INDETERMINATE.
3. **Stage membership.** The ten keys are in `CONFIG_STAGES$search` and `$calibrate` (`config.R:610,612`) and `search_one`
   receives `cfg_search` (`_targets.R:162`). Reuse slice 2's walker and `test-config-deps.R`. Red: remove one key from a
   scratch `SEARCH_KEYS`.
4. **Grid names.** The names the dispatch in `search_periods()` accepts (parsed from `R/period_grid.R:119-134`) equal the
   registry's list, and the configured value is one of them. Red: add a fourth branch in a scratch copy; set a bad name.
5. **Constants at each place.** The window constant, the second-pass centres, the mask multiples and the method string are
   each found at the places listed; a change in one place without the others fails. Red: change one in a scratch copy.
6. **Top-n overrides.** Every call of `bls_search()` that passes `top_n` is classed (flipped search, injection, flipped
   tail); a new call with another value, or a call through a name the scan cannot follow, fails or is INDETERMINATE.
7. **Worked examples reproduce the committed tables** (P1 to P5), each with three outcomes. Red: a fixture table with a
   changed baseline; a fixture where the rule's state differs; a missing table gives INDETERMINATE and stops the build.
8. **Readers.** The reader scan (P6) fails on an unclassed reader. Red: a scratch file reading `cfg$bls_top_n`.
9. **Frozen evidence.** Every quoted table is in `FROZEN_EVIDENCE` and no target writes it; the recorded file hash equals the
   table's. Red: a scratch target writing one of them; a changed table.
10. **Values read, not typed; propagation.** The typed-number scan reaches the new block (a typed digit in it fails). Change
    `bls_top_n` in a scratch config: the page changes everywhere and test 7 stays consistent.
11. **Unchanged-page guard.** The asteroid and search-preparation blocks of `dashboard/_models.md` equal the fixtures saved
    from 5a67ef9 in the first commit, apart from the one named `passed_on` sentence (its own commit, its fixture updated).
12. **Astropy cross-check** (P8): INDETERMINATE without Python, never PASS.
13. `scripts/build_models.R --check` storeless, as in slices 1 and 2; `scripts/build_quiz.R --check` after any glossary
    addition. The glossary terms (below) pass `tests/testthat/test-glossary.R`.

## Glossary and links

Every term on the new entries links to the glossary page (project rule). Existing terms used: `bls`, `period`, `duration`,
`depth`, `snr`, `peak-rank`, `harmonic-alias`, `flipped-light-curve`, `noise-cutoff`, `injection-recovery`,
`positive-control`, `bin-width`, `cadence`, `transit`, `epoch-t0`, `median`, `astropy`, `reticulate`, `percentile`,
`indeterminate`, `pre-registration`. New terms to add, each defined in plain English with a link where an authoritative
source exists: trial period, period grid, oversampling, baseline (of a light curve), frequency (as 1 over period), objective
(of a fit), BLS power, box (of the fit), peak mask. Every formula links to a code-computed worked example. Table heads that
are not glossary links go on `glossary/label_allow.json` with a reason each (the slice-2 browser check found nine such).

## Build and check commands (as in slices 1 and 2)

Commands are given with the project's Nix shell, `nix-shell default.nix --run "<command>"`. No pipeline run (`tar_make`),
no download from MAST or Hugging Face is needed.

1. Tests, first red then green: `Rscript --vanilla scripts/run_tests.R '<regex>'` for the new groups; then `--all`.
2. Page: `Rscript --vanilla scripts/build_models.R` and `scripts/build_models.R --check` (exit 0/1/3);
   `scripts/build_quiz.R --check`.
3. Site: `Rscript --vanilla scripts/build_dashboard.R --no-log`; the post-render contrast audit is part of it.
4. Artifact: `Rscript --vanilla scripts/build_dashboard_artifact.R --no-hub --no-log --stage <main checkout>/data/hf_stage
   --forecast-db <main checkout>/data/astro.duckdb`. Nothing is published (the owner decides that separately).
5. Browser check: `node scripts/check_artifact_browser.mjs`; all rows for the Models page must pass; a failing row that
   predates the change is named, not hidden.
6. Dark-contrast check: `check_dark_contrast.sh file://.../dashboard/_site/models.html`. As before, it cannot see SVG
   colours, so for SVG it is INDETERMINATE and the SVG checks and the browser check's computed contrast stand in.
7. `r_code_check.sh R/` before the commit.

## Cost and time tracking

Per the repository rule, every build step appends rows to `plans/run_log.csv` (stage, run, step, seconds, bytes, commit),
never overwritten. This plan ran nothing, so it adds no rows. The build PR runs both dashboard builds with logging on (not
`--no-log`) for one clean build of each, so the two-builds cost report (`scripts/two_builds_cost.R`, `DASHBOARD_COST`,
`config.R:887-906`) can state what the page adds, and quotes the log rather than retyping numbers.

## Out of scope

- The two vetting rules (slice 4).
- Moving any constant into config, or any other change to a function an existing target runs.
- Re-running the search, the injection or the control; recomputing the cutoff; any new analysis of any star; any download.
- Reading astropy's source (only its documented description, in the one optional cross-check).
- Choosing or testing alternative values for any setting that has no recorded rationale.
- Publishing the dashboard.

## Merge class

This plan's PR adds a plan file, a changelog entry and the version only. The build PR touches `dashboard/` sources, a live
public surface: Class C, the owner's "merge".

## Open questions for the owner

- **Q1.** Seven settings and two constants have no recorded rationale for their value. For each, would you prefer that the page says so
  and an issue is opened to record a reason (the plan's choice, as for #77), or that a short evidence plan is commissioned
  first for the ones you care about (for example the box widths, the number of peaks, the peak mask)?
- **Q2.** The period ceiling and the box widths were changed by experiment, but their present values were not chosen as
  optima. Is it right for the page to say exactly that and no more?
- **Q3.** Should the astropy cross-check of the score's definition run in CI (needs Nix or Python there) or only locally, with
  INDETERMINATE elsewhere?
- **Q4.** May the build PR correct the three comments in `config.R` (frequency factor use, the typed "5 %", and the pass-1
  settings note)? Comment-only; no value changes.
- **Q5.** `scripts/confirm_twopass.R` can rewrite the `twopass_*` evidence tables. Keep it runnable, with the page hashing
  what it read, or archive it as slice 1 and 2 treated their scripts?
- **Q6.** Three plots (periods and time, injected signals recovered, box width and ceiling) or two? Dropping the third
  saves a page section; it is the only plot that shows why two settings were set as they were.
- **Q7.** Dropped in the revision below (stale: it quoted versions that this branch has moved past).

## Review

Not yet reviewed. To be cycled with the plan-reviewer (Fable) agent, as for plans 0045 and 0046, before anything is built.

## Dated notes

Nothing above this heading is edited except by a dated revision section. Each note is dated and only appended.

## Revision 2026-12-21 (review round 1)

A review of this plan (PR #86) raised nine findings and one stale question. The original text above is kept; where it
disagrees with this section, this section governs. Each finding was checked against the code at this branch's head before
being applied; none was rejected. Two lines above were also corrected in place (the `top_n = 1` citation, F7, and Q7).

- **F1 (major; amends P7 and test 2).** `bls_durations` reaches astropy by position, not by name: `R/bls.R:34`
  `bls$power(periods, durations, objective = objective, method = "fast")`, `R/period_grid.R:96`
  `bls$autoperiod(cfg$bls_durations, ...)` and `:113` `bls$power(p1, cfg$bls_durations, ...)`. So the check "a named argument
  contains `cfg$<key>`" would not find it, and P7 is false as written. The registry now records, per forwarded key, the
  argument name AND the argument position. The Python test reads the position-to-name mapping from the INSTALLED astropy
  signatures (`inspect.signature` of `BoxLeastSquares.power` and `.autoperiod`); the mapping is not typed in the registry as a
  fact. A call is a pass when the key's expression sits at the registered position or under the registered name; otherwise
  fail, and a call the parser cannot follow (`do.call`, `cfg[[...]]`) stays INDETERMINATE. P7 now reads: all five forwarded
  keys are found, `bls_durations` by position and the others by name, none INDETERMINATE. Red input for test 2: in a scratch
  copy, move `durations` to another position of the `power` call, or replace it by a literal; and a scratch registry whose
  position disagrees with the installed signature.
- **F2 (major; amends item 5 of "How the registry handles settings consumed in Python" and test 11).** Three sentences of
  `models/models.yml` call the box search "a later slice": `:397` (the `passed_on` reason of `search_one`), `:610` (the
  `search_one` sentence, "...runs the box search, which is the subject of a later slice of this page") and `:708` ("The flipped
  SNR itself comes from the box search of a later slice of this page"). All three change to a link to the new model, each in
  its own named commit with its own updated fixture, so the byte-identical guard of test 11 allows exactly these three
  differences and no other. Without that, the public page would keep saying "later slice" about a slice that has been built.
- **F3 (amends P8, Q3 and test 12; corrects the CI statement).** CI already has Python and astropy: the suite runs inside
  `nix-shell default.nix` (`.github/workflows/tests.yml:143`), and `default.R:71` lists `py_pkgs = c("numpy", "astropy")`. So
  P8's "wherever Python is absent (CI tests without Nix)" is wrong: the astropy check runs in CI, and INDETERMINATE applies
  only to a local shell without astropy. `.github/workflows/tests.yml:46` records that an unlisted skip ends the suite
  INDETERMINATE (exit 3), so the test must not skip silently: without astropy it reports INDETERMINATE through the suite's
  listed route. Q3 is therefore answered by the repository (the check runs in CI); the owner may still ask for it to run
  only locally. The docstring word comparison (a shape check: it passes for any text containing the words) is replaced by a
  numeric identity test: on a synthetic light curve, under the configured objective, astropy's `power` equals `depth_snr`, and
  `depth_snr` equals `depth / depth_err`, within floating-point tolerance. Red input: objective "likelihood", where the power
  is a log likelihood and the identity fails.
- **F4 (amends test 1, the constants table, Gaps and test 5).** `refine_periods()` (`R/grid_loss.R:179`, default
  `window = 0.05`) is called by `twopass_union()` (`R/period_grid.R:91`). It is added to the function list of test 1. Its
  default `0.05`, the `0.05` of `two_pass_search()` (`R/grid_loss.R:192`) and the `tol = 0.05` of `local_rel_step()`
  (`R/grid_loss.R:54`) are further typed copies of the value of `TWOPASS_WINDOW` (`R/period_grid.R:80`) (the last is a
  separate tolerance that happens to equal it). The constants table lists all three places, Gaps names them as copies, and
  test 5 finds each and fails when one differs from `TWOPASS_WINDOW` without the page saying so.
- **F5 (amends the readers table, P6 and test 6).** Readers missing from the table, classed here: `R/signal_b.R:70` (reads
  `bls_top_n` and `peak_mask_frac` for its own peak list: another model); `_targets.R:1257` (passes `cfg_search$bls_top_n` to
  `plan_0011_text`, `R/plan_render.R:59`, which only prints it: not a read of the setting for the analysis); and
  `scripts/confirm_twopass.R:260`, the fourth `top_n = 1L` caller (after `R/search.R:48`, `R/calibrate.R:88`,
  `R/flipped_tail.R:54`), whose other reads (`:65-70`, `:142`, `:215`) are duplicates. P6 now reads "readers found only in the
  files of the table above plus these"; test 6 classes the four `top_n = 1L` callers and fails on a fifth.
- **F6 (extends the slice-2 walker). Result: CONFIRMED, by reading code only; R was not run.** `models_cfg_reads()`
  (`R/models_prep.R:99-141`) takes the right-hand side of `fn <- function(...) body` and calls `walk()` on it; `walk()`
  returns at once for anything that is not a call and visits the elements of a call (`as.list(e)`). For a `function`
  expression the second element is the formals pairlist, which is not a call, so a default such as
  `top_n = cfg$bls_top_n` (`R/bls.R:27`) is never visited. The key `bls_top_n` is therefore invisible to the walker in
  `bls_search`, and test 1 would report it as unread. The build extends the walker to walk the default of each formal, with
  its own red test: a scratch function `f <- function(cfg, n = cfg$k) 1` must report `k` among its keys (red before the
  change, green after), and slice 2's existing fixtures must stay unchanged.
- **F7 (origin records; corrects a citation).** Added as ORIGIN records, not rationale, for `bls_durations` and the method
  string: `ISSUES.md:307-323` (the benchmark of 2026-10-21: astropy `BoxLeastSquares`, method "fast", frequency factor 1,
  five durations; GitHub #7) and `CHANGELOG.md:477` (astropy's fast method returns 0.081 for the 0.08 grid value, so a
  duration is a result of external code and is compared within 0.005 d, never for equality). The `top_n = 1` row now cites the
  code comment `R/search.R:1-2`, not plan 0007 `:115-123`, which does not contain the wording. "No rationale found" otherwise
  stands.
- **F8 (amends worked examples 3 and 4, P3, P5).** `plans/duration_comparison.csv` is a summary table (columns `section`,
  `metric`, `run_a`, `run_b`) with no per-star rows, so its counts are quoted, not recomputed; its one overlap with
  `ceiling_comparison.csv` is a count between different runs, so no cross-check is claimed. `plans/ceiling_comparison.csv` has
  no "above 20 d" column, and the old 20 d ceiling and the 5 % mark have no home: the config entry of
  `CONFIG_MODELS$models$box_search` gets two fields, `old_ceiling_days` and `ceiling_margin_frac`, each with a reason (as the
  edge tolerance has), and the page counts from `period_run2` against them. P3 and P5 compare with numbers typed in plan
  markdown by showing both numbers side by side (the table's recomputed count and the plan's) and stating agreement or
  difference; the plan's text is not parsed. In `plans/twopass_recovery.csv` the total rows have an empty `depth` (lines 5, 9,
  13, 17, 21 and 25 at this head); the build excludes them before calling `non_inferior_r1()`, and a test fails if the
  function is given a row with empty depth.
- **F9 (amends "Frozen evidence").** `scripts/archive/measure_period_grid.R` writes `plans/period_grid_sizes.csv` and
  `plans/period_grid_control.csv` (it writes `plans/period_grid_<name>.csv`, its line 31); it is archived and not run, and
  joins the frozen-evidence list with the file hash recorded.
- **Q7 dropped.** It quoted versions of the README and `VERSION` that this branch has since moved past (`VERSION` is 0.1.24
  here; the README says 0.1.22). The README is re-rendered by the build; nothing for the owner to decide. The other open
  questions stand, except that Q3 is answered as in F3.

## Owner decisions 2026-12-21

The owner answered the plan's open questions with "use your recommendations". Each answer, and what the build did with it:

- **Q1.** The page states plainly that the seven settings and two constants have no recorded rationale (the entry "Which values have no
  recorded reason?"). One issue records the gap: [#87](https://github.com/JohnGavin/tess-transit-search/issues/87). The page and this
  plan link it. No experiment is commissioned.
- **Q2.** The page says, and no more than says, that the period ceiling and the box widths were changed by experiment and that their
  present values were not chosen as optima (the entries on the period ceiling and on the ceiling plot).
- **Q3.** Settled: CI has astropy, so `tests/testthat/test-models-box-astropy.R` runs there. It reads the position-to-name mapping of the
  registry's `forwards` from the installed astropy, and checks that the score equals the depth over its uncertainty under the "snr"
  objective, and does not under "likelihood".
- **Q4.** The three `config.R` comments the plan names are fixed (the frequency factor note, the "two settings after the first" note, and
  the typed "5 %" window). Comments only: no value changed.
- **Q5.** `scripts/confirm_twopass.R` is archived to `scripts/archive/`; its root detection is `dirname(dirname(dirname(...)))`; a line is
  added to `scripts/archive/README.md`; the path is updated in `plans/config_literal_allow.csv` and `plans/config_literal_audit.csv`. The
  second model's reader rule and `other_literals` entry for it are removed, and its fixtures are regenerated with exactly the lines that
  named it removed.
- **Q6.** Three plots: the trial periods of each grid, the signals recovered at each depth, and the stars at the widest width and near the
  ceiling.

## Red run and build notes 2026-12-21

- **Order.** The slice-2 fixtures and their guard were committed first (4226103, made from fd68256). The implementation was written before
  the new tests were run for the first time, which is the wrong order. The red run below was therefore made afterwards by stashing the
  implementation (`R/`, `config.R`, `models/`) and running the new test files against the base code, then restoring it.
- **Red.** `Rscript --vanilla scripts/run_tests.R 'models-box'` against the base code: `TOTALS failed=8 error=17 skipped=0 passed=10` (the
  runner lists only the first ten failures; the totals are for all).
- **Green.** The same command with the implementation: `TOTALS failed=0 error=0 skipped=0 passed=100` (astropy 7, page 33, registry 32,
  values 28).
- **Deviations from the plan's text.** (a) The three "later slice" sentences of the second model point to the box search model in words ("further down this page") and are not
  links: the artifact's router knows pages, not anchors (`tests/testthat/test-faq-pages.R` says so), so a link to an entry would point
  nowhere there, and the artifact's link check rejects it (found by `build_dashboard_artifact.R`). (b) The basis table carries stage, plan and reason; it does not show a checksum of each
  table (the frozen-evidence check hashes them). (c) The unregistered-copy scan for the window constant is not built: a literal `0.05`
  elsewhere in `R/` is not found by it, only the registered places are compared. 
- **Registry shape.** `CONFIG_MODELS$models$box_search` names its own `builder` and `checker`; `models_build_text()` calls them (the second
  model's functions are the defaults). `models_cfg_reads()` walks the defaults of formals (F6), with its red test. A fourth marker shape
  (triangle) and an optional mark line were added to the line plot for the four-series recovery plot.

## Owner decision 2026-12-23 (GitHub #87)

The owner accepted all nine values as defaults: the seven settings `bls_durations`, `bls_min_period`, `bls_max_period`,
`bls_frequency_factor`, `bls_objective`, `bls_top_n` and `peak_mask_frac`, and the two code constants (the multiples masked around a chosen
peak, and the astropy algorithm variant). No value changes and no experiment is commissioned.

What the record says, and does not say: the owner accepted each value as a default; no experiment chose it, and no reason for it is
recorded. Each value keeps the origin or constraint the page already states. This changes the wording of the Models page and the registry
only; it changes no setting, no constant and no target's command.

- **Where it is recorded.** `models/models.yml` (block `box_search`): each of the nine entries carries `accepted: true` beside
  `recorded: false`, and the entry "Which values have no recorded reason?" says so. The date has one home,
  `CONFIG_MODELS$models$box_search$accepted_on` in `config.R`.
- **The check stays a check.** A new setting or constant with `recorded: false` and no `accepted: true` is a registry problem, so the build
  fails until the owner records a reason or accepts it.
