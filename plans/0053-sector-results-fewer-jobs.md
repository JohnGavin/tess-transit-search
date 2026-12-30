# Plan 0053: keep the search results, store less, and stop jobs queuing (GitHub #85)

- **What:** the three changes to the [whole-sector run](0049-sector-scale.md) that the owner accepted on 2026-12-27 ("yes to all three").
- **Change 1, results:** every star gets a saved status, and every star with usable data gets a saved search result. A new check fails the stage if one is missing.
- **Change 2, size:** for the stars still to run, only the 10-minute and 30-minute averages are stored: about 47 GB for the whole sector instead of 173 GB.
- **Change 3, waiting:** each job handles 8 batches of 250 stars (10 until 2026-12-30), and one start launches at most 10 jobs, so no job waits for another.
- **Status, 2026-12-27:** built, and the first run is done. All 27,279 stars of stage 1 have a saved status, and all 27,060 with usable data have a saved search result. The check reads PASS.
- **You decided, 2026-12-30:** at 10 jobs at a time, stages 2 and 3 need about 120 hours of running, over the old limit of 72. The limit is now 130 hours, and each job has 8 batches instead of 10. The first run showed why (first fold; last fold for what changed).

| Step | What happens | Needs from the owner |
|---|---|---|
| 1. Build (done) | code and tests, no run | nothing |
| 2. Fill the gap in stage 1 (done) | a trial of one batch, then one start of 10 jobs | nothing |
| 3. Prepare the check that will end stage 2 (time, and speed of finding a star): [plan 0054](0054-stage-2-check.md) | code, then a rehearsal on stage 1 | a go-ahead for the rehearsal |
| 4. Stage 2 | about 23 hours in all (6 starts) | a written go-ahead; the 130-hour limit is decided |

Written before any code for it exists, and corrected after one review (last fold). The rules below are not edited after a run; results go in a separate section.

<details>
<summary>Results, 2026-12-27: stage 1 is complete, and slow machines matter</summary>

**The check.** Recorded by `scripts/record_sector_gate.R` in [`sector_one_detector_results_gate.csv`](sector_one_detector_results_gate.csv) and [`sector_one_detector_results_jobs.csv`](sector_one_detector_results_jobs.csv), from two runs: a [trial of one unit](https://github.com/JohnGavin/tess-transit-search/actions/runs/52164461201) and [the other 109](https://github.com/JohnGavin/tess-transit-search/actions/runs/52165279030).

| Reading | Value |
|---|---|
| gate; units reported | PASS; 110 of 110 |
| stars assigned; with a status row | 27,279; 27,279 |
| usable stars; with a search row | 27,060; 27,060 |
| search errors; rows missing, doubled or unexpected | 0; 0 |
| stars fetched again; failed; now usable | 219; 0; 0 |
| units whose search counts differ from the first run | 0 |
| bytes added on the Hub | 2.6 MB |
| longest wait in the queue | 3 s |
| highest memory of one process | 631 MB |

The recorded stage 1 gate stays FAIL. This table stands beside it.

**What was not expected.** The run took 3.6 hours, not about 3. GitHub's machines differ in speed, and a job of several units stays on one machine. Search time per unit, median within a job: 575 to 591 s in four jobs, 703 to 747 s in three, 1,107 to 1,123 s in the other three.

The table below ("Where the numbers come from") joined consecutive units of stage 1, which had run on different machines, so slow and fast ones averaged out. That hid the slow case. The first run of stage 1 shows the same three speeds. With its full shards sorted by search time (under 700 s, 700 to 1,000 s, over 1,000 s; [`sector_machine_speeds.csv`](sector_machine_speeds.csv)):

| Machine | Shards | One unit, without setup | A job of 10 units | A job of 8 units |
|---|---|---|---|---|
| fast | 39 | 1,007 s | 2.8 h | 2.3 h |
| middle | 44 | 1,291 s | 3.6 h | 2.9 h |
| slow | 26 | 1,703 s | 4.8 h | 3.8 h |

- **Ten units do not fit on a slow machine.** No unit starts after 4 hours, so a slow job leaves its tenth unit for another start. The 4 hours limit when the last unit may start, not when the job ends; the hard limit is the 300 minutes of the job. Eight units fit.
- **A start ends with its slowest job,** and most starts of 10 jobs hold a slow one. A simulation that draws each job's speed from the stage 1 shards gives the hours below for stages 2 and 3 together. They are the median of 1,500 draws, with the 5 % to 95 % range in brackets:

| Units per job | 10 jobs at a time | 14 jobs at a time |
|---|---|---|
| 8 | 120 h (117 to 122), 31 starts | 87 h (85 to 89), 22 starts |
| 10 | 112 h (110 to 114), 27 starts, with units left over and run again | 83 h (81 to 85), 20 starts |

The script is [`scripts/sector_time_estimate.R`](../scripts/sector_time_estimate.R); it writes [`sector_time_estimate.csv`](sector_time_estimate.csv), and `--check` recomputes it. The simulation assumes that machines are drawn at random in the proportions of stage 1, and that a job keeps one speed. It leaves out pauses between starts and any failed unit, so the real spread is wider than the ranges. The proposed 130 hours leaves about 10 for them.

**Item 1 as worded reads lower than the real time,** because it uses the median job: 33 starts of 2.9 h are about 95 hours at 8 units. The wording stays; the hours that starts really took will be reported beside it.

**Proposed to the owner, not decided:** a limit of 130 hours, 10 jobs at a time, 8 units per job. No setting is changed here.

</details>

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

A runner job of S units, taken as runs of S consecutive units of stage 1, with the start-up. Each stage is started separately, so the starts are counted per stage:

| S | median job | longest job | starts at 10 jobs (stages 1 + 2 + 3) | hours |
|---|---|---|---|---|
| 9 | 3.23 h | 3.58 h | 2 + 5 + 22 = 29 | 94 |
| 10 | 3.56 h | 3.995 h | 2 + 5 + 20 = 27 | 96 |
| 11 | 3.97 h | 4.36 h | 1 + 4 + 18 = 23 | 91 |

S = 10 is chosen: its longest job stays under the 4 hours of plan 0049 item 2 (two thirds of GitHub's 6), though by about 20 seconds only. S = 11 does not.
At S = 10, 13 jobs at a time need 21 starts (75 hours) and 14 jobs need 20 (71 hours). These hours use the median job. A start ends with its slowest job, so 27 starts could take up to about 107 hours.
The 47 GB is the figure of plan 0049, "Results". It is not judged here; the gate judges measured bytes.

</details>

<details>
<summary>Change 1: save the results, and check that they are there</summary>

**Two new files per shard,** beside the light-curve files:

- `status/shard-NNNNN.parquet`: one row per star of the shard, from the manifest the fetch already makes (star, status, message, rows kept, magnitude, camera and CCD from the file header), plus `source`: `fetched` or `rebuilt_from_hosted`.
- `search/shard-NNNNN.parquet`: the rows `search_shard()` already returns, one per usable star, errors included.

Messages pass through `ccd_search_safe_message()`, which withholds local paths. A shard with no usable star now uploads its status file, instead of uploading nothing.

**The check (`results`), at every stage.** After the upload, a step without the token reads the hosted files back and prints counts. It compares three lists of star ids per unit:

- **assigned:** the stars of the unit, from the file the setup step writes (the job list itself holds no star ids);
- **usable:** the stars in the hosted 10-minute file (for the fill of stage 1, the hosted full-cadence file), never the status file's own word;
- **searched:** the stars in the hosted search file.

- FAIL: an assigned star with no status row, or with two; a status row for a star not assigned; a usable star with no search row, or with two; a search row for a star that is not usable; a search row with an empty status; a status row whose rows kept differ from the light-curve file (the sum of `n_points` in the 10-minute file; for the fill, the row count of the full file); counts that differ from the unit's compute line.
- INDETERMINATE: a unit did not report, or the Hub could not be read.
- PASS: otherwise. FAIL outranks INDETERMINATE.

A search error is a row with the status `search_error`, so it counts as recorded here. How many are allowed stays with the existing search-error rule (2 %).

**Filling stage 1** (a new choice of the workflow, `one_detector_results`; not a new stage). For each of the 110 units:

1. Download the hosted full-cadence file. Its size and SHA-256 must equal the Hub's listing, and its rows and stars must equal the committed job table.
2. Search it with the same code and settings.
3. Stars in the file get a status row with `source` = `rebuilt_from_hosted`. What the file does not hold (magnitude, camera, CCD, message) is empty, not guessed.
4. The other stars are fetched again and get a normal status row.
5. Upload the two new files only, under the new label `one-detector-fill-1`. Nothing already stored is changed.

Three more conditions, for the fill only. A star fetched again whose status is not `ok` (a failed download or a file that cannot be read) makes its unit INDETERMINATE, because stage 1 recorded it as fetched: the status is not written over with a worse reason, and the unit is run again. Search counts that differ from the committed job table are FAIL. A unit that was not run is INDETERMINATE.

If a star fetched again now has usable rows, its unit reports it by count and the check reads FAIL (a usable star with no stored light curve). The owner then decides; nothing is added silently.

The `results` reading of this run is recorded beside the stage 1 gate as its own table. The recorded stage 1 gate (FAIL) is not rewritten.

</details>

<details>
<summary>Change 2: store the averages only</summary>

- For stages 2 and 3 the stored layers are `cadences_10min`, `cadences_30min`, `status` and `search`. The full cadences and the per-star file are made on the runner (the search needs the full cadences) and are not uploaded.
- The layers are one setting in `config.R`. Stage 1 keeps all its files; nothing is deleted.
- The read back after an upload compares the 10-minute file, because the full file is no longer stored. For a shard with no usable star it compares the status file.
- **Size rule (item 4).** The bytes are those of the files uploaded, read from the upload line of the log. Today the recorder takes the compute line, which counts all four files written; for stage 1 the two are equal. The bound (100 GB, whole account) and the outcomes do not change. The bytes per star used for the stars still to run come only from accepted copies stored with the current layers. Stage 1's bytes count in full as already stored. With no such copy yet, the rule is INDETERMINATE, unless the known part is already over the bound, which is FAIL.
- Cost of this change: a reader who wants the full time step of a stage 2 or 3 star fetches it from the archive.

</details>

<details>
<summary>Change 3: ten units per job, ten jobs per start</summary>

- `sector_shards_per_job` becomes 10, and a new setting caps a dispatch at 10 runner jobs. A chunk is therefore at most 100 units. Stage 1 has 2 chunks, stage 2 has 5, stage 3 has 20. Units keep their numbers and order.
- The preflight turns the units of a chunk (or the units named in `only`) into at most 10 runner jobs and refuses more.
- **Exception:** the fill of stage 1 is one dispatch of 110 units in 10 jobs of 11, because it does not fetch or write light curves: about 11 x 765 s = 2.4 h of search.
- **Inside a job:** one setup step writes a file with the target list and the detector of each star. Each unit then runs in its own R process and reads that file. Memory per process stays as measured, and a unit that fails does not stop the others. The order is: compute all units, upload all finished units (the only step with the token), read all back. The job ends as failed if any unit failed. A failed unit is run again alone under a new label.
- **One folder per unit number.** The working folders are named by shard number today, so a second unit with the same shard number on another detector would be given the first one's stars. That cannot happen in a whole chunk, but it can in a re-run through `only`.
- **Time limit of a job:** 300 minutes, under GitHub's 360. The longest job above is 240 minutes. No new unit starts after 240 minutes: what is finished is uploaded, and the units not started are reported as not run.
- **Names:** a job of several units is called `batch <n>` and prints the units it was given. The name `shard <n>` stays for the old one-unit jobs, so start-up times cannot be joined to the wrong unit.
- **Log lines** carry the unit number, because two units of one job can have the same shard number on different detectors. The parser refuses a unit that the job was not given, a unit reported twice in one label, and a line without a number in a job of several units. Logs of stage 1 still parse as before.

**How three rules of plan 0049 read a job of several units.** Fixed now, before any such job has run:

- **Item 7 (start-up at most 10 % of the job):** per runner job. The start-up includes any wait in the queue, as the owner decided on 2026-12-26. The job seconds are the setup plus all its units.
- **Item 8 (job time at most 1.25 times the pilot):** the pilot's job was one shard, so the compared value is the runner job's seconds divided by its units, and the median of that over the jobs. This is slightly easier to pass, because one setup is shared: stage 1's units would read 0.97 instead of 1.02.
- **Item 1 (at most 72 hours):** the number of starts of all three stages, times the rounds in each (runner jobs divided by the jobs that run at once, rounded up), times the median runner job plus its start-up. The jobs that run at once are the smaller of the cap of a dispatch and the held number of plan 0049. The code for it comes in the next pull request; the reading is fixed here.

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
- a star with a light curve whose status row says 0 rows; a search row with an empty status;
- a hosted file whose size, SHA-256, rows or stars differ from the record: the fill stops for that unit; a star fetched again that fails: INDETERMINATE;
- one unit of ten that crashes: nine are uploaded, the job fails, the parser names the tenth;
- two units with the same shard number on two detectors in one job: each keeps its own stars, files and log lines;
- a job past 240 minutes starts no new unit and still uploads the finished ones;
- the size rule on a unit that wrote four layers and uploaded two counts the uploaded bytes only;
- the token is present in the upload step only; the full cadences are never in the upload list of stages 2 and 3;
- a chunk of 101 units or 11 jobs is refused;
- items 7 and 8 on a job of ten units give the hand-computed values.

**Not in this pull request:** the end-of-stage-2 check needs items 1 and 3 wired into the recorder. That is the next pull request, before stage 2 starts.

</details>

<details>
<summary>Risks, and what this plan does not claim</summary>

- **Longer jobs lose more when a machine dies.** Up to 3.6 hours of one job is lost, and its units run again. Files are uploaded after all units are computed, because the token must stay out of the steps that fetch. The loss is not silent: those units read as not reported.
- **The queue can still be non-zero** if other workflows of the account are busy. The rule counts that wait as written.
- **Item 1 (72 hours) is expected to be missed at 10 jobs at a time:** 27 starts of 3.56 h are 96 hours. The owner chooses before stage 2: a higher limit in hours, or more jobs at a time (which changes the size of a chunk and the number of starts). The account's own number of allowed jobs stays out of this repository.
- **Bytes per star of the two averages are not yet measured by code** on a run that stores only them. Stage 2 measures them.
- The results of the fill are the search as run on 2026-12-27 or later, not the rows of the first run, which were not kept. Same code and settings, so the counts must match; this is checked through the committed job table.

</details>

<details>
<summary>The review of this plan (2026-12-27)</summary>

One review by Opus and a short second look, before any code: nothing blocking, 7 findings to fix and 10 minor ones. All 17 were taken into the text above.

| Finding | What changed |
|---|---|
| F1 hours counted one long queue | starts counted per stage: 96 hours, and 14 jobs instead of 13 |
| F2 item 1 had no reading for these jobs | added |
| F3, F4 the check could pass with results missing | usable stars come from the light-curve file; three more conditions for the fill |
| F5 the job list holds no star ids | the setup step writes them to a file |
| F6 units could share a folder | one folder per unit number |
| F7 size counted files not uploaded | uploaded bytes are used |
| F15 rows kept were compared with a file of averages | compared with the number of points averaged |
| F8 to F14, F16, F17 | shorter label, item 8's easier reading stated, table and star counts corrected, read back of an empty shard, job names, a stop time for new units |

</details>

<details>
<summary>Owner decision: 130 hours, 8 units a job (2026-12-30)</summary>

The owner answered "y" on 2026-12-30 to raising the limit from 72 to 130 hours (agreed in principle on 2026-12-29). The first fold's proposal is taken as written, and the settings now are `sector_wall_budget_hours` 130 and `sector_shards_per_job` 8; `sector_max_runner_jobs` stays 10. The text above this fold is not edited, except the summary at the top. Where it says 10 units a job, 100 units a chunk, 27 starts or 72 hours, it describes the plan as written on 2026-12-27.

What follows from the new settings, each number computed by code from the job list (`sector_job_list()`) and the committed table [`sector_time_estimate.csv`](sector_time_estimate.csv), not typed from memory:

- A chunk is at most 80 units (10 runner jobs of 8). Stage 1 has 2 chunks, stage 2 has 6, stage 3 has 25 (110, 436 and 1,977 units, each divided by 80 and rounded up), 33 starts in all. A test reads these three numbers from this sentence and compares them with the job list.
- Stages 2 and 3 together: about 120 hours at 10 jobs at a time (median of 1,500 draws, 119.78 h; 5 % to 95 % range 117.19 to 122.32; 31 starts), so 130 hours leaves about 10 for pauses between starts and for failed units. Stage 2 alone: about 23 hours (22.97 h). `scripts/sector_time_estimate.R --check` still reads "the committed tables equal the recomputation" with the new settings, because that table lists the sizes 6 to 10 side by side.
- Item 1 now reads "at most 130 hours" (the setting is its one home). Its reading, by the median job, stays lower than the real hours (first fold), so the hours the starts took are reported beside it.
- Not decided here: the written go-ahead for stage 2. Nothing was started.

</details>
