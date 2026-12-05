# Code-check round 1, fly#114 (branch against origin/main 8266c88)

## Checklist read

- code-check-python.md: in full.
- code-check.md: the prose of every H3 under `## Mechanisms` (14), skipping table rows and
  evidence blocks. None of the other sections read; they cover config, YAML, URLs, credentials,
  spreadsheets and PDFs, which this diff does not touch.
- code-check-r.md: "Under `R CMD check`, tests run from a temp dir against the INSTALLED
  package"; "A `function(...)` mock hides arguments the real callee no longer accepts";
  "`normalizePath()` renames through a symlink and returns a missing path as it was";
  "`tempfile()` lives in the session tempdir, so a path printed in an error names a file R is
  about to delete"; "`on.exit()` at a script's top level never fires";
  "`expect_false(identical(x, y))` cannot fail when the two are different types"; "A `pkg::`
  call in a test passes `devtools::test()` and fails `R CMD check` if `pkg` is undeclared";
  "`fs::file_move()` onto an existing directory nests the source inside it"; "Base
  `file.info()` has no inode column, so `file.info(x)$ino` is NULL and any comparison of it
  passes". 9 read, 127 not.
- code-check-spatial.md: "`sf::gdal_utils()` does not raise when GDAL cannot open the source";
  "gdalwarp writes INTO an existing destination and keeps its grid"; "GDAL applies
  `-srcnodata` and an alpha mask together, and the mask loses"; "Check an alpha-masked raster
  by its mask flags, not its colorinterp". 4 read, 97 not.
- code-check-shell.md: none read (0 of 77). The diff has no shell code.

## What was run (in a detached worktree under $TMPDIR, nothing written to the repo but this file)

- `tests/testthat/test-fly_georef_atomic.R` under `load_all()` with `NOT_CRAN=true`: 8 tests,
  0 failed, 0 errors, 0 skipped.
- `georef_one()` on a grey and an RGB source with `mask = "border"`: no `.aux.xml` or other
  sidecar was written beside the output, and no partial file was left behind.
- `sf::gdal_utils("warp", ...)` on a source that does not exist raises
  `gdal_utils warp: an error occured` and writes no destination. So the code comment's claim
  that a failed warp never reaches the rename holds for that case.
- `tempfile()` in forked workers: the names include the PID, so two workers never get the same
  temporary name even though they inherit the same random state.

## Findings

- **[severity: fragile]** R/fly_georef.R:533-549 (and `fly_rename_into()`, :566) — if
  `out_file` is a symlink, the rename replaces the link with a plain file and leaves the file it
  pointed to as it was, while returning TRUE. Reproduced: a georeferenced output sits in one
  directory, `out_file` is a symlink to it in another, and `georef_one()` is re-run onto a
  footprint 10 km away. It returns TRUE, `Sys.readlink(out_file)` is then `""` (no longer a
  link), and the target keeps its md5 and its old extent 999500..1000500. Main is also wrong
  here, but differently: gdalwarp opened the target through the link and wrote into it, keeping
  its grid. The branch now breaks the link without saying so, and leaves the linked copy fully
  stale where any other reader of it will find it. This touches a NEWS claim too. "`overwrite =
  TRUE` now takes the new footprint's grid" holds for the path `fly_georef()` returns, but not
  for the file a symlinked `out_file` pointed at. The checklist's remedy: resolve an existing
  `out_file` with `normalizePath(out_file, mustWork = TRUE)` before building `tmp_out`, put the
  temporary file beside the resolved target, and rename onto the target. The same-directory
  rename stays atomic.
  - **Rule:** code-check-r.md "`fs::file_move()` onto an existing directory nests the source inside it" ; code-check-r.md "`normalizePath()` renames through a symlink and returns a missing path as it was"

Checked and found sound (no finding):
- `on.exit(..., add = TRUE)` keeps the mask and VRT cleanup. Unlinking `tmp_out` after a
  successful rename is a no-op.
- The return value of `file.rename()` is checked (code-check.md, "A guard that fails toward
  pass", the write-path paragraph).
- The `sf::gdal_utils` mocks resolve the real function before installing themselves. They pass
  every other utility through, and their formals match the real call site (`util, source,
  destination, ...`).
- `local({ local_killed_warp() ... })` removes its mock on exit. The second call warps for
  real, which shows it.
- The `normalizePath()` comparisons in the test compare existing paths, or a path with the
  temporary file gone against one that still exists. Under the defect both paths would exist
  and normalise alike, so the assertion can fail.
- The prose claims in NEWS, CLAUDE.md and roxygen match the code and tests: unique hidden temp
  name, cleanup on error or interrupt, litter only on an outright kill, the rename failure
  warning with the earlier file left alone, the `overwrite = TRUE` grid change, and older
  cut-short files not detected. The one exception is the symlink case above.

index, diff and changed files read from file
