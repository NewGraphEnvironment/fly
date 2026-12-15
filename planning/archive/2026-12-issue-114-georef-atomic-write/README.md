## Outcome

`fly_georef()` no longer writes each warp straight to its output path. `georef_one()` warps to a
uniquely named hidden `.tif` beside the file being replaced, and renames it into place only after
gdalwarp returns, so an output at its final name is always complete. A killed warp used to leave a
zero-filled GeoTIFF that `overwrite = FALSE` reused as a success. The same change fixed a second
defect, measured before it was relied on: `overwrite = TRUE` warped into the existing file and kept
its old grid. Review added three more behaviours:
- an existing output is resolved with `normalizePath()`, so a symlink's target is replaced and the
  link kept;
- the old file's mode is carried over;
- a failed rename reports failure and leaves the old file as it was. The plan's delete-then-rename
  fallback was dropped at the plan review, because its only reachable effect was destroying a good
  output.

The same class of defect in `fly_fetch()` and `fly_mask()` was filed as #118 and #119.

Learned:
- **A temporary name must be unique per call.** gdalwarp writes into an existing destination, so a
  fixed name inherits a leftover from a killed run.
- **A test of a temporary name must compare base names.** `normalizePath()` respells the directory
  (`/var` against `/private/var` on macOS), so a fixed-name mutant passed a full-path comparison.
- **Read upstream help in full.** Rounds 4 and 5 each found the Windows symlink sentence narrower
  than R's help for `normalizePath()`, and round 6 found the NEWS copy readable as tested on
  Windows. It was cut to what is verified rather than reworded a third time.

## Measurement

`overwrite = TRUE` on main (8266c88): a 1000 m footprint, then a 2000 m footprint 10 km east, both
warped onto one path. The second extent stayed at 999500..1000500, where a fresh path gives
1009000..1011000. The second call still returned TRUE and kept the first frame's pixels. This turned
an inference from the spatial checklist into a measured defect and kept its test in the plan.

Tests: five of the first six new tests failed on main as intended. Each later guard was shown to
fail on its mutant: a fixed temporary name, a removed `Sys.chmod()`, a removed symlink resolution.
Full suite FAIL 0 / PASS 5882 at a1662d0 (later commits are prose only). `/code-check branch` ran six
rounds, five of them finding a defect inside the previous round's fix, and ended by enumeration
(`review-verdict.md`).

Closed by: the pull request for branch 114-fly-georef-writes-in-place-so-a-killed-w
