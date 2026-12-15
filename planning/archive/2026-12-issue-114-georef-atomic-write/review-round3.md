# Code-check round 3, fly#114 (branch against origin/main 8266c88, HEAD 3c73d52)

## Checklist read

- code-check-python.md: in full.
- code-check.md: the prose of every H3 under `## Mechanisms` (14), skipping table rows and
  evidence blocks. Sections outside Mechanisms not read (config, YAML, URLs, security,
  spreadsheets, PDFs): the diff touches none of them.
- code-check-r.md: "`fs::file_move()` onto an existing directory nests the source inside it";
  "`normalizePath()` renames through a symlink and returns a missing path as it was";
  "`tempfile()` lives in the session tempdir, so a path printed in an error names a file R is
  about to delete"; "`nzchar(NA)` is TRUE — non-empty checks silently pass NA"; "A
  `function(...)` mock hides arguments the real callee no longer accepts"; "`on.exit()` at a
  script's top level never fires"; "`tryCatch()` nests its handlers, so a `stop()` in one is
  caught by a later one"; "Under `R CMD check`, tests run from a temp dir against the
  INSTALLED package". 8 read, 128 not.
- code-check-spatial.md: "`sf::gdal_utils()` does not raise when GDAL cannot open the source";
  "gdalwarp writes INTO an existing destination and keeps its grid"; "GDAL caches a failed
  `/vsicurl/` open, so an in-process retry sends no request". 3 read, 98 not.
- code-check-shell.md: none read (0 of 77). The diff has no shell code.

## What was run (detached worktrees of HEAD and of 8266c88 under $TMPDIR, since removed; nothing written to the repo but this file)

- Mutation: `tmp_out` replaced by the fixed name
  `file.path(dirname(dest), paste0(".", <stem>, ".partial.tif"))`. Then
  `test-fly_georef_atomic.R` under `load_all()`, `NOT_CRAN=true`: 9 tests, **0 failed, 0
  errors, 0 skipped**. Original restored and checked with `git status` before the next probe.
- File mode on replace: `georef_one()` once, `Sys.chmod(out, "0664", use_umask = FALSE)`, then
  `georef_one()` again on a footprint 10 km away (umask 022). Branch: mode **664 -> 644**,
  extent moved to 1009000..1011000. Main: mode **664 -> 664**, extent stayed 999500..1000500.
- `fly_georef()` on bundled frame 1 with a synthetic source: the only warning is the
  "no flight bearing, so they are drawn axis-aligned" one, so the test comment at line 75 holds.
- `gh issue view` 114, 118, 119: open, titles match what CLAUDE.md and the roxygen say about them.
- `R/` holds no `list.files()` or `dir_ls()` over an output directory, so nothing in the package
  reads a leftover `.partial.` file.

## The mechanism behind rounds 1 and 2

Both rounds come from one assumption: **the name the caller passes (`out_file`), the file the
rename replaces, and the folder the temporary file sits in are a single thing in `dest_dir`.**
Round 1 found the case where the name and the file differ (a symlink). Round 2 found that the fix
made `dest` differ from `out_file` in the code, while the prose kept describing them as the same.
Every place the assumption reaches, checked:

| where the name and the file can differ | status |
|---|---|
| symlink, Unix | fixed in 1103123, tested; round 2's mutation made the test fail |
| symlink, Windows | **finding 2**: `Sys.readlink()` is always `""` there, so the link is not resolved, and three published sentences say it is |
| metadata that belongs to the old file, not the name (mode, owner, xattrs) | **finding 3**: lost on replace (measured for mode) |
| hard link | rename splits the link and the other name keeps the old content. On main that name also stayed stale, because the warp kept the old grid. No claim is made about it. Not a finding |
| `out_file.aux.xml` from an earlier run (it belongs to the name) | survives the replacement, as it did on main. Not introduced here. Not a finding |
| dangling link; `out_file == src` | accepted already (code comment; findings.md) |
| the warning in `fly_rename_into()` | names `basename(to)`, which for a symlink is the target's name. That is true, so not a finding |
| the final check `file.exists(out_file) && file.size(out_file) > 0` | follows the link to the replaced target. Holds |
| prose copies of "beside `out_file`" / "in `dest_dir`" | NEWS, roxygen and CLAUDE.md fixed in 3c73d52. The code comment at R/fly_georef.R:527 and :530 and the test header at test-fly_georef_atomic.R:4 still say "beside `out_file`" with no qualifier. For the code comment, lines 535-538 of the same block state the resolution. These are comments, not published text, so they are recorded in the table and not raised as a finding |

There is also a separate mechanism that the claim sweep reached: a decision that has a test
named after it, where the test cannot fire (finding 1).

## Findings

- **[severity: fragile]** tests/testthat/test-fly_georef_atomic.R:122-123, and the decision it
  is cited for at CLAUDE.md:562 and R/fly_georef.R:531-533. The comment says the
  leftover-partial test "guards a later change to a fixed name". It does not. With `tmp_out`
  mutated to a fixed `.frame.partial.tif`, all 9 tests in the file pass (0 failed, 0 errors). The
  planted leftover is `.frame.partial.stale.tif`, so only a fixed name spelled exactly that way
  would collide with it. The issue's own suggestion, `out_file.tmp`, would not collide either.
  So "unique per call, never fixed", the one design choice CLAUDE.md and the code comment justify
  at length, has no test. This is not the accepted point ("passes on main by construction"),
  which is about main. This is about the claim that the test protects the branch's design. A
  test that can fail: spy on the warp destination over two `georef_one()` calls onto the same
  `out_file` and require the two names to differ. Or plant a valid raster with a different grid
  at the name the first call used, and require the second call's output to take the new extent.
  - **Rule:** code-check.md "Restore the bug and prove the guard fires"

- **[severity: fragile]** NEWS.md:7, R/fly_georef.R:178-179 (roxygen **Output files**, and so
  man/fly_georef.Rd), CLAUDE.md:560-561. "A symlinked output keeps its link, and the file it
  points at is replaced" is stated for every platform. The code resolves a link only where
  `Sys.readlink()` works. R documents it as returning `""` for every path "on platforms without
  the `readlink` system call", which is Windows, and the code comment at R/fly_georef.R:537-538
  says so. On Windows, `file.rename()` onto a symlink replaces the link itself (an inference
  about R's Windows rename: no Windows host was available to measure it). That gives round 1's
  defect there: the link becomes a plain file, the target keeps its old extent, and the frame
  reports TRUE. The symlink test has `skip_on_os("windows")`, so the three-platform CI cannot
  see it. Windows symlinks are uncommon, but the claim is published without the qualifier that
  the code comment beside it carries. Either qualify the three sentences ("on Unix-alikes"), or
  detect a link on Windows another way: `normalizePath()` resolves links there, so a link shows
  up as a difference from `file.path(normalizePath(dirname(out_file)), basename(out_file))`.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies"

- **[severity: fragile]** R/fly_georef.R:539-556 (`georef_one()` step 3, `fly_rename_into()`).
  Replacing `out_file` by rename gives it the new file's mode, owner and extended attributes,
  not its own. Measured with umask 022: an output at 0664 comes back 0644 after an
  `overwrite = TRUE` re-run on the branch, and stays 0664 on main, where gdalwarp wrote into the
  existing file. A group-writable output in a shared directory loses group write. The same
  happens to a symlink's target. Neither NEWS nor the roxygen mentions it. The impact is small
  (nothing becomes unreadable at a normal umask), but it is the behaviour the checklist names
  for an atomic replace. The remedy there: where `dest` exists, give `tmp_out` the target's mode
  (`Sys.chmod(tmp_out, file.info(dest)$mode, use_umask = FALSE)`) before the rename. Otherwise
  add one NEWS clause.
  - **Rule:** code-check-python.md "`tempfile.mkstemp` then `os.replace` leaves the target at mode 0600" (the same atomic-replace mechanism, here in R)

## Claims

Every sentence the diff wrote or changed in NEWS.md, CLAUDE.md, the roxygen of `fly_georef()`,
the comments in `georef_one()` and `fly_rename_into()`, and the test comments. Line numbers are
at HEAD 3c73d52.

| claim | file:line | verdict | evidence |
|---|---|---|---|
| `fly_georef()` warps to a uniquely named temporary file beside `out_file` (beside its target where an existing `out_file` is a symlink) and renames it into place | CLAUDE.md:560-561 | holds on Unix; not for a Windows symlink | code :539-545; finding 2 |
| A warp written straight to `out_file` and killed partway left a zero-filled GeoTIFF that `overwrite = FALSE` reused as a success | CLAUDE.md:561-562 | holds (from the issue; the test simulates it) | test :64-92 fails on main (findings.md) |
| The name is unique per call (`.<stem>.partial.*.tif`), never fixed | CLAUDE.md:562 | holds in code; no test enforces it | `tempfile()` :543; finding 1 mutation |
| ...because gdalwarp writes INTO an existing destination and keeps its grid | CLAUDE.md:562-563 | holds | spatial checklist rule; findings.md measurement |
| `overwrite = TRUE` used to keep a re-run frame's old extent (measured: 10 km away kept old extent and pixels) | CLAUDE.md:563-564 | holds | findings.md table; my main probe: extent stayed 999500..1000500 |
| The rename is checked and has no delete-then-rename fallback | CLAUDE.md:564 | holds | `fly_rename_into()` :576-581 |
| `file.rename()` already replaces the target, and deleting first would destroy a good earlier output before failing anyway | CLAUDE.md:564-565 | holds | test :182-196 (direct test of the wrapper) |
| `fly_fetch()` (#118) and `fly_mask()` (#119) carry the same class of defect, filed separately | CLAUDE.md:566 | holds | `gh issue view` titles |
| `fly_georef()` no longer leaves an unfinished GeoTIFF that a later run reuses | NEWS.md:3 | holds for runs of this version | tests :49-92 |
| Each frame is warped to a hidden temporary file in `dest_dir` (beside the target, where an existing output is a symlink) | NEWS.md:3 | holds on Unix; not for a Windows symlink | finding 2 |
| ...renamed to its final name only once the warp has finished, so a file at the final name is always complete | NEWS.md:3 | holds | code :552-557; gdal_utils raises on failure (round 1 probe) |
| Before, a warp killed partway (Ctrl-C, OOM kill, killed worker) left a file that read as zeros, and `overwrite = FALSE` reused it | NEWS.md:3 | holds (issue; simulated by test) | as above |
| `overwrite = TRUE` now takes the new footprint's grid | NEWS.md:4 | holds | test :136-150; my branch probe |
| It used to warp into the existing file, which kept that file's extent: 10 km away kept old extent and old pixels and still reported success | NEWS.md:4 | holds | findings.md (no overlap, so max 200 can only be the old pixels) |
| A rename that fails reports the frame as failed, with a warning, and leaves any earlier file as it was | NEWS.md:5 | holds | tests :152-196; the warning comes from `fly_rename_into()` :578 |
| Files cut short by an earlier version still sit at their final names and are still reused by `overwrite = FALSE` | NEWS.md:6 | holds | `fly_georef()` loop: `!overwrite && file.exists(out_file)` |
| If an earlier run was killed, re-run it with `overwrite = TRUE` | NEWS.md:6 | holds (the rename replaces the zero-filled file) | code :554 |
| A symlinked output keeps its link, and the file it points at is replaced | NEWS.md:7 | holds on Unix; does not hold on Windows | finding 2; test :198-218 skips Windows |
| A process killed outright can leave a hidden `.<name>.partial.<random>.tif` behind | NEWS.md:8 | holds (`<name>` is the stem, and the target's stem for a link) | code :542-545 |
| Nothing reads it, and it is safe to delete | NEWS.md:8 | holds | no `list.files()` over outputs in `R/`; `overwrite = FALSE` checks only `out_file` |
| overwrite: If `FALSE` (default), skip files that already exist. Any existing file is trusted | R/fly_georef.R:16-17 | holds | loop at `!overwrite && file.exists(out_file)` |
| each frame is warped to a hidden temporary GeoTIFF (`.<name>.partial.<random>.tif`) in `dest_dir`, and renamed only once the warp has finished, so a GeoTIFF at the final name is always complete | R/fly_georef.R:175-177 | holds | code :539-557 |
| Where an existing output is a symlink, the temporary file goes beside the file it points at, which is replaced, and the link is kept | R/fly_georef.R:177-179 | holds on Unix; not on Windows | finding 2 |
| A warp that errors or is interrupted removes its temporary file | R/fly_georef.R:179-180 | holds | `on.exit(..., add = TRUE)` :548; test :49-62 |
| A process killed outright (OOM kill, `kill -9`) can leave one behind, which nothing reads and which is safe to delete | R/fly_georef.R:180-181 | holds | `on.exit` does not run on SIGKILL; no reader in `R/` |
| Re-running with `overwrite = TRUE` also takes the new footprint's grid; before this, the warp was written into the existing file, which kept its old extent | R/fly_georef.R:182-183 | holds | test :136-150; main probe |
| A file cut short by an earlier version still sits at its final name, and `overwrite = FALSE` reuses it: re-run with `overwrite = TRUE` | R/fly_georef.R:183-185 | holds | as NEWS.md:6 |
| warp ... into a temporary file beside `out_file` | R/fly_georef.R:527 | does not hold for a symlinked `out_file` (beside its target); lines 535-538 of the same block correct it | code :539-545 |
| rename it into place only once gdalwarp has returned | R/fly_georef.R:527-528 | holds | code :552-557 |
| Written straight to `out_file`, a killed warp left a file that read as zeros, and `overwrite = FALSE` reused it | R/fly_georef.R:528-529 | holds (issue) | as above |
| Beside `out_file` so the rename stays on one filesystem, where it is atomic | R/fly_georef.R:530-531 | the effect holds (same directory as `dest`); "beside `out_file`" does not for a link | code :544 |
| Unique per call, never a fixed name: gdalwarp writes INTO an existing destination ... a fixed name would inherit a leftover, as warping onto `out_file` under `overwrite = TRUE` used to | R/fly_georef.R:531-533 | holds as reasoning; untested | finding 1 |
| A `.tif` extension and `-of GTiff` so the format is never guessed | R/fly_georef.R:534 | holds | code :545, :555 |
| An existing symlink `out_file` is resolved first and its target replaced: renaming onto the link would swap it for a plain file and leave the target stale, while reporting success | R/fly_georef.R:535-537 | holds on Unix | round 1 reproduction; test :198-218 |
| `Sys.readlink()` is "" for a plain file and on Windows | R/fly_georef.R:537-538 | holds | `?Sys.readlink` Value section |
| a dangling link is replaced like a plain file | R/fly_georef.R:538 | holds | `file.exists()` FALSE, so `dest <- out_file` |
| A sidecar GDAL may write beside it would not travel with the rename, so it goes too | R/fly_georef.R:547-548 | holds | `unlink(c(tmp_out, paste0(tmp_out, ".aux.xml")))` |
| `sf::gdal_utils()` raises when GDAL reports failure, so a failed warp never reaches the rename | R/fly_georef.R:550-551 | holds for the case measured (missing source, round 1) | sf's `if (ret) stop(...)` |
| `file.rename()` replaces an existing target where permissions allow, and within one directory it is atomic on Unix | R/fly_georef.R:565-566 | holds | rename(2); test :182-196 |
| No delete-then-rename fallback: where a rename fails (a target held open on Windows), deleting first would only destroy a previous good output | R/fly_georef.R:566-568 | holds (no fallback in code) | :576-581 |
| Split out so the failure path is testable: base functions cannot be mocked | R/fly_georef.R:568-569 | holds | tests :158, :176 mock it |
| @return TRUE on success, FALSE with a warning otherwise, `to` left as it was | R/fly_georef.R:573-574 | holds | test :182-196 |
| `georef_one()` must never leave a file at `out_file` that it did not finish | test:1 | holds | tests :49-62, :152-163 |
| A killed warp used to leave a GeoTIFF that read as zeros, and `overwrite = FALSE` reused it | test:2-4 | holds (issue; fails on main per findings.md) | |
| The warp now goes to a temporary file beside `out_file` and is renamed into place | test:4 | does not hold for a symlinked `out_file` (beside its target) | code :539-545 |
| Every fixture here is a synthetic image written locally, so none of this needs the network | test:6 | holds | `atomic_src()`; bundled gpkg only |
| Stand in for gdalwarp being killed: a zero-filled GeoTIFF left behind, then the call dies; every other GDAL utility runs for real | test:21-23 | holds | mock :28-37 passes other utilities to `real()` |
| premise: the warp ran | test:59 | holds | `seen$dest` length 1 |
| the temporary file is cleaned up on the error | test:61 | holds | `partials(dir)` empty; `on.exit` :548 |
| One frame has no neighbour, so no bearing: `fly_georef()` warns it is drawn axis-aligned | test:75-76 | holds | my probe: the only warning is "no flight bearing ... drawn axis-aligned" |
| The mock is gone; the second call is a fresh run | test:83 | holds | `local()` scope |
| Reused, the stand-in would read 0; warped, the image's 200 comes through | test:88-89 | holds | stand-in `vals = 0L`; source `vals = 200L` |
| same filesystem | test:114 | holds (same directory) | |
| so GDAL picks the GeoTIFF driver | test:115 | holds (`-of GTiff` also forces it) | code :555 |
| Passes by construction while the name is unique; it guards a later change to a fixed name | test:122-123 | **does not hold** | finding 1: a fixed-name mutation leaves all 9 tests green |
| gdalwarp writes INTO an existing destination; before fly#114 `overwrite = TRUE` kept the old extent and pixels and reported success | test:138-140 | holds | findings.md |
| No delete-then-rename fallback: deleting first would destroy a good earlier output and still fail | test:167-168 | holds as rationale. This test mocks `fly_rename_into()` whole, so the fallback is guarded by the direct test :182-196 instead | |
| `file.symlink()` needs privileges there | test:200 | holds | Windows symlink creation needs admin or Developer Mode |
| Renamed onto the link, the link became a plain file and the target kept its old extent and pixels, while reporting success (round 1) | test:201-202 | holds | round 1 reproduction |

index, diff and changed files read from file
