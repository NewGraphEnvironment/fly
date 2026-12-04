# Findings — fly_footprint() with a DEM spends ~94% of its time in two terra::extract() calls per frame (#113)

## Issue context

## What we saw

With a DEM, `fly_footprint()`'s time is almost all `fly_dem_sample()`. Profiling one call over a 19-frame window (1:60,000, MRDEM-30 cropped to 3574 x 3059 cells) gave 18.6 s total, 17.6 s (94%) of it in `terra::extract()`.

`fly_dem_sample()` (`R/fly_footprint.R`, from line 338) calls `terra::extract()` twice per frame:

1. on `terra::crop(dem, ei)` for the values
2. on a template from `fly_dem_grid()` with every value set to 1, to count the cells expected

Each one returns every cell under the footprint as a data frame. That is about 210,000 cells per frame at 1:60,000, and each extract took about 0.25 s. Only the mean, the SD and the two counts are kept.

Measured per call, fly 0.24.1 (`90e37e4`):

| window frames | scale | `fly_footprint()` |
|---|---|---|
| 19 | 1:60,000 | 24.7 s |
| 462 | mixed | 64.5 s |

`fly_georef()` calls `fly_footprint()` on the whole `photos_sf` before it warps anything. A warp is about 0.15 s per frame. So for a year of air photos the footprint takes longer than every warp in that year, and a caller that checks footprints before georeferencing pays for it twice.

## Why it matters

stac_airphoto_bc georeferences about 10,000 frames per build, with another ~11,000 coming. Most of that stage's time is DEM sampling. Its parallel run (stac_airphoto_bc#55) cannot split a year across workers, because each worker would sample the DEM for the whole window again.

## Options, as we see them

- One extract per frame with `fun = mean` (and `fun = sd`), or `exact = FALSE` / `touches` settings that avoid building the full data frame. The two counts could come from `terra::cells()` or `expanse()` rather than from extracting a template of 1s.
- A `footprints =` argument on `fly_georef()`, so a caller that already footprinted can hand them in.

Either would need a byte check against current output: the footprint digest pins sizes to the centimetre.


## Plan-mode measurements (2026-12-04)

Synthetic 3574 x 3059 DEM at 30 m (in memory, runif values), terra 1.9.46, GDAL 3.8.5, run by `Rscript -e` in plan mode.
One 1:60,000-sized frame (half-side 6,900 m, bearing 30), 211,601 cells:

- `extract(crop, v)` 0.126 s; template `values<-` + `extract` 0.165 s; `cells(crop, v)` 0.119 s; `rasterize(v, crop)` 0.003 s.
- `Rprof` over 4 extracts: 97.5% self time in `.External` (C++ cell finding), ~2.5% in `data.frame`.
- 60 random frames (half-side 10-7,000 m, any bearing): `values(crop)[which(!is.na(values(rasterize(v, crop))))]` identical() to `extract(crop, v)[, 2]`; mean and sd identical(); rasterize template count == extract template count.
- `extract(fun = mean, na.rm = TRUE)` differs from `mean(extract(...))` by up to ~2.4e-11 (summation order).

## Errors Encountered

| Error | Resolution |
|-------|------------|
