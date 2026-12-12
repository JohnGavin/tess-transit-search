# Plan 0040: the hand-entered constants of #51 and the rename of #34 (GitHub issues #51 and #34)

Written 2026-12-12, branch `fix/manual-constants-51`. A plan only: no code, test or config is changed by this commit. Nothing
was downloaded; the evidence is the repository at `origin/main` (`git grep`) and the two issue bodies.

Terms used. A waiver is a recorded decision to keep a hand-entered value, with the reason and the address of its
documentation. Zenodo is the research-data archive that holds the pre-registered record. Frozen code is the record's own
scripts, whose outputs the record says it will post.

## Step 1: premise check

| Item | Verdict | Evidence |
|---|---|---|
| #51 a: `# MANUAL` marker on the four-outcome constants (3, 0.95, 10, 100) | OPEN | `config.R:386` carries `# MANUAL: no machine-readable source; see #51` over `s110_prereg_timing_k`, `s110_prereg_min_sensitivity`, `s110_prereg_min_cadences`, `s110_prereg_min_pool_windows` (lines 387 to 390) |
| #51 b: a machine-readable source for them exists in the record's frozen code | INDETERMINATE | plan 0037 (lines 151 to 162) says the frozen code defines the outcome and the README says its outputs will be posted; no copy of the code is in the repository (`git ls-files data` is empty; `plans/prereg_zip_*.csv` hold no threshold), and no download is allowed here |
| #51 c: a guard reads each value back from a quote | RESOLVED, with a gap | `tests/testthat/test-s110-score.R:354-361` reads the four values from the verbatim quote in plan 0037. The quote is itself a hand transcription of the PDF, so the guard proves config equals quote, not quote equals record |
| #51 d: the middle value (20) of `pilot_projection_jobs` | OPEN | `config.R:936` marks it `# MANUAL`; `tests/testthat/test-pilot-record.R:309-318` asserts the marker and `#51`. The 256 is also typed and is GitHub's matrix limit (plan 0038, line 77) |
| #34 a: repository renamed | RESOLVED | `.claude/CLAUDE.md:6` records the rename on 2026-12-05; the issue body's remote is `JohnGavin/tess-transit-search` |
| #34 b: umbrella folder and `.claude/CLAUDE.md` location | RESOLVED | `.claude/CLAUDE.md:7` names the subfolder and the umbrella |
| #34 c: live files still naming the old repo or path | OPEN | list under Step 3 |
| #34 d: local tooling outside the repo (memory folder, roborev, scheduled jobs, Hugging Face names) | INDETERMINATE | outside the repository; cannot be read from here |

## Step 2: #51, a source or a waiver, constant by constant

| Constant | Machine-readable source? | Outcome |
|---|---|---|
| 3 (timing tolerance factor) | Possibly, as a literal in the record's frozen code | Keep `# MANUAL` for now; replace by a parser only if the code has it |
| 0.95 (minimum sensitivity) | Same | Same |
| 10 (usable cadences) | Same | Same |
| 100 (noise-pool windows) | Same | Same |
| 20 (free-plan concurrent jobs) | No: GitHub's documentation page is prose, not a data file | Waiver: put the documentation URL in the comment on `config.R:936`, with the date it was read |
| 256 (matrix limit) | No: same page | Waiver, same comment |

**For the four constants, the decision is conditional and is the owner's**: the first action is a read-only fetch of the record's
frozen code (one `GET` of the record's file list, saved under `data/` with its SHA-256, by committed parser code, not by the
model). If it holds the four values as literals or a settings file, a parser extracts them and `config.R` takes them from it
(the `# MANUAL` marker goes). If it does not, the correct outcome is a waiver: keep the values, name the record URL, the DOI
(`10.5281/zenodo.23175179`), the file, Table 4 and Section 4.4 in the comment, and say "no machine-readable source" once.

**A test that fails if a constant drifts from its source.** Two tests, both to be seen failing once before they are trusted:

1. If the frozen code is fetched: `tests/testthat/test-prereg-constants-source.R` parses the saved copy and asserts each
   `CONFIG$s110_prereg_*` equals the parsed value. Red input: set `s110_prereg_min_sensitivity` to 0.9 in a scratch copy of
   `config.R` and confirm the test fails on that name for that reason; restore and confirm green. Positive control: the parser
   run on a fixture with a different value returns that value (so the test cannot pass on an empty parse); a parse that finds
   fewer than four values is INDETERMINATE (exit 3 style, `skip` with a reason is not allowed), never a pass.
2. If it is not (waiver): keep the existing read-back test, and add a check that the `# MANUAL` block of `config.R` names the
   record URL and DOI, and that the sha256 of the PDF in plan 0037 equals the one the record lists. Red input: remove the DOI
   from the comment in a scratch copy and confirm failure.

For 20 and 256: extend `test-pilot-record.R:309-318` to require a `https://docs.github.com/` URL on the `config.R:936` line.
Red input: delete the URL from a scratch copy.

Order of work, one PR: (1) fetch and save the frozen code (owner decision, see questions); (2) parser plus tests, or the waiver
comments plus the two tests; (3) close #51 once each item has a source or a recorded waiver.

## Step 3: #34, what remains

Live edits (git grep of `astrostatistics`, excluding CHANGELOG and plan history):

| File | Line | What it is | Proposal |
|---|---|---|---|
| `config.R` | 272, 497 | `exofop_user_agent` and `faq_user_agent` = "astrostatistics research pipeline" | Rename to the project name. Not a rename of history, but a changed request header: a test and a plan note are needed, and the owner decides because servers may log it |
| `scripts/migrate_issues_to_github.R` | 17 | `REPO <- "JohnGavin/astrostatistics"` | One-off migration script. GitHub redirects the old name; either keep as history with a dated comment, or update. Prefer a dated comment |
| `ISSUES.md`, `plans/issues_md_github_map.csv` | many | Links to `JohnGavin/astrostatistics/issues/N` | History of the migration; the redirect works. Leave; add one line at the top of ISSUES.md saying the repo was renamed. Not a link rewrite |
| `tests/expected_skips.csv`, `tests/testthat/helper-ci-budget.R`, `test-ci-budget.R` | 14, 1, 1 | Issue references `astrostatistics#39` | Leave (issue references, redirect works) or rename to `tess-transit-search#39`; trivial |
| `plans/0035-faq-quiz.md` | 1, 15 | Old-repo links | Plan history: leave |
| `README.md:17`, `README.qmd:25` | | "an astrostatistics umbrella" | Correct as written (it names the umbrella); leave |
| `.gitignore:2`, `.claude/CLAUDE.md:12` | | `astrostatistics.md` symlink to personal notes outside the repo | Owner's notes file; its name is the owner's choice |

Needs the owner:

- Whether to rename the two user-agent strings (outward-facing).
- Re-keying local tooling outside the repo (Claude Code memory folder, roborev configuration, scheduled jobs such as the
  worktree clean-up job, r-universe or CI settings that name the repository) and whether the Hugging Face dataset names or
  descriptions carry the old name. I cannot read these from the repository.
- Whether #34 closes once the live edits are done, or stays open for the Euclid project that the issue mentions.

## Open questions for the owner

1. May a read-only fetch of the record's frozen code (Zenodo 23175179) be made, to decide parser versus waiver for the four constants?
2. User-agent strings: rename now, or leave?
3. #34: after this plan's edits, close, or keep open for the Euclid subproject?

## Results

(To be added in a separate commit after the work, with the red-then-green evidence of each test.)

## Revision 2026-12-12 (after a review of this plan; the text above is left as written)

Terms. A waiver is a recorded decision to keep a hand-typed value, with its reason and the address of its documentation.
The frozen code is the pre-registered record's own Python scripts.

- **#51 goes ahead on the waiver path only.** The four-outcome constants (3, 0.95, 10, 100) and the two GitHub limits (20, 256)
  keep their values; each `# MANUAL` comment in `config.R` now says "WAIVER", names the source, the reason and `#51`.
- **Premise check on the frozen code (the question the plan left open).** The kept copy of the record's ZIP
  (`data/prereg/tic4206066_S110_prereg_final.zip`, plan 0028, read locally, no request) holds Python code for the rule. In
  `s110_final.py`, `SENS_MIN = 0.95` and `MIN_POOL = 100` are named constants; the factor 3 appears only inline
  (`tolerance_min=3 * s_tot`) and the 10 only inline (`len(lc["t"]) < 10`). So a parser would read two named constants and
  scrape two inline numbers from source text. Not built: the ZIP is gitignored, so such a test would need `data/`, which CI
  does not have, and a skip is not allowed. The values agree with the plan 0037 quote. Whether to build the parser anyway is
  the owner's call.
- **Tests (no dependence on `data/`).** `test-s110-score.R` test 5b: the comment block above the four settings contains
  "WAIVER", "MANUAL", `#51` and the record's address, derived from `CONFIG$prereg_record_url` (not typed twice).
  `test-pilot-record.R` (job counts): the `pilot_projection_jobs` line contains "WAIVER" and a `https://docs.github.com/` address.
  Each was seen failing on a scratch edit (address removed), then green after restoring.
- **#34 item d is RESOLVED, and the user-agent rename is dropped.** The comments of #34 record the inventory (2026-12-05) and the
  re-key, rename and move as done; the two user-agent strings in `config.R` are deliberately unchanged, because changing a
  config value would make fetch targets outdated. Only `scripts/migrate_issues_to_github.R:17` could remain, and the inventory
  lists it as a one-off record: not changed here. This change does not close either issue.
- Open for the owner: the docs.github.com address in the comment was not re-read in this change (no network); please confirm it.
