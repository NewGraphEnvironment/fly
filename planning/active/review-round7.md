# Code-check round 7, fly#113 (scope: 761b57f, `git diff 527ee5c..HEAD`)

## Checklist read

- `code-check-python.md`: read in full (nothing in it applies to this diff).
- `code-check.md`: the prose of all 14 H3s under `## Mechanisms`, `|` rows and evidence blocks
  skipped. The 25 H3s outside Mechanisms not read (none names a tool or shape the diff uses).
- `code-check-r.md`: 6 of 136 headings read: "Tests that silently do not run", "A `skip_if_not()`
  skips only its own `test_that()` block", "testthat counts an uncaught error under `error`, not
  `failed`", "`expect_false(identical(x, y))` cannot fail when the two are different types",
  "`identical()` on two reader results tests the reader, not the file", "`identical(-0, 0)` is
  TRUE in R, and the two still digest differently". 130 not read.
- `code-check-spatial.md`: 3 of 101 headings read: "terra: operator dispatch and edge cases in
  package code", "terra: `extract()` returns no row for ground beyond the raster, and counts cells
  by centre", "terra: `align()` defaults to `snap = "near"`, so the aligned window need not contain
  the input". 98 not read.
- `code-check-shell.md`: 0 of 77 read; the diff has no shell.

## Probes

All in a detached worktree of 761b57f with `git checkout 119d670 -- R/fly_footprint.R` (confirmed:
`fly_dem_read` absent from the namespace), `pkgload::load_all()` of the worktree, NOT_CRAN=true, CI
unset, macOS arm64, terra 1.9.46, GDAL 3.8.5. Worktree removed afterwards.

- **P1, does `seen()` compute what the parity test compares?** For seeds 21 to 25 on both grids,
  per frame: raw value vectors differ (round 5's predicate), `seen()` differs (the new predicate),
  and `!identical(fly_dem_sample(d, rects[i]), ref_dem_sample(d, rects[i]))` with the first version
  loaded (the parity test's own comparison, frame by frame):

  | seed | raw, bundled / lon/lat | seen | output differs | seen == output, every frame |
  |---|---|---|---|---|
  | 21 | 2 / 0 | 1 / 0 | 1 / 0 | TRUE / TRUE |
  | 22 | 3 / 2 | 2 / 2 | 2 / 2 | TRUE / TRUE |
  | 23 | 4 / 1 | 3 / 0 | 3 / 0 | TRUE / TRUE |
  | 24 | 1 / 3 | 1 / 3 | 1 / 3 | TRUE / TRUE |
  | 25 | 0 / 2 | 0 / 2 | 0 / 2 | TRUE / TRUE |

  The per-frame `seen()` vector equals the per-frame output-difference vector on all 3,000 frames.
  The whole-batch parity comparison differs exactly where the per-frame count is above 0.
- **Analytically**: every output field is a function of (mean, sd, non-NA count, template count),
  and the template count is computed the same way in both versions, so equal `seen()` implies equal
  output. The converse fails only where mean and SD are identical, the non-NA count differs and
  `covered` is clamped to 1 on both sides (or the template count is 0). That needs two different
  multisets of cell values with the same mean and SD, which a real DEM does not produce. It is a
  theoretical gap, not a defect.
- **P2, the frames raw counts and `seen()` disagree on** (raw differs, `seen()` equal): seed 21
  bundled frame 71 (18 non-NA cells on both sides, the same multiset; 2,730 against 2,660 cells),
  seed 22 bundled frame 262, seed 23 bundled frame 175, seed 23 lon/lat frame 33 (the last three
  all NA on both sides). Each one differs only in NA cells, which is what findings.md says.
- **P3, the test file, first version restored, seed 22**: "edges on cell centres match extract()
  ..." 2 expectations, **2 failed**, so it fails on both grids. The new premise block passes, 2 of
  2. ("the values come back in extract()'s order" errors because `fly_dem_read()` does not exist in
  that version. That is expected and outside this scope.)
- **P4, premise block only at seed 23** (one line changed in a copy of the file, diffed to confirm
  the edge-on-grid test kept seed 22): premise block 2 expectations, **1 failed**, and P1 puts that
  failure on lon/lat.
- **P5, the 40-frame `fun = mean` probe**: found in the session transcript (plan mode,
  2026-12-04T15:54Z). A synthetic DEM under `set.seed(1)` with `runif(500, 1500)`, then
  `set.seed(2); sapply(1:40, ...)` with half-side `runif(10, 7000)` and bearing `runif(0, 360)`.
  Re-run here: range -2.376055e-11 to 1.671197e-11, 37 of 40 frames non-zero. That reproduces
  findings.md exactly.

## Findings

- **[severity: fragile]** planning/active/task_plan.md:47 — the commit withdraws "(summation order)"
  from findings.md as unmeasured, and findings.md:150 says that note "is gone". But the same cause
  still stands in the plan's frame: "`extract(fun = mean)` differs by about 1e-11 because it sums in
  a different order". So a committed file in this public repo keeps the unmeasured causal claim the
  commit retracted, with a magnitude ("about 1e-11") that disagrees with the corrected figure
  ("as much as 2.4e-11"). It will also be carried into the archive. The file is outside the diff, but
  it is a copy of a fact the diff changed. Fix: drop the "because" clause and quote the figure as
  findings.md does, or point to it.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies" (a justification that
    was never measured; when a derived value changes, enumerate every artifact quoting it).

No defect in the test change itself. `seen()` computes exactly what the parity test compares (P1, and
analytically above). The premise fails where it should (P4) and holds at seed 22 (P3). The parity
test reaches the first version on both grids at seed 22 (P3).

## Enumeration

| file:line | claim | producer | verdict |
|---|---|---|---|
| test:332-335 | the first version must change what that test compares (mean, SD, non-NA count) on at least one frame per grid, or that test passes for nothing | P1: `seen()` differs exactly where the per-frame output differs; P3, P4 | supported; the predicate is now the property (gap only in the theoretical clamp case above) |
| test:335 | seed 21 drew no such frame on lon/lat | P1 seed 21 lon/lat: seen 0, output 0 | supported |
| test:336 | seed 22 draws 2 on each grid | P1 seed 22: seen 2 / 2, output 2 / 2 | supported |
| test:336-338 | measured on macOS arm64 only; no other platform measured; so checked off CI while parity runs everywhere | `uname -m` arm64; `skip_on_ci()` sits inside the premise block only | supported |
| test:343 | `seen()` is what the parity test sees: elev, spread and the covered count | P1 (identical per-frame vectors); code: covered = pmin(1, got/expected) with expected shared | supported ("covered count" means the numerator of covered) |
| findings.md:45 | second probe of 40 random frames, set.seed(2), half-side 10-7,000 m, any bearing; differences -2.376e-11 to 1.671e-11 | P5, transcript and re-run | supported; reproduces exactly. The DEM's own seed (1) and value range are in the transcript, not in findings.md |
| findings.md:45 | no cause was measured | transcript: the probe prints differences only | supported |
| findings.md:144 | round 5's premise counted raw value vectors while the parity test sees only elev, SD and coverage | review-round6.md; diff of 527ee5c | supported |
| findings.md:144 | a frame whose difference sits only in NA cells passed the premise and moved no output | P2 (every raw-not-seen frame differs only in NA cells) | supported |
| findings.md:144 | under seed 23 that let the premise pass while the lon/lat parity test stayed blind | P1 seed 23 lon/lat raw 1, output 0; P2 frame 33 all NA | supported |
| findings.md:144 | recounted per seed: 21: 1/0, 22: 2/2, 23: 3/0, 24: 1/3, 25: 0/2 | P1 seen column | supported, all ten |
| findings.md:147 | first version restored: the edge-on-grid parity test fails twice under seed 22, once per grid | P3 (2 of 2 failed) | supported |
| findings.md:148 | with seed 23, the premise test fails | P4 (1 of 2 failed, lon/lat) | supported |
| findings.md:150 | "a sample of 40 frames" was the second plan-mode probe, now recorded; "(summation order)" note gone | P5; grep | supported for findings.md; the same claim survives at task_plan.md:47 (finding) |

index read from file; diff read with git
