# Progress — fly_georef() writes in place, so a killed warp leaves a zero-filled GeoTIFF that overwrite = FALSE reuses (#114)

## Session 2026-12-05

- Plan-mode exploration — phases approved by user
- Created branch `114-fly-georef-writes-in-place-so-a-killed-w` off origin/main
- Scaffolded PWF baseline from issue #114 with approved phases
- Next: start Phase 1

## Phases 1-3, 2026-12-05

- Phase 1: measured the `overwrite = TRUE` grid defect on main (findings.md). Wrote
  `test-fly_georef_atomic.R`; five of six tests failed on main as intended (8dfc74c)
- Phase 2: temporary file plus checked rename in `georef_one()`, `fly_rename_into()`, and the
  **Output files** details (c5c4768). Full suite FAIL 0 / PASS 5860 at c5c4768
- Plan review (review-plan.md) folded in: the delete-then-rename fallback was dropped and the
  sidecar is removed; two more tests (78f3f8c)
- Phase 3: filed #118 (`fly_fetch()`) and #119 (`fly_mask()`), NEWS entry, CLAUDE.md Key Decision.
  Lint: no new findings in the touched files against main
- Next: `/code-check branch`, then archive and PR

## Code-check, 2026-12-05

Six rounds (`review-round1.md` to `review-round6.md`); verdict in `review-verdict.md`, ended by
enumeration at 7b4b783.

| Round | Findings | Fixed | Inside previous fix? | Commit |
|---|---|---|---|---|
| 1 | 1: a symlinked out_file was replaced by a plain file, its target left stale | 1 | — | 1103123 |
| 2 | 1: prose still placed the temp file in dest_dir | 1 | yes (round 1) | 3c73d52 |
| 3 | 3: Sys.readlink() is "" on Windows; mode dropped by the rename; leftover test could not fail | 3 | yes (round 1) | 9fbf2fc |
| 4 | 1: CLAUDE.md overstated normalizePath() on Windows. Enumerated every out_file/dest/tmp_out read and 55 claims | 1 | yes (round 3) | a1662d0 |
| 5 | 1: the qualifier still narrower than R's help; cut rather than reworded a third time | 1 | yes (round 4) | d6a26b5 |
| 6 | 1: NEWS bracket read as "tested on Windows"; replaced by the verified roxygen sentence | 1 | yes (round 5) | 7b4b783 |

Full suite: FAIL 0 / PASS 5882 at a1662d0. Commits after it touch only prose (NEWS, roxygen, CLAUDE.md).
