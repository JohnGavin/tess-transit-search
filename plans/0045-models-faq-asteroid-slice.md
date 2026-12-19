# 0045: the expanded FAQ, first slice: the asteroid check of plan 0022 (GitHub #73)

Written before any code (2026-12-18), from the owner's request in #73 and the session of that date ("write and review a plan
for the first slice of the expanded FAQ"). A plan only: nothing was built, run or fetched to write it. Every file and line
cited was read on 2026-12-18 in the main checkout at origin/main 9b8b2d3 (v0.1.17).

**Charter limit, unchanged.** The page explains settings and models already used. It adds no analysis of TIC 4206066, runs
no gate, fetches nothing and changes no setting's value.

## What this slice is for

#73 asks for an FAQ in which every major setting of every model has an entry (what it does, the equation it enters, why it
has its value, which way results move, where it is used), and every model is explained in words, equations and plots from
the real analysis. The first slice does this for one model, the asteroid brightness limit of plan 0022 (Amendment 2,
`R/asteroid_limit.R`), so the owner can judge the shape before the rest is written. The questions #73 leaves open are
decided below for this slice, each with its reason; the decisions are meant to carry over to later slices.

## Decisions on the open questions of #73

1. **One page or several.** A new sibling page, **Models**, next to the FAQ (same build path as `faq.qmd`), holding one
   section per model and, inside it, one entry per setting. The existing FAQ answers questions about the data; a model page
   grows by model, and the two would otherwise compete for one page's length. Later slices add a section each; a shared
   index of settings is the page's own table of contents, generated, not a second page. (A standalone vignette stays a
   later option: the generated HTML block can be reused.)
2. **First slice.** The asteroid limit model only: the equation `V_lim = T_star - 2.5 log10(S * sigma / sqrt(n_in)) +
   (V - T)`, capped, and its matching rule (aperture, margin band). Seven settings (listed below).
3. **Where the words live, kept in step with `config.R`.** The words go in a new `models/models.yml` (same conventions as
   `faq/faq.yml`: no typed digit, `{{key}}` placeholders, glossary links on first use, `sources:`). Each setting entry names
   its **config path** (for example `CONFIG_FLIPPED_TAIL$ft_service$v_minus_t`); its value is read from that path by code,
   never typed. The waiver comments in `config.R` stay where they are, as the record of the decision (who, when, which
   issue); the entry does not copy them: it states the reasoning in reader's words and links the decision record (the
   `config.R` line, via a `#L<n>` link generated from the path, and the issue). Two texts with different jobs, no number in
   either that is not read from its home.

## The model and its settings (from the code, 2026-12-18)

The limit is computed in `ab_limit_vmag()` (`R/asteroid_limit.R:36-46`), per object in `ab_object_limits()` (`:51-56`) and
matched in `ab_window_match()` (`:60-64`). The settings reach it from `CONFIG_FLIPPED_TAIL` (`config.R:1038-1201`) through the
calls in `R/flipped_evidence.R` (lines 86, 88, 107, 215, 320, 322, 547) and the band rule at `:332`.

| Setting | Home | Enters | Moves results how |
|---|---|---|---|
| `S`, the SNR the event must reach | `plans/ccd_search_main_threshold.csv` (main's flipped_q99), read by `ft_files$thr_main` | `- 2.5 log10(S ...)` | larger S, brighter (smaller) limit, fewer objects count |
| `v_minus_t` | `ft_service$v_minus_t` (`config.R:1098`, waiver `:1084-1097`) | `+ (V - T)` | larger, fainter limit, more objects count |
| `vmag_cap` | `ft_service$vmag_cap` (`:1099`) | `pmin(v, cap)` | the faintest the services list; binds only when the limit would be fainter |
| `pixel_arcsec` x `aperture_pixels` = aperture radius `R` | `:1081-1082` (pixel_arcsec is a MANUAL waiver) | crossing time `2R / rate`, so `n_in`; and the cone match | larger R, longer crossing, more points, fainter limit, and a wider match |
| `bin_minutes` | `CONFIG_CCD_SEARCH$bin_minutes` | `n_in = crossing days / bin width` | the bin width converts time in the aperture to points |
| `margin_mag` | `ft_service$margin_mag` (`:1100`) | Amendment 3's H8a band `V_lim < V <= V_lim + margin` (`flipped_evidence.R:332`) | wider band, more near-miss objects examined |
| `sigma`, `T_star` | per star, from data (`flipped_tail_a2_stars.csv`) | the equation | inputs, not settings: described in the model section, no setting entry |

**Which settings count as "major" (the rule #73 asks for, made testable).** A setting is major for a model when it is
passed, from configuration or from a configured file, into that model's own functions. For this model: every `svc$<name>`,
`bin_minutes`, `radius` and `snr` argument of a call to `ab_limit_vmag`, `ab_object_limits`, `ab_window_match` or of the band
rule, in `R/flipped_evidence.R` and `R/flipped_poor_orbit.R`. A test derives this list from the code (parse, walk the calls)
and fails when a derived setting has no entry, or an entry names a setting the code no longer passes. The list is derived,
not typed, so it cannot drift from the code. Settings a model only uses for bookkeeping (URLs, timeouts, user agent, retry
waits) are not passed into the model functions and so are not major by this rule.

## Each entry (setting) holds

1. What it does, in words (the #73 worked example for `v_minus_t` is the model).
2. The equation it enters, shown once per model, with the setting's symbol highlighted, and a `#L<n>` link to the line of
   `R/asteroid_limit.R` that computes it (generated from a small registry `model_code_links()`, the `mermaid-click-anchors`
   pattern; a test fails on a link without `#L` or past the file's end).
3. Why it has its value: the value (read from config), then the reasoning in words, then the decision record (config line
   and issue/plan links). For a waiver setting, the page says it is a waiver and links it.
4. Sensitivity: the direction of change in words, and, where the committed tables allow it without new analysis, a number
   (below).
5. Where it is used: the functions and amendments that read it (from the same code walk as the coverage test).

## The model section holds

1. The model in words: what a passing asteroid does to a light curve, why a faint one cannot make a strong event, why the
   limit is a bound (all the light in the aperture for the whole crossing).
2. The equations, from the derivation of plan 0022 (`0022-flipped-tail.md:481-492`), each symbol linked to its setting entry
   or described as an input.
3. A worked example computed by code: one real `TOP` window from `flipped_tail_a2_windows.csv`, its `tessmag`, `sigma` and
   duration, plugged through `ab_limit_vmag()` with the configured settings, step by step, ending at the stored
   `best_v_lim`; the test checks the recomputed value equals the stored one (a cross-check of the table against today's code
   and settings, and the "formulas link to code-computed worked examples" convention).
4. Two plots from committed tables, each with a question-framed caption of at least three sentences (`visualization`):
   - **"Is every counted asteroid at or brighter than its limit?"** A dot plot of `best_vmag` against `best_v_lim` for the
     hit windows of `flipped_tail_a2_windows.csv`, by condition (`TOP`, `CTRL`, `SHIFT` in the table; plan 0022 calls them TOP2, CTRL2 and SHIFT2), with the line V = V_lim. Cross-check
     stated in the caption and asserted by a test: no hit lies on the faint side of the line. Axis ranges from the data.
   - **"How much room does each hit have?"** The margin `best_v_lim - best_vmag` per hit window, sorted (Cleveland dot plot),
     with a reference line at the value of `v_minus_t`: a hit whose margin is smaller than a given drop in `v_minus_t` would be
     lost if `v_minus_t` were lowered by that much. This is the sensitivity number for `v_minus_t` and for `S` (a change of S
     by a factor k moves every limit by `2.5 log10 k`). **Limit stated on the page:** the table holds only each window's best
     object, so the plot shows which hits would be lost by a lower value, not which new ones a higher value would add (the
     other objects in the cone are in the gitignored ephemeris cache, which this slice does not read).
5. Where the model's result is stated (plan 0022's conclusion block) and the one number it carries (51 of 99 explained),
   read from `flipped_tail_conclusion.csv`, never typed.

## How it is built (the FAQ's path, reused)

Plan 0033 found that the artifact reads only the raw-HTML blocks of a page, so a page that R renders at build time is
invisible to it. The Models page therefore follows the FAQ exactly:

```
config.R (CONFIG_FLIPPED_TAIL) + committed plans/flipped_tail_*.csv
   └─► targets (models_*) ─► models/values.json (committed) ─┐
models/models.yml (words, {{key}}, {{plot:..}}) ─────────────┴─► scripts/build_models.R ─► dashboard/_models.md ─► models.qmd
                                                                                          (site: quarto; artifact: qmd_expand)
```

- **Targets.** New `models_*` targets in `_targets.R` read the committed CSVs as `format = "file"` targets and a new
  `cfg_models` target holding only the `ft_service` keys the coverage rule finds, plus `bin_minutes`. Open point for review
  (R1 below): whether `cfg_models` may read `CONFIG_FLIPPED_TAIL` from the main pipeline, or whether the values should be
  written by the flipped-tail project (`_targets_flipped_tail.R`) and read as a committed file. Recommendation: read the
  committed CSVs plus a cfg target in the main pipeline; the flipped-tail store is not needed, nothing there reruns.
- **Plots are inline SVG written by R code** (`R/models_plot.R`, base string building, no new package), placed inside the
  raw-HTML block, so both builds carry the same figure by construction and no image file has to be copied into either
  build. Colours from the dashboard's CSS variables (`currentColor` and the existing palette variables), so dark mode works;
  the contrast gate runs on the rendered page. Each SVG has `<title>`, `role="img"` and alt text generated from the same data
  (no typed number). Considered and not chosen: `ragg` PNG (in `default.R`, but a binary file per plot and a copy step in two
  builds); a JS chart (a new chart module and a data file in both builds, more machinery than two static plots need);
  ggplot2 (not in `default.R`; adding a package is a `default.R` change, an owner "merge").
- **New placeholders.** `{{plot:<name>}}` alone in its paragraph, rendered from `values.json$plots$<name>` (points, axes,
  caption keys). `{{setting:<path>}}` renders a setting's value with its unit. `{{code:<name>}}` renders a `#L<n>` link from
  `model_code_links()`. The renderer reuses `faq_answer_blocks()` and the table and list renderers of `R/faq.R`; new kinds
  are added there or in `R/models.R` (decided at build time by which keeps `R/faq.R` smaller), with no change to how the FAQ
  renders.
- **Dashboard wiring.** `DASHBOARD_STATIC_PAGES` (`R/dashboard_artifact.R:64`) gains `models = "models.qmd"`; one nav pill in
  `dashboard/_nav.html`, after FAQ; `artifact_problems()` exempts `models` by name with a reason as it does `faq`;
  `scripts/check_artifact_browser.mjs` and `dashboard/tests/artifact.test.mjs` page lists gain the page; a row in
  `plans/artifact_browser_check.csv`.
- **Glossary.** Terms the page uses and the glossary lacks are added to `glossary/terms.yml` by its own rules (expected:
  minor planet / asteroid, ephemeris, aperture, magnitude, colour index, signal-to-noise ratio if missing; the term scan lists
  the real set).

## Tests (written first; each seen red, the red run recorded in the dated note)

1. **Coverage of major settings.** The code walk finds exactly the settings passed into the model's functions; every one has
   an entry; an entry for a setting no longer passed fails. Red: delete the `margin_mag` entry; add an entry for a made-up
   setting; a stub walker that returns a fixed list (fails when a new `svc$` argument is planted in a scratch copy).
2. **Values read, not typed.** Each `{{setting:..}}` resolves through the config path; changing `v_minus_t` in a scratch copy
   of the config changes the rendered page in every place it appears and nowhere is the old value left (the propagation test
   of `dynamic-prose-values`). Red: a typed `0.7` in `models.yml` fails the digit scan (the FAQ's test 9, applied).
3. **Worked example reproduces the stored limit.** Recomputed `V_lim` for the chosen window equals `best_v_lim` within a
   stated tolerance. Red: the example computed without `v_minus_t`, or with `S` from the secondary threshold, fails. The
   window is chosen by a rule (the first `TOP` hit by rank), not by hand.
4. **Plot cross-check.** No hit in the table is fainter than its limit (a test on the data, and the caption's claim is
   generated from the same test result, PASS / FAIL / INDETERMINATE when the table is missing or has no hit). Red: a fixture
   with one planted hit fainter than its limit FAILs; an empty table is INDETERMINATE, not PASS.
5. **SVG is generated, accessible and theme-safe.** Each plot has `<title>`, `role="img"`, alt text with no typed number,
   no hard-coded colour outside the allowed variables, axis ranges from the data (no literal limits). Red: a literal colour;
   a missing title.
6. **Code links.** Every generated link has `#L<n>` within the file's length and lands on a line containing the named
   function. Red: a link to a line past the end; a link whose line no longer holds the function after a planted edit.
7. **Glossary links, typed numbers, placeholders, staleness, both builds.** The FAQ's tests 8, 9, 10, 12 and 13 applied to
   `models.yml` / `models/values.json` / `_models.md`, reusing their functions (not copies of them).
8. **Nothing else outdated.** The FAQ's test 15 gate: after the `models_*` and `cfg_models` additions, `tar_outdated()` minus a
   baseline taken first holds only the new targets. Red case as in plan 0033.

## Order of work

1. Tests 1 to 6 red; `R/models.R`, `R/models_plot.R`, the code walk and `model_code_links()`.
2. `cfg_models` and `models_*` targets; baseline and gate (plan 0033's step 2: clone of main's store with `cp -cRp`, after
   `du -sh` and `git check-ignore`; stop INDETERMINATE and ask if anything outside the new targets is outdated); `tar_make`
   of the new targets only; write `models/values.json`.
3. `models/models.yml` for the model section and the seven entries; tests 2 and 7; glossary terms.
4. `scripts/build_models.R --check` (exit 0 / 1 / 3 as `build_faq.R`), `models.qmd`, nav pill, static-page wiring.
5. Build both dashboards; browser check on both, contrast gate; record build seconds and bytes in `plans/run_log.csv` and the
   two-builds cost report.

## Out of scope

- Any other model (the BLS search, calibration, the forecast, the EB vetting). Each is a later slice with its own plan or a
  dated amendment to this one, once the owner has seen this page.
- Changing any setting's value, any waiver, or plan 0022's recorded results.
- Reading the ephemeris caches (so no sensitivity in the "more objects" direction; stated on the page).
- A standalone vignette.
- Phone-width layout.

## Merge class

The PR touches `dashboard/` sources (a live public surface), so it is **Class C**: it needs the owner's "merge" even when
green. It does not touch `default.R`, `default.nix` or `.github/workflows/`.

## Open points for the reviewer

- **R1.** Main pipeline reads `CONFIG_FLIPPED_TAIL` through a new `cfg_models`, versus the flipped-tail project writing a
  committed values file. Which keeps one home per value and the fewest moving parts?
- **R2.** Is the "major setting" rule (passed into the model's functions) right, and is a parse-based code walk robust enough,
  or should the model functions declare their settings in a small registry the test checks against the calls?
- **R3.** Inline SVG from R string building versus `ragg` PNG: is the accessibility and dark-mode claim for inline SVG sound
  in both builds (the artifact rewrites ids and links; does it touch SVG)?
- **R4.** Is a separate Models page right, or should the slice be a section of the FAQ page to avoid a second static page?
- **R5.** Is the "how much room" plot an honest sensitivity display given that only the best object per window is stored?

## Done when

- Tests 1 to 8 seen red and green; existing tests green; `parse("_targets.R")` succeeds.
- The Models page in both builds shows the asteroid limit model (words, equations, worked example, two plots with captions)
  and seven setting entries, every value read from its home; the browser check and the contrast gate pass on both.
- A dated note records the red runs, the gate's baseline and set difference, the cross-check outcome and the build cost.

## Review

Not yet reviewed. The owner asked (2026-12-18) for this plan to be cycled with the Fable model once it is available
(2026-12-19), before anything is built.

## Dated notes

Nothing above this heading is edited except by a dated revision section. Each note is dated and only appended.

### Revision after review round 1 (2026-12-19)

Round 1 was run by the `plan-reviewer` agent on the Fable model (2026-12-19). Verdict: revise; three major findings, seven
minor, no blocker. The "Review" section above ("Not yet reviewed") is superseded by this note. Where this note and a section
above disagree, this note wins. I checked two claims myself before accepting them: `bin_minutes` has its home at
`config.R:22` (`CONFIG`), and `ab_object_limits()` computes `n_in` through `ab_event_points(rate, box_days, bin_minutes,
radius)` (`R/asteroid_limit.R:27-31, 54`), so the stored limit depends on each object's own rate.

**F1 (major, accepted): the worked example and the limit have two branches.** `n_in = min(crossing time 2R / rate, box
length) / bin width`. The windows table has no rate column, so only the box-limited branch can be recomputed from it; the
reviewer's recompute matched 40 of 54 hits and missed 14 `TOP` hits by up to 0.35 mag. Changes to "The model section holds":
- Item 2 states both branches in words and equations.
- Item 3: the worked example is the first `TOP` hit by rank **whose stored limit equals the box-limited recompute**; the page
  names the branch. The number of crossing-limited hits (stored limit differs from the recompute) is counted by code and
  shown, never typed. The page says the crossing-limited branch, and with it the aperture's effect on `n_in`, cannot be
  worked from this table; adding a rate column is a change to plan 0022's outputs and is out of scope.
- Test 3 becomes: the chosen window reproduces its stored limit within a stated tolerance, and the chosen window is
  box-limited. Red: a fixture whose first `TOP` hit is crossing-limited must select the next box-limited one, and a fixture
  with none must give INDETERMINATE, not a pass.

**F2 (major, accepted) and R2: a declared registry replaces the code walk.** Each setting entry in `models/models.yml`
declares its config path and the function and formal argument it feeds. A `formals:` block classes every formal argument
of `ab_crossing_days`, `ab_event_points`, `ab_limit_vmag`, `ab_object_limits` and `ab_window_match` as setting, data input
or derived, each with a one-line reason. The band rule is not a function, so its settings are registered against the call
site instead.
- Test 1 becomes: every formal of those functions is classed (read with `formals()`, so a new argument fails it); every
  setting-class formal has an entry; every registered config path exists in config; and every registered path is passed at
  a call site in `R/flipped_evidence.R` or `R/flipped_poor_orbit.R` (including through `ft_aperture_radius()`,
  `R/flipped_params.R:7-9`). Red: a planted extra formal in a scratch copy; a deleted `margin_mag` entry; a registered path
  that does not exist.
- Decisions on the settings the old rule left unclear:
  - The secondary S values (`thr_ccd` flipped_q99, `flipped_evidence.R:150, 170`; `a2$snr_tail`, `:116, 171`) go in the
    S entry, which names all three values the code passes and says which one decides the conclusion. They are secondary
    rows, not separate entries.
  - `svc$no_rates_radius_arcsec` (`:89, 323`) gets its own entry: it is the match radius for objects without rates, so it
    changes which objects count.
  - `bars$float_tol` (`:332`) is classed as a numerical tolerance, not a model setting, with that reason.
- The "seven entries" count above is dropped. The count is whatever the registry holds; the page and the "Done when" list
  read it from there.

**F3 (major, accepted) and R1: no committed values file.** Every input of this page is committed (`config.R`,
`models/models.yml`, the `plans/flipped_tail_*.csv` tables), so a pure function `models_values(config, paths)` computes the
values. `scripts/build_models.R` and the tests call it directly.
- There is no `models/values.json` and no `cfg_models` target. One target, `models_md` (`format = "file"`), calls the same
  build function, so `tar_make()` rebuilds the page when an input changes.
- `scripts/build_models.R --check` rebuilds `dashboard/_models.md` from the inputs without a targets store and fails (exit 1)
  when the committed file differs. A `config.R` edit without a rebuild is therefore caught by a storeless test. Red: change
  `v_minus_t` in a scratch copy of the config and leave `_models.md` as it was.
- The flipped-tail project writes nothing new (a third copy, rejected).

**F10 (accepted in part).** The registry and the storeless path remove the code walker, the values file and the store
clone. Test 8 (the `tar_outdated` gate) is replaced by a diff check: the PR may not edit `R/faq.R` or any function an
existing target uses. New placeholder kinds live in `R/models.R`. If the build finds it must edit `R/faq.R`, plan 0033's
baseline and gate return for that step. The three placeholder kinds stay; each is needed.

**F4 (minor, accepted).** The `ab_limit_vmag` call is at `flipped_evidence.R:214`. `bin_minutes` lives at `config.R:22`
(`CONFIG`, inherited through `modifyList`). The `#L<n>` link to a config line comes from
`getParseData(parse("config.R", keep.source = TRUE))`: it finds the argument named by the last element of the path, nested
in the list the earlier elements name. Test 6 adds: the linked line holds `<key> =`. Red: a line inserted above it in a
scratch copy, with the link not rebuilt.

**F5 (minor, accepted).** The `margin_mag` entry states both uses: the allowance of Amendment 1's magnitude rule, and
Amendment 3's H8a band. It also says the Amendment 2 hit rule uses no margin.

**F6 (minor, accepted).** The wiring step adds `models` to `ARTIFACT_NUMBER_EXEMPT_PAGES` (`R/dashboard_artifact.R:70`),
because inline SVG coordinates are digits, and to the page list in `artifact_problems()` (`:773`).

**F7 (minor, accepted).** "No hit is fainter than its limit" is true by construction (the best object comes from the hit
rows, `flipped_evidence.R:172-173`). The caption says so, and test 4 is described as a table-integrity check. A check with
content is added: the number of `TOP` hits in the windows table equals the "explained" count in
`flipped_tail_conclusion.csv`, both read by code. Red: a fixture with one hit row removed.

**F8 (minor, accepted).** The page shows, computed by code: hits per condition; the number of hit limits at the cap; and the
number of hits whose margin is below the value of `v_minus_t`. The claim "a change of S by a factor k moves every limit by
2.5 log10 k" is shown only when the computed cap count is zero, and otherwise is replaced by a stated exception.

**F9 (minor, accepted; the contrast part is still unverified).** Each SVG gets `role="img"`, a `<title>` and a `<desc>`,
joined by `aria-labelledby`. SVG has no alt attribute, so the earlier wording is withdrawn. The plots sit inside the existing
`.plot-host` element so the existing `.plot-host svg` styles (`dashboard.css:337, 444`) give the theme colours. SVG ids
carry a `models-` prefix. Test 5 adds: plant a low-contrast stroke in a scratch build and check whether the contrast gate goes
red. If it does not, the result is recorded as INDETERMINATE for SVG, and the colour-token check of test 5 is the guard.

**R3 (accepted).** `artifact_rewrite_page()` (`R/dashboard_artifact.R:407-418`) rewrites only page links, the glossary link
and the `tabs` and `chips` ids, so it leaves SVG alone. Inline SVG stays.

**R4 (accepted).** A sibling Models page stays.

**R5 (accepted).** The "room" plot carries three statements, each computed: it shows losses only; the shift is exact only
because no stored limit is capped (from F8); and each limit is the best object's own, with the crossing-limited count from
F1, so it cannot show the effect of a change in aperture or bin width. It is offered as the sensitivity display for
`v_minus_t` and S only.

Order of work, revised: (1) tests 1 to 7 red, `R/models.R`, `R/models_plot.R`, `models_values()` and the registry;
(2) `models/models.yml` and glossary terms; (3) `scripts/build_models.R --check`, the `models_md` target, `models.qmd`, the
nav pill and the static-page wiring (with F6); (4) build both dashboards, run the browser check and the contrast gate, and
record build seconds and bytes.

### Revision after review round 2 (2026-12-19)

Round 2 was also run on Fable. Verdict: pass, with a recommendation to stop reviewing because what remains can only be
settled by building. It judged F1 to F9 and R1 to R5 resolved and F10 partly resolved, and it raised four new minor
findings. All four are accepted below. Review ends here. Building waits for the owner's go-ahead.

**F11: the registry allows three more shapes.**
- A home may be a file plus a metric. S's home is `flipped_q99` in the file named by `ft_files$thr_main`. The test checks
  that the file exists and holds the metric.
- One formal may map to several paths. `radius` maps to `pixel_arcsec` and `aperture_pixels`, through
  `ft_aperture_radius()`.
- Any setting may be registered against a call site rather than a formal. This covers `no_rates_radius_arcsec`, which
  feeds `jpl_window_match` (`flipped_evidence.R:89, 323`), and `margin_mag`, which feeds `fu_faint_flag` (`:333`).
  `fu_faint_flag` and `jpl_window_match` join the list of functions whose formals test 1 classes.

**F12: inherited keys.** The home of `bin_minutes` is registered as `CONFIG$bin_minutes` (`config.R:22`). A test checks it is
identical to `CONFIG_FLIPPED_TAIL$bin_minutes`, the value the model reads. The `getParseData` lookup walks parent
expressions, including `utils::modifyList(base, list(...))`, rather than assuming a top-level `list(` call. Test 6 adds a red
case for this: a key that exists only through inheritance must resolve to its written home.

**F13: glossary additions and the quiz.** After the glossary step, run `scripts/build_quiz.R --check`. If it fails, plan
0033's store clone and `tar_outdated` gate return for that step, exactly as allowed above for `R/faq.R`.

**F14: the `models_md` target.**
- `models/models.yml` and the CSVs it reads are declared as upstream `format = "file"` targets. The glossary file already is
  one (`quiz_glossary_in`, `_targets.R:1202`).
- The config values enter the target's command through `models_values(config, paths)`, so targets tracks them.
- A test checks that `tar_manifest()` lists those inputs as dependencies of `models_md`.
- `--check` stays the storeless guard.

**Done when (supersedes the list above):**
- Tests 1 to 7, as revised in these notes, have each been seen red and then green, and the existing tests are green.
- `parse("_targets.R")` succeeds.
- `scripts/build_models.R --check` and `scripts/build_quiz.R --check` exit 0.
- The Models page in both builds shows the model's words, its equations with both branches, the worked example (with its
  branch named), and the two plots with their computed statements and captions. It has one entry per registered setting.
- The browser check passes on both builds. The contrast gate either passes, or is recorded as INDETERMINATE for SVG (F9).
- A dated note records the red runs, the cross-check outcomes and the build cost.
