# 0052: what is left of GitHub #9 (output hierarchy and dashboard): re-time the Star page, a star-across-sectors page, the deferred pages and components, and how to close the issue

Written 2026-12-25, before any code, and revised the same day after a review (section "Review round 1 and decisions
(2026-12-25)"), still before any code and before any timing run. A plan only: nothing was built, run, fetched, uploaded or
published to write it. Files were read at origin/main 65f9752 (`VERSION` 0.1.31). Plan 0049 (sector scale) and plan 0050 (FAQ)
are on main; plan 0051 is on another open branch, so this is 0052. Predictions and decision rules below are not edited after the
revision commit that fixes them; results go in a separate commit under "Results".

Terms used. A sector is one pointing of the TESS space telescope (Transiting Exoplanet Survey Satellite), about 27 days. A
cadence is one time sample of a light curve (a star's brightness against time). A TIC number names a star in the TESS Input
Catalog. MAST (the Mikulski Archive for Space Telescopes) is the public archive that serves the TESS data. HF is Hugging Face,
where the derived tables are hosted. Parquet is a column-oriented file format and DuckDB is the engine that queries it;
`duckdb-wasm` is DuckDB compiled to run inside a browser. jsDelivr is the public content-delivery host that serves the
browser libraries the pages load. A cold load is a page load with an empty browser cache. SNR is signal-to-noise ratio. BLS
(box least squares) is the transit search statistic; its power is the strength of the best period and its false-alarm
probability is the chance that noise alone gives a power that high. The noise cutoff is the SNR that noise alone reaches in 1
of 100 flipped light curves (plan 0021). CI (continuous integration) is the automatic test run on GitHub. Tippy is a tooltip
library bundled with Quarto and Mermaid is a text-to-diagram library; both appear in plan 0008 as template components. An
interval for a median here is the range between two ordered runs that holds the true median with a stated probability, with no
assumption about the shape of the times. Each technical term on a dashboard page links to its entry in
`dashboard/glossary.json`.

## Question

Issue 9 (title "Output hierarchy and dashboard") set an order of work: (1) a one-star read under 2 s in the browser, (2) an
audit of every template component, (3) build. A page per hierarchy level was the goal. This plan fixes, before any code:
what is done and what is not, how the Star page is re-timed and judged, whether a star-across-sectors page can exist,
which of the deferred pages and components are built, and what closes the issue.

## Premise check (done before writing)

- `git log --all --oneline --grep "#9"`, `git ls-tree` of every remote branch for `plans/005*`: no plan for the remaining
  items; plan 0051 (Models, slice 4) is unrelated. Verdict: **OPEN**.
- The read-only review of 2026-12-24 was re-checked item by item below. One of its claims differs from what the code shows
  (the Sector page; see the status table), and plan 0008 has four contradictions.

## 1. Status of issue 9

### The three ordered items

| Item | Status | What shows it |
|---|---|---|
| (1) One-star read under 2 s in the browser | PARTLY | The data read passes: one-star blob read 0.49 to 0.61 s cold (plan 0041, Step 1, row "duckdb `hf://` query time"; `plans/browser_read_timing.csv`). The page passes on one build only: 2026-12-13, 3 cold loads each, medians Sector 1414, Star 1900, Signal 1431 ms against limits 5000, 2000, 2000 (`plans/run_log.csv`, stage `dashboard`, steps `page:*`, rows 1187 to 1195; plan 0041 "Results"). Star runs were 2154, 1900 and 1480 ms: one over the limit, 100 ms of margin at the median. Nine commits touched `dashboard/` after that run (`git log --since=2026-12-13 -- dashboard`: a2ef90b, 0a75f33, 3f174e2, d64253f, de7a75f, cf8f3a3, dfabd23, f2adc02, af7c4b7), so the recorded source hash `c6d2b71adc2c...` (last column of those rows) should no longer equal the hash of the sources now: the freshness check `scripts/check_dashboard_timing_fresh.R` is expected to say STALE (exit 1). That is TO BE CONFIRMED by running it; it was not run for this plan. No decision closing the item is recorded in `CHANGELOG.md` (2026-12-13 entry) or in plan 0041. |
| (2) Audit every template component | DONE, with contradictions | `plans/0008-dashboard.md`, lines 19 to 54 (status of every component) and 84 to 121 (verdict of every component). Four rows disagree between those two tables; see "Plan 0008 contradictions" below. |
| (3) Build | PARTLY | See the hierarchy table. |

### The hierarchy (issue 9, six levels)

| Level (issue 9 wording) | Status | What shows it |
|---|---|---|
| Cadence (one flux measurement) | PARTLY: a chart, no page | Chart `star_lightcurve` (`dashboard/catalogue.csv`, line 4) on the Star page. It draws detrended flux only; flagged cadences are already removed (`dashboard/lib/charts-star.js`, caption, line 33). The hosted cadence table holds only rows with quality flag 0 (`R/hf_stage.R`, column text at line 306). Raw flux and quality flags, which the issue lists for this level, are not hosted. |
| Transit event (one dip) | PARTLY: charts, no page | `signal_events` (`catalogue.csv`, line 10) and `control_events` (line 15): time, depth, points in transit, per-event SNR. Duration and odd/even depths sit on the Signal page (lines 7 to 9). Dip shape (U against V) is shown nowhere and no hosted table holds it. |
| Signal (events sharing a period) | DONE, without BLS power and false-alarm probability | `dashboard/signal.qmd`; charts `signal_folded`, `signal_odd_even`, `signal_snr`, `signal_events` (`catalogue.csv`, lines 7 to 10). Issue 9 lists BLS power and false-alarm probability for this level; `catalogue.csv` has no chart for either (a search for "power", "bls" and "false alarm" in it finds nothing). The page shows the SNR against the noise cutoff instead (`signal_snr`), which is how this project judges a signal (plan 0021). Whether the two missing quantities are wanted is an owner question; they are not planned here. |
| Star x sector (one light curve) | DONE | `dashboard/star.qmd`; charts `star_lightcurve`, `star_folded`, `star_signals` (lines 4 to 6). |
| Star across sectors | NOT DONE as a page; the sectors of the control star are listed on the FAQ page | No page, no chart, no catalogue row. The hosted dataset is one sector: `HF_REPO` is `JohnGavin/tess-qlp-s0098-prototype` (`dashboard/lib/dash.js`, line 22) and `config.R` line 6 sets `sector = 98L`. Plan 0041 (line 43) says the same. The FAQ page already lists the control star's three sectors (6, 32 and 98, with year and cadence; `dashboard/_faq.md`, lines 224 to 226, item "faq-star-sectors") and the Models page already states its sector 6 search result (`dashboard/_models.md`, lines 363 to 368). Both are written at build time by `scripts/build_dashboard.R` (lines 25 to 34) from committed files, with no upload. |
| Sector across stars | PARTLY | The Sector page (`dashboard/index.qmd`; charts `sector_stars_table`, `sector_snr_dots`, `catalogue.csv`, lines 2 and 3). It shows the hosted 1,000-star sample (`dashboard/lib/charts-sector.js`, lines 54 and 103; `dashboard/lib/dash.js`, `TABLES`, lines 31 to 37; `plans/control_isolation.csv`, row `stars`, 1,000 rows), not a detector and not the sector. The 2026-12-24 review said "one detector only"; the dashboard code reads no detector or shard table (a search of `dashboard/lib` and the pages for `ccd`, `detector`, `shard`, `star_index` finds only prose on the Models page). The whole-sector view waits on the run of plan 0049 (its "Done when", item 4). |

Pages that exist beyond the six levels: Positive control, Predictions, Calibration, FAQ, Models, Quiz, Glossary, Details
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
  (`signal.html?tic=<id>&rank=1`); the default star is 436639526 (a test subject, line 35). The runs of one page are made back to
  back, then the next page (lines 257 to 259).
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

### The rule (fixed now, before any run; no choice is left to the run)

The harness `scripts/time_dashboard.mjs` and the median judge `scripts/dashboard_timing_judge.mjs` are not changed. A new
wrapper (`scripts/retime_dashboard.R`) applies the guards below around the harness, then records the runs through the existing
recorder. The interval judge is a pure R function (`R/dashboard_retime.R`) with a thin script
(`scripts/judge_retime_interval.R`). Every number of the rule lives in `R/dashboard_retime.R` and nowhere else.

**Batches and what each fixes**

| Batch | Pages | Cold loads per page | Interval | Probability the interval holds the true median |
|---|---|---|---|---|
| First | `sector`, `star`, `signal`, one invocation of the harness | 11 | x(3) to x(9) | 1 - 2 x P(Binomial(11, 0.5) at most 2) = 1 - 2 x 67/2048 = 0.9346 |
| Repeat | one page, its own invocation | 21 | x(6) to x(16) | 1 - 2 x P(Binomial(21, 0.5) at most 5) = 1 - 2 x 27,896/2,097,152 = 0.9734 |

x(k) is the k-th smallest of a page's load times in milliseconds, as the harness reports them (the run log holds them as
seconds divided by 1000 and the judge multiplies back and rounds to a whole millisecond). The number of runs is exactly 11 or
exactly 21: the wrapper has no `--runs` option. Estimated cost: 33 loads at about 2.3 s each (21 s for 9 loads) is about 80 s,
plus one site render (8.8 s for `dashboard:render`, 2.8 s for `dashboard:checks`, `plans/run_log.csv`, lines 1184 and 1186):
a few minutes. TO BE MEASURED, recorded in `plans/run_log.csv`.

**Verdict per page (exclusive, in this order), with the page's limit from `dashboard_timing_judge.mjs` (Sector 5000, Star 2000,
Signal 2000)**

1. INDETERMINATE, with a reason, if the number of times is not the batch size (11 or 21), or any time is missing, not a number
   or not finite, or the indices need more runs than there are. Never PASS or FAIL in that case, even if the present times
   would decide it.
2. FAIL if x(lo) is above the limit (3 for the first batch, 6 for the repeat): the whole interval is over the limit.
3. PASS if x(hi) is at or under the limit (9 for the first batch, 16 for the repeat): the whole interval is under it.
   A time exactly equal to the limit is under it: x(3) = 2000 is not FAIL and x(9) = 2000 is PASS.
4. INDETERMINATE otherwise: the interval holds the limit.

**Repeat**

- Allowed once, and only for a page whose first-batch verdict is INDETERMINATE (for any reason: the interval holds the limit,
  a run had no time, the tree changed, the machine was busy). 21 FRESH cold loads of that page alone, never pooled with the
  11; the verdict comes from x(6) and x(16) by the same four steps. The repeat's verdict is final for that page (PASS, FAIL or
  INDETERMINATE); there is no second repeat.
- A first-batch PASS or FAIL stands and is never re-run. A page is never repeated until it passes.
- The repeat is subject to the same load guard and clean-tree guard as a first batch, with its own count of attempts.

**Error bound, and what it assumes.** For one page and one side, a wrong decisive verdict has probability at most
67/2048 + 27,896/2,097,152 = 0.0327 + 0.0133 = 0.0460 (about 4.6 %): the first batch can be wrong at most 0.0327 of the time
(0.0327 alone, about 3.3 %, if there were one stage), and the repeat is reached only when the first batch is INDETERMINATE,
so adding its 0.0133 over-counts. The assumptions: the runs of one batch are independent draws from one distribution, and the
true median is the same in the repeat as in the first batch. Neither is established. The harness makes a page's loads back to
back, so a slow minute on the network touches neighbouring runs together; the interval is therefore a statement about the
median load in that minute on that network, from this laptop, and the bound is not a promise about other times.

**Load guard (the threshold is a judgement, chosen now)**

- Before any load, the wrapper reads the 1-minute load average and the number of processor cores. If the load average divided
  by the cores is above 1.0 (the earlier version of this plan said "load average above the number of cores"; the value is kept
  so no new number is invented), it REFUSES to start: nothing is timed. A reading that cannot be read as a number is also a
  refusal. The data that would settle a better threshold is the spread of runs under load, which the attempts file records.
- A refused attempt is not a batch. At most 3 attempts per batch, at least 60 s apart (the wrapper waits). If all three are
  refused, the outcome for every page of that batch is INDETERMINATE with the reason "machine busy"; nothing was timed.
- The load average is read again after the batch and recorded (not a gate).
- The guard lives in the wrapper. Its test passes the load reading in as a function argument. The real script has no flag and
  no environment variable that skips or loosens it.

**Clean tree.** `git status --porcelain -- dashboard` must print nothing before the render, and the wrapper checks it again
before the first load and after the last. If it prints anything after the timing, the batch's verdict for every page is
INDETERMINATE with the reason "source changed during timing"; the times are still recorded, never discarded. The build changes
nothing in the hashed source set (every file under `dashboard/` except `dashboard/tests/`, `.quarto/`, `_artifact/`, `_site/`
and `*.quarto_ipynb`, `R/dashboard_staleness.R` line 30); the clean-tree check is stricter than the hash (it also sees
`dashboard/tests/`), which is accepted. FRESH lasts only until the next dashboard change merges.

*Clarification, 2026-12-25 (review round 2; the rule above is unchanged).* The paragraph says what happens to a tree that is dirty
AFTER the timing, and only that the wrapper checks it again BEFORE the first load. What the wrapper does for a dirty (or unreadable)
tree before the first load, as the code that produced the 2026-12-25 run was written: nothing is timed; one row is added to the attempts
file (attempt 0, decision REFUSED, reason "the dashboard tree was not clean before timing"); it is not one of the 3 load attempts, but it
does use up the batch (it is a batch that was begun and never timed, like three busy-machine refusals), and every page of the batch gets
INDETERMINATE with the reason "source changed before timing". For a first batch that verdict opens the page's one repeat; for a repeat it
is the page's final verdict. This case did NOT occur in the 2026-12-25 run (the tree printed nothing before every batch); it is written
down here after the run, as a clarification of code that already behaved this way, and a test pins it ("a dirty tree before the start is
a refusal that reaches the table").

**Overall:** FAIL if any page's final verdict is FAIL; else INDETERMINATE if any is; else PASS. The old median verdict (the
median at or under the limit is PASS, over is FAIL) is computed from the same times and printed beside the interval verdict;
the interval verdict decides, the median verdict is kept for continuity with plan 0041.

**Outcomes and what the build does**

| Final outcome | What happens |
|---|---|
| Every page PASS | Item (1) of issue 9 is RESOLVED for this build; recorded as "target met; re-time when `dashboard/` changes (`check_dashboard_timing_fresh.R`)". |
| Any page FAIL or INDETERMINATE (after its one allowed repeat) | The build records it and STOPS there. The target stays 2 s: nothing is restated and nothing is accepted in advance. The three options are listed as an owner decision with their costs and a recommendation labelled as judgement (next section). |

**Make it fail once.** (a) The interval function is tested on planted arrays: an array wholly over the limit gives FAIL, one
wholly under gives PASS, one straddling it gives INDETERMINATE, one with a missing run and one with the wrong length give
INDETERMINATE, and the boundary values (x(3) exactly 2000, x(9) exactly 2000) give INDETERMINATE-not-FAIL and PASS. Each test
is seen red against a stand-in that returns one fixed verdict, so it is red for the stated reason, not because the function
does not exist. (b) The wrapper's guards are tested with planted readings: a load above the threshold is refused, three
refusals give INDETERMINATE "machine busy", an unreadable reading is refused, a non-empty `git status` output after the
timing gives "source changed during timing". (c) `--limit star=1` must give FAIL and `--limit star=999999` PASS on the same
data (the existing test covers 1 ms). (d) Before the run the freshness check must say STALE, after recording it must say FRESH.

### Prediction (judgement; settled by the run)

Judgement: Star INDETERMINATE (its three 2026-12-13 times already straddle 2000), Signal PASS, Sector PASS. The data that
would settle it is the 33 runs.

### Where the result is recorded

- `plans/run_log.csv`: the `page:*` rows (one per cold load, run labels as the recorder writes them), recorded through
  `scripts/record_dashboard_timing.R`, and one `plan0052` step `retime` row per timing invocation with the wall seconds and the
  run count in the run label (the log has no column for it).
- `plans/dashboard_retime_0052_attempts.csv` (new, committed, written by the wrapper, never typed): one row per attempt, refused
  ones included: UTC time, batch kind (first or repeat), pages, attempt number, load average and cores before, decision (START or
  REFUSED) and reason, the batch label for a started one, load average after, and the clean-tree result after.
- `plans/dashboard_retime_0052.csv` (new, committed): one row per page and batch, **recomputed by code** (`scripts/build_retime_table.R`)
  from the committed `page:*` rows of `plans/run_log.csv` for the batches the attempts file lists, and from the attempts file:
  `n`, the sorted times, `x_lo_ms`, `median_ms`, `x_hi_ms`, `slowest_ms`, `n_over_limit`, `limit_ms`, the interval and its
  probability, `interval_verdict`, `median_verdict`, `source_hash`, load before and after, cores. A test recomputes it and fails
  if the committed file differs.
- A "Results" section of this plan, with the predictions against the outcomes and what the run does not show: it is one
  laptop, one network, the site build only. The single-file artifact (the second build) reads a snapshot beside the page and
  makes no HF request, so it is not covered by this timing and is not claimed to be.

### Where it runs

On the laptop, in a few minutes, started by the owner or the owner's session: it needs a real Chrome, the network and a built
site, and one run is under the 30-minute rule for laptop jobs. CI is not proposed: `.github/workflows/tests.yml` never
renders the dashboard (its header, line 13), a CI runner reaches HF from a data-centre address, so its times would answer a
different question from a reader's, and adding a render step is a workflow change of its own.

### What the build must not do

The build changes nothing in the hashed source set (not even a comment), because every such change makes the new timing STALE
the moment it lands. The order inside the build PR: this plan revision first (its commit time shows the rule preceded the run),
then tests and the judge and wrapper, then render, then time, then record, and the PR's last dashboard-touching commit is
none. The site is rendered to `dashboard/_site`, which git ignores; if the render changes a tracked file under `dashboard/`,
the build stops and reports which, and nothing is timed.

### If a page is a final FAIL or INDETERMINATE: the options plan 0008 left open

Plan 0008 ("What would get one star under 2 s", lines 226 to 241) names three. All three are TO BE MEASURED before they are
chosen; none is built by this plan, and none is accepted in advance.

| Option | What it changes | Cost |
|---|---|---|
| A. A small pure-JavaScript Parquet reader, so the stars row and the light curve load without waiting for `duckdb-wasm` | `dashboard/lib/` and one new pinned library (a read-for-ideas, re-implemented-in-our-style rule applies to any outside code; a pinned, reviewed library is the alternative) | Plan 0008 estimates the page ready near 1.5 s (a projection, not a measurement). Touches both builds. |
| B. Host the one-star light curve as a browser-native binary file plus a small offsets file | The hosted data (an HF upload, which is the owner's), the staging code, both builds | Largest change; reversible only by another upload. |
| C. Accept a slower cold load | Nothing built | Zero. The 2 s target is the owner's; only the owner changes it, and issue 9 would need to say so. |

The recommendation, with the numbers, is written in "Results" once they exist and is labelled judgement there. The plan
commits to no band and no restatement of the target in advance.

## 3. A star-across-sectors page

### What data exists for one star in more than one sector

| Source | What it holds | Sectors | Committed? | Hosted for the dashboard? |
|---|---|---|---|---|
| `plans/other_years_sectors.csv` (13 lines) | which sectors and data products exist for the control star | 6 (2018, 1800 s), 32 (2020, 600 s), 98 (2025, 200 s) | yes | no |
| `plans/control_other_years.csv` (4 rows) | per sector and per variant ("rule", "post hoc variant"): verdict, period, SNR, cutoff, depth, events with data | 6, 32 | yes | no |
| `plans/fold_sector6.csv` (2 rows), `plans/transit_times.csv` (91 rows), `plans/transit_epoch_stacks.csv`, `plans/transit_epoch_matches.csv` | fold depth and SNR; timed transits; stacked transit times, per sector and variant (real, flipped, shifted) | 6, 32, 98 | yes | no |
| `plans/claims_check.csv` (rows "other years") | the article's claim about 2018 and 2020 against our result | 6, 32 | yes | no |
| FAQ item "faq-star-sectors" (`dashboard/_faq.md`, lines 224 to 226) and the Models page list (`dashboard/_models.md`, lines 363 to 368) | the control star's three sectors with year and cadence; its sector 6 search result | 6, 32, 98 and 6 | written at build time from committed files | already on the pages, without an upload |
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
| Display-only page for the control star, from the committed tables above | holds: it only draws existing rows | fails: other sectors are named as needing a decision, and showing sector 6 and 32 results is not showing the forecasts | holds: a page written at build time from committed files, as the FAQ and Models pages already are, needs no HF table and no upload | not allowed now, on R2 alone |
| Shell page that fills when "the sector run provides multi-sector data" | holds | fails (as above) | holds | not allowed now on R2, and it would never fill: the sector run is one sector |
| Page for any star across sectors | fails: no second sector exists; it needs a new fetch and search | fails | holds only if built from nothing | out |

**Verdict: defer.** Not display-only now, not a shell now. The reason by the rule is R2 alone: the only existing data is the
control star's, and it is in the area the charter fences ("other sectors"). R3 holds, because the FAQ and Models pages already
show these sectors from committed files at build time. Nothing is lost: the committed tables stay as the single home of the
values.

What would change the verdict (owner decisions, not mine): (1) a new charter line allowing the control star's other-sector
results to be shown, which turns the display-only option into allowed work; (2) a decision to run a second sector, which is
what a page for stars in general needs.

### If the owner decides (1): the smallest design, so it can be costed (not planned for build)

This is a conditional outline, not a commitment. It adds no fetch, search or statistic, and no hosted table.

| Part | Design |
|---|---|
| Page | One tab group on the control page (no new page), written at build time from the committed tables, like the FAQ and Models bodies, so both dashboard builds read the same file and no HF upload is needed. |
| Charts | (a) a table, one row per sector (6, 32, 98) and variant with verdict, period, SNR against the cutoff. (b) a dot chart of SNR per sector against the noise cutoff, one dot per sector and variant. No pie or bar chart (plan 0008, "Charts"). |
| Tables read | `plans/control_other_years.csv` and `plans/other_years_sectors.csv` (and the existing FAQ values for sector 98). Never typed: a test compares what the page shows with the CSVs. |
| Captions | Each caption states n (rows drawn), the method (the same pipeline, unchanged settings, and which variant was pre-stated), caveats, and what the figure does not show: that matching a period is not vetting a signal (the wording of `charts-control.js`, line 70), that sector 6 was not searched under the stated rule (`control_other_years.csv` row 1: `too_few_points`), that two variants are shown and one was decided after the fact (the "post hoc variant" label stays on the chart), and that nothing here is a detection claim. |
| Catalogue | Two rows in `dashboard/catalogue.csv`: `chart_name`, `page` control, `hierarchy_level` star, `viz_type` table and dot, `variables`, a question title, a short tab label, a `tab_term`; `test-dashboard-catalogue.R` must still pass. |
| Glossary | New entry "other years" (`glossary/terms.yml`); existing: `positive-control`, `noise-cutoff`, `snr`, `sector`, `period`, `phase-fold` (all present). The existing `controlLimits()` sentence "only sector N is searched here" (`dashboard/lib/astro.js`, line 227) would need to change to point at the new tab. |
| Both builds | The site and the single-file artifact both read the build-time body; the artifact's browser check is extended. No owner upload step. |
| Tests, red first | A test that the control page's catalogue rows exist (red before they do); a test that the page's values equal the CSVs row for row (red when one value is changed); the browser check opens the new tabs and reads the table (red against a build without it). |
| Files the build would touch | `dashboard/catalogue.csv`, `dashboard/lib/charts-control.js`, `dashboard/lib/charts.js` (registry), a build step for the body, `glossary/terms.yml`, the glossary build outputs, the tests above, `scripts/check_artifact_browser.mjs`. Size: TO BE MEASURED; the source CSV is 4 rows. |

*Revision, 2026-12-25 (review round 2): which design this is.* It is a build-time page: the table and the dot chart are static markup
(an HTML table and an inline SVG) written at build time from the two committed CSVs, like the FAQ and Models bodies. So the outline
above is read without `dashboard/lib/charts-control.js`, without a `charts.js` registry entry and without catalogue chart rows or a
hosted table (the "Catalogue" row, and the `charts-control.js` and `charts.js` entries of the "Files the build would touch" row, belong
only to the JavaScript-chart alternative, which is NOT recommended: it would need the rows embedded at build time and a catalogue test
rule for a chart with no hosted table). The "Charts" row still applies: the same table and dot chart, drawn as static HTML and inline
SVG. In the "Tests, red first" row the catalogue-rows test falls away with the catalogue rows; the test that the page's values equal
the CSVs row for row and the browser check both stay.

## 4. Separate Transit and Cadence pages, the Schema and Exceptions pages, the hosting line, and the four deferred components

### Rule

Build a page or component only if all three hold: (a) a reader task in issue 9 is not served by a chart that already exists;
(b) the data it needs is already hosted; (c) it is not a second home for something an existing mechanism shows. Otherwise,
"keep deferred" when a real gap exists but a condition is unmet (the condition is named so it can be revived), and "drop"
when an existing mechanism already serves the purpose (the plan 0008 row is then closed by a dated note).

| Item | (a) unserved? | (b) data hosted? | (c) not a second home? | Recommendation |
|---|---|---|---|---|
| Transit page (one dip: depth, duration, shape, per-event SNR) | partly: depth, per-event SNR and duration are on the Signal page (`signal_events`, `signal_odd_even`); dip shape (U or V) is shown nowhere | no for shape: no hosted table holds per-event flux or shape, and computing a shape is a new statistic | n/a | **Keep deferred.** Revive if the owner wants shape; that needs its own plan (a new statistic). |
| Cadence page (raw and detrended flux, quality flags) | partly: detrended flux is on the Star page; raw flux and quality flags are not | no: hosted cadences hold detrended flux with quality 0 only (`R/hf_stage.R`, lines 301 to 306); raw flux would need an ingest change (`R/fetch.R` is protected) and a hosted-data change | n/a | **Keep deferred.** Revive with a plan for hosting raw flux and flags. |
| Schema page (plan 0008 line 7; plan 0041 question 2, line 148) | no reader task for it is named in issue 9 or plan 0008; the Details page already lists the hosted tables and their sources | yes (the hosted tables exist) | no: a column listing would be a second home for what `R/hf_stage.R` and the Details page already state | **Keep deferred.** Revive when the owner names a reader task a column listing would serve. |
| Exceptions page (same references) | no reader task named; the exclusions of stars are already stated where they apply (the Models page lists which stars a setting excluded, `dashboard/_models.md`, lines 361 to 368) | yes | no: it would be a second list of the same exclusions | **Keep deferred.** Revive when exclusions grow beyond what those pages hold. |
| Hosting (issue 9: "later, when this repo goes public, or alongside a public API and R package") | the repository is public now (checked: `gh repo view`) and has no GitHub Pages site (the Pages API answers 404); the dashboard is reachable only as the published artifact linked from the README | n/a | n/a | **Keep deferred, owner decision.** A Pages site is a workflow and a publication change; the owner decides if and when. Revive on the owner's ask. |
| Mermaid diagrams | no reader task in issue 9 needs them | n/a | no: the Models page already links each model to its code and settings, and the Details key-value list names the sources | **Drop.** A diagram would be a second description of the pipeline. |
| Tippy tooltips | the need (definitions on hover) is met | n/a | no: `glossary-popups.js` is the one popup mechanism (plan 0050 reused it); Tippy would be a second | **Drop.** |
| Nomenclature check (one word per concept) | yes, in principle: nothing checks it | n/a (no data) | partly: link and unit checks cover neighbours, not synonyms | **Keep deferred**, low priority. Revive when a review finds two words for one concept a second time; the build then adds a list of concept words and one test. |
| Quality-bit badges | no reader asked; the Star caption already says flagged cadences are removed | yes: `quality_bits` is hosted but not read by the dashboard | n/a | **Keep deferred.** Revive with the Cadence page, which is where the reader task (which cadences were removed) sits. |

Do I agree with the working assumption "keep deferred, do not build" for Transit and Cadence? Yes, with a different reason
from "their charts already sit on other pages": the charts that exist cover most of the Transit page's tasks, but shape is a
real gap, and the Cadence page's raw flux and flags are a real gap; both are blocked by hosted data and by "no new analysis"
(shape), not by being already served. So they stay on a list with their conditions, not closed. For Mermaid and Tippy the
answer is "drop", because an existing mechanism serves each. This plan edits no plan other than 0008 (a dated note at its
end) and its own.

## 5. What closes issue 9

Checklist, in three groups.

**Delivered by the build PR that follows this plan** (one PR, separate commits; the review's scope, nothing more):
- [ ] The interval judge, the wrapper and the table builder, with their tests (written first, each seen red on planted arrays),
      added beside the unchanged median judge and harness.
- [ ] The re-time of the three pages by the rule above, recorded in `plans/run_log.csv`, `plans/dashboard_retime_0052_attempts.csv`
      and `plans/dashboard_retime_0052.csv`, with a verdict per page; on a final FAIL or INDETERMINATE the options are listed as
      an owner decision and the build stops there.
- [ ] A dated revision at the end of `plans/0008-dashboard.md` saying the four components marked both "use" and "deferred" are
      not in the code, and which verdict stands for each. The two original tables are not rewritten.
- [ ] The "Results" section of this plan.
- [ ] `VERSION` raised by the repository's rule (patch for tests and docs); `CHANGELOG.md` entry; `README.md` version line and
      project-structure counts edited by hand to match `git ls-files` (the README render currently fails on a missing package),
      because `tests/testthat/test-readme-structure.R` fails against a stale count.

**Waits on the whole-sector run (plan 0049, issue 85)** (nothing is written into plan 0049 or issue 85 by this build):
- [ ] The sector index read inside the 2 s one-star target (plan 0049, item 3, readings at gates B and C).
- [ ] The sector-across-stars view over the whole sector (today the Sector page shows the 1,000-star sample).

**Only the owner can decide:**
- [ ] The 2 s decision if the Star page ends as FAIL or INDETERMINATE (options A, B, C).
- [ ] A charter line for the control star's other sectors, or for a second sector run (section 3), else star-across-sectors
      stays deferred.
- [ ] Whether Transit, Cadence, Schema, Exceptions, hosting, the nomenclature check and the quality-bit badges stay on a list,
      or are dropped.
- [ ] Whether the Signal level should gain BLS power and false-alarm probability.
- [ ] What happens to issue 9 after the build is merged, including any move of its sector-dependent part to issue 85, and the
      explicit "close" verb. This plan proposes no edit to issue 85 and no note in plan 0049.

## Open questions for the owner, with recommended answers

1. Run the re-time now, before anything else? Recommended: yes; it is a few minutes on the laptop and it decides whether
   anything on the Star page must change. (It is the build that follows this plan.)
2. If the Star page ends FAIL or INDETERMINATE, A, B or C? The target stays 2 s and nothing is accepted in advance; the
   recommendation, labelled judgement, is written next to the numbers in "Results".
3. Allow the control star's other-sector results to be shown (a build-time page from committed files, no upload)?
   Recommended: no for now, because it adds no scoring value; revisit when the Sector 110 scoring is recorded and the charter
   returns to the pipeline.
4. Run a second sector? Recommended: not now; it is the precondition for any star-across-sectors page and is larger than
   plan 0049 by a factor the owner can ask for once stage A of plan 0049 has measured its cost.
5. Drop Mermaid and Tippy from plan 0008, and keep Transit, Cadence, Schema, Exceptions, hosting, the nomenclature check and
   the quality-bit badges on a list? Recommended: yes.
6. What to do with issue 9 afterwards (keep it open, split it, or close it)? That is yours; no recommendation is built into this
   plan, and no issue is touched by it.

## Out of scope

- Any change under `dashboard/`, any hosted file, any HF upload or write, any MAST fetch, any new search or statistic, any
  workflow dispatch, publishing the dashboard, closing, commenting on or editing any issue, any edit to plan 0049, any new
  dashboard page.
- Protected files, which the build must not edit: `R/fetch.R`, `R/bin.R`, `R/confirm*.R`, `R/forecast*.R`, `R/signal_b.R`
  (its hash is held in `tests/testthat/helper-protected-files.R`), and the frozen records (`plans/forecast_s110*.csv` and the
  matching `.sha256` files, and the other frozen tables their tests guard).
- The known gaps of the artifact's layout check (plan 0050, "Out of scope").

## Tests the build must write first (each seen red for the stated reason, on planted arrays)

| Test | Red because |
|---|---|
| `judge_retime_interval()` gives FAIL, PASS and INDETERMINATE on planted arrays; INDETERMINATE (with a reason) for a missing, non-finite or non-numeric time, for the wrong number of times and for indices that need more runs than exist; the boundaries x(3) = 2000 (not FAIL) and x(9) = 2000 (PASS) | a stand-in returning one fixed verdict fails every test that expects another |
| the interval is x(3), x(9) for 11 runs and x(6), x(16) for 21, and the stated probabilities 0.9346 and 0.9734 are computed by code | a stand-in with the wrong indices or probability |
| the load guard refuses above 1.0 per core, accepts at 1.0, refuses an unreadable reading; three refusals give INDETERMINATE "machine busy"; the reading is a function argument and the real script has no bypass | a stand-in that always starts |
| a non-empty `git status --porcelain -- dashboard` after the timing gives INDETERMINATE "source changed during timing" and the same output before the start refuses it (attempt 0, REFUSED; the batch is begun and every page INDETERMINATE "source changed before timing"; see the clarification in the clean-tree paragraph) | a stand-in that ignores it |
| `plans/dashboard_retime_0052.csv` equals the recomputation from the committed `page:*` rows of `plans/run_log.csv` and the attempts file | a stand-in that returns a different table, and a planted changed row |
| the existing `test-dashboard-timing.R` and `timing.test.mjs` still pass; `check_dashboard_timing_fresh.R` is STALE before the run and FRESH after | n/a (controls) |

## Cost and time tracking (repo rule)

Every stage appends to `plans/run_log.csv`: the build and checks rows, the `page:*` rows of every batch and the `plan0052`
`retime` row of every invocation. The size of the rendered site is already recorded by the render step (`dashboard:site`); this
plan adds no new file size to record beyond the two small tables above.

## Review round 1 and decisions (2026-12-25)

A reviewer read the first version of this plan (head 7072ac0) and returned "revise". Each finding was checked against the
files before it was applied; all twelve held. One line per finding.

- **F1 (changed).** Confirmed: `dashboard/_faq.md` lines 224 to 226 list sectors 6, 32 and 98 for the example star and
  `dashboard/_models.md` lines 363 to 368 state its sector 6 search; both are written at build time (`scripts/build_dashboard.R`
  lines 25 to 34) with no upload. R3 now holds ("a build-time page"); the deferral rests on R2 only; "needs an upload" is gone
  from the question and from the design; the FAQ item is in the status and data tables.
- **F2 (changed).** The rule of section 2 now fixes batch sizes (11 first, 21 repeat), the order statistics, the verdict per page,
  the repeat's scope and precedence, the two-stage error bound with its assumptions (F9), the load guard (threshold 1.0 per core,
  at most 3 attempts, 60 s apart, "machine busy"), the clean-tree guard and every outcome. No free choice is left to the run.
- **F3 (changed).** The harness stays unchanged; the load reading and the guards are in a wrapper (`scripts/retime_dashboard.R`).
  The text no longer says the harness writes the load average.
- **F4 (changed).** The outcome-conditional restatement of the target is removed (old open question 2 and the "only if
  INDETERMINATE or a narrow FAIL" band). The target stays 2 s. On a final FAIL or INDETERMINATE the build records it and stops;
  the three options are an owner decision, the recommendation is written with the numbers and labelled judgement.
- **F5 (changed).** Added to the deferred list with a verdict each: the Schema page, the Exceptions page (plan 0008 line 7; plan
  0041 line 148) and issue 9's hosting line (the repository is public, the Pages API answers 404, so there is no Pages site).
- **F6 (changed).** The clean-tree rule is in section 2: `git status --porcelain -- dashboard` empty before the render and checked
  by the wrapper before the first load and after the last, else INDETERMINATE "source changed during timing"; "changes nothing
  under `dashboard/`" is reworded "nothing in the hashed source set" (`dashboard/tests/` is outside it, `R/dashboard_staleness.R`
  line 30); FRESH lasts only until the next dashboard change merges.
- **F7 (changed).** The committed result table is recomputed by code from the committed `page:*` rows of `plans/run_log.csv`
  (and the committed attempts file); the old test against a temporary JSON file is gone.
- **F8 (changed).** "Four contradictions" everywhere (it said three in two places; the table has four rows).
- **F9 (changed).** The runs of a page are back to back (`scripts/time_dashboard.mjs` lines 257 to 259), so independence is an
  assumption; stated beside the bound, with "the interval is for the median load in that minute on that network".
- **F10 (changed).** Tests are red on planted arrays against a fixed-verdict stand-in, not because a function is missing; the
  interval script's exit codes are 0 PASS, 1 FAIL, 3 INDETERMINATE, 2 usage.
- **F11 (changed).** No note in plan 0049 and no proposal to edit issue 85; closing issue 9 and moving anything is the owner's
  decision afterwards and is listed as an owner step only.
- **F12 (changed).** The Signal level reads "DONE, without BLS power and false-alarm probability" (`dashboard/catalogue.csv` has
  no chart for either); MAST, CI, jsDelivr, Tippy, Mermaid and BLS are defined on first use.

Scope of the build that follows (the reviewer's and the orchestrator's): the interval judge, the wrapper and their tests; the
re-time and its recorded result; the dated revision at the end of plan 0008; this plan's own results section. No new dashboard
page, no change to plan 0049.

## Results (2026-12-25)

The rule of section 2 was fixed and pushed (commit d9f74e3, 2026-12-25 00:55:38 UTC) before the first timing run (the first
invocation started 2026-12-25 01:06:33 UTC, the first loads at 01:14:00 UTC). The site was rendered to `dashboard/_site` (ignored by
git) with `scripts/build_dashboard.R` (build checks passed, 12 pages, 2,170,958 bytes); `git status --porcelain -- dashboard` printed
nothing before the render, after it, before each batch and after each batch. The hashed source set is the same throughout
(`6b9f644b7f61...`). The freshness check said STALE before the run (exit 1, recorded `c6d2b71adc2c...` from 2026-12-13) and FRESH after
(exit 0, `6b9f644b7f61...`).

**What happened, in order** (every invocation is a row of `plans/dashboard_retime_0052_attempts.csv`; the tables are
`plans/dashboard_retime_0052.csv`, recomputed by `scripts/build_retime_table.R`, and the `page:*` rows of `plans/run_log.csv`):

1. First batch (`--kind first`): refused at all three attempts, nothing timed. The refusals were NOT a busy machine: the wrapper called
   `Sys.getloadavg()`, a function R does not have, so every reading failed ("could not find function"). The rule counts three
   refusals as "machine busy" for all three pages, so each page's first-batch verdict is INDETERMINATE and its one repeat is open. The
   reader was fixed (`retime_read_load()`, with tests seen red first) before any repeat; the rule itself was not touched. The 11-run
   first batch was therefore never measured, and the 21-run repeat is the only measurement of each page.
2. Repeat, Sector: refused at all three attempts (load per core 1.27, 1.11, 1.17, all above 1.0). Final: INDETERMINATE, "machine busy".
3. Repeat, Star: attempt 1 refused (load per core 1.11), attempt 2 started (0.85; load 10.15 on 12 cores); 21 cold loads.
4. Repeat, Signal: attempt 1 started (0.89; load 10.67 on 12 cores); 21 cold loads.

| Page | Final verdict | Interval | Sorted times, ms (21 fresh cold loads) | Median | Slowest | Over limit | Old median rule | 2026-12-13 median (3 runs) | Load before / after |
|---|---|---|---|---|---|---|---|---|---|
| Sector | INDETERMINATE, "machine busy" (nothing timed) | none | none | none | none | none | none | 1414 PASS | refused at 15.28, 13.29, 14.09 on 12 cores |
| Star | PASS | x(6) = 1200 to x(16) = 1274 ms, probability 0.9734, limit 2000 | 1149, 1168, 1180, 1193, 1196, 1200, 1201, 1211, 1214, 1214, 1229, 1235, 1250, 1253, 1265, 1274, 1313, 1320, 1405, 1576, 2447 | 1229 | 2447 | 1 | PASS | 1900 PASS | 10.15 / 11.29 |
| Signal | PASS | x(6) = 1173 to x(16) = 1257 ms, probability 0.9734, limit 2000 | 1130, 1152, 1152, 1165, 1171, 1173, 1185, 1186, 1190, 1194, 1198, 1206, 1215, 1218, 1226, 1257, 1267, 1267, 1298, 1404, 1749 | 1198 | 1749 | 0 | PASS | 1431 PASS | 10.67 / 19.09 |

Overall (FAIL if any page FAIL, else INDETERMINATE if any page is): INDETERMINATE, because of the Sector page. The Star page, the page
issue 9's 2 s target is about, is PASS: the whole interval for its median (1200 to 1274 ms) lies under 2000 ms; one of its 21 runs
(the first, 2447 ms) was over the limit; why that run was slow is not known.

**What the verdicts rest on.** The first batch of 11 never ran, because of a defect in the wrapper's load reader (it called a function R
does not have). The rule was applied literally, so all three verdicts come from 21-load batches (Sector's never started). For those the
single-stage coverage is the plan's 0.9734 figure (the chance that the interval from x(6) to x(16) holds the true median, under the
assumptions of section 2); the two-stage bound of 0.0460 was not realised, because the first stage never ran.

**Predictions against outcomes.** Star INDETERMINATE: wrong (PASS, with a median 671 ms lower than on 2026-12-13). Signal PASS:
right. Sector PASS: not tested (no timing), so neither right nor wrong.

**What this does not say.**
- Why the Star median is 1229 ms now against 1900 ms on 2026-12-13 is not known. The laptop was less loaded this time (load 10 on
  12 cores against about 17 then) and the network and the dashboard sources differ; no side-by-side build was run.
- The interval holds the median of that minute's loads on this laptop and network (the runs of a page were made back to back, so
  they are not independent). The two-stage bound of section 2 was not used as designed: the first stage never ran.
- The Sector page has no new timing. Its 2026-12-13 median was 1414 ms against a limit of 5000 ms (3 runs); that is a record, not a
  verdict under this rule.
- One load reading is taken before a batch and one after; the load during the loads is not known. The Signal batch ended at a load
  of 19.09 on 12 cores; its slowest runs (1404 and 1749 ms) were the 17th and 18th of 21, which may be that.
- Only the site build was timed; the single-file artifact is not covered.

**Owner decision (nothing is accepted in advance, the target stays 2 s).**
- Star: the Star page's own verdict is PASS, and no decision about the 2 s target is needed for that page on this timing. Item (1) of
  issue 9 is NOT recorded as resolved: the outcome table of section 2 gives the record "target met; re-time when `dashboard/` changes"
  only when EVERY page is PASS, and the overall outcome is INDETERMINATE because of Sector. (Reworded 2026-12-25, review round 2: the
  first wording applied the all-PASS outcome to a run whose overall outcome is INDETERMINATE.)
- Sector (final INDETERMINATE: the machine was busy and the rule allowed one repeat, which it spent). The options plan 0008 left open
  are A (a small pure-JavaScript Parquet reader), B (host the light curve as a browser-native binary file) and C (accept a slower cold
  load), with the costs in section 2. None of them addresses what went wrong here (a busy machine, not a slow page). A fourth option
  is a further Sector timing: the rule allows no further Sector attempt (its one repeat is spent), and since 2026-12-25 the wrapper
  refuses one (exit 4), so a further Sector timing is the owner's decision and needs a plan revision first. Recommendation, labelled judgement: the further
  Sector timing, because the data that would settle it is 21 loads (about 1 minute) and the 2026-12-13 median was 1414 ms against
  5000 ms; building A or B for a limit the page met with a margin of three would have no basis.

## Review round 2 and corrections (2026-12-25, after the results)

Four code reviews of the build PR (of its docs revision, tests, code and results commits) were checked against the files; each change
is dated and the rule of section 2 is not rewritten. What changed:

- **Rule enforcement (code).** The plan fixed "a repeat is allowed once, and only for a page whose first verdict is INDETERMINATE", but
  the wrapper only checked the shape of its arguments. It now reads the committed attempts file and run log first and refuses, with
  one DISALLOWED row in the attempts file and exit 4 (nothing timed), a repeat unless that page's first verdict is INDETERMINATE and no
  repeat was begun, and a second first batch. `retime_table()` also marks any batch beyond the allowed ones in a new column `counts`
  ("yes" or "no: <why>"), so extra runs stay visible and cannot improve the table. A batch is begun when it started or when its
  attempts gave up. Checked against the recorded run: all six rows of `plans/dashboard_retime_0052.csv` are "yes" (the first batch was
  refused three times for the reader defect and counted as "machine busy" by the rule; Sector's repeat was refused three times and is
  spent; Star's and Signal's repeats started), and no recorded row changed; only the `counts` column was added, by code.
- **Exit codes.** An unexpected error in the wrapper or the table builder prints its message and exits 3; exit 1 now means only a page FAIL
  (wrapper) or a real difference (`--check`). The wrapper lists a started batch in the attempts file before it writes the recorder rows,
  so a recorded batch is always listed; a listed batch with no runs in the run log is an INDETERMINATE row, not a missing one.
- **Tests.** The wrapper and table-builder tests run in a throwaway copy of the project under a timeout, through one helper, and a
  static check fails if a test starts either script elsewhere. The repeat-boundary test now has arrays where the indices (6, 16) and
  (3, 9) disagree.
- **Text.** "Five levels" is "six levels" (the table lists six); the dirty-tree-before-timing case is clarified in section 2; the
  star-across-sectors design is stated as static markup written at build time; the Results text no longer applies the all-PASS outcome to
  Star, and says what the verdicts rest on.

## Owner decisions and one further Sector timing (2026-12-25)

Written after the results above and before any further timing. The earlier sections are not edited. The owner's reply to the list of
recommendations at the end of the results was two words, "accept dashboard"; each item below is recorded as his decision on that
list.

The list the owner replied to with the words "accept dashboard" (the session's message, 2026-12-25):

| # | Question | Recommendation given |
|---|---|---|
| 1 | Allow one more Sector page timing? | Yes. It takes about a minute; the only reason it is undecided is that the machine was busy. |
| 2 | What to do if the Star page misses 2 seconds? | Nothing: it passed. |
| 3 | Show the control star across Sectors 6, 32 and 98 on its own tab? | No for now, as the plan says. The charter fences "other sectors", the values are already on the FAQ page, and it does not serve the Sector 110 scoring. Revisit after that scoring. |
| 4 | Run a second sector? | Not now. Decide after this sector run has measured the real cost. |
| 5 | Drop Mermaid diagrams and Tippy tooltips; keep the other seven deferred items on a list? | Yes. |
| 6 | Add the search statistic's power and false-alarm probability to the Signal level? | Not now. It is a new statistic on the page and belongs with the sector results, not before them. |
| 7 | Issue 9 itself? | Close it once question 1 is run and recorded. Its sector-wide part moves to #85 and the seven deferred items go into one new issue. |

That list was the session's message to the owner, not a list in this plan. Items 6 and 7 answer questions on which the plan itself
made no recommendation (open question 6, section 5, and the review note that the plan proposes no edit to issue 85); the owner's
acceptance of this list supersedes those for these two items. Closing issue 9 still needs the owner's separate "close" verb, and
nothing is posted on issue 85 or as a new issue by this PR.

**Decisions**

1. One further Sector page timing is allowed: yes.
2. The Star-page 2-second options (a faster reader, re-hosting the data, accepting a slower load): not needed, the Star page passed.
3. Show the control star across Sectors 6, 32 and 98 on its own tab: no for now; revisit after the Sector 110 scoring is recorded.
4. Run a second sector: not now; decide after the whole-sector run has measured its cost.
5. Drop Mermaid diagrams and Tippy tooltips from plan 0008; keep the other seven deferred items (Transit page, Cadence page, Schema
   page, Exceptions page, hosting on a Pages site, the nomenclature check, quality-bit badges) on a list: yes.
6. Add the search statistic's power and false-alarm probability to the Signal level: not now; it belongs with the sector results.
7. Issue 9 is to be closed once the Sector timing is run and recorded, with its sector-wide part moved to issue 85 and the seven
   deferred items in one new issue. The close itself needs the owner's separate "close" verb; the build that records this plan
   revision closes nothing.

**The rule for the further Sector timing (fixed now; it leaves no choice to the run)**

- Exactly ONE further batch, of the Sector page only, of the repeat size section 2 already fixes (21 cold loads; the numbers live in
  `R/dashboard_retime.R`, where the batch is named `further` and takes the same size and order statistics as the repeat).
- It is judged by the SAME interval judge, the same page limit (read from `scripts/dashboard_timing_judge.mjs`), the same load guard
  and the same clean-tree guard as section 2. The load guard may refuse a start up to the same number of times as before (the
  attempts, and the wait between them, are those of section 2).
- Its outcome is PASS, FAIL or INDETERMINATE and is FINAL for the Sector page under this plan, whatever it is. There is no further
  attempt after it. A batch that is refused at every attempt, or that fails, is recorded as such: it is the final outcome too.
- The allowance is data, not a flag: one dated row in the committed file `plans/dashboard_retime_0052_allowances.csv` (page, kind,
  date, authority). The wrapper and the table builder read it through the same rule function as every other batch; without that row
  the further batch is refused as before, and a row for another page, or the same row twice, allows nothing more.
- The result table marks this batch in its `counts` column as an owner-allowed further attempt, not as a plain "yes".

**What a reader should discount.** This attempt exists because the owner allowed it after the allowance of the written rule (one
first batch, one repeat) was spent: both of Sector's earlier batches were refused at the load guard and nothing was ever timed for
it. It is outside the original pre-written rule, was fixed after the rest of the results were known, and rests on one batch. The table
shows it as such.

**What happens after, by the outcome table of section 2.** If every page's final verdict is then PASS, item (1) of issue 9 is
recorded as met for this build ("target met; re-time when `dashboard/` changes"). Otherwise it is not.

**Revision after review (2026-12-25), before any further batch.** Appended after the code review of this plan and its build; the text
above is not rewritten.

- **One build.** The verdicts of the three pages may be combined ONLY at one source hash (the `source_hash` column of
  `plans/dashboard_retime_0052.csv`, the hash of the dashboard sources at the time of the runs). Star and Signal count at the hash
  recorded in that table. On a `further` request the wrapper compares the hash of the dashboard sources as they are now with the hash
  of the other pages' final verdicts, before it writes any attempt row. If they differ, or the current hash cannot be read, it times
  nothing, logs one row labelled `SOURCE_MOVED` (a refused request: it is no batch and counts as no attempt, like a `DISALLOWED` row)
  and exits 5, a code that is neither the rule's refusal (4) nor a spent attempt. At the same hash it behaves as before.
  `retime_final_verdicts()` returns each page's `source_hash`, and `retime_overall_outcome()` reports "not met for this build:
  verdicts come from different builds" when the counting rows' hashes differ, whatever the verdicts are.
- **If the sources have changed.** The Sector attempt is NOT started and stays unspent. Item (1) of issue 9 cannot then be recorded as
  met without re-timing all three pages on one build, which is outside this plan and the owner's decision to make.
- **When the attempt starts.** The wrapper is invoked for the further batch only after ONE reading of the 1-minute load, taken by
  `Rscript --vanilla scripts/retime_dashboard.R --precheck`, at or under the load guard's own per-core limit (`RETIME_LOAD_MAX_PER_CORE`
  in `R/dashboard_retime.R`; this text does not repeat the number). `--precheck` prints the reading and whether it is at or under the
  limit, starts nothing and writes nothing (exit 0 at or under, 1 above, 3 could not read). An invocation refused by the rule (exit 4)
  or by the same-build check (exit 5) spends nothing. Once an invocation passes both, its outcome is final, including a refusal by
  the clean-tree guard (attempt 0) and three refusals by the load guard. For the further batch a change to a hashed dashboard source
  is caught by the same-build check first and is unspent, so the section 2 case "a dirty tree before the first load uses up the
  batch" applies only to changes under `dashboard/` that the hash does not cover.
- **Added to what a reader should discount.** The time of the attempt is chosen by a load pre-check outside the wrapper, and that
  reading is not recorded in the attempts file. The three pages' verdicts are combined only at one build; where the sources have
  moved since Star and Signal were timed, no combined outcome is recorded.

## Not yet timed (2026-12-25)

The further Sector batch was NOT started. The site was rendered (build checks passed, 12 pages, 2,170,958 bytes; `git status --porcelain --
dashboard` printed nothing), the machine was left alone for 3 minutes and then longer, and the 1-minute load average stayed far above
the guard's limit of 1.0 per core (12 cores, so 12) for the whole session. Readings by `uptime`, local clock, 1-minute average first:
16:13 34.11; 16:24 23.47; 16:28 33.38; 16:28 113.77; 16:29 112.65; 16:35 68.82; 16:35 140.52. The load came from other sessions on the
same machine, not from this build. Starting would only have used the allowance on a refusal, so it was not started.

The allowance is unspent: `plans/dashboard_retime_0052_attempts.csv` has no row for a further batch, and the rule is unchanged. The
batch is to be run later, when the machine is quiet, by the same wrapper (`scripts/retime_dashboard.R --kind further --page sector`),
and its results go in a later commit. Until then the Sector page's final verdict stays INDETERMINATE ("machine busy"), item (1) of
issue 9 is not recorded as met, and issue 9 is not closed.

**Freshness check, 2026-12-25 (after the review; read-only, nothing timed).** `Rscript --vanilla scripts/check_dashboard_timing_fresh.R`
printed `STALE: the dashboard sources changed after the newest timing`, recorded `6b9f644b7f61...`, current `fc819b5836d7...`, exit
code 1. So the source hash HAS already moved since Star and Signal were timed (when this was first written, which change moved it had not been looked into). Looked into the same day:
`git diff --stat aa950a3 HEAD -- dashboard` (aa950a3 is the merge that recorded the Star and Signal timings) lists one committed
file, `dashboard/_models.md`, 8 lines changed. That page cites settings in `config.R` by line number, and a later merge added one
line to `config.R`, so the page was rebuilt with shifted line references. Nothing a reader of the Star, Signal or Sector page loads
changed in substance, but the hash covers the file, so the timing is stale by the rule as written. Under the revision above, a further Sector batch started now would be refused by the wrapper (exit 5) with the
allowance unspent. Whether to re-time all three pages on the current sources is the owner's decision and is not part of this plan.

## Re-time of all three pages on the current build (owner decision 2026-12-25)

Written after the "Not yet timed" paragraph and the freshness check above, before any code change for it and before any further timing.
The sections above are not edited. The owner's decision, in his words: "re-time all three dashboard pages."

This is the plan's own line "re-time when `dashboard/` changes" made exact. The rule below is fixed now and leaves no choice to the run.
Every number it uses lives where section 2 puts it (`R/dashboard_retime.R`, and the page limits in `scripts/dashboard_timing_judge.mjs`);
none is retyped here.

**The rule**

1. **A round is one build.** The rule of section 2 applies afresh to each source hash of the dashboard (the hash `dashboard_source_hash()`
   returns, the one the recorder writes into the run log): a first batch of the three pages; one repeat for a page whose first verdict
   is INDETERMINATE; the same interval judge, the same page limits, the same clean-tree guard and the same load guard, all by reference
   to section 2. Batches timed at another hash neither count for nor against the current build. A second first batch at the same hash
   is still refused, and so is a second repeat.
2. **The three pages' verdicts combine only within one build.** (Already stated in "Revision after review" above; it now follows from
   item 1, because a batch of another build does not count.)
3. **The owner-allowed further Sector batch of 2026-12-25 is withdrawn, unspent.** It was given for the build whose hash the result table
   holds for Star and Signal. It grants nothing on any other build, so on the current build the wrapper refuses a further batch and
   nothing is spent. The allowance file records the hash of the build the allowance was given for, read from the committed result
   table by code and not typed a second time; an allowance counts only at that hash.
4. **When a round starts.** Only after one `Rscript --vanilla scripts/retime_dashboard.R --precheck` reading at or under the load
   guard's own per-core limit, taken after the machine was left alone for a few minutes and after the site was rendered (a second
   reading once the render has settled). If the render changes a tracked file under `dashboard/`, nothing is timed and the change is
   reported. Once a round starts, its outcome under the rule is final for this build, including a refusal by the clean-tree guard or by
   the load guard. A request refused by the rule or by the same-build check spends nothing. If the machine never reads quiet, no round
   is started: the rule and code are pushed without results and a dated "Not yet timed" paragraph gives the readings. A round is
   never started on a busy reading in the hope of a pass.
5. **How builds are told apart.** Each row of the attempts file gets a column `source_hash`, written when the invocation starts from
   `dashboard_source_hash()`. The 2026-12-25 rows predate the column. Their hash is derived by code, not typed, and their other values
   are not edited: a batch that ran takes the hash its run-log rows carry; a refused row, which timed nothing, takes the hash of the
   next batch in file order that has one, and failing that the hash of the previous one (all nine rows are then of one build, which the
   Results section of this plan states: "The hashed source set is the same throughout"). The result table lists the build of every
   batch. The build of the table is the build of its newest batch; a batch of any other build is listed with its own times and marked
   "no: earlier build" in the `counts` column. The final verdict of a page, and the overall outcome, are those of the current build.
6. **What the outcomes record for item (1) of issue 9** (the outcome table of section 2, applied to this build):
   - every page PASS at this build: item (1) is RESOLVED for this build, recorded as "target met; re-time when `dashboard/` changes";
   - any page FAIL or INDETERMINATE after its one allowed repeat: the build records it and stops, the target stays 2 s, and the options
     of section 2 are an owner decision. Nothing is restated or accepted in advance.

**What a reader should discount.** This is the second build timed. The earlier build's Star and Signal PASS are history: they are not
part of this outcome and are not a second chance for it. The new rule was written after the earlier results were known, and
the decision to time again was made because the sources moved, not because of a verdict. The outcome rests on one batch per page (a
repeat only where the first was INDETERMINATE), from one laptop and one network, on the site build only; the single-file artifact is
not covered. Any later change to a hashed source makes it stale again. That includes a rebuild of the Models page after a line is added
to or removed from `config.R`, because that page cites `config.R` by line number.

### Not yet timed: the re-time of all three pages (2026-12-25, after the rule and code above were pushed)

The round was NOT started. After the rule and code of this section were committed and the tests passed, the machine was left alone for
3 minutes and the load was read with `Rscript --vanilla scripts/retime_dashboard.R --precheck`; it was read four more times, 5 minutes
apart, which is all the rule above allows. Every reading was above the guard's own per-core limit (`RETIME_LOAD_MAX_PER_CORE`; the
`--precheck` line states it). Readings, local clock, 1-minute load average on 12 cores (load per core in brackets):

| Time | Load | Per core |
|---|---|---|
| 17:44 | 217.02 | 18.09 |
| 17:50 | 141.17 | 11.76 |
| 17:56 | 142.46 | 11.87 |
| 18:01 | 35.59 | 2.97 |
| 18:06 | 52.65 | 4.39 |

The load came from other sessions on the same machine, not from this build. A round started on any of these readings would only have used
its one attempt on refusals (a started round is final), so none was started. Consequences, each checked:

- The site was not rendered (the render is the step that follows the first quiet reading) and `git status --porcelain -- dashboard` prints
  nothing.
- Nothing was written to `plans/run_log.csv`, and the attempts file has no new row: `--precheck` writes nothing, so the round and every
  batch of it are unspent.
- The freshness check still says STALE (exit 1): recorded `6b9f644b7f61...`, current `fc819b5836d7...`. No page is timed on the current
  build, so item (1) of issue 9 is not recorded as met and issue 9 is not closed.
- The result table was rebuilt by its script and `--check` says it matches. Its six rows of 2026-12-25 still read "yes": under the rule
  they read "no: earlier build" only once a batch of another build is listed in the attempts file, and none is. Their `source_hash` column
  now shows the build (`6b9f644b7f61...`) for all six, including the four rows that timed nothing, derived by the migration rule of item 5.
- The allowance of the further Sector batch names that same build, so on the current build it grants nothing; the wrapper refuses a
  `further` request there, and nothing is spent.

To run the round later: render the site with `Rscript --vanilla scripts/build_dashboard.R`, take one `--precheck` reading at or under
the limit (another after the render settles), then run `scripts/retime_dashboard.R --kind first` and, for each page left INDETERMINATE,
`--kind repeat --page <page>`, in the foreground. Its results then go in a later commit under their own dated heading.


## Revision after review (2) (2026-12-25, before any timing)

Written after a second code review of the re-time commits, before any further timing; no page was timed, no attempt was spent and no row was
added to the attempts file or the run log by this revision. The sections above are not edited.

- **A request is judged against the batches of the build it is for.** The review found that the wrapper asked the rule only about batches
the result table marks as counting, and the table marks every batch whose build is not the newest listed batch's as "no: earlier build". So
when the sources were at a build B that already had listed batches and a later batch was listed at another build (an attempt logged from an
uncommitted edit that was then discarded, a hashed file that changed during a batch and was restored, a revert to an earlier timed build),
B's batches were dropped and a second first batch, or a second repeat, at B would have been allowed. Now the batches of the requested build
(plus those of unknown build) are re-judged by the rule in file order, whichever build is the newest, so a second first batch and a second
repeat at the same build are refused whatever was listed after them. A first batch at a build with no listed batches is still allowed, a
refused request still logs one DISALLOWED row and spends nothing, and a build that cannot be read stays unscoped: then every listed batch
of every build is judged by the rule of section 2, which refuses more and never less.
- **Which hash charges a batch: the hash its invocation STARTED on.** The attempts row carries it (`source_hash`, read once before the guards).
If the run log later records a different hash for the same batch (the sources changed while it ran), the batch stays charged at the start
hash, so a batch voided by a source change stays spent at the build it began on. The result table lists the start hash first and then the
run-log hash, joined with ";"; a joined value still reads as two builds, so the three pages' verdicts are never combined across them.
- **The overall line.** A batch that the table does not count can no longer give `overall: PASS` or exit 0; its own verdict is shown, but the
outcome of the invocation is INDETERMINATE (exit 3).
- **Exit 5 (SOURCE_MOVED).** Since an allowance counts only at its own build, a `further` request on sources of another build is refused first
by the rule: DISALLOWED, exit 4, reason "given for another build". Exit 5 is reached only when the rule allows the request (the allowance names
this build) but the other pages' final verdicts were timed at a different build, or the current hash cannot be read.

2026-12-25: this paragraph supersedes the statements above (the "Revision after review" bullets on exit 5, and the build item 3 of "Re-time of all
three pages on the current build") that a further batch on sources of another hash is refused with SOURCE_MOVED and exit 5.

### Corrections after the review of this revision (2026-12-25, before any timing)

Four points from the review of the commits that made this revision. No page was timed; the text above is left as committed.

- **Which passages the note above supersedes.** The note names the wrong passage. The statements it supersedes are: the "One build" and
"When the attempt starts" bullets of "Revision after review (2026-12-25)", and the "Freshness check" sentence of "Not yet timed
(2026-12-25)" that says a further Sector batch started then would be refused by the wrapper with exit 5 (it would be refused by the rule,
exit 4). Item 3 of "Re-time of all three pages on the current build" is NOT superseded: its words "the wrapper refuses a further batch and
nothing is spent" still hold.
- **"Refuses more and never less" is too strong.** When the build cannot be read, every listed batch of every build is judged together. In
one arrangement (an older build's first verdict INDETERMINATE, a newer build's PASS) that lets a repeat through which the scoped rule
would refuse. The result table then marks that batch as not counting and the invocation ends INDETERMINATE (exit 3), so it cannot give a
verdict; but an attempt would have run. The honest statement is: an unreadable build usually refuses more, and a batch it lets through
cannot count.
- **One changed expectation arrived with the code, not with the red tests.** The older test "a further batch is timed only on the build the
other pages were timed on" used a batch whose attempts row says one hash and whose run-log rows say another. Charging a batch at its start
hash changes what that test must expect (the batch counts at its start hash, its table cell lists both hashes, and the other pages are then
not on one build). That expectation was rewritten in the same commit as the code instead of in the red-test commit before it. It is stated
here so the change in the further-batch check's answer for that input is visible as a requirement and not only as a test edit.
- **Scope of exit 5.** The same-build check (exit 5) applies only to a further batch. A first batch or a repeat at a new build is never
refused by it; the wrapper's header said "a request", and now says "a further batch".
- **A further correction to the second point (2026-12-25, after the review of these corrections; nothing timed).** "A batch it lets
through cannot count" is also too general; it holds only for the arrangement named there. The general behaviour: an invocation whose
build cannot be read writes its attempts row with no start hash, and the result table reads such a batch as belonging to its newest listed
build. There it counts only if that build's own batches allow it, and if they do, it spends that build's attempt. Example, traced by reading
and not run: one listed build where Sector's first verdict is INDETERMINATE and no repeat was begun; the sources have moved to a build with
no listed batch; the hash cannot be read. A Sector repeat is then allowed, and it would spend the listed build's one repeat, whereas the
rule scoped at the real build would refuse it. So an unreadable build usually refuses more, but it is not a safe state to time in: if
`dashboard_source_hash()` cannot be read, the cause is fixed first and nothing is timed. That is a rule for whoever runs the timing: the
wrapper refuses an unreadable hash only for a further batch, not for a first batch or a repeat.

### The start of a round, made exact (2026-12-25, before any round on the current build)

A review of the earlier commits found that item 4 of "Re-time of all three pages on the current build" does not fix how many load
readings are taken, how far apart, in which order the render and the readings come, or when a repeat may start, although that section
says the rule leaves no choice to the run. It also found two sentences of "Not yet timed" that disagree with item 4. No round has started
on the current build, so the procedure is fixed here, before any; the sections above are left as committed and this one supersedes them
where they differ.

1. **Order.** First render the site (`Rscript --vanilla scripts/build_dashboard.R`). If the render changes a tracked file under
   `dashboard/`, stop: nothing is timed and the change is reported. Then wait 120 seconds. Then take the first reading with
   `Rscript --vanilla scripts/retime_dashboard.R --precheck`.
2. **Readings.** A sitting has at most five readings, each 300 seconds after the one before. The first reading that exits 0 (at or under
   the guard's own per-core limit) starts the round at once: `--kind first`, with no further reading in between. A reading that exits 1
   (busy) or 3 (could not be judged) starts nothing. After five readings without an exit 0 the sitting ends and no round is started.
3. **A later sitting.** A sitting that started no round spent nothing, so another sitting may be held later, by the same procedure from
   step 1. The number of sittings is not capped. That is a choice a reader should weigh (see below), and every sitting is recorded.
4. **Repeats.** A page whose first verdict is INDETERMINATE gets its one repeat (`--kind repeat --page <page>`) immediately after the first
   batch ends, in the page order of `RETIME_PAGES`, with no `--precheck` reading before it. The wrapper's own load guard still applies to
   each batch, and its refusal is that batch's final result.
5. **Record.** Every reading of every sitting (local time, 1-minute load, load per core, exit code) is copied from the command's output into
   a dated paragraph of this plan, whether or not a round starts. `--precheck` writes nothing itself, so these readings are a log kept by
   hand; no verdict is computed from them. The load readings that the verdicts rest on are the ones the wrapper takes and writes to the
   attempts file.

**Corrections to "Not yet timed (2026-12-25, after the rule and code above were pushed)".** Its words "which is all the rule above allows"
are wrong: item 4 fixed no number of readings. The five readings of that sitting happen to fit the procedure above (one, then four more),
except that the second and third were 6 minutes after the one before, not 5, and that the site had not been rendered first. Its sentence
"the render is the step that follows the first quiet reading" disagrees with item 4 and with its own last paragraph; under the procedure
above the render comes first. Neither point changed anything: no round started.

**What a reader should discount, added.** The moment a round starts is chosen by readings taken until the machine is quiet, over as many
sittings as it takes. That is the purpose of the load guard, and the target is a statement about the dashboard on a quiet machine; but it
means the timings say nothing about a busy one, and the choice of moment is recorded only in this plan's hand-kept log of readings.

### Results: all three pages on the current build (2026-12-25, 22:49 to 22:58 local)

One sitting, by the procedure above; it was run by a script that follows its five steps, so no step was chosen by hand. The site was
rendered first (done 22:50:18) and changed no tracked file under `dashboard/`. The readings, 300 seconds apart:

| Reading | Local time | 1-minute load | Load per core (12 cores) | Exit |
|---|---|---|---|---|
| 1 | 22:52:20 | 21.84 | 1.82 | 1 (busy) |
| 2 | 22:57:20 | 11.49 | 0.96 | 0 (start) |

The first batch, 11 cold loads of each page, started at once. The rule's verdicts:

| Page | Median | x(9), the value the rule compares | Limit | Verdict |
|---|---|---|---|---|
| sector | 1,084 ms | 1,152 ms | 5,000 ms | PASS |
| star | 1,180 ms | 1,382 ms | 2,000 ms | PASS |
| signal | 1,208 ms | 1,270 ms | 2,000 ms | PASS |

**Outcome: all three pages met their limit on one build** (source hash `fc819b5836d7...`). No page was INDETERMINATE, so no repeat was due,
and no allowance was used. After recording, `scripts/check_dashboard_timing_fresh.R` says FRESH (exit 0). The runs are in
`plans/run_log.csv` (batch `dashboard-timing-20261225T225721Z`) and the batch in `plans/dashboard_retime_0052_attempts.csv`.

What a reader should discount: two single loads were over the 2,000 ms limit (star 4,143 ms, signal 2,372 ms); the rule judges the ordered
runs, not the slowest one. The load after the batch was 15.23, above the 12 that would have allowed a start. This was the second
sitting on this build (the first, earlier the same day, found no quiet moment), one laptop and one network. Between the two, the load was
also looked at with `uptime` a few times (171 at 19:54, 87 at 21:03, 67 at 22:00, 22 at 22:48); this sitting was begun because it was
falling.
