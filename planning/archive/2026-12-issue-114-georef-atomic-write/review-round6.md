# Code-check round 6 (fly#114, delta6 = d6a26b5)

## Checklist read
- `delta6` (/private/tmp/claude-501/s/874970365272/scratchpad/ck1/delta6)
- `index` (/private/tmp/claude-501/s/874970365272/scratchpad/ck1/index): section headings, Code Check Conventions in full
- R help for `normalizePath()` (`tools::Rd2txt(tools::Rd_db("base")[["normalizePath.Rd"]])`), and for `Sys.readlink()`
- R/fly_georef.R lines 170-185 (roxygen) and 530-590 (`georef_one()` resolve/rename block, `fly_rename_into()`)
- man/fly_georef.Rd changed lines
- NEWS.md lines 1-10
- tests/testthat/test-fly_georef_atomic.R header and the symlink test (lines 228-250); `skip_if_no_terra()` in tests/testthat/setup.R; DESCRIPTION (terra in Imports)
- .github/workflows/R-CMD-check.yaml matrix (ubuntu-24.04, macos-latest, windows-latest; check-r-package runs the tests)
- index, diff and changed files read from file

## Findings
- **[severity: fragile]** NEWS.md:7 — "(tested on macOS and Linux; on Windows, only where `normalizePath()` resolves the link)". The parenthesis opens with "tested", so the elided verb of the second clause reads as "tested": "on Windows, [tested] only where `normalizePath()` resolves the link". Nothing is tested on Windows: the symlink test carries `skip_on_os("windows")` (test-fly_georef_atomic.R:232), so the windows-latest CI job skips it. The roxygen and Rd, changed in the same commit, avoid this by switching subject ("This is tested on macOS and Linux; on Windows it holds only where ..."); NEWS keeps the elided form the previous wording also had. Suggest the roxygen's construction, e.g. "(tested on macOS and Linux; on Windows it holds only where `normalizePath()` resolves the link)".
  - **Rule:** none

## Claims
| sentence | verdict | evidence |
|---|---|---|
| CLAUDE.md: "The symlink test skips on Windows" | holds | test-fly_georef_atomic.R:232 `skip_on_os("windows")` |
| CLAUDE.md: "where `normalizePath()` does not always resolve a link (its help names when)" | holds | Help, Details: on Windows it resolves links via `GetFinalPathNameByHandle`, but on an error ("such as insufficient permissions") or where that returns a UNC path while `GetLongPathName` gives a drive letter, it falls back to the R 3.6 implementation; Note: in R 3.6 and older on Windows "symlinks will not be resolved". The help names the conditions as classes (an error, the UNC/drive-letter case), not an exhaustive list; "names when" does not claim more than that |
| CLAUDE.md: "an unresolved link is itself replaced, round 1's defect" | holds | `georef_one()`: an unresolved path leaves `dest` at the link's own path; the temporary file goes in `dirname(dest)` and `fly_rename_into(tmp_out, dest)` renames onto the link, which is the round-1 behaviour described in the code comment at R/fly_georef.R:538-540 |
| CLAUDE.md: "no base R call detects a link there" | holds (unchanged claim, carried into the new sentence) | `Sys.readlink()` help: links are "not implemented on Windows", and on platforms without `readlink` every element is `""`; the code comment at R/fly_georef.R:541 records the same |
| NEWS.md: "A symlinked output keeps its link, and the file it points at is replaced" | holds | `dest <- normalizePath(out_file, mustWork = TRUE)` when `out_file` exists; symlink test asserts the link survives and the target takes the new extent |
| NEWS.md: "tested on macOS and Linux" | holds | CI matrix runs ubuntu-24.04 and macos-latest; terra is in Imports, so `skip_if_no_terra()` does not skip |
| NEWS.md: "on Windows, only where `normalizePath()` resolves the link" | does not hold as parsed (finding above) | elided "tested"; the Windows job skips the test |
| roxygen/Rd: "Where an existing output is a symlink, the temporary file goes beside the file it points at, which is replaced, and the link is kept." | holds | `tempfile(tmpdir = dirname(dest))` with `dest` the resolved path; a dangling link fails `file.exists()` and so is not an "existing output" |
| roxygen/Rd: "This is tested on macOS and Linux" | holds | as for NEWS |
| roxygen/Rd: "on Windows it holds only where [normalizePath()] resolves the link" | holds | where it does not resolve, `dest` is the link and the link is replaced (row 3) |
| Rd render | holds | Rd text matches the roxygen text; `[normalizePath()]` renders as `\code{\link[=normalizePath]{normalizePath()}}`; no roxygen line over 100 characters |
