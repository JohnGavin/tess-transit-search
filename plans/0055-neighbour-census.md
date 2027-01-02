# Plan 0055: a census of neighbouring stars for the control and every above-cutoff star (GitHub #115)

- **What:** for the positive control and the 14 stars above the cutoff, list the stars within three TESS pixels that are bright enough to cause the dip, and give each star a verdict. The fit-quality checks (RUWE, non-single-star flag, contamination) of [`R/followup.R`](../R/followup.R), which so far look at one star only (`followup_tic_id`), become one function applied to the whole list.
- **Why:** a TESS pixel is 21 arcseconds wide, so a fainter star next door can hide a deep eclipse inside one pixel and look like a dip on the target. Blends are the main impostor for shallow dips.
- **Status:** the code and tests are written; **no request has been made** and none is made by this change. The request plan below is the one to approve.
- **You decide:** whether to approve the request plan (31 requests for 15 stars, each made once). Running them is a separate step after the merge.
- **Outcome words, per star:** PASS, FLAG or INDETERMINATE, each with a reason. A request that failed is never read as "no neighbours".

Written before any code for it exists. Rules are not edited after a run; results go in a separate section.

## The stars (derived by code, never typed)

- The positive control: the `tic_id` of `controls/article_claims.csv`.
- Every star with `above_vetted` TRUE in `plans/min_events_above.csv`.
- Depth of each star: the smallest depth in `plans/edge_trim_above_new.csv`, `plans/inspect_six_checks.csv` and `plans/control_signals.csv` (the control). The smallest depth is the widest test: a shallower dip is reachable from a fainter neighbour.

## The rules

1. **Cone radius:** three pixels of the pixel scale, both settings in `CONFIG_NEIGHBOURS` (config.R); the radius is derived from them, with the source of each in the comment beside it.
2. **Magnitude limit:** a neighbour whose light is the fraction `f` of the target's can produce a dip of depth `d` at most when `f >= d` (its own light fully blocked). In magnitudes that is `delta_m <= -2.5 * log10(d)`, with `delta_m` = neighbour G minus target G. This is the `mag_limit` of each star. A neighbour brighter than the limit **can cause** the dip; one fainter cannot.
3. **Bands:** the Gaia G band is used for both stars. It differs from the TESS band by a colour term that is not applied, so a neighbour just past the limit is not certainly excluded. This is recorded as a limit of the census, not corrected.
4. **Per star, in this order:**
   - FLAG when any neighbour can cause the dip, or the RUWE check fires (RUWE above `FOLLOWUP$ruwe_max`), or Gaia marks the target an eclipsing binary (`non_single_star` bit `FOLLOWUP$eb_bit`). The reason names each check that fired.
   - INDETERMINATE when nothing fired but something could not be decided: a request failed, the target was not found in its own cone, the depth or the target's G magnitude is missing, a neighbour has no G magnitude (it cannot be excluded), or RUWE or the flag is empty. The reason says which.
   - PASS when every check was decided and none fired.
   - Contamination (`contratio` of the TIC row) is recorded with the dilution it implies, as in the follow-up stage. It has no cutoff in this project, so it does not change the verdict.
5. **One shared function** (`fit_quality_checks()`, R/followup.R) gives `ruwe_high`, `nss_eclipsing`, `dilution_applied` and `dilution_scale` for a vector of stars. The follow-up row of TIC 713222452 calls it and its recorded outcome must not change (regression test against the committed `plans/tic_713222452_result.csv`).

## Request plan (at most 31 requests, each made once, by code, never by hand)

None is made by this change. With approval, `scripts/neighbour_census.R --go` makes them. For the 15 stars the budget is `1 + 2 x 15`.

1. **The TIC rows** of all 15 stars: one POST to the MAST API (`tic_api_url`), the ids in one filter. Columns: id, version, Gaia DR2 id, position, TESS magnitude, contamination ratio. Purpose: the DR2 id and the position to centre each cone on.
2. **The DR3 id of each star** (15): one ADQL query each to the Gaia archive (`gaia_tap_url`) on `gaiadr3.dr2_neighbourhood`, with the query text of the follow-up stage (`gaia_adql_dr3_id`, the same as for TIC 713222452). The closest match is the target's DR3 id, as `fetch_gaia_ids()` does for one star. A star whose TIC row has no DR2 id makes no such request.
3. **One cone per star** (15): one ADQL query on `gaiadr3.gaia_source` with `CONTAINS(POINT, CIRCLE)` at the TIC position and the cone radius. Columns: source id, position, G magnitude, RUWE, `non_single_star`.

Rules for all of them:

- The generic User-Agent of the existing client, no account, no key, no cookies, no personal details.
- One request at a time, at least `request_gap_s` apart, each made once. A server refusal (HTTP 429 or 5xx) or a lost connection is retried by the existing client (`followup_tries` tries, `followup_retry_wait_s` apart); those repeats are the same request and are logged.
- Replies are cached under gitignored `data/neighbours/`. A re-run reads the cache and makes no request.
- The budget is checked in code: a run that would make a request beyond it stops with an error.
- Every reply is untrusted data and is read only by committed parsers (`R/neighbours.R`), tested on made-up replies. Nothing is read by eye.
- Every request is one row of `plans/neighbour_census_queries.csv` (purpose, address, HTTP status, status, rows), written by the script.
- A failed request gives status `request_failed`, a reply that is not the expected table `bad_reply`, a table with no rows `not_found`. The three are told apart.

## Outputs of the run (written by `scripts/neighbour_census.R --go`)

- `plans/neighbour_census_neighbours.csv`: one row per neighbour in a cone (star, source id, separation, G magnitude, `delta_m`, can cause the dip).
- `plans/neighbour_census_verdicts.csv`: one row per star (depth, `mag_limit`, counts, the fit-quality results, verdict, reason).
- `plans/neighbour_census_queries.csv`: every request.

## Tests (seen failing before the code)

- the magnitude limit (a known depth gives a known limit; the sign and the scale are pinned);
- neighbour selection from a small made-up cone table: the target is excluded, a star beyond the radius is not a neighbour, separations are right;
- the verdict per star: an injected bright neighbour gives FLAG and the same cone without it PASS; a neighbour too faint does not flag; a neighbour with no magnitude, a failed request and a missing target give INDETERMINATE;
- the shared fit-quality function equals the code it replaced on a grid, and gives the recorded outcome for TIC 713222452;
- the request code, given a made-up fetch function, makes exactly the planned calls, none to the real network, refuses a request beyond the budget and reads the cache on a second run.

## Not in this plan

- Running the requests and recording the census: left for #115.
- A colour correction between the G and TESS bands, a cutoff for contamination, proper-motion correction of the cone centre (the TIC position is for the year 2000, the Gaia position for 2016, so a neighbour just inside the edge of the cone may be missed for a star with large proper motion; the edge is rarely the deciding case).
- Any other star, and any other catalogue.

## Dated notes

(none yet; a note is appended here before any request is made, with the approval quoted)

- 2027-01-01 (review of the first two commits, roborev 19534): line 5 was written for the finished change; at the commit of this plan only the plan existed, and the code and tests came in the next two commits. The depth of every file is converted to a fraction before the minimum (`unit` of each entry of `depth_sources`, tested with a ppm row and the equal fraction). The pixel scale (21 arcseconds) is still typed twice, in `CONFIG_NEIGHBOURS` and in `CONFIG_FLIPPED_TAIL$ft_service$pixel_arcsec`; making the first read the second is ready as a patch but any edit of that list re-triggers the raw-SQL gate on its ADQL text, so it waits for the owner. No request has been made.
- 2027-01-01 (review of the pixel-scale commit, roborev 19575): rule 1 above says the pixel count and the pixel scale are both settings in `CONFIG_NEIGHBOURS`. Since the pixel scale was made to have one home, the pixel count is set in `CONFIG_NEIGHBOURS` and the pixel scale is read from `CONFIG_FLIPPED_TAIL$ft_service$pixel_arcsec`, where its source is recorded. The rule itself (three pixels, a derived radius) is unchanged.
- 2027-01-01 (review of the census commits, roborev 19561): the record of requests is kept across runs. `plans/neighbour_census_queries.csv` gets one row for each request really made, with an added column `run` (the UTC time of the run, also the label of that run's row in `plans/run_log.csv`). Each `--go` run appends its own rows, so a fail-then-retry leaves every request, the failed one with its HTTP status included. A reply read from the cache is not a request: it gets no row and no row of an earlier run is replaced. The line above ("every request is one row") reads this way. The run label is the UTC time to the second, so a second `--go` on the same day logs itself and exits 0 or 3 as documented. No request has been made.
- 2027-01-01 (review of the census commits, roborev 19601): the retries are now logged as the plan says. `followup_http()` returns the number of HTTP attempts it made and the record of requests has an `attempts` column (empty for a reply read from the cache); a retried request is still one request against the budget of 31, and the last printed line gives the attempts too. No request has been made.
