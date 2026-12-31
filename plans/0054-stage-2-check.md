# Plan 0054: the check that ends stage 2 (GitHub #85)

- **What:** the code that decides whether stage 2 of the [whole-sector run](0049-sector-scale.md) passed. It adds two readings that no code makes yet: the total time, and how fast one star can be found.
- **Why now:** the check must exist, and its rules must be fixed, before stage 2 runs.
- **Problem found:** the speed rule reads a "per-star file". Since [plan 0053](0053-sector-results-fewer-jobs.md) that file is no longer stored for stages 2 and 3.
- **Answer:** read the star from its batch's file of 10-minute averages, downloaded whole. A trial on stage 1's files took about 0.4 seconds, without the download of the table that names the file. The limit for both together is 2 seconds. No extra star data is stored.
- **What gets uploaded:** one small table that says which file holds each star, and a made-up table of full size for a speed test. No star data changes.
- **Rehearsed on 2026-12-29: too slow.** Eight of ten reads took 2 seconds or more (1.95 to 2.82 s). Every read returned the right data. The download of the 11 MB file is the slow part (first fold).
- **You decide, before stage 2:** how to make it faster. Proposed: also store each star's 10-minute averages in a per-star file, so that a reader downloads only that star's part. It adds an estimated 24 GB, about 71 GB in all; the limit is 100 GB. It may still miss the limit (about 1.6 to 2.0 s, estimated), so a small test comes first.
- **Owner's answer, 2026-12-30:** "ok" to the small test only. Its rules are in the last fold, written before its code. The 24 GB and stage 2 are not approved.
- **Owner's answer, later on 2026-12-30:** "ok" to storing the per-star file, after the small test passed (all five reads under 2 s). So stages 2 and 3 will store it again; the code that writes it for those stages is still to be done. Stage 2 itself is still not approved: that needs the written go-ahead naming both failures of [plan 0049](0049-sector-scale.md).
- **Built after that answer (2026-12-31):** stages 2 and 3 write the per-star file and the index carries each star's byte range, so the check reads the real file, not the made-up one. What is written, where, and how it is read: the last fold. Stage 2 itself is still not approved.

| Step | What happens | Needs from the owner |
|---|---|---|
| 1. Build (done 2026-12-28) | code and tests, no run | nothing |
| 2. Rehearse on stage 1 (done 2026-12-29, missed the limit) | build the table for stage 1's stars, upload it, and time it from the laptop in about a minute. This finds faults before stage 2 depends on it | given 2026-12-29 |
| 3. After stage 2 | the same for all of camera 3, then the verdict | covered by the go-ahead for stage 2 |

Written before any code for it exists, and corrected after one review (last fold). Rules are not edited after a run; results go in a separate section.

<details>
<summary>Results of the rehearsal, 2026-12-29: the whole-file read misses 2 seconds</summary>

The tables were uploaded and read back by [run 52588705017](https://github.com/JohnGavin/tess-transit-search/actions/runs/52588705017). The ten rounds were timed once, from the owner's laptop, and are in [`sector_one_detector_readings.csv`](sector_one_detector_readings.csv).

| Reading | Five rounds, seconds | Under 2 s |
|---|---|---|
| real index | 2.03, 2.19, 2.05, 1.95, 1.97 | 2 of 5 |
| size test | 2.82, 2.44, 2.31, 2.62, 2.54 | 0 of 5 |
| structure checks | four of four PASS | |

By the rule in the fold "Speed: the star index and its readings (item 3)" below (all five rounds under 2 s), both readings would be FAIL. This is a rehearsal, so it is not a gate reading.

**Where the time goes** (a separate diagnosis on other files, not a second attempt at the reading):

| Part | Seconds |
|---|---|
| download the real index (0.14 MB) | 0.23 to 0.33 |
| download the made-up full-size index (3.9 MB) | 0.46 to 0.60 |
| download a 10-minute file (about 11 MB) | 1.56 to 1.70 |
| parse any one of them | 0.01 to 0.07 |

**Whole file against one star's part,** four files of each kind, 60,000 bytes for the part:

| Download | First time | Repeats |
|---|---|---|
| whole 10-minute file | 1.57 to 1.84 s | 1.14 to 1.58 s |
| a part of a per-star file | 0.68 to 0.87 s | 0.22 to 0.34 s |

- The trial of 2026-12-28 read the whole file in 0.4 s. A nearby cache does not explain that alone, because repeats are slow here too. The connection was probably slower on this day; the laptop was also busy (load about 14 on 12 cores).
- With a per-star file, the slowest measured parts of the size test add up to 0.60 + 0.87 + two parses of 0.07 = 1.61 s. That is an estimate, not a reading, and it is too low for two reasons:
  - the timed size-test reads took about 0.3 to 0.4 s longer than their measured parts add up to (2.31 to 2.82 s against 2.04 to 2.44 s, counting two parses). With the same gap the estimate is about 2.0 s, which is at the limit;
  - to read one star's part, the index needs two more columns, where the part starts and how long it is. The 0.60 s was measured without them, and the extra download time is not measured.
- So the per-star file may pass only narrowly, or not at all. It needs a size test with the two columns added before 24 GB is stored for it.

</details>

<details>
<summary>Terms used</summary>

- **Unit:** a batch of 250 stars, numbered 1 to 2,523 in the job list. **Shard:** the same batch, numbered within its detector.
- **Star index:** a table with one row per star that says which file holds it.
- **Gate:** the check that ends a stage. **Items 1, 3 and 4:** the numbered rules of plan 0049.
- **Runner job:** one GitHub machine working through several units. **Start:** one start of the GitHub workflow. **Chunk:** the units one start covers.
- **Round (time):** the runner jobs of a start that run side by side. **Dispatch cap:** the most jobs one start may run at once, 10.
- **Held number:** the number of jobs the account can spare. It is kept out of this repository.
- **W:** the owner's limit on total running time (`CONFIG_SECTOR$sector_wall_budget_hours`).
- **Hub:** Hugging Face, where the files are stored.
- **Accepted copy:** the newest upload of a unit that passed its checks. Any other upload of it is an **orphan**.

</details>

<details>
<summary>The trial that settled how a star is read (2026-12-28)</summary>

Five rounds from one laptop, one star of unit 50 of stage 1, no login. The file of 10-minute averages is 11,069,977 bytes. It was a scratch trial, not a gate reading.

| Way of reading | First round | Later rounds |
|---|---|---|
| DuckDB, filter on the star inside the hosted file | 2.75 s | 2.11 to 2.16 s |
| download the whole file, then filter | 0.39 s | 0.37 to 0.40 s |
| one byte-range request on the per-star file (stage 1 only) | 0.42 s | 0.15 to 0.18 s |

These times leave out the download of the star index. The file had been downloaded once just before the rounds, so it may have come from a nearby cache.

A per-star file made of the 10-minute averages would be 10.1 MB per unit, about 24 GB for the sector. The whole-file read makes it unnecessary.

</details>

<details>
<summary>Speed: the star index and its readings (item 3)</summary>

**The index.** Columns: `tic_id`, `detector` (the predicted one, the folder), `shard`, `label` (the run label of the accepted copy of the light curves; a stage 1 star's status file has another label, which is used only in the build), `n_rows` (rows kept; 0 for a star with no usable data), `header_detector` (from the star's own file; empty where stage 1's fill did not have it). This replaces the byte offsets of plan 0049 item 3, which pointed into the per-star file.

**How it is built.** By code, from the committed job tables (which copy of each unit is accepted, for the light curves and, for stage 1, separately for the status files) and the hosted status files. Each star of the units in scope must appear exactly once; the star count of each unit must equal the job table. Otherwise the build stops, and the reading is INDETERMINATE.

**What is uploaded,** under a new label per run, by a new choice of the workflow (`star_index`):

- the index of the stars run so far, one for all detectors and one per detector;
- once only, under a label of its own, the **size test**: an index of 628,730 made-up rows with the same columns, row counts per detector from `ccd_slice_selection.csv`. It is plainly marked as made up in its file name (`synthetic_star_index.parquet`), and its bytes are listed as an orphan, as plan 0049 says.

All these bytes count as stored in item 4. The token is in the upload step only, as in the other jobs.

**The two readings.** Each one is timed from the start of the index download to the star's rows in memory:

1. download the index, find the star, download its 10-minute file, keep the star's rows (the reading of the real index);
2. the size test: download the made-up index and find one of its rows (a made-up star drawn by the seed). That row cannot name a real file, so the reader then downloads a real 10-minute file, of a star not used in reading 1.

- Five rounds each, in a new R process per round. The ten rounds use ten **different** stars in ten different units, chosen by a fixed seed among stars with usable rows. So no light-curve file is read twice. The index itself is the same file in each round and may come from a cache after the first; all five times are recorded.
- The number of points in the star's rows (the sum of `n_points`) must equal `n_rows` of that star in the **real** index, in both readings. A mismatch is a failed read.
- **PASS: all five rounds are under 2 s.** FAIL: any round took 2 s or more, or any read failed while the Hub answered. INDETERMINATE, if there is no FAIL: the index was not built, or any round met a Hub that could not be reached or that answered HTTP 429 (too many requests). `sector_index_reading()` gets a state for 429. This is plan 0049's rule for one read, applied to each of five.
- **Where it is timed:** on the owner's laptop, like the readings the 2-second target came from. It takes about a minute.

**Structure checks,** from the public file listing: every path inside the sector's folder, no path twice, exactly one accepted copy per unit, no folder with 10,000 entries or more. The function exists (`sector_structural_checks()`); the listing is new.

**Outcome at this gate:** as plan 0049 says. A FAIL fails the gate. If all pass, item 3 reads PARTIAL, because the index covers camera 3 only: it neither passes nor blocks.

</details>

<details>
<summary>Time: item 1</summary>

The rule was fixed in plan 0053, "Item 1": the number of starts of all three stages, times the rounds in each, times the median runner job of stage 2 plus its start-up, compared with W.

- The jobs that run at once are the smaller of the dispatch cap and the held number of plan 0049. The held number is read from the untracked inputs file, as today. The public table says only at most W, above W, or not decided.
- The median is over the runner jobs of all chunks of stage 2 together, counting only first runs of a full job (`sector_shards_per_job` units). Re-runs and a short last job are left out, because they would pull the median down. The seconds of a unit that was re-run still count in its first job. If a full job's seconds are not known, the reading is INDETERMINATE.
- If the held number cannot be read, the reading is INDETERMINATE.
- **Reported beside it, not judged:** the hours the starts of stage 2 really took (first job start to last job end, summed over the starts), and the same per unit times the units of all stages. Plan 0053's results show that the median hides slow machines, so this figure will be higher.

</details>

<details>
<summary>The verdict, and how it is recorded</summary>

- `scripts/record_sector_gate.R` gets a closing mode for the stage. It reads the committed tables of every chunk of stage 2, never the logs again.
- It judges: every chunk's own reading; every unit of the stage accepted; the size rule over everything stored; item 1; item 3.
- A chunk is recorded only after its re-runs are done, because a recorded table is never overwritten.
- FAIL outranks INDETERMINATE. A chunk that was not recorded makes the gate INDETERMINATE.
- A chunk's FAIL stays a FAIL at the gate. It is not cured by averaging over chunks.
- It writes its own table; the chunk tables are not rewritten. `--check` recomputes it from the committed tables. Two things cannot be recomputed from those: the read times, which are measurements, and item 1's outcome, which needs the held number. Both are kept in a table of their own, item 1 as its three-word outcome only, and `--check` reads them from there. Where the held number can be read, `--check` also recomputes item 1 and compares.

</details>

<details>
<summary>What is built, and the tests that must be able to fail</summary>

One pull request. Tests first, seen failing, on made-up data.

1. The index: build, checks and the made-up one (new file `R/sector_index.R`).
2. The reader and its timing script.
3. The workflow choice `star_index`: build, upload, read back. No light curves are fetched.
4. Item 1 by starts and rounds; the closing mode of the recorder.

Tests:

- a star twice, a star missing, a unit with two accepted copies, a unit whose star count differs from the job table: the build stops;
- a re-run unit: the index names the newer label;
- a star with no usable rows: in the index with 0 rows, never chosen for timing;
- a reader that returns one row too few: a failed read, FAIL; a Hub that does not answer, or answers 429, in one round of five: INDETERMINATE; one round of exactly 2 s: FAIL, even beside an unreachable one;
- the made-up index has 628,730 rows, the right count per detector, and a name that says it is made up;
- item 1 on hand-computed starts and rounds, with a re-run and a short last job that must not change the median, with the cap below and above the held number; the public table never holds the held number or the hours derived from it;
- a gate with one chunk missing, one chunk FAIL, or one unit not accepted;
- `--check` gives the same answer with and without the inputs file;
- the token is in the upload step only; the guard refuses a used label.

</details>

<details>
<summary>Risks, and what this plan does not claim</summary>

- **The size test is an estimate.** Made-up values compress differently from real ones. The real index of the whole sector is read at the end of stage 3.
- **A laptop's network varies.** Every one of the five rounds must be under 2 s, so one slow round fails the reading; the five recorded times show whether it was a single outlier. A FAIL is recorded as it is, not repeated until it passes. A new reading needs a reason written down first.
- **A reader now downloads about 11 MB for one star,** and gets 10-minute averages. The original time step comes from the archive, as plan 0053 says.
- **The outcome of item 1 can say a little about the held number.** The cap, W and the job times are public. An "above W" where the public figures alone give "at most W" would show that the held number is below the cap. It would not give the account's limit. Plan 0049 allows the outcome to be published.
- The rehearsal on stage 1 is not a gate reading and does not change stage 1's recorded FAIL.

</details>

<details>
<summary>The review of this plan (2026-12-28)</summary>

One review before any code: two findings that had to be fixed and nine minor ones. All 11 were taken into the text above.

| Finding | What changed |
|---|---|
| F1 the median of five was looser than plan 0049 | every round must be under 2 s; HTTP 429 and partly unreachable readings have a stated outcome |
| F2 `--check` could not recompute item 1 without an untracked file | its public outcome is kept in a committed table |
| F3 the size test re-read the same file | ten different stars and files; the looked-up row and the count are named |
| F4 the made-up index was uploaded on every run | once, under its own label |
| F5 the median job was not defined | full first runs only, over all chunks |
| F6 two labels for a stage 1 star | the light curve's label is kept |
| F7 the 0.4 s left out the index | said in the summary |
| F8 late re-runs could not be recorded | a chunk is recorded after its re-runs |
| F9 what item 1's outcome reveals | added to the risks |
| F10 readability | the owner's column, the laptop and five terms added |
| F11 readings on the GitHub machine | cut |

</details>

<details>
<summary>The small test of a per-star file: what is made up, what is read, and the verdict (written 2026-12-30, before its code)</summary>

**The owner's decision, 2026-12-30:** "ok" to a small test of the per-star file, which the first fold of this plan proposed. That covers the test only. Storing the file for the sector (about 24 GB) is **not** approved, and neither is stage 2.

**What the test can show.** PASS means only that the 24 GB file is worth asking the owner for. It stores nothing for the sector. FAIL means the per-star file does not bring one read under 2 seconds, and a different way is for the owner to choose.

**What is made up.** All of it, and its names say so:

| Made-up thing | What it is | Size |
|---|---|---|
| index of the size test | 628,730 rows (one per star of the sector, rows per detector from [`ccd_slice_selection.csv`](ccd_slice_selection.csv)), the columns of the real index plus two: `part_start` and `part_bytes` (where one star's part begins in its unit's per-star file, and how long it is). File `synthetic_star_index_ranges.parquet` | 6.8 MB (6,814,378 bytes), measured when the folder was built on the laptop for the dry run; the earlier made-up index, without the two columns, was 3.9 MB |
| per-star files | five made-up files, one for each round, each holding 250 stars' parts end to end: each part is a small parquet file of 10-minute averages (`time`, `flux`, `flux_err`, `n_points`), written by the code that writes the real per-star file (`build_star_blob()`, [`R/star_blob.R`](../R/star_blob.R)). Folder `synthetic_per_star/` | cut to 10.1 MB each (the plan's own figure: 24 GB for 2,523 units); built, they are 9.4 to 9.6 MB (5 to 7 % under), 48 MB for the five, 55 MB with the index. A part is that much smaller, so the download of a part is about as long as a real one |

- Star numbers are below 0, so no made-up star can be a real one.
- In the index, the parts of one unit lie end to end from byte 0, in the order of the star numbers, as in the file. For the five units whose file is built, `part_start`, `part_bytes` and `n_rows` are those of the real file. For the other units the lengths are drawn, with the fixed seed, from the lengths of the built parts, so the index is full size and plausible.
- **The file is made up, not a stage 1 file, on purpose.** A stage 1 per-star file holds 2-minute rows, so its parts have another size than the parts of 10-minute averages that are being proposed. A made-up file also lets each round read a **different** file, as a real reader would. The cost: the values are random, so they compress differently from real ones (the same limit as the earlier size test).

**What is timed.** One round: from the start of the index download to the star's rows in memory.

1. download the made-up index and find the star's row;
2. **one** request for the bytes `part_start` to `part_start + part_bytes - 1` of that star's per-star file (an HTTP range request, answered 206);
3. open the bytes as a parquet file and keep the rows.

- Five rounds, a new R process for each. The five stars are in five different files, drawn with `CONFIG_SECTOR$sector_index_seed` (54). The listing of the folder and the download of the index that the draw needs are not timed.
- The count must hold: the sum of `n_points` in the part equals `n_rows` of that star in the index, and the request must return exactly `part_bytes` bytes (a server that ignores the range and sends the whole file is a failed read). The same two rules as the reads of the real index.
- **Where it is timed:** on the owner's laptop, like every reading the 2-second limit came from (the review F11 cut readings on the GitHub machine, and a datacentre's network is faster than a laptop's, so its times could mislead). The workflow's `star_index` choice only **uploads** the made-up files and reads them back.

**The verdict, fixed now.**

- **PASS:** all five rounds are under 2 s (`CONFIG_SECTOR$sector_index_read_target_s`), each with the right count.
- **FAIL:** any round took 2 s or more (exactly 2 s is a FAIL, even beside a round that could not be made), or any read failed while the Hub answered.
- **INDETERMINATE**, if there is no FAIL: a round met a Hub that could not be reached, an answer of HTTP 429 (too many requests), or a missing index; fewer than five different files; or the table is a local dry run.
- A FAIL is recorded as it is and not repeated until it passes. A new reading needs a reason written down first. This is the rule of the fold "Speed" above, applied to the per-star file.

**What the estimate says, so the test is not a surprise.** The first fold estimates 1.61 s for the per-star file from measured parts, and about 2.0 s if the timed reads again take 0.3 to 0.4 s more than their parts add up to. The test settles the part the estimate left out: the extra download time of the two new columns.

**The dry run, no network.** `scripts/time_per_star_read.R --local=<folder>` builds the same made-up folder on the laptop's disk, from the same selection, and times five rounds on local files with the same code, a new R process each. Its table says `local_dry_run` in every row, its verdict is never PASS or FAIL, and its times are **not a reading**. It proves the path from file to rows, not the speed.

**What is added to the dataset, when the owner starts the upload:** a new folder, under a new label, of 55 MB: the made-up index and five made-up files. It is listed as made-up bytes, as the earlier size test is (plan 0049, item 4: all of these count as stored). Nothing is deleted, and nothing real changes.

**Built (one pull request, tests first):** `R/sector_perstar.R` (the made-up folder, the reader, the rounds, the table and the verdict), a third optional folder in `R/sector_index_upload.R` and a new input `per_star_test_label` of the `star_index` choice, and `scripts/time_per_star_read.R`. The two earlier readings, their table and the verdict code are not changed. The run itself has not happened.

</details>

<details>
<summary>The per-star file for stages 2 and 3: what is written, where, and how the check reads it (written 2026-12-31, before its code)</summary>

**The owner's decision, 2026-12-30:** "ok" to storing the per-star file for stages 2 and 3, after the small test passed (five reads, 1.41 to 1.79 s, all under 2 s). This fold says what the code does. It does not approve stage 2: that still needs the written go-ahead of [plan 0049](0049-sector-scale.md).

**What is written.** For every unit of stages 2 and 3, one more file, next to the unit's 10-minute file:

| Thing | Where | What it is |
|---|---|---|
| per-star file | `<stage folder>/cam<c>-ccd<d>/by_star_10min/shard-NNNNN.bin` | each star's 10-minute averages (`time`, `flux`, `flux_err`, `n_points`) as its own small parquet file, the parts laid end to end in star order. Built by the same writer as stage 1's per-star file (`build_star_blob()`, [`R/star_blob.R`](../R/star_blob.R)), from the unit's own 10-minute file, so it holds exactly what that file holds |
| byte range of each star | two new columns, `part_start` and `part_bytes`, in the unit's **status file** | where the star's part begins in the per-star file (bytes from 0) and how long it is; empty for a star with no usable rows |
| the index the check reads | the whole-sector `star_index.parquet` and the one per detector, built by the `star_index` choice from the hosted status files as before | the same columns as before, plus `part_start` and `part_bytes` (empty for a star of stage 1, which has no such file) |

- The name is `by_star_10min` and not `by_star`, because stage 1 already has a `by_star` file made of the 2-minute rows; the two are not mixed. It is a new layer, `by_star_10min`, in `CONFIG_SECTOR$sector_stored_layers` (so the size rules and the lists of files count it with no other change).
- **Stage 1 is not changed:** it writes its four layers as before, and its status files have no range columns. A dispatch that does not store the layer writes none and its status file has no range columns.
- The file is built after the unit's 10-minute file and checked against it before anything is uploaded: every star with rows in the 10-minute file has exactly one part, the parts lie end to end, and each part read back by its byte range equals that star's rows value for value (the check that stage 1's file already passes). If a star is missing, or a part does not read back, the unit fails with a message that names the cause. Nothing is skipped silently.
- A unit with no usable star has no 10-minute file, so it has no per-star file either; that is not an error. A unit that has usable stars but no 10-minute file is an error.
- The workflow's list of uploaded files comes from the unit's own table of files, so the per-star file is uploaded with the others, with the same size and checksum check against the Hub's listing. No change to the workflow file itself is needed.

**How the check reads it.** One round: download the index, find the star's row, make ONE range request for bytes `part_start` to `part_start + part_bytes - 1` of that unit's per-star file (answered 206), and open the bytes as a parquet file. The count must hold: the request returns exactly `part_bytes` bytes, and the sum of `n_points` equals the star's `n_rows` in the index. These are the rules of the small test, applied to the real files (the reader takes the real file's name instead of the made-up one's). The verdict rule is unchanged: all five rounds under 2 s.

**Expected size: the plan's estimate, not a measurement.** About 24 GB for the 2,523 units of stages 2 and 3 (10.1 MB a unit), about 71 GB in all, against the 100 GB limit. The estimate comes from the first fold and from the made-up files of the small test, whose random values compress differently from real ones. What settles it: the recorder already records the bytes uploaded for each unit, so the bytes of this file for the units of stage 2 (the first 6 chunks) are read from its tables; if the real files are larger than 10.1 MB, the projection of the size rule (item 4) says so before stage 3.

**What is not covered.** The script that times the five rounds on the real index (`scripts/time_star_index.R`) is not changed by this fold: it still times the whole-file read. The reader can read the real per-star file (the same rules as the small test), but the script's rounds are not yet wired to it; that is a separate step, and until it is done the speed check measures the whole-file read. Stage 2 is not started. No file was uploaded and nothing was timed on the Hub when this fold was written. Stars of stage 1 have no per-star file of 10-minute averages, so a check on one of them reads `part_start` as empty and fails the read as "no usable range" (it never falls back to another file).

**Tests, each seen failing before the code:** the shard writes the file and its two columns for every usable star; a star missing from the file, an empty file and a part that does not read back each stop the unit with a clear message; the files uploaded for a stage 2 or 3 dispatch include the layer, and a stage 1 dispatch or one without the layer writes none; every byte range of the index reads back that star's exact rows (round trip); the index carries the range columns exactly when a unit's status file has them.

</details>

<details>
<summary>The stage 2 speed reading now reads one star's byte range (written 2026-12-31, before its code)</summary>

**In short.** The script that times the five rounds (`scripts/time_star_index.R`) downloaded a unit's whole file of 10-minute averages. That is the read that failed the rehearsal of 2026-12-29 (8 of 10 reads at 2 s or more), and the reason the per-star file was proposed and approved. After this fold the script times the path the 2-second limit was set for: look the star up in the real index, then download only that star's part of the unit's per-star file.

**What a round reads now.**

1. The real `star_index.parquet` (downloaded, parsed, the star's row found).
2. ONE request for the bytes `part_start` to `part_start + part_bytes - 1` of the file `cam<c>-ccd<d>/by_star_10min/shard-NNNNN.bin` named by that row (answered 206).
3. The bytes opened as a parquet file; the rows are kept.

The count rules are those of the small test: the request must return exactly `part_bytes` bytes, and the sum of `n_points` must equal `n_rows` of the row, else the round is a failed read. The size-test reading (reading 2) looks up a made-up star number in the made-up index, as before, but then reads a **real** star's part by the byte range of that star's row in the real index (a star not used in reading 1), not a whole file.

**How stars are sampled (the choice).** Stars without a byte range are **excluded by rule**: only a star whose index row has `part_start` and `part_bytes` (and rows above 0) can be drawn. Stars of stage 1 have no per-star file, so they are never drawn. The draw is still by `CONFIG_SECTOR$sector_index_seed`, ten different units. When the index has no range columns at all, or fewer than ten units hold a star with a range, the run stops with a message that says so (exit 3, INDETERMINATE). It never falls back to a whole-file read and never samples a star without a range. The plain consequence: the check needs ten units with a per-star file, which the 6 chunks of stage 2 provide; a run on stage 1 alone stops.

**What stays unchanged.** The limit (2 s, `CONFIG_SECTOR$sector_index_read_target_s`), the number of rounds (5 of each reading, `CONFIG_SECTOR$sector_index_rounds`), every round in a new R process, every round must be under the limit, exactly 2 s is a FAIL, and a FAIL is recorded as it is and not repeated until a new reading has a reason written down. The table of readings keeps its columns, its states and its verdict code; only the file each round downloads changes.

**The whole-file reader is removed.** `sector_index_read()` read a whole 10-minute file. Nothing else used it once the script reads by range, and the speed it measured is the one that failed, so it and its tests go; the range reader (`sector_perstar_read()`) takes its place, with the one new argument it needs for the size-test reading.

**Tests, each seen failing before the code:** a round makes exactly one request for the star's byte range and never asks for the unit's 10-minute file; a draw never takes a star without a range, and stops loudly when the index has no range columns or too few units have a range; the size-test round reads the real star's range after looking up the made-up row; a request that returns the wrong number of bytes, a missing part and a count that differs are each a failed read, and a 429 on the part is its own state. The whole-way test on made-up data serves ranges.

</details>
