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
