# Plan 0044: a derived check of the typed colour correction `v_minus_t` (#69)

Written 2026-12-18. Owner instruction: "the derivation as a check only". GitHub issue #69 stays open: whether to replace the typed value is the owner's decision (see "Open decision").

Terms. **V** is the magnitude in the Johnson V band (visual light); **T** is the magnitude in the TESS band; `v_minus_t` is V minus T of a Sun-coloured object. **Gaia G** is the magnitude in Gaia's broad optical band; **G_BP - G_RP** (here `c`) is the Gaia colour, the blue-band magnitude minus the red-band magnitude (larger is redder). **Scatter** is the spread of the measured values about a fitted relation, in magnitudes; it says how far one star may sit from the relation, not how far the relation is from the truth for a given object.

## Premise (checked on `origin/main` at 73a9aee)

- `config.R` holds `v_minus_t = 0.7` with a `# MANUAL, WAIVER` comment. It feeds the asteroid brightness limits (`R/asteroid_limit.R`, `R/flipped_evidence.R`, `R/flipped_poor_orbit.R`). The recorded results of plan 0022 were computed with 0.7.
- No published TESS-band solar magnitude was found: the web copy of Willmer 2018 (read 2026-12-17) and Willmer's online solar magnitude table https://mips.as.arizona.edu/~cnaw/sun.html (fetched 2026-12-18, HTTP 200) do not contain "TESS".

## Sources read for this plan (2026-12-18, web copies, HTTP 200)

1. Stassun et al. 2019, "The Revised TESS Input Catalog and Candidate Target List", arXiv 1905.10694, https://ar5iv.labs.arxiv.org/html/1905.10694, sections 2.3.1 and 2.3.2. With c = G_BP - G_RP:
   - Eq. 1: T = G - 0.00522555 c^3 + 0.0891337 c^2 - 0.633923 c + 0.0324473; formal scatter 0.006 mag; valid for -0.2 < c < 3.5. A fit to model (PHOENIX) colours.
   - Eq. 2: T = G - 0.430, "the value that specifically corresponds to a star like the Sun, with a color of G_BP - G_RP = 0.82".
   - Eq. 3: V = G + 0.01760 + 0.006860 c + 0.1732 c^2; reported scatter about 0.046 mag. Empirical, cited by the paper to the Gaia team. Whether Eq. 3's V is exactly Johnson V was not checked.
2. Casagrande & VandenBerg 2018, arXiv 1806.01953, https://ar5iv.labs.arxiv.org/html/1806.01953, section 4: (G_BP - G_RP) of the Sun = 0.82 in the Vega system. An independent source for the same colour.

The journal copies were not read.

## Derivation

V - T at colour c is Eq. 3 minus Eq. 1 (G cancels):

    V - T = (0.01760 - 0.0324473) + (0.006860 + 0.633923) c + (0.1732 - 0.0891337) c^2 + 0.00522555 c^3

At c = 0.82 this is 0.570 (V - G = 0.13968, T - G = -0.43032). Internal cross-check: Eq. 1 at c = 0.82 must reproduce Eq. 2's offset, -0.430, to the three decimals the paper prints (tolerance 5e-4).

The typed 0.7 minus the derived 0.570 is 0.130 mag. That is 2.8 times the reported scatter of the V relation (0.046 mag). It is NOT a significance: the true error of the T relation is not known (the paper says it is likely larger than the formal 0.006), so the check uses the V-relation scatter alone and says only "within" or "outside" the reported scatter. This is a statement about relations fitted to stars, applied at the Sun's colour; it is not a measured solar TESS magnitude.

The V leg has an independent cross-check: Casagrande & VandenBerg give M_G,sun = 4.67 and the Willmer copy read on 2026-12-17 gives the Sun's V as 4.82, so V - G = 0.15 against Eq. 3's 0.140. The V leg agrees to about 0.01, so the whole 0.13 gap rests on the model-only T - G = -0.430.

## Change

Nothing that any pipeline target reads changes. `v_minus_t` stays 0.7. The "no target becomes outdated" claim holds by construction: a new top-level list and new functions that nothing references change no target hash, and comments do not change a list's value.

1. `config.R`: a NEW top-level list `CONFIG_V_MINUS_T_CHECK` holding the coefficients of Eq. 1 and Eq. 3, the Eq. 2 offset (0.430), the solar colour (0.82), Eq. 1's validity range (-0.2, 3.5), the two scatters. Each value has a plain source comment (paper, equation, URL); these values have a published source, so they carry no `# MANUAL` marker. A dated line is appended to the waiver comment above `v_minus_t`; it points here and to the test and does not restate the numbers.
2. `R/v_minus_t_check.R`: small pure functions that take `cfg` as an argument and read no global setting (`tests/testthat/test-config-deps.R`):
   - `vt_tess_minus_g(colour, cfg)` (Eq. 1), `vt_v_minus_g(colour, cfg)` (Eq. 3), `vt_derived_v_minus_t(colour, cfg)` (their difference);
   - `vt_check(typed, cfg, colour)` returning a one-row data frame: typed, derived, difference, scatter, difference in units of scatter, and an outcome: `within_reported_scatter` (|difference| <= scatter), `outside_reported_scatter`, or `indeterminate` (any input missing or not finite, a missing setting, or a colour outside Eq. 1's range). An indeterminate row carries NA numbers.
3. `tests/testthat/test-v-minus-t-check.R`, written before the R file; it records the comparison (0.570, 0.130, outside the scatter) so it fails if `v_minus_t`, a coefficient or the solar colour changes. Falsification cases: typed equal to derived, a colour of 9, 3.6 and -0.3, a missing typed value, an NA coefficient, a missing setting, a coefficient moved by 0.01.
4. `VERSION` 0.1.15 to 0.1.16, a `CHANGELOG.md` entry, `README.md` re-rendered after the code commit.

## Must not change

- `v_minus_t` or any other existing value; any `_targets` result; any frozen or pre-registered file; any other file under `plans/`; `R/b110_*`; `.github/workflows/`. No new package dependency.

## Open decision for the owner (not part of this PR)

(Decided on 2026-12-18: see "Owner decision (2026-12-18)" at the end of this plan.)

Whether to replace 0.7 by the derived value. Replacing it would make every asteroid limit 0.13 mag brighter below the cap (`vmag_cap = 20` caps the limit, so above it nothing moves), meaning fewer objects count as bright enough, and could change the recorded results of plan 0022. `margin_mag = 1.5` is more than ten times the 0.13 difference.

UNVERIFIED (general knowledge, no source read): asteroids reflect sunlight reddened, so their V - T is probably larger than the solar value. The check therefore tests the label "the solar value", not the fitness of 0.7 for the asteroid limit.

## Verification

- New test file: fails before `R/v_minus_t_check.R` and the config list exist, passes after.
- `Rscript -e 'invisible(parse("_targets.R"))'` succeeds.
- Related tests pass: `Rscript scripts/run_tests.R 'v-minus-t|manual-constants|config-deps|asteroid-limit|flipped'`.
- `scripts/audit_config_literals.R` run once (see Result).
- The full suite is left to CI (it takes over 30 minutes locally).

## Result (2026-12-18)

Before `R/v_minus_t_check.R` and `CONFIG_V_MINUS_T_CHECK` existed (`Rscript scripts/run_tests.R 'v-minus-t'`):

    v-minus-t-check: 1
    Error in `eval(code, test_env)`: object 'CONFIG_V_MINUS_T_CHECK' not found
    TOTALS failed=0 error=1 skipped=0 passed=0

After (`Rscript scripts/run_tests.R 'v-minus-t|manual-constants|config-deps|asteroid-limit|flipped'`):

    v-minus-t-check: ................................
    SKIPS listed=0 unlisted=0 env=local
    TOTALS failed=0 error=0 skipped=0 passed=530

`parse("_targets.R")`: succeeded.

What the code prints for the real config:

      typed   derived difference scatter difference_in_scatter                  outcome
    1   0.7 0.5700021  0.1299979   0.046               2.82604 outside_reported_scatter

`scripts/audit_config_literals.R`: exit 1, "scanned 209 files against 511 config values: 61 suspect(s)". None of the suspects involves the new list or the new file. The run also rewrote `plans/config_literal_audit.csv` with differences that predate this change (added rows for `dashboard/lib/charts-star.js`, `R/b110_autostart.R`, `R/b110_step2.R`, `R/glossary_build.R`, `scripts/confirm_twopass.R`; removed `R/faq.R` 147; moved `R/s110_score.R` line). That file was restored to its committed state and is not part of this change; the stale audit file is for the owner to decide.


## Owner decision (2026-12-18)

GitHub #69: `v_minus_t` stays 0.7. Its description in `config.R` is corrected: it is not the solar value (the derived check above gives a lower value for a star of the Sun's colour), and the label "V minus TESS magnitude of a Sun-coloured object" is replaced by one saying it is the value assumed for an asteroid. No value changed.

Reasons:

- 0.7 is kept as a generous value for objects that reflect sunlight.
- Plan 0022 gives the colour term as "about 0.6 to 1.0 mag", and 0.7 is inside that range.
- An object counts only if its V magnitude is at most the limit (plan 0022, "Bright enough"), so a larger `v_minus_t` counts more objects, not fewer.
- The same rule also carries the 1.5 magnitude allowance (`margin_mag`).
- Not checked: a source for asteroid colours. The statement that asteroids are redder than the Sun remains UNVERIFIED general knowledge.

Option not taken: re-running the pipeline with the derived value and with a redder value, to measure how much the results move. It was judged not needed, because the recorded results of plan 0022 were computed with 0.7 and the value stays.
