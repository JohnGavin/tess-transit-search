# 0052: what is left of GitHub #9 (output hierarchy and dashboard): re-time the Star page, a star-across-sectors page, the deferred pages and components, and how to close the issue

Written 2026-12-25, before any code. A plan only: nothing was built, run, fetched, uploaded or published to write it. Files
were read at origin/main 65f9752 (`VERSION` 0.1.31). Plan 0049 (sector scale) and plan 0050 (FAQ) are on main; plan 0051 is on
another open branch, so this is 0052. Predictions and decision rules below are not edited afterwards; results go in a
separate commit under "Results".

Terms used. A sector is one pointing of the TESS space telescope (Transiting Exoplanet Survey Satellite), about 27 days. A
cadence is one time sample of a light curve (a star's brightness against time). A TIC number names a star in the TESS Input
Catalog. HF is Hugging Face, where the derived tables are hosted. Parquet is a column-oriented file format and DuckDB is the
engine that queries it; `duckdb-wasm` is DuckDB compiled to run inside a browser. A cold load is a page load with an empty
browser cache. SNR is signal-to-noise ratio. The noise cutoff is the SNR that noise alone reaches in 1 of 100 flipped light
curves (plan 0021). An interval for a median here is the range between two ordered runs that holds the true median with a
stated probability, with no assumption about the shape of the times. Each technical term on a dashboard page links to its
entry in `dashboard/glossary.json`.

## Question

Issue 9 (title "Output hierarchy and dashboard") set an order of work: (1) a one-star read under 2 s in the browser, (2) an
audit of every template component, (3) build. A page per hierarchy level was the goal. This plan fixes, before any code:
what is done and what is not, how the Star page is re-timed and judged, whether a star-across-sectors page can exist,
which of the deferred pages and components are built, and what closes the issue.

## Premise check (done before writing)

- `git log --all --oneline --grep "#9"`, `git ls-tree` of every remote branch for `plans/005*`: no plan for the remaining
  items; plan 0051 (Models, slice 4) is unrelated. Verdict: **OPEN**.
- The read-only review of 2026-12-24 was re-checked item by item below. One of its claims differs from what the code shows
  (the Sector page; see the status table), and plan 0008 has three contradictions, not two.

## 1. Status of issue 9

### The three ordered items

| Item | Status | What shows it |
|---|---|---|
| (1) One-star read under 2 s in the browser | PARTLY | The data read passes: one-star blob read 0.49 to 0.61 s cold (plan 0041, Step 1, row "duckdb `hf://` query time"; `plans/browser_read_timing.csv`). The page passes on one build only: 2026-12-13, 3 cold loads each, medians Sector 1414, Star 1900, Signal 1431 ms against limits 5000, 2000, 2000 (`plans/run_log.csv`, stage `dashboard`, steps `page:*`, rows 1187 to 1195; plan 0041 "Results"). Star runs were 2154, 1900 and 1480 ms: one over the limit, 100 ms of margin at the median. Nine commits touched `dashboard/` after that run (`git log --since=2026-12-13 -- dashboard`: a2ef90b, 0a75f33, 3f174e2, d64253f, de7a75f, cf8f3a3, dfabd23, f2adc02, af7c4b7), so the recorded source hash `c6d2b71adc2c...` (last column of those rows) should no longer equal the hash of the sources now: the freshness check `scripts/check_dashboard_timing_fresh.R` is expected to say STALE (exit 1). That is TO BE CONFIRMED by running it; it was not run for this plan. No decision closing the item is recorded in `CHANGELOG.md` (2026-12-13 entry) or in plan 0041. |
| (2) Audit every template component | DONE, with contradictions | `plans/0008-dashboard.md`, lines 19 to 54 (status of every component) and 84 to 121 (verdict of every component). Three rows disagree between those two tables; see "Plan 0008 contradictions" below. |
| (3) Build | PARTLY | See the hierarchy table. |

### The hierarchy (issue 9, five levels)

| Level (issue 9 wording) | Status | What shows it |
|---|---|---|
| Cadence (one flux measurement) | PARTLY: a chart, no page | Chart `star_lightcurve` (`dashboard/catalogue.csv`, line 4) on the Star page. It draws detrended flux only; flagged cadences are already removed (`dashboard/lib/charts-star.js`, caption, line 33). The hosted cadence table holds only rows with quality flag 0 (`R/hf_stage.R`, column text at line 306). Raw flux and quality flags, which the issue lists for this level, are not hosted. |
| Transit event (one dip) | PARTLY: charts, no page | `signal_events` (`catalogue.csv`, line 10) and `control_events` (line 15): time, depth, points in transit, per-event SNR. Duration and odd/even depths sit on the Signal page (lines 7 to 9). Dip shape (U against V) is shown nowhere and no hosted table holds it. |
| Signal (events sharing a period) | DONE | `dashboard/signal.qmd`; charts `signal_folded`, `signal_odd_even`, `signal_snr`, `signal_events` (`catalogue.csv`, lines 7 to 10). |
| Star x sector (one light curve) | DONE | `dashboard/star.qmd`; charts `star_lightcurve`, `star_folded`, `star_signals` (lines 4 to 6). |
| Star across sectors | NOT DONE | No page, no chart, no catalogue row. The hosted dataset is one sector: `HF_REPO` is `JohnGavin/tess-qlp-s0098-prototype` (`dashboard/lib/dash.js`, line 22) and `config.R` line 6 sets `sector = 98L`. Plan 0041 (line 43) says the same. |
| Sector across stars | PARTLY | The Sector page (`dashboard/index.qmd`; charts `sector_stars_table`, `sector_snr_dots`, `catalogue.csv`, lines 2 and 3). It reads the hosted 1,000-star sample (`plans/control_isolation.csv`, row `stars`, 1,000 rows), not a detector and not the sector. The 2026-12-24 review said "one detector only"; the dashboard code reads no detector or shard table (a search of `dashboard/lib` and the pages for `ccd`, `detector`, `shard`, `star_index` finds only prose on the Models page). The whole-sector view waits on the run of plan 0049 (its "Done when", item 4). |

Pages that exist beyond the five levels: Positive control, Predictions, Calibration, FAQ, Models, Quiz, Glossary, Details
(`dashboard/_nav.html`). They are not part of the issue's hierarchy and are not touched by this plan.

### Plan 0008 contradictions, resolved by reading the code

| Component | Status table says | Verdict table says | What the code shows | Resolution |
|---|---|---|---|---|
| Tippy tooltips | line 44: "built, partly; native browser tooltips; Quarto's Tippy deferred" | line 111: "use, Quarto's bundled Tippy" | No Tippy anywhere under `dashboard/` (searched `.html`, `.qmd`, `.md`, `.js`, `.css`, `.yml`, `.json`). Native `title` hints are used (`dashboard/lib/charts-sector.js`, lines 48 and 49) and the project's own popup `dashboard/lib/glossary-popups.js` (loaded by `dashboard/_foot.html`, line 2) shows a term's definition on hover, keyboard focus and touch. | Tippy is NOT in use. The purpose ("definitions of terms on hover") is met by `glossary-popups.js`. The status table is right. |
| Nomenclature check (one word per concept) | line 48: deferred | line 115: "use" | No test or script checks one word per concept. The nearest are `scripts/check_glossary_links.R` (technical labels are glossary links) and `tests/testthat/test-unit-wording.R` (unit words). | NOT in use. The status table is right. |
| Mermaid diagrams | line 46: deferred | line 113: "use" | No Mermaid anywhere under `dashboard/` (same search). The Details page uses a key-value list. | NOT in use. The status table is right. |
| Quality-bit badges | line 49: "built, partly; quality-bit flags deferred" | line 116: "use, flagged quality bits" | Badges "above cutoff" and "not searched" exist (`charts-sector.js`, lines 48 and 49); none for quality bits. A hosted table `quality_bits` exists (`R/hf_stage.R`, lines 12 and 205) but the dashboard never reads it (`TABLES`, `dash.js` lines 31 to 37, lacks it). | NOT in use. The status table is right. |

In every case the status table is the one that matches the code. The build commit adds one dated revision section at the end
of plan 0008 that says so; it does not rewrite the two tables.

## 2. Re-time the Star page

### How the existing timing was made

- Script `scripts/time_dashboard.mjs`: for each page and run, a fresh headless Chrome with an empty profile opens the page
  from a local copy of the rendered site (`dashboard/_site`), while the data and libraries come from the real HF and
  jsDelivr hosts. The page sets `<body data-ready-ms>` when its first chart or table is on screen (`dashboard/lib/dash.js`,
  `markReady`); that number is the time. Pages: `sector` (`index.html`), `star` (`star.html?tic=<id>`) and `signal`
  (`signal.html?tic=<id>&rank=1`); the default star is 436639526 (a test subject, line 35).
- Judge `scripts/dashboard_timing_judge.mjs`: the one home of the limits (Sector 5000 with an aim of 2500; Star 2000; Signal
  2000). The page time is the median of the runs; a run with no time is bounded below by 0 and above by infinity, and the page
  is PASS or FAIL only if both bounds agree, else INDETERMINATE. Exit codes 0 PASS, 1 FAIL, 3 INDETERMINATE.
- Recorder `scripts/record_dashboard_timing.R` appends one row per run to `plans/run_log.csv` (stage `dashboard`, step
  `page:<name>`), with a `source_hash` of the dashboard sources. `scripts/check_dashboard_timing_fresh.R` says FRESH, STALE
  or INDETERMINATE (plan 0041, revision of 2026-12-12).
- Tests: `tests/testthat/test-dashboard-timing.R` (the harness against a fixture site, with a planted impossible limit that
  must give exit 1 and a never-ready page that must give exit 3) and `dashboard/tests/timing.test.mjs` (the judge). The
  harness test is skipped unless Chrome exists (`skip_without_browser()`, line 80) and `scripts/run_tests.R` leaves it out
  unless `--all` (header, lines 6 and 47 to 49).
- Cost of the last run: 9 loads took 21 s (`plans/run_log.csv`, stage `plan0041`, step `retime`, line 1196).

### Why the old rule is not enough

Three runs cannot separate a median of 1900 ms from the limit of 2000 ms (plan 0041 says so). A median alone also says
nothing about how far the true median may be from the one measured. The 2026-12-13 run also had a busy laptop (load average
about 17, plan 0041 "What this does not say"), which was not controlled.

### The rule (fixed now, before any run)

- **Runs:** 11 cold loads for each of the three pages, in one invocation of the unchanged harness (`--runs 11`). The number
  is odd so the median is a measured run. Estimated cost: 33 loads at about 2.3 s each (21 s for 9 loads) is about 80 s, plus
  one site render (8.8 s for `dashboard:render`, 2.8 s for `dashboard:checks`, `plans/run_log.csv`, lines 1184 and 1186):
  a few minutes. TO BE MEASURED, recorded in `plans/run_log.csv`.
- **Page time:** the median of the 11 runs, as the judge computes it. The slowest run and the number of runs over the limit
  are reported.
- **Interval:** order the 11 times x(1) to x(11). The range from x(3) to x(9) holds the true median with probability
  1 - 2 x P(Binomial(11, 0.5) at most 2) = 1 - 2 x 67/2048 = 0.9346, about 93 %, whatever the distribution of the times.
- **Verdict per page (exclusive, in this order):**
  - FAIL if x(3) is above the limit (the whole interval is over it).
  - PASS if x(9) is at or under the limit (the whole interval is under it).
  - INDETERMINATE otherwise: the interval holds the limit, so the run cannot say which side the true median is on.
  A run with no time is handled as the judge does (bounded by 0 and by infinity); the verdict is called only if both bounds
  give the same one. Fewer than 11 loads attempted is INDETERMINATE.
- **Load guard (judgement, chosen now):** the 1-minute load average and the number of processor cores are recorded just
  before and just after the run. If the load average before the run exceeds the number of cores, every page is INDETERMINATE
  and the run is repeated later; the value of that rule is a choice, not a measurement, and the data that would settle a
  better one is the spread of runs under load, which this run also records.
- **Overall:** FAIL if any page is FAIL; else INDETERMINATE if any page is; else PASS. Both the old judge's median verdict and
  this interval verdict are printed side by side; the interval verdict decides, the median verdict is kept for continuity
  with plan 0041.
- **One batch only.** The first complete batch is the result. If it is INDETERMINATE, one repeat with 21 runs is allowed,
  decided by the same rule with the interval x(6) to x(16) (probability 1 - 2 x P(Binomial(21, 0.5) at most 5) = 1 - 2 x
  27,896/2,097,152 = 0.9734, about 97 %), and that repeat is final. A batch is never repeated until it passes.
- **Make it fail once:** (a) `--limit star=1` must give FAIL and `--limit star=999999` must give PASS on the same data, as the
  existing test does for 1 ms; (b) the interval function is tested on planted arrays (an array wholly over the limit, one
  wholly under, one straddling it, one with a missing run) and each must give its own verdict; (c) before the run, the
  freshness check must say STALE, after recording it must say FRESH.

### Prediction (judgement; settled by the run)

Judgement: Star INDETERMINATE (its three 2026-12-13 times already straddle 2000), Signal PASS, Sector PASS. The data that
would settle it is the 33 runs.

### Where the result is recorded

- `plans/run_log.csv`: the `page:*` rows (11 per page, run labels as the recorder writes them), one `plan0052`, step
  `retime` row with the wall seconds and the run count in the run label (the log has no column for it), and the load average
  and core count in a committed table below.
- `plans/dashboard_retime_0052.csv` (new, committed, written by code from the harness's JSON file, never typed): one row per
  page with `n`, `x3_ms`, `median_ms`, `x9_ms`, `slowest_ms`, `n_over_limit`, `limit_ms`, `median_verdict`,
  `interval_verdict`, `source_hash`, `chrome`, `load_before`, `load_after`, `cores`, `utc`.
- A "Results" section of this plan, with the predictions against the outcomes and what the run does not show: it is one
  laptop, one network, the site build only. The single-file artifact (the second build) reads a snapshot beside the page and
  makes no HF request, so it is not covered by this timing and is not claimed to be.

### Where it runs

On the laptop, in a few minutes, started by the owner or the owner's session: it needs a real Chrome, the network and a built
site, and one run is under the 30-minute rule for laptop jobs. CI is not proposed: `.github/workflows/tests.yml` never
renders the dashboard (its header, line 13), a CI runner reaches HF from a data-centre address, so its times would answer a
different question from a reader's, and adding a render step is a workflow change of its own.

### What the build must not do

The build commit changes nothing under `dashboard/` (not even a comment), because every such change makes the new timing
STALE the moment it lands. The order inside the build PR: tests and judge change first, then render, then time, then record,
and the PR's last dashboard-touching commit is the one before the timing.

### If a page is FAIL: the options plan 0008 left open

Plan 0008 ("What would get one star under 2 s", lines 226 to 241) names three. All three are TO BE MEASURED before they are
chosen; none is built by this plan.

| Option | What it changes | Cost |
|---|---|---|
| A. A small pure-JavaScript Parquet reader, so the stars row and the light curve load without waiting for `duckdb-wasm` | `dashboard/lib/` and one new pinned library (a read-for-ideas, re-implemented-in-our-style rule applies to any outside code; a pinned, reviewed library is the alternative) | Plan 0008 estimates the page ready near 1.5 s (a projection, not a measurement). Touches both builds. |
| B. Host the one-star light curve as a browser-native binary file plus a small offsets file | The hosted data (an HF upload, which is the owner's), the staging code, both builds | Largest change; reversible only by another upload. |
| C. Accept about 2.4 s cold and restate the target | Nothing built; the owner restates the number in issue 9 | Zero. The 2 s target is the owner's; only the owner changes it. |

Recommendation if the Star page is FAIL: **C when the measured median is at or under 2500 ms, A (as its own plan, with its
own timing) when it is above 2500 ms; B only if A is shown not to reach the target.** Judgement: the 2500 ms band is a
choice (it is the Sector page's aim in `dashboard_timing_judge.mjs`, line 20, reused so no new number is invented); the data
that would settle it is the new run and a measured trial of A. Option A before B because A leaves the hosted data alone, so
nothing already published is touched.

If INDETERMINATE after the one allowed repeat: the page has no margin, which is itself the finding. Recommendation: treat it
as C (accept, and record that the median is within noise of 2 s), and do not build A or B on a result that could not decide.
If PASS: item (1) is RESOLVED for this build and the recorded decision is "target met; re-time when `dashboard/` changes
(`check_dashboard_timing_fresh.R`)".

## 3. A star-across-sectors page

### What data exists for one star in more than one sector

| Source | What it holds | Sectors | Committed? | Hosted for the dashboard? |
|---|---|---|---|---|
| `plans/other_years_sectors.csv` (13 lines) | which sectors and data products exist for the control star | 6 (2018, 1800 s), 32 (2020, 600 s), 98 (2025, 200 s) | yes | no |
| `plans/control_other_years.csv` (4 rows) | per sector and per variant ("rule", "post hoc variant"): verdict, period, SNR, cutoff, depth, events with data | 6, 32 | yes | no |
| `plans/fold_sector6.csv` (2 rows), `plans/transit_times.csv` (91 rows), `plans/transit_epoch_stacks.csv`, `plans/transit_epoch_matches.csv` | fold depth and SNR; timed transits; stacked transit times, per sector and variant (real, flipped, shifted) | 6, 32, 98 | yes | no |
| `plans/claims_check.csv` (rows "other years") | the article's claim about 2018 and 2020 against our result | 6, 32 | yes | no |
| Hosted tables `controls`, `control_signals`, `control_events`, `control_cadences` (`R/hf_stage.R`, line 10; `dash.js`, `TABLES`) | the control star's signals, events and light curve | 98 only | no (hosted) | yes |
| Light curves, signals and events of sectors 6 and 32 | not kept: no committed file holds them (the targets store is not in git) | | no | no |

So one star, TIC 4206066 (the control star of plan 0011), has committed per-sector summaries for sectors 6, 32 and 98. No
other star has data in more than one sector: the hosted dataset and the whole-sector run of plan 0049 are both Sector 98
(plan 0049 "Terms used": "this project works on Sector 98"; its job list comes from the Sector 98 selection table). The
`followup` star (TIC 713222452, plan 0016) has one sector. The `control`, `other_years` and `followup` stages are in
`config.R` (stage keys at lines 694 to 711) and they search one named star each.

Correction to a premise: a star-across-sectors page for stars in general does not wait on "the whole-sector run". That run
covers Sector 98 only, so it adds no second sector for any star. A second sector run would be a new piece of work that no
plan or issue holds.

### The rule and the verdict

The charter (issue 5, amendment of 2026-11-14) limits new work on the single target star to "what scoring needs: freezing,
recording and scoring the forecasts, and showing them", and says "anything beyond that (new signals, new stars to forecast,
other sectors) needs a new owner decision and its own charter line".

Rule, stated before choosing: work on this star's other sectors goes ahead without a new owner decision only if all three
hold. (R1) It needs no new fetch, search or statistic. (R2) It is on the amendment's list (freezing, recording, scoring,
showing the forecasts). (R3) It needs no write to HF.

| Option | R1 | R2 | R3 | Result |
|---|---|---|---|---|
| Display-only page for the control star, from the committed tables above | holds: it only draws existing rows | fails: other sectors are named as needing a decision, and showing sector 6 and 32 results is not showing the forecasts | fails: the dashboard reads HF tables (and the artifact reads a snapshot of them); these tables are in neither, so a new hosted table is needed | not allowed now |
| Shell page that fills when "the sector run provides multi-sector data" | holds | fails (as above) | fails (it needs a table to fill) | not allowed now, and it would never fill: the sector run is one sector |
| Page for any star across sectors | fails: no second sector exists; it needs a new fetch and search | fails | fails | out |

**Verdict: defer.** Not display-only now, not a shell now. The reason by the rule: the only existing data is the control
star's, it is in the area the charter fences ("other sectors"), and showing it needs a hosted table. It is not lost: the
committed tables stay as the single home of the values.

What would change the verdict (owner decisions, not mine): (1) a new charter line allowing the control star's other-sector
results to be shown, which turns the display-only option into allowed work; (2) a decision to run a second sector, which is
what a page for stars in general needs.

### If the owner decides (1): the smallest design, so it can be costed (not planned for build)

This is a conditional outline, not a commitment. It adds no fetch, search or statistic.

| Part | Design |
|---|---|
| Charts (control page, new tabs, level "star"; no new page) | (a) `control_sectors_verdict`: one row per sector (6, 32, 98) and variant with verdict, period, SNR against the cutoff (table). (b) `control_sectors_snr`: a dot chart, SNR per sector against the noise cutoff, one dot per sector and variant. No pie or bar chart (plan 0008, "Charts"). |
| Tables read | `plans/control_other_years.csv`, `plans/other_years_sectors.csv`, and sector 98's row from the hosted `controls` table. Staged by code (a new hosted table `control_sectors`, written by `R/hf_stage.R` from those CSVs, never typed); the single-file artifact gets the same table in its snapshot. |
| Captions | Each caption states n (rows drawn), the method (the same pipeline, unchanged settings, and which variant was pre-stated), caveats, and what the figure does not show: that matching a period is not vetting a signal (the wording of `charts-control.js`, line 70), that sector 6 was not searched under the stated rule (`control_other_years.csv` row 1: `too_few_points`), that two variants are shown and one was decided after the fact (the "post hoc variant" label stays on the chart), and that nothing here is a detection claim. |
| Catalogue | Two rows in `dashboard/catalogue.csv`: `chart_name`, `page` control, `hierarchy_level` star, `viz_type` table and dot, `variables`, a question title, a short tab label, a `tab_term`; `test-dashboard-catalogue.R` must still pass. |
| Glossary | New entry "other years" (`glossary/terms.yml`); existing: `positive-control`, `noise-cutoff`, `snr`, `sector`, `period`, `phase-fold` (all present). The existing `controlLimits()` sentence "only sector N is searched here" (`dashboard/lib/astro.js`, line 227) would need to change to point at the new tab. |
| Both builds | The site reads the new hosted table; the artifact snapshot includes it (`scripts/build_dashboard_artifact.R`); both are built and the artifact's browser check is extended. Owner step: the HF upload of the one new table. |
| Tests, red first | A test that the control page's catalogue rows exist (red before they do); a test that the staged table equals the CSVs row for row (red when one value is changed); the browser check opens the new tabs and reads the table (red against a build without it). |
| Files the build would touch | `R/hf_stage.R`, `dashboard/catalogue.csv`, `dashboard/lib/charts-control.js`, `dashboard/lib/charts.js` (registry), `dashboard/lib/dash.js` (`TABLES`), `dashboard/lib/backend-snapshot.js` only if the table list is not read from `TABLES`, `glossary/terms.yml`, the glossary build outputs, the tests above, `scripts/check_artifact_browser.mjs`. Size: TO BE MEASURED; the source CSV is 4 rows. |

## 4. Separate Transit and Cadence pages, and the four deferred components

### Rule

Build a page or component only if all three hold: (a) a reader task in issue 9 is not served by a chart that already exists;
(b) the data it needs is already hosted; (c) it is not a second home for something an existing mechanism shows. Otherwise,
"keep deferred" when a real gap exists but a condition is unmet (the condition is named so it can be revived), and "drop"
when an existing mechanism already serves the purpose (the plan 0008 row is then closed by a dated note).

| Item | (a) unserved? | (b) data hosted? | (c) not a second home? | Recommendation |
|---|---|---|---|---|
| Transit page (one dip: depth, duration, shape, per-event SNR) | partly: depth, per-event SNR and duration are on the Signal page (`signal_events`, `signal_odd_even`); dip shape (U or V) is shown nowhere | no for shape: no hosted table holds per-event flux or shape, and computing a shape is a new statistic | n/a | **Keep deferred.** Revive if the owner wants shape; that needs its own plan (a new statistic). |
| Cadence page (raw and detrended flux, quality flags) | partly: detrended flux is on the Star page; raw flux and quality flags are not | no: hosted cadences hold detrended flux with quality 0 only (`R/hf_stage.R`, lines 301 to 306); raw flux would need an ingest change (`R/fetch.R` is protected) and a hosted-data change | n/a | **Keep deferred.** Revive with a plan for hosting raw flux and flags. |
| Mermaid diagrams | no reader task in issue 9 needs them | n/a | no: the Models page already links each model to its code and settings, and the Details key-value list names the sources | **Drop.** A diagram would be a second description of the pipeline. |
| Tippy tooltips | the need (definitions on hover) is met | n/a | no: `glossary-popups.js` is the one popup mechanism (plan 0050 reused it); Tippy would be a second | **Drop.** |
| Nomenclature check (one word per concept) | yes, in principle: nothing checks it | n/a (no data) | partly: link and unit checks cover neighbours, not synonyms | **Keep deferred**, low priority. Revive when a review finds two words for one concept a second time; the build then adds a list of concept words and one test. |
| Quality-bit badges | no reader asked; the Star caption already says flagged cadences are removed | yes: `quality_bits` is hosted but not read by the dashboard | n/a | **Keep deferred.** Revive with the Cadence page, which is where the reader task (which cadences were removed) sits. |

Do I agree with the working assumption "keep deferred, do not build" for Transit and Cadence? Yes, with a different reason
from "their charts already sit on other pages": the charts that exist cover most of the Transit page's tasks, but shape is a
real gap, and the Cadence page's raw flux and flags are a real gap; both are blocked by hosted data and by "no new analysis"
(shape), not by being already served. So they stay on a list with their conditions, not closed. For Mermaid and Tippy the
answer is "drop", because an existing mechanism serves each.

## 5. What closes issue 9

Checklist, in three groups.

**Delivered by the build PR that follows this plan** (one PR, separate commits):
- [ ] The interval judge and its tests (written first, each seen red), added beside the unchanged median judge.
- [ ] The re-time of the three pages, 11 loads each, recorded in `plans/run_log.csv` and `plans/dashboard_retime_0052.csv`,
      with a verdict per page and the recorded decision (PASS, or the owner's choice of A, B or C on a FAIL or INDETERMINATE).
- [ ] A dated revision at the end of `plans/0008-dashboard.md` resolving the four contradictions above, and closing the Mermaid
      and Tippy rows as dropped. The two original tables are not rewritten.
- [ ] A dated note at the end of `plans/0049-sector-scale.md` ("Done when", item 4) saying the dashboard hierarchy view of the
      sector moves to #85 if the owner accepts the close-out below.
- [ ] `README.md` re-rendered from `README.qmd`: this plan adds a file to `plans/`, which changes the project-structure count
      (the tree line `plans/  (337 files)`, `README.md` line 199; `tests/testthat/test-readme-structure.R` fails against a
      stale count, CHANGELOG entry of 2026-12-12). The commit that adds this plan alone does NOT fix it; the build commit does.
- [ ] `VERSION` raised by the repository's rule (patch for tests and docs); `CHANGELOG.md` entry.

**Waits on the whole-sector run (plan 0049, issue 85):**
- [ ] The sector index read inside the 2 s one-star target (plan 0049, item 3, readings at gates B and C).
- [ ] The sector-across-stars view over the whole sector (today the Sector page shows the 1,000-star sample).

**Only the owner can decide:**
- [ ] The 2 s decision if the Star page is FAIL or INDETERMINATE (options A, B, C).
- [ ] A charter line for the control star's other sectors, or for a second sector run (section 3), else star-across-sectors
      stays deferred.
- [ ] Whether Transit, Cadence, the nomenclature check and the quality-bit badges stay on a list, or are dropped.
- [ ] The explicit "close" verb on issue 9.

**Proposal.** Close issue 9 after the build PR is merged and the timing decision is recorded, moving the sector-dependent
part to issue 85 and opening one new issue, "Star across sectors and the deferred pages", that holds the star-across-sectors
page (blocked on an owner decision), Transit, Cadence, the nomenclature check and the quality-bit badges, each with its revive
condition. Judgement: the issue's own order of work ends at "build", every remaining item either waits on a run that is
already planned elsewhere or needs a decision that is not the dashboard's, and a long-open issue that waits on a run of tens
of hours hides finished work; the data that would settle it is the owner's preference for one issue or two. If the owner
prefers to keep it open, the alternative is to keep issue 9 open as the home of the sector-dependent view only, and say so
in its first line.

## Open questions for the owner, with recommended answers

1. Run the re-time now, before anything else? Recommended: yes; it is a few minutes on the laptop and it decides whether
   anything on the Star page must change.
2. Is the 2 s target a hard limit or a goal? Recommended: restate it as "median at or under 2 s, and the 93 % interval of the
   median at or under 2.5 s" only if the first result is INDETERMINATE or a narrow FAIL; keep 2 s while it passes.
3. If the Star page fails, A, B or C? Recommended: C within 2500 ms, A above it (section 2).
4. Allow the control star's other-sector results to be shown? Recommended: no for now, because it adds no scoring value and
   needs an HF upload; revisit when the Sector 110 scoring is recorded and the charter returns to the pipeline.
5. Run a second sector? Recommended: not now; it is the precondition for any star-across-sectors page and is larger than
   plan 0049 by a factor the owner can ask for once stage A of plan 0049 has measured its cost.
6. Drop Mermaid and Tippy from plan 0008, and keep Transit, Cadence, the nomenclature check and the quality-bit badges on a
   list? Recommended: yes.
7. Close issue 9 after the build, moving the sector view to issue 85 and the rest to one new issue? Recommended: yes
   (section 5).

## Out of scope

- Any change under `dashboard/`, any hosted file, any HF upload or write, any MAST fetch, any new search or statistic, any
  workflow dispatch, publishing the dashboard, closing any issue.
- Protected files, which the build must not edit: `R/fetch.R`, `R/bin.R`, `R/confirm*.R`, `R/forecast*.R`, `R/signal_b.R`
  (its hash is held in `tests/testthat/helper-protected-files.R`), and the frozen records (`plans/forecast_s110*.csv` and the
  matching `.sha256` files, and the other frozen tables their tests guard).
- The known gaps of the artifact's layout check (plan 0050, "Out of scope").

## Tests the build must write first (each seen red before the code)

| Test | Red because |
|---|---|
| `judgeInterval()` gives FAIL, PASS, INDETERMINATE on planted arrays, INDETERMINATE for a missing run that could change the side, and INDETERMINATE for fewer than 11 runs | the function does not exist |
| the interval is the order statistics x(3) and x(9) for 11 runs, and x(6) and x(16) for 21, and their stated probabilities are computed by code (0.9346, 0.9734) | not written |
| the harness writes the load average and core count, and an overloaded fixture gives INDETERMINATE | not written |
| `plans/dashboard_retime_0052.csv` equals the harness JSON row for row | the table does not exist |
| the existing `test-dashboard-timing.R` and `timing.test.mjs` still pass; `check_dashboard_timing_fresh.R` is STALE before the run and FRESH after | n/a (controls) |

## Cost and time tracking (repo rule)

Every stage appends to `plans/run_log.csv`: the build and checks rows, the 33 `page:*` rows and the `plan0052,retime` row.
The size of the rendered site is already recorded by the render step (`dashboard:site`); this plan adds no new file size to
record beyond `plans/dashboard_retime_0052.csv`.
