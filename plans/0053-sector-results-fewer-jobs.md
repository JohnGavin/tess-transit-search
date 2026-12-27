# Plan 0053: keep the search results, store less, and stop jobs queuing (GitHub #85)

- **What:** the three changes to the [whole-sector run](0049-sector-scale.md) that the owner accepted on 2026-12-27 ("yes to all three").
- **Change 1, results:** every star gets a saved status, and every star with usable data gets a saved search result. A new check fails the stage if one is missing.
- **Change 2, size:** for the stars still to run, only the 10-minute and 30-minute averages are stored: about 47 GB for the whole sector instead of 173 GB.
- **Change 3, waiting:** each job handles 10 batches of 250 stars, and one start launches at most 10 jobs, so no job waits for another.
- **First run after this is built:** search the 27,279 stars of stage 1 again from their stored data, and fetch again the 219 that have none. About 3 hours on GitHub.
- **You decide later, before stage 2:** at 10 jobs at a time the whole sector takes about 93 hours, over your limit of 72. Either raise the limit or allow 13 or more jobs. Nothing here depends on the answer.

| Step | What happens | Needs from the owner |
|---|---|---|
| 1. Build | code and tests, no run | nothing |
| 2. Fill the gap in stage 1 | one start, 10 jobs | nothing: it is part of change 1 |
| 3. Check for the end of stage 2 | code only | nothing |
| 4. Stage 2 | 5 starts of about 3.6 hours each | a written go-ahead, and the 72-hour decision |

Written before any code for it exists. The rules below are not edited after a run; results go in a separate section.

<details>
<summary>Terms used</summary>

- **Shard:** a batch of 250 stars processed as one unit.
- **Unit:** one shard in the numbered list of 2,523 (the column `job` of the job list). The numbers do not change.
- **Runner job:** one GitHub machine. Until now it did one unit; now it does up to 10.
- **Dispatch:** one start of the GitHub workflow. **Chunk:** the units one dispatch covers.
- **Light curve:** a star's brightness against time. **Full cadences:** the light curve at its original time step.
- **Usable star:** a star with at least one row left after the quality cuts.
- **Status row:** one row per star saying whether its file was fetched and how many rows were kept.
- **Search row:** one row per usable star with the strongest repeating dip found, or the error the search raised.
- **Gate:** the check that ends a stage. **Item 1, 2, 4, 7, 8:** the numbered rules of plan 0049.
- **HF, the Hub:** Hugging Face, where the files are stored.

</details>

<details>
<summary>Where the numbers come from</summary>

Computed from `plans/sector_one_detector_jobs.csv` and `plans/ccd_slice_selection.csv`.

| Figure | Value |
|---|---|
| stars in stage 1; with usable data; without | 27,279; 27,060; 219 |
| fetches that failed in stage 1 | 0, so the 219 were fetched but had no usable row |
| shards in stages 1, 2, 3 | 110, 436, 1,977 |
| median setup of a job; median of the rest of a unit | 79 s; 1,264 s |
| median search part of a unit | 765 s |
| start-up without a queue | 53 s |

A runner job of S units, taken as runs of S consecutive units of stage 1, and the whole sector at 10 jobs at a time (`ceiling(ceiling(2,523 / S) / 10)` rounds):

| S | median job | longest job | rounds | hours |
|---|---|---|---|---|
| 9 | 3.23 h | 3.57 h | 29 | 94 |
| 10 | 3.56 h | 3.98 h | 26 | 93 |
| 11 | 3.96 h | 4.34 h | 23 | 91 |

S = 10 is chosen: its longest job stays under the 4 hours of plan 0049 item 2 (two thirds of GitHub's 6). S = 11 does not.
The 47 GB is the figure of plan 0049, "Results". It is not judged here; the gate judges measured bytes.

</details>

<details>
<summary>Change 1: save the results, and check that they are there</summary>

**Two new files per shard,** beside the light-curve files:

- `status/shard-NNNNN.parquet`: one row per star of the shard, from the manifest the fetch already makes (star, status, message, rows kept, magnitude, camera and CCD from the file header), plus `source`: `fetched` or `rebuilt_from_hosted`.
- `search/shard-NNNNN.parquet`: the rows `search_shard()` already returns, one per usable star, errors included.

Messages pass through `ccd_search_safe_message()`, which withholds local paths. A shard with no usable star now uploads its status file, instead of uploading nothing.

**The check (`results`), at every stage.** After the upload, a step without the token reads both hosted files back and prints counts. For each unit it compares the star ids with the ids the job list gives that unit.

- FAIL: a star with no status row, or with two; a status row for a star not in the unit; a usable star with no search row and no recorded search error, or with two; a search row for a star that is not usable.
- INDETERMINATE: a unit did not report, or the Hub could not be read.
- PASS: otherwise. FAIL outranks INDETERMINATE.

A search error counts as recorded here. How many are allowed stays with the existing search-error rule (2 %).

**Filling stage 1** (a new choice of the workflow, `one_detector_results`; not a new stage). For each of the 110 units:

1. Download the hosted full-cadence file. Its size and SHA-256 must equal the Hub's listing, and its rows and stars must equal the committed job table.
2. Search it with the same code and settings.
3. Stars in the file get a status row with `source` = `rebuilt_from_hosted`. What the file does not hold (magnitude, camera, CCD, message) is empty, not guessed.
4. The other stars are fetched again and get a normal status row.
5. Upload the two new files only, under the new label `one-detector-results-1`. Nothing already stored is changed.

If a star fetched again now has usable rows, its unit reports it by count and the check reads FAIL (a usable star with no stored light curve). The owner then decides; nothing is added silently.

The `results` reading of this run is recorded beside the stage 1 gate as its own table. The recorded stage 1 gate (FAIL) is not rewritten.

</details>

<details>
<summary>Change 2: store the averages only</summary>

- For stages 2 and 3 the stored layers are `cadences_10min`, `cadences_30min`, `status` and `search`. The full cadences and the per-star file are made on the runner (the search needs the full cadences) and are not uploaded.
- The layers are one setting in `config.R`. Stage 1 keeps all its files; nothing is deleted.
- The read back after an upload compares the 10-minute file, because the full file is no longer stored.
- **Size rule (item 4).** The bound (100 GB, whole account) and the outcomes do not change. The bytes per star used for the stars still to run come only from accepted copies stored with the current layers. Stage 1's bytes count in full as already stored. With no such copy yet, the rule is INDETERMINATE, unless the known part is already over the bound, which is FAIL.
- Cost of this change: a reader who wants the full time step of a stage 2 or 3 star fetches it from the archive.

</details>

<details>
<summary>Change 3: ten units per job, ten jobs per start</summary>

- `sector_shards_per_job` becomes 10, and a new setting caps a dispatch at 10 runner jobs. A chunk is therefore at most 100 units. Stage 1 has 2 chunks, stage 2 has 5, stage 3 has 20. Units keep their numbers and order.
- The preflight turns the units of a chunk (or the units named in `only`) into at most 10 runner jobs and refuses more.
- **Exception:** the fill of stage 1 is one dispatch of 110 units in 10 jobs of 11, because it does not fetch or write light curves: about 11 x 765 s = 2.4 h of search.
- **Inside a job:** one setup, then each unit in its own R process. Memory per process stays as measured, and a unit that fails does not stop the others. The order is: compute all units, upload all finished units (the only step with the token), read all back. The job ends as failed if any unit failed. A failed unit is run again alone under a new label.
- **Time limit of a job:** 300 minutes, under GitHub's 360. The longest job above is 239 minutes.
- **Log lines** carry the unit number, because two units of one job can have the same shard number on different detectors. The parser refuses a unit that the job was not given, a unit reported twice in one label, and a line without a number in a job of several units. Logs of stage 1 still parse as before.

**How two rules of plan 0049 read a job of several units.** Fixed now, before any such job has run:

- **Item 7 (start-up at most 10 % of the job):** per runner job. The start-up includes any wait in the queue, as the owner decided on 2026-12-26. The job seconds are the setup plus all its units.
- **Item 8 (job time at most 1.25 times the pilot):** the pilot's job was one shard, so the compared value is the runner job's seconds divided by its units, and the median of that over the jobs.

Memory, completeness, commits, archive refusals and search errors stay per unit.

</details>

<details>
<summary>What is built, in order, and how it is checked</summary>

One pull request holds step 1. Tests are written first and seen failing.

1. Settings, job list, chunks and the grouping into runner jobs (`R/sector_jobs.R`, `scripts/sector_preflight.R`).
2. The two result files and the choice of layers, in a new file `R/sector_results.R`. The functions shared with the pilot and the full-detector run (`R/shard_stream.R`, `R/shard_upload.R`, `R/ccd_search.R`, `R/pilot_shard.R`) keep their behaviour for those callers.
3. The job script and the workflow (`scripts/sector_shard.R`, `.github/workflows/sector-run.yml`).
4. The fill of stage 1.
5. The parser, the `results` rule, items 4, 7 and 8 as above, and the recorder for a chunk and for the fill.
6. `scripts/record_sector_gate.R --check` must still reproduce the two committed stage 1 tables exactly.

Tests that must be able to fail, each on made-up data:

- a missing, a doubled and an unexpected status row; a usable star with no search row; a doubled search row; a search error that is recorded (allowed);
- a shard with no usable star: status stored, no search row, PASS;
- a hosted file whose size, SHA-256, rows or stars differ from the record: the fill stops for that unit;
- one unit of ten that crashes: nine are uploaded, the job fails, the parser names the tenth;
- two units with the same shard number on two detectors in one job;
- the token is present in the upload step only; the full cadences are never in the upload list of stages 2 and 3;
- a chunk of 101 units or 11 jobs is refused;
- item 7 and item 8 on a job of ten units give the hand-computed values.

**Not in this pull request:** the end-of-stage-2 check needs items 1 and 3 wired into the recorder. That is the next pull request, before stage 2 starts.

</details>

<details>
<summary>Risks, and what this plan does not claim</summary>

- **Longer jobs lose more when a machine dies.** Up to 3.6 hours of one job is lost, and its units run again. Files are uploaded once per job, after all units are computed, because the token must stay out of the steps that fetch.
- **The queue can still be non-zero** if other workflows of the account are busy. The rule counts that wait as written.
- **Item 1 (72 hours) is expected to be missed at 10 jobs at a time:** 26 rounds of 3.56 h are 93 hours. At 13 jobs it is 20 rounds, 71 hours. The owner chooses before stage 2: a higher limit in hours, or more jobs at a time. The account's own number of allowed jobs stays out of this repository.
- **Bytes per star of the two averages are not yet measured by code** on a run that stores only them. Stage 2 measures them.
- The results of the fill are the search as run on 2026-12-27 or later, not the rows of the first run, which were not kept. Same code and settings, so the counts must match; this is checked through the committed job table.

</details>
