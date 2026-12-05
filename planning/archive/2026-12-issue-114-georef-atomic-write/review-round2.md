# Code-check round 2, fly#114 (branch against origin/main 8266c88, HEAD 1103123)

## Checklist read

- code-check-python.md: in full (only "`tempfile.mkstemp` then `os.replace` leaves the target at
  mode 0600" touches this diff; R/GDAL create the temp file at 0666 & ~umask, not 0600, so it
  does not apply).
- code-check.md: the prose of every H3 under `## Mechanisms` (14), skipping table rows and
  evidence blocks. Sections outside Mechanisms not read (config, YAML, URLs, security,
  spreadsheets), since the diff touches none of them.
- code-check-r.md: "`fs::file_move()` onto an existing directory nests the source inside it";
  "`normalizePath()` renames through a symlink and returns a missing path as it was"; "Base
  `file.info()` has no inode column, so `file.info(x)$ino` is NULL and any comparison of it
  passes"; "`nzchar(NA)` is TRUE — non-empty checks silently pass NA"; "`tempfile()` lives in
  the session tempdir, so a path printed in an error names a file R is about to delete"; "A
  `function(...)` mock hides arguments the real callee no longer accepts"; "Under `R CMD
  check`, tests run from a temp dir against the INSTALLED package"; "A `pkg::` call in a test
  passes `devtools::test()` and fails `R CMD check` if `pkg` is undeclared"; "`on.exit()` at a
  script's top level never fires". 9 read, the rest not.
- code-check-spatial.md: "`sf::gdal_utils()` does not raise when GDAL cannot open the
  source"; "gdalwarp writes INTO an existing destination and keeps its grid"; "GDAL applies
  `-srcnodata` and an alpha mask together, and the mask loses"; "Check an alpha-masked raster
  by its mask flags, not its colorinterp". 4 read, the rest not.
- code-check-shell.md: none read. The diff has no shell code.

## What was run (detached worktree under $TMPDIR, since removed; nothing written to the repo but this file)

- `tests/testthat/test-fly_georef_atomic.R` under `load_all()`, `NOT_CRAN=true`: 9 tests,
  0 failed, 0 errors, 0 skipped.
- Mutation: `dest <- normalizePath(out_file, mustWork = TRUE)` replaced by `dest <- out_file`.
  The symlink test goes red (2 failures); the other 8 stay green. The round-1 fix is guarded.
- A relative link to a link to a file (`d/frame.tif -> ../mid/hop.tif -> store/real.tif`):
  `georef_one()` returned TRUE, both links survive unchanged, `real.tif` took the new extent
  1009000..1011000, and no partial file was left in any of the three directories.
  `normalizePath()` follows the whole chain, as intended.
- An existing `out_file` (plain, or a link's target) whose directory is read-only while the file
  itself is writable: the warp now raises `Permission denied` creating the temporary file, and
  `fly_georef()`'s per-frame `tryCatch` turns that into a failed frame. Main would have warped
  into the existing file. Loud, no data touched, and a read-only output directory is outside
  any documented use, so not reported as a finding.
- `gh issue view` 114, 118, 119: all open, titles match the work CLAUDE.md attributes to them.

## Findings

- **[severity: fragile]** NEWS.md:3, R/fly_georef.R:175-178 (roxygen **Output files**, and the
  generated man/fly_georef.Rd), CLAUDE.md Key Decision for #114 — the prose says each frame is
  warped to a hidden temporary file "in `dest_dir`" (CLAUDE.md: "beside `out_file`"), and
  that a killed process leaves `.<name>.partial.<random>.tif` there. Commit 1103123 made that
  false for a symlinked `out_file`: `tmp_out` is now built from `dest`, the resolved target, so
  the temporary file is created in the *target's* directory and named after the *target's*
  stem (R/fly_georef.R:537-544; confirmed in the chain probe above, where the partial would
  sit in `store/` as `.real.partial.*.tif`, not in `dest_dir` as `.frame.partial.*.tif`). The
  only practical consequence is the litter note: a user told to look in `dest_dir` for a
  leftover from an outright kill will not find it when outputs are links into another
  store. The code is right; the three prose copies were not updated with the fix. A
  qualifying clause in each ("beside the file `out_file` names, its target if it is a
  symlink") would make them true.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies"

Checked and found sound (no finding):

- The symlink fix: the guard is `file.exists(out_file) && nzchar(Sys.readlink(out_file))`.
  `file.exists()` is FALSE for a dangling link or a loop, so `normalizePath(mustWork = TRUE)`
  is reached only for a link that resolves (dangling links replaced as a plain file, accepted).
  If `Sys.readlink()` ever returned NA, `nzchar(NA)` is TRUE and `normalizePath()` of a plain
  existing file returns that file, so the fallback is harmless. The temp file sits beside the
  resolved target, so the rename stays within one directory and one filesystem; the final
  `file.exists(out_file) && file.size(out_file) > 0` follows the link to the replaced target.
- A link to a directory at `out_file` resolves to the directory; `file.rename()` of a file onto
  it returns FALSE, so `fly_rename_into()` warns and the frame reports FALSE.
- `on.exit(..., add = TRUE)` keeps the mask and VRT cleanup; it removes the temp file and its
  `.aux.xml` on error and on interrupt; after a successful rename it is a no-op.
- `fly_rename_into()` checks `file.rename()`'s return value and has no delete-then-rename
  fallback (accepted).
- The `sf::gdal_utils` mocks resolve the real function before installing themselves and match
  the call site's formals; `fly_rename_into` is mocked with `.package = "fly"`.
- NEWS, roxygen and CLAUDE.md claims other than the one above match the code and the tests:
  unique hidden `.tif` temp name with `-of GTiff`, cleanup on error or interrupt, litter only
  on an outright kill, a failed rename warns and leaves the earlier file alone, `overwrite =
  TRUE` takes the new grid (test and findings.md measurement), cut-short files from earlier
  versions not detected, and #118/#119 as filed.

index, diff and changed files read from file
