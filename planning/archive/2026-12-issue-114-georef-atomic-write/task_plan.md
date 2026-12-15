# Task: fly_georef() writes in place, so a killed warp leaves a zero-filled GeoTIFF that overwrite = FALSE reuses (#114)

`fly_georef()` warps each frame straight to its `out_file` with gdalwarp. A process killed partway through the warp (Ctrl-C, an OOM kill, a killed parallel worker) leaves a file at `out_file` that opens and reads as all zeros. On the next call with `overwrite = FALSE`, that file exists, so it is reused and reported as written.

Plan approved by the owner at the plan gate, 2026-12-05.

## Context

`fly_georef()` warps each frame straight to `out_file` (`R/fly_georef.R:515`, `georef_one()` step 3).
If the process is killed partway through the warp, a file is left at `out_file` that opens but reads
as all zeros. The next call with `overwrite = FALSE` sees the file at `R/fly_georef.R:342`, reuses it
and reports it as written. One caller works around this today by dropping its records of every path
before it warps. The fix: warp to a temporary file in the same directory, and rename it to `out_file`
only after gdalwarp returns successfully. A rename within one filesystem is atomic, so `out_file`
is then either absent or complete.

**A second defect the same change fixes (measured in Phase 1 before relying on it).** `overwrite = TRUE`
never deletes the old `out_file` before the warp, and gdalwarp writes *into* an existing destination,
keeping that file's grid (`code-check-spatial.md`, "gdalwarp writes INTO an existing destination").
So re-running a frame with a changed footprint (a new `dem`, a new `rotation`) can produce the old
extent with the new pixels resampled onto it. A fresh temporary file every time removes this.

## Decided at the gate

Mechanism decisions made in the plan (agent-operations §4, mechanism is promoted); the plan as a whole was approved by the owner, 2026-12-05.

- **The temporary file:** `tempfile(pattern = paste0(".", <stem>, ".partial."), tmpdir = dirname(out_file), fileext = ".tif")`.
  It sits in the same directory, so the rename stays atomic. The name is unique to each call, so it
  never collides with a file left by an earlier killed run (which gdalwarp would otherwise warp into).
  The leading dot keeps it out of `list.files()` by default. It keeps a `.tif` extension so GDAL
  recognises it as a GeoTIFF; the issue's `out_file.tmp` would leave GDAL guessing the format.
  `-of GTiff` is also passed explicitly.
- **Cleanup:** `on.exit(unlink(c(tmp_out, <its .aux.xml>)), add = TRUE)` is registered as soon as the name exists. It runs on an
  error and on Ctrl-C, but not on SIGKILL. A SIGKILL leaves a hidden `.<stem>.partial.*.tif` that
  nothing reuses. Documented in `@details`, not swept: deleting another process's in-progress file
  would be worse than leaving litter.
- **Rename:** `file.rename(tmp_out, out_file)`, with its return value checked, through the internal
  `fly_rename_into()`. *Corrected by the plan review:* the plan's delete-then-rename fallback was
  dropped. `file.rename()` already replaces an existing target where permissions allow, CI cannot
  reach the fallback, and the fallback's only reachable effect was to destroy a good earlier output
  before failing anyway. On failure the frame reports FALSE with a warning and `out_file` is left as it was.
- **Success** is decided on the temporary file before the rename (it exists and is not empty), then
  `out_file` is checked after the rename.
- **Scope:** `fly_fetch()` has the same pattern (`R/fly_fetch.R:105`, `download.file()` writing in
  place and guarded only by `file.size() > 0`). It is filed as its own issue, not built here.
- **Written data outlives the fix:** files cut short by earlier versions are still reused under
  `overwrite = FALSE`, and nothing can tell them apart reliably. NEWS says so and tells the reader
  to re-run with `overwrite = TRUE`.

## Phase 1: Tests that fail on main

- [x] Measure the `overwrite = TRUE` grid defect on main: georeference a bundled frame, then run it
      again with `overwrite = TRUE` and a shifted footprint, and compare the extents. If the extent
      does not stay stale, drop the second defect from the plan, the NEWS entry and the test, and
      say so in `findings.md`
- [x] `tests/testthat/test-fly_georef_atomic.R`:
  - [x] a killed warp leaves no `out_file`. Mock `sf::gdal_utils` (`.package = "sf"`; testthat >= 3.2.0
        is already pinned) so that the `"warp"` call runs the real warp into its destination and
        then `stop()`s. Assert that `out_file` is absent, `success` is FALSE, no `.partial.` file
        remains, and a second call with `overwrite = FALSE` warps the frame rather than reusing it
  - [x] the warp's `destination` is never `out_file`, it is in `dirname(out_file)`, and its name ends `.tif`
  - [x] a stale `.partial.` file from an earlier run is left alone and not reused (a unique name)
  - [x] `overwrite = TRUE` with a shifted footprint writes the new extent (only if Phase 1's measurement confirms the defect)
  - [x] a failed rename reports `success = FALSE` (mock `file.rename` through a package-internal wrapper if base cannot be mocked)
  - [x] the normal path is unchanged: same band count, alpha and extent as before. The existing
        `test-fly_georef*.R` files cover this
- [x] Prove each new test fails on main (temporarily put the in-place warp back in a worktree copy)

## Phase 2: Implementation

- [x] `georef_one()`: build `tmp_out`, unlink it on exit, warp with `destination = tmp_out` and
      `-of GTiff`, check the result, rename with the fallback, return `file.exists(out_file) && file.size(out_file) > 0`
- [x] If the rename needs a wrapper for mocking, add a small internal `fly_rename_into()` beside
      `georef_one()`, returning TRUE or FALSE
- [x] `@details` of `fly_georef()`: a short **Output files** paragraph covering the temporary file
      and rename, what a SIGKILL leaves behind, and that `overwrite = FALSE` trusts any existing
      file, so files cut short by versions before this one are not detected
- [x] `devtools::document()`, `lintr::lint_package()` (compared per file against main), `devtools::test()`

## Phase 3: Follow-ups and release notes

- [x] File the `fly_fetch()` in-place download issue in this repo, with the lines and the same remedy (#118); the plan review's `fly_mask()` finding filed as #119
- [x] NEWS bullet under a development heading: what changed, the `overwrite = TRUE` grid fix if
      confirmed, and that older cut-short files need `overwrite = TRUE`. Every number in it comes
      from a test or a measurement. `Bump: patch` in the PR body
- [x] `CLAUDE.md` Key Decisions: one short entry, the temporary file and rename and why the name is unique

## Validation

- [x] Tests pass (`devtools::test()`, FAIL/ERROR grep)
- [x] `/code-check branch` clean (three-round floor)
- [x] PWF checkboxes match landed work
- [x] `/planning-archive` on completion

**Verification:** each new test is shown to fail against the in-place warp and pass after the
change. The existing georef suites (band count, alpha, digital and mask) stay green, which shows
the normal path is unchanged. The three-platform CI decides the Windows rename behaviour.

