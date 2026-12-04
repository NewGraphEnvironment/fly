# Code-check round 6, fly#113 (scope: 527ee5c, `git diff 30aa974..HEAD`)

## Checklist read

- `code-check-python.md`: read in full (nothing in it applies to this diff).
- `code-check.md`: the prose of all 14 H3s under `## Mechanisms`, `|` rows and evidence blocks
  skipped. The 25 H3s outside Mechanisms were not read (none names a tool or shape the diff uses).
- `code-check-r.md`: 6 of 136 headings read: "Tests that silently do not run", "A `skip_if_not()`
  skips only its own `test_that()` block", "testthat counts an uncaught error under `error`, not
  `failed`", "`expect_false(identical(x, y))` cannot fail when the two are different types",
  "`identical()` on two reader results tests the reader, not the file", "Under `R CMD check`, tests
  run from a temp dir against the INSTALLED package". 130 not read.
- `code-check-spatial.md`: 4 of 101 headings read: "terra: operator dispatch and edge cases in
  package code", "terra: `extract()` returns no row for ground beyond the raster, and counts cells
  by centre", "terra: `mask()` is `touches = TRUE`, so two "clip to the polygon" routines disagree
  by a cell ring", "terra: `align()` defaults to `snap = "near"`, so the aligned window need not
  contain the input". 97 not read.
- `code-check-shell.md`: 0 of 77 read; the diff has no shell.

## Probes (all in a detached worktree of 527ee5c, removed afterwards; NOT_CRAN=true, `pkgload::load_all()` of the worktree, `testthat::test_file()`, macOS arm64)

- **P1, counts per seed, the test's own predicate** (raw `extract(cr, v)[, 2]` against
  `values(cr)[fly_dem_centres(cr, v)]`, NA and NaN alike), and beside it whether the first
  version's **parity summary** (mean, sd, non-NA count, which is what `expect_dem_read_parity()`
  compares) differs from the old code's:

  | seed | raw differs, bundled / lon/lat | summary differs, bundled / lon/lat |
  |---|---|---|
  | 21 | 2 / 0 | 1 / 0 |
  | 22 | 3 / 2 | 2 / 2 |
  | 23 | 4 / 1 | 3 / **0** |
  | 24 | 1 / 3 | 1 / 3 |
  | 25 | 0 / 2 | 0 / 2 |

  The raw counts reproduce findings.md's table and the test comment exactly. Seed 22's third
  bundled frame is 672 cells (old) against 720 (first), **all NA on both sides**, so it changes
  no output field.
- **P2, the first version restored** (`git checkout 119d670 -- R/fly_footprint.R` in the worktree,
  confirmed: `fly_dem_read` absent from the namespace). Seed 22: the edge-on-grid parity test
  fails on **both** grids (2 failures, elev differs on each); the new premise block passes 2/2.
  Seed 23 (both blocks edited to 23): parity fails on the bundled grid only, **passes on
  lon/lat**, while the premise block passes 2/2.
- **P3, HEAD code, both blocks at seed 21:** the premise block fails on lon/lat
  (`Expected sum(differs) > 0 ... 0.0 <= 0.0`), passes on bundled. So the new block does fire on
  the case round 5 found.
- **P4, HEAD under `CI=true`:** the premise block reports `expectation_skip, Reason: On CI`; the
  parity block runs and passes.
- dem.tif has one layer, so the test's `values(cr, mat = FALSE)[hit]` equals the first version's
  `values(subset(cr, 1), mat = FALSE)[hit]`.

## Findings

- **[severity: fragile]** tests/testthat/test-fly_footprint_dem_read.R:348-356 — the premise block
  measures a neighbouring value, not the property its title states. It counts frames where the
  raw value vectors differ, but the parity test it guards compares only `elev`, `spread` and
  `covered`, which cannot see a difference confined to NA cells (or, in principle, to order). P2
  shows the gap is real, not theoretical: at seed 23 the premise block passes on both grids while
  the edge-on-grid parity test, with the first version restored, **passes on lon/lat**, which is
  exactly the vacuity round 5 found at seed 21 and this block exists to catch. At seed 22 it
  happens to hold (P1: 2/2 of the frames that count on each grid; 1 of the 3 bundled frames the
  comment counts is an all-NA frame the parity test cannot see). So the guard is satisfied by
  seed 22 by luck of the draw, and a future re-seed or terra/GDAL change can leave the parity
  half vacuous with this block green. Fix: compare what the parity test compares, e.g.
  `summ <- function(x) c(mean(x, na.rm = TRUE), if (sum(!is.na(x)) > 1) sd(x, na.rm = TRUE) else NA, sum(!is.na(x)))`
  and `!identical(summ(old), summ(first))`, or call `fly_dem_sample()`'s summary on both reads.
  Then the comment's "3 on the bundled grid" becomes 2, and findings.md's seed table should carry
  the summary column (23 lon/lat is 0, not 1).
  - **Rule:** code-check.md "A proxy is not the property" (ask whether your assertion could tell
    the property from a neighbouring value; restore the defect and watch the premise fail), and
    code-check.md "A fixture that cannot reach the failure mode" (assert the premise beside the
    property).

- **[severity: fragile]** R/fly_footprint.R:406-407 and inst/notes/terrain-correction.md:209-210 —
  the new qualifier "in a sample of 40 frames" has no producer. findings.md's plan-mode entry says
  only "up to ~2.4e-11" with no sample size; the 60-frame probe beside it is an identity check,
  not this one; round 3 P1 (20 bundled frames) found `fun = mean` output identical, and round 4
  Q6 (20 rotated frames) reached 2.50e-11, which is above 2.4e-11, so 40 is not the union of
  those either. The figure ships (the note is under `inst/`). Either record the probe that drew
  40 frames, or drop the count ("in one sample of frames").
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies" (a justification that
    was never measured; every number needs its producer).

## Enumeration

| file:line | claim | producer | verdict |
|---|---|---|---|
| R/fly_footprint.R:406-408 | `fun = mean` returned means as much as 2.4e-11 away from the old code's | findings.md plan-mode "up to ~2.4e-11" | supported as a sample maximum |
| R/fly_footprint.R:406-408 | "in a sample of 40 frames" | none found (findings.md gives no n; round 3 P1 20 frames identical; round 4 Q6 20 frames, max 2.50e-11) | **unsupported** (finding 2) |
| R/fly_footprint.R:406-408 | so not byte-identical, and the count would need a second call | code; Q6 | supported |
| R/fly_footprint.R:476-478 | re-cropped, crop() errored on 51 of 1,500 axis-aligned frames | findings.md template paragraph (51, 39, 51) | supported as the bundled/synthetic count (lon/lat 39); as before round 6 |
| R/fly_footprint.R:477-479 | each edge on a cell boundary, a cell centre or a quarter-cell between, every fifth frame under a cell across | findings.md: offsets {0, 0.25, 0.5} are stated for the 1,500-frame sweep header; the template paragraph says "every fifth frame under a cell across" and "all 1,500 of each grid" | supported by reading the template paragraph as that sweep; findings.md does not restate the offsets in that paragraph |
| R/fly_footprint.R:479-481 | as it is, the count matched the old extract on every one of those frames, on three grids | findings.md template paragraph | supported |
| inst/notes/terrain-correction.md:209-210 | in a sample of 40 frames, means as much as 2.4e-11 away | as R:406 | max supported; **"40" unsupported** (finding 2) |
| test:274 (seed 22) | the edge-on-grid parity test reaches the first version on both grids | P2: fails on both grids with 119d670 restored | supported |
| test:331-333 | rasterize onto the crop must differ from extract() at least once per grid, or that test passes for nothing | P1, P2 | true as a necessary condition; the block treats it as sufficient, which P2 seed 23 refutes (finding 1) |
| test:333 | seed 21 drew no such frame on lon/lat | P1 2/0; P3 premise fails at 21 | supported |
| test:334 | seed 22 draws 3 on the bundled grid and 2 on lon/lat, measured on macOS arm64 | P1 (arm64) | reproduces under the test's predicate; under what the parity test sees it is 2 and 2 (finding 1) |
| test:335-337 | whether a frame trips it depends on floating-point rounding, which can differ between platforms | none; not measured on a second platform | inference, hedged with "can"; sits uneasily beside the accepted "cause not established" for the crop/re-crop difference, but it is the stated reason for the skip, not a claim about the cause |
| test:329 (title) | the draws reach the difference they guard against, on both grids | P2 | holds at seed 22; the assertion cannot establish it in general (finding 1) |
| findings.md "Code-check round 5" | counts per seed 21: 2/0 … 25: 0/2 | P1 raw column | reproduce exactly |
| findings.md "Code-check round 5" | "Up to 2.4e-11" is now stated as the maximum of a 40-frame sample | none | unsupported (finding 2) |

`skip_on_ci()` (test:338): sound as a choice. It skips only the premise block (P4), the parity
assertions run on every platform, and the reason is stated in the comment. What it costs is
stated too: on Linux and Windows nothing checks that the parity half reaches its defect. That is
an accepted, visible tradeoff, not a hidden one. The block is a skip-not-twin case under
code-check-r.md "Tests that silently do not run", acceptable because the property it checks is
platform-dependent by its own account.

No bugs in the changed runtime code: the R/ and inst/ changes are comment and prose only.

index read from file; diff read with git
