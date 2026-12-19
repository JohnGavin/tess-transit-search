# 0046: the expanded FAQ, second slice: light-curve preparation and the noise cutoff (GitHub #73)

Written before any code (2026-12-19), after slice 1 (plan 0045, PR #75) merged, from the owner's "yes" to writing the plan
for slice 2. A plan only: nothing was built, run or fetched to write it. Files and lines were read at origin/main a2ef90b
(v0.1.18).

**Charter limit, unchanged from 0045.** The page explains settings and models already used. It adds no analysis, fetches
nothing, changes no setting's value and does not change any function an existing target runs.

## What this slice covers

Slice 1 covered the asteroid limit. Slice 2 covers the two steps every searched star passes through before and after the
box search:

1. **Light-curve preparation** (`R/bin.R`, `R/search.R:23-43`): split at gaps, divide each segment by its median, drop
   short segments, trim segment edges, bin, and skip a star with too few binned points.
2. **The noise cutoff** (`R/calibrate.R:180-201`): the signal-to-noise ratio (SNR) a real signal must beat, taken as a high
   quantile of the best SNR found in the flipped light curves (the same star's light curve turned upside down, which can
   hold no transit, so its best peak is pure noise; plan 0007 "4. Calibrate").

Left for later slices, each with its own plan: the box search itself and its period grid (its SNR is computed in Python by
astropy, so the registry needs another shape; plan 0018), and the two vetting rules (`min_events`, `variable_flag`; plans
0013 and 0015), which were measured and left switched off.

## Settings in this slice

All are written once in `CONFIG` (`config.R:3`). `CONFIG_CCD_SEARCH` and `CONFIG_FLIPPED_TAIL` inherit them through
`modifyList` without overriding any of them (`config.R:940-943`).

| Setting | Home | Enters | Why it has its value (decision record) |
|---|---|---|---|
| `seg_gap_days` | `config.R:30` | `segment_ids()`, `R/bin.R:6-11`: a gap longer than this starts a segment | plan 0009, "Evidence for the two settings"; comment `config.R:23-29` |
| `seg_min_points` | `config.R:35` | `normalise_lc()`, `R/bin.R:18-44`: a shorter segment is dropped | plan 0009; comment `config.R:31-34`; `plans/segment_drops.csv` |
| `seg_edge_trim_days` | `config.R:43` | `trim_edges()`, `R/bin.R:51-64` | plan 0010, "Evidence for the margin"; comment `config.R:36-42`; `plans/edge_trim_cover.csv`, `plans/edge_trim_loss.csv` |
| `bin_minutes` | `config.R:22` (already an entry in slice 1) | `bin_lightcurve()` via `prepare_binned()`, `R/search.R:23-28` | plan 0007, "3. Search" |
| `min_binned_points` | `config.R:21` | `search_one()`, `R/search.R:43`: a star with fewer binned points is not searched | no rationale found in a plan or comment: the entry says so (see "Gaps" below) |
| `threshold_probs` | `config.R:100` | `threshold_table()`, `R/calibrate.R:180-201`: the quantiles reported | plan 0007, "4. Calibrate" and the 1c threshold section |
| the 99% quantile as the cutoff | a literal in code: `R/calibrate.R:186-187` (also `:216`, and the default of `vetting_cutoff()`, `R/vetting.R:112`) | which of `threshold_probs` decides | plan 0007; registered as a code constant, not moved to config (moving it would change a function an existing target runs) |

The cutoff's value itself (main's `flipped_q99`) has its home in `plans/ccd_search_main_threshold.csv`, already registered in
slice 1 as S. This slice links that entry; it adds no second copy.

## Worked examples (computed by code from committed tables, no new analysis)

1. **Edge trim.** `seg_edge_trim_days` is "the smallest 0.05-day step that removes every event of every single-event edge
   signal" (`config.R:39-42`). From `plans/edge_trim_cover.csv` the code finds the first `margin_d` at which
   `single_event_edge_removed` equals `single_event_edge_signals` (and the same for the `above_` columns), and the test checks
   that it equals the configured value. From `plans/edge_trim_loss.csv` the page shows what that margin costs: the share of
   cadences dropped at that margin.
2. **Short segments.** `plans/segment_drops.csv` gives the longest dropped segment and the shortest kept segment. The test
   checks that `seg_min_points` lies strictly between them, so any value in that range drops the same segments; the page
   states the range and the count of segments dropped, all read from the table.
3. **The cutoff.** The page shows the configured quantiles and the one that decides, the value from
   `ccd_search_main_threshold.csv` and its sample size, with the rule in words. No per-star table of main's flipped SNR is
   committed, so the quantile itself cannot be recomputed here; the page says so and links the record.

## Plots (committed tables only, inline SVG, the slice-1 builders generalised)

1. **"What does each edge margin buy, and what does it cost?"** `edge_trim_cover.csv` (share of single-event edge signals
   removed) and `edge_trim_loss.csv` (share of cadences dropped), against `margin_d`, with the configured margin marked.
2. **"Where do gaps fall, and why split at half a day?"** `plans/segment_gap_classes.csv` (gaps by length), with the
   configured `seg_gap_days` marked; and `plans/segment_gap_sensitivity.csv` as a small generated table (segments, stars
   with four segments, short segments at each tried gap).

Each caption is a question, at least three sentences, every number read by code. Each plot states its basis (stage and
sample) as read from the table or its plan.

## Changes to the slice-1 machinery

Slice 1 wired one model throughout. To take a second without copying code:

1. **One block per model in `models/models.yml`.** Each model has its own `settings`, `formals`, `inputs`, `constants`,
   `code_links` and words. A setting shared by two models (`bin_minutes`) has one entry, referenced from the second model.
2. **`CONFIG_MODELS` holds one entry per model** (its tables, call-site files, tolerances), so `models_values()` dispatches
   per model; the asteroid model's values and plots are unchanged, and the slice-1 tests stay green unchanged.
3. **List-passed settings.** `search_one(item, cfg)` and `threshold_table(summary, stars, cfg)` take a whole `cfg` list.
   The registry gains a kind "formal `cfg`, keys read", checked by scanning the function body for `cfg$<key>` (the slice-1
   `via.reads` check, `R/models.R:190-196`, extended). Coverage test: every `cfg$<key>` read by the model's functions is
   classed as a setting with an entry, or as belonging to another model with a reason.
4. **Call sites in `_targets.R`.** The settings reach these functions through `stage_cfg()` and `CONFIG_STAGES`
   (`config.R:594-612`, `R/config_stage.R:19-22`, `_targets.R:75-79`). The test checks each registered key is in the right
   stage list (`CONFIG_STAGES$search` or `$threshold`), instead of a `passed_as` expression.
5. **Code constants that are not one number in one function.** The 99% literal appears in three places; the constant kind
   gains "the same literal at each listed place", and a test fails if one place changes without the others.
6. **Plot builders.** Two generic builders in `R/models_plot.R`: a line-and-points plot against a numeric setting with the
   configured value marked, and a bar or dot count plot; the slice-1 plots are unchanged.

## Gaps the page states, not hides

- `min_binned_points` has no recorded rationale. The entry says what it does and that no plan records why 200; it does
  not invent a reason. An issue is opened for the owner to record one or accept that.
- The comment at `config.R:127-128` (variable flag) types counts that differ from the committed
  `plans/variable_flag_headline.csv` (66 vs 65 flagged). That setting is not in this slice; the plan records it here and the
  build PR fixes the comment by pointing to the table instead of typing the counts (a comment-only edit, no value change).

## Tests (written first; each seen red, the red run recorded in a dated note)

1. Coverage: every `cfg$<key>` read by `search_one`, `prepare_binned`, `normalise_lc`, `trim_edges`, `segment_ids`,
   `bin_lightcurve` and `threshold_table`, and every formal of the scalar functions, is classed. Red: plant a new `cfg$` read
   in a scratch copy.
2. Stage membership: each registered key is in the stage list its function receives. Red: register `seg_gap_days` against
   the threshold stage.
3. Edge-trim worked example reproduces the configured value. Red: a fixture in which the full cover is first reached at a
   different margin; a fixture where it is never reached gives INDETERMINATE.
4. `seg_min_points` lies inside the dropped/kept range. Red: a fixture with the range moved.
5. The 99% constant agrees at all listed places. Red: change one in a scratch copy.
6. Values read, not typed; propagation (change `seg_edge_trim_days` in a scratch config: the page changes everywhere and test
   3 fails, as it must).
7. The slice-1 tests stay green with no edit to them, apart from the move to per-model blocks if a test reads the yml shape
   directly (each such edit listed in the PR).
8. `build_models.R --check` storeless, as in slice 1; `build_quiz.R --check` after any glossary addition.

## Out of scope

- The box search and period grid, and the two vetting rules (later slices).
- Moving the 99% literal into config, or any other change to a function an existing target runs.
- Recomputing the cutoff from light curves.
- Publishing the dashboard (a separate owner decision).

## Merge class

The PR touches `dashboard/` sources: Class C, the owner's "merge".

## Open points for the reviewer

- **R1.** Is this the right boundary for slice 2 (preparation plus cutoff), or should the cutoff go with the search slice?
- **R2.** Is a body scan for `cfg$<key>` a sound coverage check, given `cfg` may also be passed on whole (e.g. `search_one`
  calls `bls_search(..., cfg)`), so keys read further down belong to the next slice?
- **R3.** Per-model blocks in one `models.yml`, or one file per model?
- **R4.** Is registering the 99% literal as a code constant better than moving it into config, given the charter?
- **R5.** Are the two plots honest about their basis (the edge-trim tables come from stage 1c-seg, not the final run)?

## Review

Not yet reviewed. To be cycled with the Fable model, as for plan 0045, before anything is built.

## Dated notes

Nothing above this heading is edited except by a dated revision section. Each note is dated and only appended.

### Revision after review round 1 (2026-12-19)

Round 1 was run by the `plan-reviewer` agent on the Fable model. Verdict: revise. It made three major and eight minor
findings, all accepted below. Where this note and a section above disagree, this note wins.

I checked two claims myself before accepting them:
- `R/vetting.R:124` selects the cutoff by the metric name `"flipped_q99"`.
- `R/other_years.R:190` rescales `seg_min_points` by exposure time.

**F1 (major): the 99% choice is a name, not only a literal.** The registered constant "the cutoff is the 99th percentile"
covers two kinds of place:
- the 0.99 and 0.999 literals in `R/calibrate.R:187-188, 216` and `R/vetting.R:112`;
- every consumer that selects the metric name `flipped_q99`: `R/vetting.R:124`, `R/variable_flag.R:94`,
  `R/flipped_evidence.R:100, 149, 293, 489, 645`, `R/ccd_search.R:294` and `models/models.yml`.

The consumer list is found by a parse-data search, not typed, and the dashboard's JavaScript is searched as text. Test 5
becomes three checks:
- `quantile_label(0.99)` equals the name the consumers select;
- 0.99 and 0.999 are both in `CONFIG$threshold_probs`, so `match()` cannot silently return NA;
- every consumer selects the same name.

Red cases: a scratch copy where one consumer reads `flipped_q95`, and a scratch config without 0.99. Moving the literal into
config stays out of scope (R4), and an issue is opened for a later move.

**F2 (major): "where used" comes from the whole code base.**
- The list is generated from parse data over all of `R/` and `_targets*.R`: every `$<key>` read of a registered key,
  whatever the formal's name (`cfg`, `cfg_search`, `cfg_s`, `base_cfg`, ...).
- Each reader is classed in the registry as this model, another model, or a duplicate preparation (`R/flipped_tail.R:35-40`,
  `R/inspect.R:492-495`), with a reason.
- A reader that is not classed fails test 1. `cfg[[...]]`, `with(cfg, ...)` or reassigning a list gives INDETERMINATE, not
  a pass.
- A list passed on whole (`bls_search(..., cfg)`) is recorded as "passed on to <function>: next slice".
- The `seg_min_points` entry states that `scale_search_cfg()` (`R/other_years.R:190`) rescales it by exposure time for
  other-year sectors, so the configured value is the count at the reference cadence.

Red: plant a read of `seg_gap_days` under a new formal name in a scratch copy.

**F3 (major): the change is additive.**
- The asteroid model keeps its existing top-level `CONFIG_MODELS` keys and its top-level yml blocks, unchanged.
- The new model goes under a new key, `CONFIG_MODELS$models$search_prep`, and a `models:` block in `models/models.yml`.
- The machinery reads the top level as the asteroid model and each entry under `models` as a further model.
- No slice-1 test is edited. A test checks that `dashboard/_models.md`'s asteroid section is byte-identical to the one on
  main. Folding the asteroid model into `models:` is a later, separate change, guarded the same way.
- Test 7 is restated: the slice-1 tests pass unedited.

**F4.** `prepare_lc()` (`R/bin.R:71`) joins test 1's list.

**F5.** The `seg_min_points` range comes from the code's rule, `seg_n >= min_points` (`R/bin.R:38`): it runs from the longest
dropped segment plus one to the shortest kept segment, inclusive. The page and test 4 use those bounds.

**F6.** The build PR fixes the config comments whose typed numbers disagree with their tables, by pointing to the table
instead of typing the count: the 66 and 30.88 at `config.R:127-128`, and "about 5 per star" at `config.R:26`. These are
comment-only edits; no value changes.

**F7.** The gap plot leaves out the first class (gaps within normal cadence spacing). Its count goes in the caption, read
from the table. The configured `seg_gap_days` is marked between the classes whose bounds bracket it, found by parsing the
interval labels with a tested parser. A label the parser cannot read is INDETERMINATE.

**F8.** Each evidence table gets one home for its basis: a field in `CONFIG_MODELS$models$search_prep` naming the stage and
plan, with a reason. The page reads it from there. The page also says these tables are frozen evidence from that stage and
are not rebuilt by the current pipeline. Before writing that, the build confirms it from code by checking that no target
writes them.

**F9.** Test 2 also checks, with the slice-1 call-site walker, that `search_one` receives `cfg_search` (`_targets.R:162`) and
`threshold_table` receives `cfg_threshold` (`_targets.R:193`, `_targets_ccd_search.R:72`). If `test-config-deps.R` already
checks stage membership, the new test reuses it rather than copying it.

**F10.** The `modifyList` cites are `config.R:945` (`CONFIG_CCD_SEARCH`) and `:1069` (`CONFIG_FLIPPED_TAIL`). The 0.99 is on
`R/calibrate.R:187`.

**F11.** Worked example 3 gains a check: the quantile metric names in `ccd_search_main_threshold.csv` equal
`quantile_label(CONFIG$threshold_probs)`. Red: add a probability to a scratch config. The page shows the table's
`source_sha256` as provenance.

**R1 to R5, as answered by the reviewer and accepted:**
- **R1.** The cutoff stays in this slice. The page says the flipped SNR comes from the box search of the next slice.
- **R2.** The scan runs on parse data and covers the whole code base, as in F2.
- **R3.** One file, `models/models.yml`, with per-model blocks.
- **R4.** The 99% choice is registered as a constant, not moved; see F1.
- **R5.** The plots state their stage, that the tables are frozen, and the denominators: the 17 single-event edge signals,
  the 7 of them above the flipped 95th percentile, and the 821 stars. All are read by code and plotted as counts, not
  shares. They also say the evidence was measured before the trim was applied.

### Revision after review round 2 (2026-12-19)

Round 2, also on Fable, passed. It judged F1-F7 and F9-F11 resolved and F8 partly resolved, and it recommends stopping:
what is left needs building. Its four new minor findings are all accepted below. The review ends here. Building waits for
the owner's go-ahead.

**F12: the cutoff's names are built from one label.**
- A consumer is any string constant equal to `paste0("flipped_", quantile_label(0.99))`, or to one of the names derived
  from it. The derived names are `n_real_above_<that>` and `share_real_above_<that>`, used for example at
  `R/ccd_search.R:294` and `R/calibrate.R:195`.
- The check rebuilds every name from `quantile_label(0.99)` and compares it with each consumer's constant.
- The scan covers the non-archived `scripts/` as well as `R/` and `_targets*.R`; for example `scripts/record_ccd_search.R`
  selects `flipped_q99`.
- Red: change one consumer to the q95 name in a scratch copy.

**F13: four reader classes, and scripts scanned.** Each `$<key>` match is classed as one of:
- this model;
- another model;
- a duplicate preparation;
- not a read of the setting (for example `out$bin_minutes`, a data column), with a reason.

The scan covers `R/`, `_targets*.R` and the non-archived `scripts/`. `scripts/archive/` is left out because its scripts are
frozen records and are not run.

**F14: the unchanged-page guard.**
- In the first commit, the rendered HTML block of each asteroid question id is saved, made from a2ef90b, as a committed
  fixture under `tests/testthat/fixtures/`.
- A test compares each block against that fixture, so it can go red on any machine after merge.
- Every word check in `R/models.R` (the typed-number scan, the placeholder check and the FAQ-shaped view) is extended to read
  the `models:` blocks.
- A red test proves the scans reach them: a typed digit in the nested block must fail.
- The top-level `scope` text changes from "one model" to a text that does not count models. That is the only intended change
  to the asteroid words. It is listed in the PR, and its fixture block is updated in a separate, named commit.

**F15: frozen evidence.** The five evidence tables are added to `FROZEN_EVIDENCE` (`config.R:735`), and
`tests/testthat/test-frozen-evidence.R` carries the "no target writes them" check. The page's "frozen evidence" statement
reads that list rather than typing it.

### Build note (2026-12-19)

Built test-first, as the plan says. Each test file was written and run before the code existed, and went red for the reason the plan names. Commands are `nix-shell default.nix --run "Rscript --vanilla scripts/run_tests.R '<regex>'"`.

**Red runs (before `R/models_prep.R` existed).**
- `'models-prep-registry'`: `TOTALS failed=0 error=10 skipped=0 passed=0`. First error `test-models-prep-registry.R:13:3`, `could not find function "models_prep_registry_problems"`, then `could not find function "models_sub"`.
- `'models-prep-(values|plot|page)'`: `TOTALS failed=10 error=17 skipped=0 passed=8`. First error `test-models-prep-page.R:10:3`, `models_typed_numbers` not found, then `models_prep_values`.
- The guard (`test-models-guard.R`, first commit): red when `fixtures/models_asteroid/setting-cap.html` was changed by one character: `TOTALS failed=2 error=0 skipped=0 passed=32`, failing at `test-models-guard.R:18:5` and `:19:5`; restored, `passed=34`.
- Scratch-copy mutations inside the tests (each red for its own reason, then green on the real files): a classed formal removed, a setting removed from the registry, a read of an unregistered key in a scratch `R/search.R`, a reader nobody classed, a rule that matches no reader, a `cfg_search` target built from another stage list, a `0.95` literal in `R/vetting.R`, a `flipped_q95` name in `R/vetting.R` and in the JavaScript, a deleted `threshold_probs` entry, a changed edge margin (check FAIL, and every place the setting appears changes), a missing evidence table (INDETERMINATE and the build stops).

**Green.** `'models-prep-registry'` `failed=0 error=0 passed=121`; `'models-prep-(values|plot)'` `failed=0 error=0`; the whole `models-` group green once the page was rebuilt.

**Deviations, with the reason.**
1. `tests/testthat/helper-models.R` (a slice-1 helper, not a test) gained one line: the scratch project of `models_fix_root()` also copies the files the second model reads (`models_prep_scan_inputs()`), because the slice-1 page tests build the whole page in a scratch folder and the page now holds two models. No slice-1 test file was edited.
2. `tests/testthat/test-models-guard.R` compares the asteroid blocks with the line numbers of `config.R` links normalised (`config.R#L<n>` and `line <n>`). Those lines move whenever `config.R` gains a line above them (this change added about 40), which is not a change of the page; the link tests check each line against `config.R` itself.
3. The line `expect_identical(lengths(regmatches(a, gregexpr("<svg ", ...))), 2L)` of `test-models-page.R` builds the asteroid model alone, so it still holds; but the test that reads the BUILT artifact (skipped when the artifact is absent) counts the SVGs of the whole Models page and fails once the artifact is built here (the page now draws 4). It was not edited (slice-1 tests stay unedited). Proposed one-line fix for the owner: expect the count from the number of plots in the values, not a literal 2.
4. `models_parse_cache` (content-keyed) was added to `R/models_prep.R`: the scans visit the same files many times and the registry tests build scratch copies; without it `'models-prep-registry'` took over 25 minutes.
5. `R/models.R` was refactored without changing the first model's output (`models_home_scalars`, `models_article`, `models_read_csv` extracted; `models_fragment` and `models_page_text` take an `extra` argument; `link: false` on a home). `R/faq.R` and every function a target runs are unchanged.

**Cross-checks.** The 99% cutoff is found as the literal written in `R/calibrate.R` (`threshold_table`, `threshold_by_camera`) and `R/vetting.R`, and by name in every consumer (`flipped_q99`, `n_real_above_flipped_q99`, `share_real_above_flipped_q99`, `n_real_above_global_q99`). Two other files hold a `0.99` that is a different quantity (`R/flag_analysis.R`, `scripts/confirm_twopass.R`); they are registered as other literals with their reason in `models/models.yml`, so the scan does not call them a failure and does not miss a new one.

**Open item.** `min_binned_points` has no recorded reason: [#77](https://github.com/JohnGavin/tess-transit-search/issues/77). The page says so.

**Verification run (same day, after the build).**
- `run_tests.R --all` on the code before the last two commits: `TOTALS failed=0 error=1 skipped=11 passed=21474`. The one error is `test-forecast-history.R:256:3`, a scratch `git commit` that fails in this environment (it also failed in the first full run, before the second model's tests passed); it is outside this change. After that run, two further commits changed only the page's table heads and `glossary/label_allow.json`; the groups `models-|glossary|label|dashboard-artifact|dashboard-checks` were re-run: `TOTALS failed=1 error=0 skipped=1 passed=1875`. The one failure is `test-models-page.R:174` (see deviation 3): once the artifact is built here, the slice-1 test expects 2 SVGs and the page now draws 4. It was not edited. Proposed one-line fix for the owner: count the plots in the values instead of a literal 2.
- `scripts/build_models.R --check`: `dashboard/_models.md is up to date` (exit 0). `scripts/build_quiz.R --check`: `quiz/quiz.json and dashboard/_quiz.md are up to date` (exit 0).
- Site (`scripts/build_dashboard.R --no-log`): `build checks passed: 12 pages, 2074633 bytes rendered`, contrast audit `11 file(s) checked, 0 with violations` (built before the table-head change; the artifact was rebuilt after it).
- Artifact (`build_dashboard_artifact.R --no-hub --no-log --stage <main checkout>/data/hf_stage --forecast-db <main checkout>/data/astro.duckdb`): `artifact built and checked: 51 files, 42.2 MB`. Nothing was published.
- Browser check (`node scripts/check_artifact_browser.mjs`, final build): 150 rows PASS, 1 FAIL. All ten Models rows PASS (4 SVG, 69 table rows, 23 glossary terms, no console error, no sideways scroll at 400 px at either text size, every label linked or allowed, contrast 6.19 against 3 needed in both themes). The FAIL is `page draws from the snapshot quiz`, present since the quiz PR and the same as in slice 1; not caused by this change. The first run of this check found a real problem, nine table heads that were neither glossary links nor on `glossary/label_allow.json`; they were added with a reason each, and the header with a typed number ("Stars with 4 segments") was reworded.
- `check_dark_contrast.sh file://.../dashboard/_site/models.html`: exit 0, `Inline LIGHT-coloured backgrounds: none found`. As in slice 1 this static scan cannot see SVG colours (INDETERMINATE for SVG); those are covered by `models_svg_problems()` and the browser check's computed contrast.
- `r_code_check.sh R/`: the two `r-no-suppress-warnings-as-numeric` errors it reported: one in `R/models_prep.R` was fixed; the other is in `R/prereg_zip.R`, not touched here. Warnings are `stop()` uses in other files.
