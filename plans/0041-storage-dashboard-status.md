# Plan 0041: status of the storage, dashboard and charter issues (GitHub #10, #9, #5)

Written 2026-12-12, branch `feat/storage-dashboard-10`. PLAN ONLY: no code, no data, no download, no Hugging Face (HF)
upload, no issue closed. The premise check in Step 1 reads plans, CSVs, the CHANGELOG and `dashboard/` as they are on
`origin/main`. The owner closes issues; this plan only recommends. The slice in Step 2 is written before anything for it
exists, and the section "Results" is added later in a separate commit.

Terms used. Parquet is a column-oriented file format; DuckDB is the query engine that reads it; `duckdb-wasm` is DuckDB
compiled to run inside a browser. HF is Hugging Face, where the derived tables are hosted. A shard is 250 stars processed
as one unit (plan 0020). A cold read is a read with an empty browser cache. TIC is a star's TESS Input Catalog number.
MANIFEST and run log are the repo's own files (`plans/run_log.csv` holds step timings and file sizes). Each technical term
on first use on a page links to `dashboard/glossary.json` (see "Glossary links").

## Verdict key

RESOLVED = evidence in the repo shows the item done. OPEN = evidence shows it not done. INDETERMINATE = the repo cannot
tell (not measured, or measured on a build that has since changed), stated with the reason.

## Step 1. Premise check

### Issue #10, storage prototype (parquet + duckdb on HF)

| Acceptance item | Verdict | Evidence |
|---|---|---|
| Parquet size at full cadence and 10- and 30-minute bins, one slice | RESOLVED | `plans/storage_1c.csv` (1,000 stars, plan 0007); 5,000-star slice in plan 0019; whole detector (63,412 stars, 254 shards, about 53 GB for the sector) in plan 0020 and `plans/ccd_full_shards.csv` |
| Upload time to HF and any repo or file limits hit | RESOLVED for a detector; OPEN for a sector | `plans/ccd_full_upload_log.csv`: 32 batches of about 200 MB, 13 to 33 s each, no HF rate limit. HF limits read 2026-11-03 (plan 0019 line 190: no per-repo dataset limit, under 100k files per repo, under 10k entries per folder). A sector is about 53 GB in about 10,000 files; plan 0020 "What would need to change" lists "the HF storage limit checked for about 53 GB" as not done |
| duckdb `hf://` query time: one star; one CCD summary; pruning versus scanning | RESOLVED | plan 0017 and `plans/hf_read_speed.csv`, `plans/hf_read_diagnosis.csv`; plan 0019 "Hosted reads" (median of 7 reads, per-star file 0.60 s, scan versus prune); browser: `plans/browser_read_timing.csv`, one-star blob read 0.49 to 0.61 s cold, stars table 1.9 to 2.6 s |
| Design idea: fetch from MAST, search, keep only derived tables | RESOLVED | plan 0020 (shard stream), plan 0021 (search the CCD, verdict PASS, 4 files, 2.26 MB hosted), plan 0038 (GitHub Actions pilot, verdict GO, run 47533762038) |
| Cross-origin finding (browser cannot fetch MAST) | RESOLVED | recorded in the issue; the dashboard reads only HF, never MAST |
| "Then: filter to a scale the limits allow and record the filter in the charter" | OPEN | the sector-scale run is not planned; plan 0038 "What is left for a full-sector plan" lists the unsettled items (concurrent-job limit, cutting a sector into matrices, 53 GB on the free tier, compaction, MAST under 256 clients, Nix cold start, search seconds per star on a runner, 6.36 times the laptop) |

**Recommendation for #10: close it, after the owner opens one new issue "Sector-scale plan" that carries the OPEN rows
above.** The question the issue asks (does parquet plus duckdb on HF scale?) is answered for a detector, with the sector
projected (plan 0019 verdict: "the format scales, the pipeline does not"; plans 0020, 0021 and 0038 then fixed the pipeline).
Leaving #10 open as the home of a sector plan would keep an answered question open.

### Issue #9, output hierarchy and dashboard

| Acceptance item | Verdict | Evidence |
|---|---|---|
| Decided: Quarto dashboard, browser charts querying HF through duckdb-wasm | RESOLVED | `dashboard/` (Quarto site plus the single-file artifact); plan 0008 |
| Audit every template component, verdict each (use / not applicable) | RESOLVED | plan 0008 "Template components: verdicts" (every row has a verdict) and its status table; plan 0033/0035 pages added later |
| Page per hierarchy level: Star x sector, Signal, Sector, star across sectors | OPEN, partly | built: Sector, Star, Signal, Calibration, Control, Predictions, Details, FAQ, Quiz, Glossary. Deferred in plan 0008: Transit (event), Cadence, Schema, Exceptions pages; "star across sectors" has no page |
| Chart catalogue driving tabsets, with tests | RESOLVED | `dashboard/catalogue.csv`, `test-dashboard-catalogue.R` |
| Deferred components: Mermaid diagrams, Tippy tooltips, nomenclature check, quality-bit badge | OPEN | plan 0008 status table marks each "deferred" |
| Order step (1): one-star read under 2 s in the browser | OPEN | read itself passes (0.49 to 0.61 s, plan 0007); the page does not: Star 2,395 ms and Signal 2,350 ms cold against the 2,000 ms limit, Sector 2,000 ms against 5,000 (plan 0008 "Measured", `plans/run_log.csv` rows `page:*`, 2026-10-29, build 80759ad). Plan 0008 lists three options "needs an owner decision" and none is recorded as chosen |
| Is that timing still true of the current build? | INDETERMINATE | the only `page:*` timing rows in `plans/run_log.csv` are dated 2026-10-29. Since then the pages gained charts, the Predictions, FAQ and Quiz pages, a split of `charts.js` and a larger default text size (CHANGELOG 2026-11-02 to 2026-12-08). Nothing measures the current page load, so neither "still fails" nor "now passes" can be said |
| Hosting | RESOLVED as decided | decided "later when the repo is public"; interim, the single-file artifact is published (`plans/artifact_published.csv`, last 2026-11-15, README links it, HTTP 200 on 2026-12-08); no GitHub Pages site by design |
| Two builds (site and artifact) kept, cost tracked | RESOLVED | `plans/two_builds_cost.csv`, `two_builds_cost_summary.csv` (artifact-only files 19.8% of line changes, 12.3% of build-and-check seconds) |

**Recommendation for #9: keep it open.** It is not done and the next step is not code: first measure the current build
(Step 2), then the owner picks one of plan 0008's three options (accept about 2.4 s cold; a small pure-JavaScript Parquet
reader; a browser-native light-curve file). The deferred pages and components should move to a short list in the issue
or a new issue when the owner decides which still matter (they are listed in plan 0008, not lost).

### Issue #5, charter

| Item | Verdict | Evidence |
|---|---|---|
| Question: reproducible, tested pipeline ranking periodic signals across hundreds of thousands of light curves, honest false-alarm rates | OPEN | one detector (63,412 of 628,730 stars) searched end to end (plans 0020, 0021, 0038 for the runner path); the sector is not run; false-alarm calibration exists for sampled stars (plan 0007, `plans/null_fap_*.csv`) and the detector |
| Done (prototype): one sector processed end to end | OPEN | a detector, not a sector. Projected 230 h on 4 runner jobs, 46 h on 20, 3.7 h on 256 (plan 0038 results; the 20 is a MANUAL figure, issue 51) |
| Injection-recovery gives detection efficiency and false-alarm rate | RESOLVED for the sampled stars and one detector | plans 0007, 0018, 0021, `plans/period_grid_recovery.csv`, `plans/ccd_search_*`; sector-level not run |
| Dashboard shows the hierarchy of #9 | OPEN | see #9 |
| Amendment 2026-11-14: single-star forecast ends once Sector 110 forecasts are scored | OPEN | plan 0037, open issues #11 and #60 (scoring INDETERMINATE on a missing epoch-row cycle) |
| Out of scope respected (no confirming planets, no pixel photometry) | RESOLVED | no such work in `plans/` |

**Recommendation for #5: keep it open.** Its "Done" line needs a sector, which only the sector-scale plan can reach, and its
amendment is still running. Close it when the sector run and the Sector 110 scoring are both recorded.

### Summary

| Issue | Recommendation |
|---|---|
| #10 storage prototype | close, after one new "Sector-scale plan" issue takes its OPEN rows |
| #9 dashboard | keep open; next: re-time the current build, then an owner decision on the 2 s target |
| #5 charter | keep open; closes with the sector run and the Sector 110 scoring |

## Step 2. The smallest remaining slice: time the current dashboard build

Why this slice. It is the only item that decides what to build next on #9 and it is a measurement, not code: the
Star and Signal pages missed 2 s by about 0.35 to 0.4 s on 2026-10-29, the build has changed a lot since, and nobody knows
the current numbers. If Star and Signal now pass, #9's order step (1) is RESOLVED and no reader is built; if they fail
the same way, the owner chooses among plan 0008's three options with fresh numbers, and each option becomes its own plan.
Everything else (deferred pages, sector run) is larger and needs a decision that this slice informs.

Not in this slice: any change to `dashboard/lib/`, any hosted file, any reader library, any MAST fetch, any HF upload.

### Predictions (written now, before timing)

Sector median under 5,000 ms (about 2,000 to 2,600); Star and Signal medians between 2,000 and 3,000 ms, so still above
the 2,000 ms limit; the three-run spread 200 to 500 ms as on 2026-10-29. These could be wrong in either direction (the
bigger default text size and more JavaScript do not change the network chain; a warmer HF CDN could).

### Steps

1. **Red first: a staleness test.** Add a test (in the existing dashboard timing test file) that reads `plans/run_log.csv`
   and fails when the newest `stage == "dashboard"`, `step` starting `page:` rows carry a `git_sha` that is not the commit of
   the newest change under `dashboard/lib/` or `dashboard/*.qmd`. It fails now (rows are from 80759ad, 2026-10-29). A
   second test: it passes on a fixture whose rows carry the current sha, and is INDETERMINATE (exit 3, not a pass) on an
   empty log. Both must be seen failing before the timing run.
2. **Time the current build** with the repo's own scripts, unchanged: `scripts/time_dashboard.mjs` (three cold runs per page,
   fresh Chrome profile, real HF and jsDelivr) and `scripts/record_dashboard_timing.R`, which append `page:sector`,
   `page:star`, `page:signal` rows to `plans/run_log.csv`. The run needs the network and a Chrome, so the owner or the
   owner's session starts it; it is a short job (a few minutes) and fits the laptop-short-run rule.
3. **Apply the limits already in the plan** (Sector 5,000 ms with aim 2,500; Star and Signal 2,000 ms): PASS, FAIL or
   INDETERMINATE per page; a page with fewer than 3 successful runs is INDETERMINATE, not a pass.
4. **Report** the three medians, the spread and a verdict per page in a "Results" section of this plan and as a comment on
   #9. If a page fails, state the critical-path split (database ready, first query, range read) as plan 0008 did; do not
   propose a change in the same commit.
5. **Housekeeping the owner decides** (not done here): open the "Sector-scale plan" issue; close #10; record the 2 s decision.

### Tests that must fail first

| Test | Red because | Green when |
|---|---|---|
| timing rows match the dashboard sources | newest rows are from build 80759ad | step 2 appended rows at the current sha |
| timing check is INDETERMINATE on an empty log | not yet written | test and code in step 1 |
| a page with under 3 runs is not PASS | not yet written | step 3 |
| make-it-fail control: edit a copy of a limit to 1 ms | n/a | the verdict for that copy is FAIL, then restored, recorded beside the result |

### Cost and time tracking (repo rule)

Every stage appends to `plans/run_log.csv`: the three `page:*` timing steps as above (seconds in `seconds_sum`, bytes
transferred in `bytes_in`), plus one row `stage = "plan0041"`, `step = "retime"` with the wall seconds of the whole run and
the number of runs. File sizes: the size of the published artifact folder is already recorded by the build step
(`artifact:folder`, about 42 MB on 2026-11-17); this slice does not rebuild it, so no new size row is expected. The plan's
own cost (agent time, tokens) is reported in the closing comment, not hand-typed into a table.

### Glossary links

Every technical term this slice puts on a page or in a comment is linked to its entry in `dashboard/glossary.json` (shown
at `dashboard/glossary.qmd`): cadence, light curve, cold read, range request, Parquet, DuckDB, shard, SNR, false-alarm
rate. A term with no entry gets an entry first (same commit), through the repo's glossary generation, not typed ad hoc.

### What needs the owner

- **Closing #10, #9, #5:** the owner's explicit verb per issue; this plan only recommends (#10 close, #9 and #5 keep).
- **The "Sector-scale plan" issue** (a new, owner-created issue) and whether it carries the open items of plan 0038.
- **The 2 s decision** on plan 0008's options after the new timing, if Star or Signal still fail.
- **Running the timing** (a real Chrome and the network), unless the owner allows the session to.
- **MANUAL figures:** 20 concurrent GitHub Actions jobs for a public repository on the owner's plan (issue 51), and the HF
  storage position for about 53 GB in about 10,000 files (read the current page, not the 2026-11-03 reading). Both belong to
  the sector-scale plan, not to this slice.

## Open questions

1. Is a Sector-scale plan wanted next, or the dashboard 2 s decision first? This plan assumes the cheap measurement first.
2. Should the deferred pages (Transit, Cadence, Schema, Exceptions, star across sectors) be kept as a list in #9 or split to
   their own issue?
3. Does the owner want #5's "sector" reading kept as written, or amended to "one detector" (a charter change, so the owner's
   decision, as for the 2026-11-14 amendment)?

## Revision 2026-12-12: the staleness test in Step 2 (review points F3, F4, F5)

A review of this plan found Step 1 sound and Step 2's staleness test wrong in three ways. The original text above is kept
as written; where it disagrees with this section, this section governs.

- **F3 (supersedes Step 2 item 1, and the first row of "Tests that must fail first"):** the recorder writes the commit it
  runs on (`git rev-parse HEAD`), not the newest dashboard commit, and a squash merge drops a branch's commit ids from
  main (the id `80759ada0bad` in the 2026-10-29 rows is not in the repository). So a commit id cannot say whether the
  dashboard changed. A timing row now records a SHA-256 (a 64-character fingerprint of file contents) of the dashboard
  sources, in a new last column `source_hash` of `plans/run_log.csv`, and the check compares it with the hash of the
  sources now. FRESH = same hash; STALE = different hash; INDETERMINATE (exit 3) = the recorded value is missing, empty,
  not a 64-character lower-case hex string, or the newest batch holds two different hashes. It is never a pass or a fail.
  Code: `R/dashboard_staleness.R`; command: `scripts/check_dashboard_timing_fresh.R`; tests:
  `tests/testthat/test-dashboard-staleness.R`.
- **F4 (supersedes Step 2 item 3's clause "a page with fewer than 3 successful runs is INDETERMINATE", and the third row of
  the test table):** dropped. The unchanged judge `scripts/dashboard_timing_judge.mjs` already decides it ("the verdict
  holds whatever they took", around line 63), and a second rule here would contradict it. The other two tests the table
  listed as "not yet written" already exist: the 1 ms limit (`test-dashboard-timing.R`, "an impossible limit gives 1": the
  harness exits 1 and prints `verdict: FAIL` on `--limit star=1`) and "no time" (the same test file: a page that never
  becomes ready gives exit 3 and `verdict: INDETERMINATE`; a run with no time is kept with an empty value). The staleness
  check does not look at run counts: it dates a timing, it does not judge it.
- **F5:** the hashed source set is every file under `dashboard/` except `dashboard/tests/`, the Quarto cache
  (`.quarto/`), the artifact build output (`_artifact/`, `_site/`) and `*.quarto_ipynb`. That covers `dashboard/lib/`,
  `dashboard/css/`, every `.qmd`, the includes (`_head.html`, `_nav.html` and the other `_*` files), `glossary.json` and
  `catalogue.csv`, not only `lib/` and `*.qmd`. A test changes one css file and sees the hash change.

Applied to the existing last timing (2026-10-29, nine rows): INDETERMINATE (exit 3). Those rows were written before the
column existed, so no source hash was recorded, and the commit id they carry cannot be compared (F3). It is not STALE,
because nothing recorded can show the sources differ; it is not FRESH. The next timing run (needs the owner, Step 2 item
2) records the hash, after which the check gives FRESH or STALE. The `source_hash` column is added to the file the first
time rows are appended; the committed rows are not rewritten by this revision.

## Results

Run 2026-12-13 (13:35 UTC). The site was built with `scripts/build_dashboard.R` (build checks passed) and timed with the
unchanged `scripts/time_dashboard.mjs` and limits: 3 cold loads per page (fresh headless Chrome profile, empty cache),
real Hugging Face and jsDelivr. Times are milliseconds to the first chart or table. The values are recorded in
`plans/run_log.csv`: stage `dashboard`, steps `page:*` (run labels `dashboard-timing-20261213T133530Z-r1` to `-r3`), and
stage `plan0041`, step `retime` (wall seconds of the timing run; the run count, 9, is in the run label because the log
has no column for it).

| Page | Runs (ms) | Median | Spread (slowest minus fastest) | Limit | Verdict | Median on 2026-10-29 |
|---|---|---|---|---|---|---|
| Sector | 1625, 1414, 1279 | 1414 | 346 | 5000, aim 2500 | PASS, aim met | 2000 |
| Star | 2154, 1900, 1480 | 1900 | 674 | 2000 | PASS | 2395 |
| Signal | 1431, 1685, 1415 | 1431 | 270 | 2000 | PASS | 2350 |

Overall verdict PASS (exit 0). No page fails, so no critical-path split is required and no code change is proposed.

**Read the Star verdict with care.** Its median is 100 ms under the limit, one of its three runs was over (2154 ms) and
its spread is 674 ms. Three runs cannot separate 1900 ms from 2000 ms on this network.

**Predictions against outcomes.**

| Prediction | Outcome |
|---|---|
| Sector median under 5,000 ms, about 2,000 to 2,600 | under 5,000: right; the range: wrong (1414, faster) |
| Star and Signal medians between 2,000 and 3,000 ms, still above the limit | wrong: 1900 and 1431, both under the limit |
| Three-run spread 200 to 500 ms | right for Sector and Signal; wrong for Star (674) |

**What this does not say.** Why the pages are faster than on 2026-10-29 is not known: the build and the network both
differ and no side-by-side comparison of the old and new build was run. The laptop was busy during the run (load average
about 17, other processes using several processor cores), which was not controlled for. The result is a cold load from
this laptop and network only.

**Controls.**

| Check | Result |
|---|---|
| `scripts/check_dashboard_timing_fresh.R` | FRESH, exit 0 (recorded and current source hash equal) |
| Make it fail: a 1 ms limit on all three pages (`--limit page=1`, the file of limits untouched) | FAIL on all three, exit 1; medians of that second set of loads 1330, 1477, 1527 (not recorded) |

A first 1 ms control also gave FAIL on all three (medians 1322, 1505, 1534, not recorded); it was repeated only to
capture the exit code.

Glossary: the glossary has entries for Parquet, DuckDB and light curve; "cold load" and "range request" (a request for
part of a file) have none. None was added here, because any change under `dashboard/` would make this timing STALE.
