## Checklist read

- delta (a1662d0): CLAUDE.md ~566-571, NEWS.md:7, R/fly_georef.R roxygen 176-181, man/fly_georef.Rd 205-209
- R 4.5.2 help for `normalizePath` (Details, Windows paragraph, Value, Note on R 3.6) and `Sys.readlink`
- R/fly_georef.R `georef_one()` lines 530-566 (the `dest <- normalizePath(out_file, mustWork = TRUE)` line, temp-file placement, `Sys.chmod`) and `fly_rename_into()`
- tests/testthat/test-fly_georef_atomic.R symlink test (230-251) and its `skip_on_os("windows")`
- DESCRIPTION `Depends: R (>= 4.1)`; .github/workflows/R-CMD-check.yaml matrix (ubuntu-24.04, macos-latest, windows-latest)
- `tools::checkRd("man/fly_georef.Rd")` (no link error; only the pre-existing non-ASCII note at :200)
- code-check.md, "A guard's scope, escape hatches, and remedies"
- index, diff and changed files read from file

## Findings

- **[severity: bug]** CLAUDE.md:569-571, NEWS.md:7, R/fly_georef.R:179-180 (man/fly_georef.Rd:208-209) — The Windows carve-out names one member of the set R's help defines, and CLAUDE.md attributes the narrower wording to the help. The help does not say "on a mapped network drive". It says `normalizePath()` falls back to the R 3.6 implementation (which, per the Note, does not resolve symlinks) in two cases: (a) "in case of an error (such as insufficient permissions)", i.e. any error, of which permissions is an example; and (b) "if `GetFinalPathNameByHandle` returns a UNC path, but `GetLongPathName` returns a path starting with a drive letter", introduced as "in presence of mapped drives or symbolic links". Condition (b) is met by a path on a mapped network drive, and also by a symlink on a **local** drive whose target is on a network share (UNC or a mapped drive): the final path is UNC, while `GetLongPathName` of `C:\...\frame.tif` keeps its drive letter. That second case — a local output directory linking into network storage — is the realistic way someone symlinks georef outputs, and the docs as written tell them it works. So:
  - CLAUDE.md "R's help says `normalizePath()` does not resolve links on a mapped network drive or after a permissions error" restates the help more narrowly than it reads: "any error", not "a permissions error"; "a path on, or a link pointing to, a network share", not "on a mapped network drive".
  - NEWS "on Windows, not for a link on a mapped network drive" reads as: every other Windows link is resolved. It also drops the error case that CLAUDE.md names.
  - The roxygen is closest to right, because its governing clause is general ("only where [normalizePath()] resolves the link"), but "which it does not on a mapped network drive" reads as the exception rather than an example of one.
  Suggested wording, held to the help: "on Windows, not where the link or its target is on a network drive, or where Windows refuses to open the target". Then the three copies say the same thing.
  - **Rule:** code-check.md, "A guard's scope, escape hatches, and remedies" ("Pin scope against its source of truth"; "Read the upstream that imposed a constraint ... not ... a downstream restatement of it"). Also CLAUDE.md "Writing for the Reader", "State each claim by the code's definition" (the set is named by its best-known member).

## Claims

| sentence | verdict | evidence |
|---|---|---|
| NEWS: "tested on macOS and Linux" | holds | the symlink test skips only on Windows; CI matrix runs ubuntu-24.04 and macos-latest |
| NEWS: "on Windows, not for a link on a mapped network drive" | narrower than source | help's fallback (b) also covers a local link whose target is on a network share; (a) any error is omitted |
| roxygen: "on Windows only where [normalizePath()] resolves the link" | holds | `dest <- normalizePath(out_file, mustWork = TRUE)`; an unresolved path keeps the link as `dest` |
| roxygen: "which it does not on a mapped network drive" | true but reads as the whole exception | see finding |
| roxygen `[normalizePath()]` link renders | holds | Rd has `\code{\link[=normalizePath]{normalizePath()}}`; checkRd raises no link error |
| CLAUDE.md: "The symlink test skips on Windows" | holds | test-fly_georef_atomic.R:232 `skip_on_os("windows")` |
| CLAUDE.md: "R's help says ... mapped network drive or after a permissions error" | narrower than source | help: "an error (such as insufficient permissions)"; UNC-vs-drive-letter fallback "in presence of mapped drives or symbolic links" |
| CLAUDE.md: "in those cases the link itself is replaced (round 1's defect)" | holds by reading | in the fallback, `normalizePath` returns the link's own absolute path, so the temp file goes beside the link and `file.rename()` replaces the link; not testable here (no Windows) |
| CLAUDE.md: "no base R call detects a link there" | holds | `Sys.readlink` help: "" on platforms without `readlink`, and symlinks are "not implemented on Windows" as a POSIX concept; `file.info()` has no link column |
| R 3.6 Note relevance | n/a | DESCRIPTION `Depends: R (>= 4.1)`, so the "R 3.6 and older never resolves" case cannot arise except through the fallback |
