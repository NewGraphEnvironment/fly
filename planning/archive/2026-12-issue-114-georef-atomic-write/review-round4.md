# Code-check round 4, fly#114 (branch against origin/main 8266c88, HEAD 9fbf2fc)

## Checklist read

- code-check-python.md: in full (only "`tempfile.mkstemp` then `os.replace` leaves the target at
  mode 0600" touches this diff; round 3's mode fix follows its remedy).
- code-check.md: the prose of every H3 under `## Mechanisms` (14), skipping table rows and
  evidence blocks. Sections outside Mechanisms not read: the diff touches no config, YAML, URLs,
  credentials, spreadsheets or PDFs.
- code-check-r.md: "`normalizePath()` renames through a symlink and returns a missing path as it
  was"; "`fs::file_move()` onto an existing directory nests the source inside it"; "Base
  `file.info()` has no inode column, so `file.info(x)$ino` is NULL and any comparison of it
  passes"; "`tempfile()` lives in the session tempdir, so a path printed in an error names a file
  R is about to delete"; "A `function(...)` mock hides arguments the real callee no longer
  accepts"; "`on.exit()` at a script's top level never fires". 6 read, the rest not.
- code-check-spatial.md: "`sf::gdal_utils()` does not raise when GDAL cannot open the source";
  "gdalwarp writes INTO an existing destination and keeps its grid". 2 read, the rest not.
- code-check-shell.md: none read. The diff has no shell code.
- Also read: R 4.5.2's own help for `normalizePath()`, `Sys.readlink()`, `file.rename()` and
  `unlink()` (`tools::Rd_db("base")`), since round 3's fix rests on them.

## What was run (detached worktree of HEAD under $TMPDIR, since removed; nothing written to the repo but this file)

- `test-fly_georef_atomic.R` under `load_all()`, `NOT_CRAN=true`: 10 tests, 0 failed, 0 errors,
  0 skipped (macOS).
- Mutation M1, the `Sys.chmod()` line removed: 1 failed expectation (the mode test). Restored.
- Mutation M2, `tmp_out` replaced by the fixed name `file.path(dirname(dest), ".<stem>.partial.tif")`:
  1 failed expectation (the unique-name test). Round 3 found 0 under the same mutation; the new test fires.
  Restored.
- Mutation M3, the `normalizePath()` resolution removed (`dest` always `out_file`): 2 failed
  expectations (testthat's `failed` counts expectations), consistent with the symlink test's two
  assertions (still a link; the target's new extent). Restored; `git status` clean in the
  worktree after each.

## Round 3's fixes, checked for defects inside them

| fix | check | verdict |
|---|---|---|
| `normalizePath(out_file, mustWork = TRUE)` on any existing `out_file` | Unix: `realpath`, resolves link chains and relative links (better than `Sys.readlink()`, which would have needed the link's directory joined to a relative target). Windows: see finding 1 | holds on Unix; finding 1 on Windows |
| relative `dest_dir` (default `"georef"`) | missing `out_file`: `dest` stays relative, `tmp_out` relative to the same directory, nothing changes the working directory between; existing: `dest` absolute. Both rename within one directory | holds |
| `Sys.chmod(tmp_out, file.info(dest)$mode, use_umask = FALSE)` | `file.info()` follows the link, so the mode is the target's; skipped for a dangling link (`file.exists()` FALSE); M1 shows the test catches its removal | holds |
| unique-name test (base names of two warps differ) | M2 turns it red; the base-name comparison is needed because the second call's directory is the resolved spelling | holds |

## Findings

- **[severity: fragile]** CLAUDE.md:569-570, and the unqualified NEWS.md:7 ("A symlinked output
  keeps its link, and the file it points at is replaced") and roxygen R/fly_georef.R:178-179
  (man/fly_georef.Rd). CLAUDE.md says the Windows case "rests on R's documented `normalizePath()`
  behaviour". The documentation says more than that. On Windows `normalizePath()` resolves links
  through `GetFinalPathNameByHandle`, but "in case of an error (such as insufficient permissions)
  it currently falls back to the R 3.6 (and older) implementation", and it also falls back when
  `GetFinalPathNameByHandle` returns a UNC path while `GetLongPathName` returns a drive letter,
  which is the case for a file on a mapped network drive. Its Note says that in the R 3.6
  implementation "symlinks will not be resolved". So in those two documented cases `dest` stays
  the link, `file.rename()` replaces the link with a plain file, and the target keeps its old grid
  while the frame reports TRUE: round 1's defect, on a Windows symlink on a mapped drive or one
  whose final path cannot be read. Narrow (Windows symlinks need privileges), and NEWS's
  "(tested on macOS and Linux)" is honest about the test, but CLAUDE.md presents the documented
  behaviour as covering the case and it does not. Remedy: qualify CLAUDE.md's sentence (the
  documentation names fallbacks that leave a link unresolved: a mapped network drive, or a path
  whose final name cannot be read), and, if wanted, the NEWS/roxygen sentence "except where R
  cannot resolve the link on Windows". No base R call detects a link on Windows, so a code fix is
  not cheap; a qualifier is enough.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies"

Checked and not raised:
- Read-only existing output on Windows: `Sys.chmod()` gives `tmp_out` the read-only attribute, the
  rename onto a read-only target is expected to fail, and whether `unlink()` then removes the
  read-only temporary file on Windows is not documented. Main also failed that frame (gdalwarp
  cannot update a read-only file), and no sentence claims cleanup after a failed rename, so not a
  finding.
- "hidden": a leading dot is hidden to `list.files()` (all platforms, "Unix-style visibility"),
  shell globs and Finder, not to Windows Explorer. The claim holds in the sense a reader of an R
  package would take; not raised.
- `normalizePath(mustWork = TRUE)` raising (a path that exists but cannot be canonicalised) is
  caught by `fly_georef()`'s `tryCatch()` and reported as a failed frame.

## Variable reads

Every line in `fly_georef()`, `georef_one()` and `fly_rename_into()` that reads `out_file`, `dest`
or `tmp_out` (line numbers at 9fbf2fc).

| line | code | should read | does it |
|---|---|---|---|
| R/fly_georef.R:351-352 | `out_file <- file.path(dest_dir, sub(..., basename(src)))` | the caller's name | yes |
| :353 | `results$dest[i] <- out_file` | `out_file`: the path returned is the name the caller asked for, link kept | yes |
| :355 | `!overwrite && file.exists(out_file)` | `out_file` (follows a link; a dangling link re-warps) | yes |
| :408 | `georef_one(src, fp, out_file, ...)` | `out_file` | yes |
| :542 | `dest <- out_file` | default for a missing or dangling `out_file` | yes |
| :543 | `if (file.exists(out_file)) dest <- normalizePath(out_file, mustWork = TRUE)` | test and resolve `out_file` | yes (Windows: finding 1) |
| :545 | `basename(dest)` in the temp pattern | `dest` (the name of the file being replaced); `out_file` would also be harmless | yes |
| :546 | `tmpdir = dirname(dest)` | `dest`: must share the rename target's directory | yes |
| :549 | `on.exit(unlink(c(tmp_out, paste0(tmp_out, ".aux.xml"))), add = TRUE)` | `tmp_out` | yes |
| :555 | `destination = tmp_out` | `tmp_out`, never `out_file`/`dest` | yes |
| :559 | `file.exists(tmp_out) && file.size(tmp_out) > 0` | `tmp_out` | yes |
| :562 | `if (file.exists(dest)) Sys.chmod(tmp_out, file.info(dest)$mode, ...)` | mode of `dest` onto `tmp_out` | yes |
| :563 | `fly_rename_into(tmp_out, dest)` | onto `dest`, not `out_file` (which would replace a link) | yes |
| :564 | `file.exists(out_file) && file.size(out_file) > 0` | either; `out_file` follows a link to `dest` | yes |
| :581 | `file.rename(from, to)` (`to` = `dest`) | `dest` | yes |
| :582 | `basename(to)` in the warning | `dest`'s name; for a link, the target's name, which is the file left as it was | yes |

No other line in `georef_one()` reads any of the three (grep).

## Claims

Every sentence the diff wrote or changed in NEWS.md, CLAUDE.md, the roxygen of `fly_georef()`,
code comments and test comments. Line numbers at 9fbf2fc.

| claim | file:line | verdict | evidence |
|---|---|---|---|
| `fly_georef()` warps to a uniquely named temporary file beside `out_file` (beside its target where an existing `out_file` is a symlink) and renames it into place | CLAUDE.md:560-561 | holds on Unix; Windows per finding 1 | code :542-563; M2, M3 |
| A warp written straight to `out_file` and killed partway left a zero-filled GeoTIFF that `overwrite = FALSE` reused | CLAUDE.md:561-562 | holds | test :64-92 fails on main (findings.md) |
| The name is unique per call (`.<stem>.partial.*.tif`), never fixed | CLAUDE.md:562 | holds, now tested | `tempfile()` :544; M2 red |
| ...because gdalwarp writes INTO an existing destination and keeps its grid | CLAUDE.md:562-563 | holds | spatial checklist; findings.md |
| That is also why `overwrite = TRUE` used to keep a re-run frame's old extent (measured, 10 km) | CLAUDE.md:563-564 | holds | findings.md table; test :168-180 |
| The rename is checked and has no delete-then-rename fallback | CLAUDE.md:564 | holds | `fly_rename_into()` :580-585 |
| `file.rename()` already replaces the target; deleting first would destroy a good earlier output before failing anyway | CLAUDE.md:565 | holds | R help for `file.rename()`; test :197-211 |
| An existing `out_file` is resolved with `normalizePath()` (not `Sys.readlink()`, which is `""` on Windows) so a symlink's target is replaced | CLAUDE.md:566-567 | holds on Unix; on Windows except the documented fallbacks (finding 1) | R help; M3 |
| ...and its mode is carried over | CLAUDE.md:567 | holds | :562; M1 |
| The symlink test skips on Windows, so the Windows case rests on R's documented `normalizePath()` behaviour | CLAUDE.md:567-568 | **overstated**: the documentation names two fallbacks that do not resolve links | finding 1 |
| `fly_fetch()` (#118) and `fly_mask()` (#119) carry the same class of defect, filed separately | CLAUDE.md:569 | holds | round 3 `gh issue view` |
| `fly_georef()` no longer leaves an unfinished GeoTIFF that a later run reuses | NEWS.md:3 | holds for this version's runs | tests :49-92 |
| Each frame is warped to a hidden temporary file in `dest_dir` (beside the target, where an existing output is a symlink) | NEWS.md:3 | holds (hidden in the dot-file sense; Windows link per finding 1) | :544-546 |
| ...renamed to its final name only once the warp has finished, so a file at the final name is always complete | NEWS.md:3 | holds | `gdal_utils()` raises on failure; size check :559 |
| Before, a warp killed partway (Ctrl-C, OOM kill, killed worker) left a file that read as zeros, reused by `overwrite = FALSE` | NEWS.md:3 | holds | issue; test simulates |
| `overwrite = TRUE` now takes the new footprint's grid; it used to keep the old extent and pixels and report success | NEWS.md:4 | holds | test :168-180; findings.md |
| A rename that fails reports the frame as failed, with a warning, and leaves any earlier file at that name as it was | NEWS.md:5 | holds | tests :182-228 |
| Files cut short by an earlier version still sit at their final names and are reused by `overwrite = FALSE`; re-run with `overwrite = TRUE` | NEWS.md:6 | holds | loop :355 |
| A symlinked output keeps its link, and the file it points at is replaced (tested on macOS and Linux) | NEWS.md:7 | holds where tested; Windows per finding 1 | test :230-251 |
| A replaced output keeps its file permissions | NEWS.md:7 | holds (mode bits; owner/xattrs/ACLs excluded, accepted) | :562; M1 |
| A process killed outright can leave a hidden `.<name>.partial.<random>.tif`; nothing reads it, safe to delete | NEWS.md:8 | holds | no reader in `R/` (round 3); `on.exit` does not run on SIGKILL |
| overwrite: skip files that already exist; any existing file is trusted | R/fly_georef.R:16-17 | holds | :355 |
| each frame is warped to a hidden temporary GeoTIFF (`.<name>.partial.<random>.tif`) in `dest_dir`, renamed only once the warp has finished, so a GeoTIFF at the final name is always complete | R/fly_georef.R:175-177 | holds | as NEWS.md:3 |
| Where an existing output is a symlink, the temporary file goes beside the file it points at, which is replaced, and the link is kept | R/fly_georef.R:177-179 | holds on Unix; Windows per finding 1 | :543-546 |
| A warp that errors or is interrupted removes its temporary file | R/fly_georef.R:179-180 | holds | `on.exit(add = TRUE)` :549; test :49-62 |
| A process killed outright can leave one behind, which nothing reads and which is safe to delete | R/fly_georef.R:180-181 | holds | as NEWS.md:8 |
| Re-running with `overwrite = TRUE` takes the new footprint's grid; before, it kept its old extent | R/fly_georef.R:182-183 | holds | test :168-180 |
| A file cut short by an earlier version is reused by `overwrite = FALSE`: re-run with `overwrite = TRUE` | R/fly_georef.R:183-185 | holds | :355 |
| Step 3 comment: warp to a temp file, rename only once gdalwarp returned; straight to `out_file` a killed warp left zeros reused by `overwrite = FALSE` | R/fly_georef.R:527-530 | holds | as above |
| The temporary file sits beside the file being replaced, so the rename stays on one filesystem, where it is atomic | R/fly_georef.R:530-531 | holds (atomic on POSIX; a code comment) | :546 |
| Unique per call, never fixed: a fixed name would inherit a leftover, as warping onto `out_file` under `overwrite = TRUE` used to | R/fly_georef.R:531-534 | holds; now tested | M2 |
| A `.tif` extension and `-of GTiff` so the format is never guessed | R/fly_georef.R:534-535 | holds | :546, :556 |
| An existing `out_file` is resolved first, so a symlink's target is replaced; renaming onto the link would swap it for a plain file and leave the target stale while reporting success | R/fly_georef.R:537-539 | holds on Unix | round 1; M3 |
| `normalizePath()`, not `Sys.readlink()`, which is "" for every path on Windows | R/fly_georef.R:539-540 | holds (as to `Sys.readlink()`) | R help |
| A dangling link does not exist, so it is replaced like a plain file | R/fly_georef.R:540-541 | holds (accepted) | `file.exists()` follows links |
| A sidecar GDAL may write beside it would not travel with the rename, so it goes too | R/fly_georef.R:548 | holds | :549 |
| `sf::gdal_utils()` raises when GDAL reports failure, so a failed warp never reaches the rename | R/fly_georef.R:551-552 | holds for the warp (round 1 probe); a warp that warns and writes nothing returns FALSE at :559 | spatial checklist |
| A rename gives `dest` the new file's permissions; carry the old mode over | R/fly_georef.R:560-561 | holds | M1 |
| `file.rename()` replaces an existing target where permissions allow, and within one directory it is atomic on Unix | R/fly_georef.R:568-569 | holds | R help |
| No delete-then-rename fallback: deleting first would only destroy a previous good output | R/fly_georef.R:569-572 | holds | as CLAUDE.md:565 |
| Split out so the failure path is testable: base functions cannot be mocked | R/fly_georef.R:572-573 | holds | tests mock `fly_rename_into` |
| returns FALSE with a warning, `to` left as it was | R/fly_georef.R:576-577 | holds | test :213-228 |
| Test header: `georef_one()` must never leave a file at `out_file` it did not finish; the warp goes to a temp file beside the file it replaces (a symlink's target) and is renamed | test:1-5 | holds | as above |
| Killed-warp mock: destination left as a valid zero-filled GeoTIFF, then the call dies; every other utility runs for real | test:22-24 | holds | mock passes non-warp calls to `real` |
| premise: the warp ran / the temporary file is cleaned up on the error | test:60, :62 | holds | assertions |
| One frame has no neighbour, so no bearing: `fly_georef()` warns it is drawn axis-aligned | test:76-77 | holds | round 3 probe |
| The mock is gone; the second call is a fresh run | test:84 | holds | `local()` scope |
| Reused, the stand-in would read 0; warped, the image's 200 comes through | test:89-90 | holds | fails on main (findings.md) |
| same filesystem / so GDAL picks the GeoTIFF driver | test:115-116 | holds | same directory implies same filesystem |
| Two warps onto one `out_file` must use two names; a fixed name fails here | test:123-125 | holds | M2 red |
| Base names: the second call resolves `out_file`, so its directory can be spelled differently (`/private/var` on macOS) under a fixed name too | test:145-146 | holds | macOS `tempdir()` under `/var` |
| no POSIX modes (Windows skip) | test:153 | holds | |
| A rename gives the final name the new file's permissions; a group-writable output came back 0644 under umask 022 | test:154-155 | holds | round 3 measurement; M1 |
| gdalwarp writes INTO an existing destination; before fly#114 `overwrite = TRUE` kept the old extent and pixels and reported success | test:170-172 | holds | findings.md |
| No delete-then-rename fallback; a failure reports FALSE and keeps whatever `out_file` held | test:199-200 | holds | test :197-211 |
| `file.symlink()` needs privileges there (Windows skip) | test:232 | holds | |
| Renamed onto the link itself, the link became a plain file and the target kept its old extent, while reporting success | test:233-234 | holds | round 1; M3 red |

index, diff and changed files read from file
