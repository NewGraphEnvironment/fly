# Findings — fly_georef() writes in place, so a killed warp leaves a zero-filled GeoTIFF that overwrite = FALSE reuses (#114)

## Issue context

**If we do it:** a run killed mid-warp can never leave a GeoTIFF that `fly_georef(overwrite = FALSE)` later reuses as a success, for every caller. **If we never do:** each caller has to track which outputs it vouches for, or it can publish an all-zero raster.

## What happens

`fly_georef()` warps each frame straight to its `out_file` with gdalwarp. A process killed partway through the warp (Ctrl-C, an OOM kill, a killed parallel worker) leaves a file at `out_file` that opens and reads as all zeros. On the next call with `overwrite = FALSE`, that file exists, so it is reused and reported as written.

## Option

Warp to a temporary path beside `out_file` (for example `out_file.tmp`) and rename it into place only once gdalwarp has returned successfully. The rename is atomic on one filesystem, so `out_file` is then either absent or complete.

## Context

stac_airphoto_bc works around this today. Before warping, its georef stage drops the manifest rows for every path it is about to write, so a cut-short file is regenerated rather than trusted (stac_airphoto_bc#55). A temp-and-rename here would make that unnecessary for every caller.

## Errors Encountered

| Error | Resolution |
|-------|------------|

## overwrite = TRUE re-warps into the old file and keeps its grid (measured 2026-12-05, on main 8266c88)

`georef_one()` called twice on one `out_file`, a 100 x 100 synthetic Byte image, `mask = "none"`,
`rotation = 0`. The first footprint is a 1000 m square centred on (1,000,000, 1,000,000). The second
is a 2000 m square centred 10 km east, which does not overlap the first.

| run | extent (xmin xmax ymin ymax) |
|---|---|
| first | 999500 1000500 999500 1000500 |
| second, same path | 999500 1000500 999500 1000500 |
| second, fresh path | 1009000 1011000 999000 1001000 |

The second call returned TRUE and left the first frame's extent and pixels in place (band max
still 200). gdalwarp writes into an existing destination and keeps that file's grid, and
`fly_georef(overwrite = TRUE)` deletes nothing before the warp. So the second defect in the plan
stands, and its test stays in.
Producer: a scratch script (`georef_one()` called twice), not committed. The test in
`test-fly_georef_atomic.R` reproduces it.

## The new tests against main (2026-12-05)

Run against main's `georef_one()` with the tests in place: five of the six fail as intended (out_file
left behind, zero-filled file reused with max 0, warp destination is out_file, stale extent
999500..1000500, `fly_rename_into` not found). The test for a leftover partial file passes on main by
construction, as its comment says. It guards a later switch to a fixed temporary name.
Mocking `sf::gdal_utils` with `local_mocked_bindings(.package = "sf")` reaches fly's `sf::gdal_utils()`
calls: the killed-warp mock recorded exactly one warp destination.

## Edge noted, out of scope

If a source image is itself a `.tif` in `dest_dir`, `out_file` equals the source path
(`R/fly_georef.R`, `sub("\\.[^.]+$", ".tif", basename(src))`). Under `overwrite = TRUE` main warped
into the source. The new code renames over it instead, which still replaces the source. Not
changed here.
