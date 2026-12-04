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
- `extract(fun = mean, na.rm = TRUE)` against `mean(extract(...))`, on a second probe of 40 random frames (set.seed(2), half-side 10-7,000 m, any bearing): the differences ranged from -2.376e-11 to 1.671e-11, so as much as 2.4e-11. No cause was measured.

## Is "rasterize() finds no cell" exactly extract()'s touched fallback? (Phase 1, 2026-12-04)

Probe by `Rscript -e`. Synthetic 10 x 10 DEM at 100 m. 3,000 rectangles drawn with sides 0.03 to 3 cells, bearings 0 or random, and centres placed near each edge, near corners or anywhere. After the `on_dem` extent guard, 1,891 reached a crop. On each, `extract(crop, v)[, 2]` was compared with `values(crop)[which(!is.na(values(rasterize(v, crop))))]`:

- rasterize found >= 1 cell: 358 frames, values `identical()` on every one (0 mismatches).
- rasterize found no cell: 1,533 frames, and `extract()` returned rows on all 1,533.

**Corrected after the Plan review (G2):** `extract()` always returns at least one row, an NA placeholder where the polygon touches nothing, so "returned rows" does not detect the touched-cells fallback. Measured with `small = TRUE` against `small = FALSE` over 871 frames on three grids, the review found the fallback fired only where rasterize found zero cells. Some zero-cell frames get the NA placeholder instead: rotated frames whose bbox overlaps the DEM while the polygon does not. The condition is safe (fallback ⊆ zero cells) but not "exact". The permanent test sweeps the hostile shapes (geographic CRS, anisotropic, multi-layer, centres on edges) against the verbatim reference.

Phase 1 against the unchanged code: 22 parity expectations pass trivially (the reference is the code). `an interior frame is read without calling terra::extract()` fails, with 4 calls on 2 frames, which is the red test Phase 2 must turn green.

## Restore the bug (Phase 2, 2026-12-04)

Each defect was restored in a scratch `git worktree` and `test-fly_footprint_dem_read.R` re-run. The tests that went red:

| restored defect | tests red |
|---|---|
| A: values with no `extract()` fallback | two resolutions/anisotropic; touched-cells fallback |
| B: count with no `extract()` fallback | the same two |
| C: `rasterize(touches = TRUE)` | 6 of 7 parity tests, edges-on-centres included (not the structural one) |
| D: read the last layer, not the first | geographic/multi-layer only |

With no defect, 23 of 23 pass, and the structural test (no `extract()` on interior frames) is green.

## Suite and lint (Phase 2, 2026-12-04)

- Full `devtools::test()` (NOT_CRAN=true) on 119d670: `[ FAIL 0 | WARN 0 | SKIP 0 | PASS 5788 ]`, in 86 s.
- `lintr::lint_package()` counted per file, linter and source line, on a worktree of origin/main and on the branch. The branch added three: a brace lint on `vals <- if (...) else {`, a multi-line `function(dp)` body in the test, and `expect_identical` unbound in a top-level test helper. All three were fixed (restructured; `testthat::` in the helper). The four lints left in `R/fly_footprint.R` are already on main.

## Edge-on-centre parity: rasterize onto a re-cropped window (after the Plan review, 2026-12-04)

Axis-aligned frames with each edge at `xmin + (i + {0, 0.25, 0.5}) * res`, 1,500 per grid, built in the DEM's own CRS. Compared with `extract(crop, v)[, 2]`, NaN and NA treated alike:

| grid | rasterize onto the crop | rasterize onto `crop(crop, ext(v), snap = "out")` |
|---|---|---|
| bundled dem.tif (30.45109 m) | 9 differ | 0 |
| the same DEM projected to EPSG:4326 | 7 differ | 0 |
| synthetic, 30.45109 m on the bundled origin | 0 (400-frame sweep) | 0 (400-frame sweep) |

The whole-DEM check came from a separate sweep: 400 frames per grid, seed 7, each edge on a boundary or a centre (offset 0 or 0.5). There rasterize onto the crop differed on 9 (bundled), 6 (lon/lat) and 0 (synthetic), and every differing frame matched `extract(dem, v)` on the whole DEM, which the old windowed read did not. The 1,500-frame sweep (seed 11, offsets 0, 0.25 or 0.5) did not run the whole-DEM check. A first count on lon/lat showed 230 differences, which was NaN against NA, not cells; the counts above treat NaN and NA alike.

Template count, with every fifth frame under a cell across: `rasterize(v, tmpl)` matched the old template extract on all 1,500 of each grid. Rasterizing onto the re-cropped template made `crop()` error on 51, 39 and 51 frames. So the template is rasterized as it is.

On one 1:60,000 frame the re-cropped window costs 0.0071 s against 0.0046 s for rasterizing onto the crop.

Two errors in my own sweeps, not in the code: frames built with `fly_rectangles()` from a scalar half-side (only the first is built), and a fixed frame sized for the bundled grid used on the smaller lon/lat grid.

## Fallback ⊆ zero rasterize cells, re-measured on the shipped window (2026-12-04)

The review's G2 detector: touched-cells fallback = `extract(cells = TRUE, small = TRUE)$cell` differs from `small = FALSE`. Zero cells = `fly_dem_centres()` on `crop(cr, ext(v), snap = "out")`. 1,500 draws per grid (sides 0.03 to 3 cells, edges, corners, interior), kept where the extent guard passes:

| grid | frames | fallback, cells > 0 | fallback, zero cells | zero cells, no fallback (NA row) |
|---|---|---|---|---|
| 100 m projected | 1,095 | 0 | 450 | 34 |
| 120 x 30 m anisotropic | 1,068 | 0 | 439 | 45 |
| 1/1200 degree geographic | 1,095 | 0 | 456 | 33 |

## Timing (data-raw/dem_measure-sample_speed.R, FLY_SPEED_REMOTE=1, run 16:23Z)

- A: `fly_dem_sample()`, 19 frames at 1:60,000, 209,031 cells each: old 4.77 s, new 0.40 s, 12.0x, identical.
- A: `fly_footprint()` on the same 19 frames: old 9.45 s, new 0.72 s, 13.0x, identical.
- B: `fly_footprint()`, 20 bundled frames on dem.tif: old 2.10 s, new 0.72 s, 2.9x, identical. An earlier run, rasterizing onto the crop itself, gave 3.6x.
- C: `fly_footprint()`, 20 bundled frames on MRDEM-30 over `/vsicurl/`, one fresh process each: old 10.16 s, new 8.19 s; areas identical.

## Timing rerun after code-check round 1 (16:38Z)

Round 1 found that the remote case's "areas identical" check compared an empty field: `format()` padding put a leading `""` at split field 4 in both processes. Each process now writes its full `fly_footprint()` result to an RDS, and the parent compares the two with `identical()`.

- A: cells per frame 209,030 to 209,034 over all 19. `fly_dem_sample()`: old 4.89 s, new 0.46 s, 10.5x. `fly_footprint()`: old 9.69 s, new 0.75 s, 12.8x. Identical.
- B: old 2.12 s, new 0.73 s, 2.9x. Identical.
- C: old 13.09 s, new 16.29 s. Identical. That reverses the earlier run's 10.16 s against 8.19 s, so the remote timing is network noise.

## Timing with the DEM on disk (after code-check round 3, run 16:58Z)

Round 3 found that case (a)'s DEM is held in memory, so "local DEM" overstated it. The script now also writes that DEM to a tiled DEFLATE GeoTIFF and reads it from disk (`inMemory()` FALSE, asserted).

- A: `fly_dem_sample()` old 5.21 s, new 0.57 s, 9.1x. `fly_footprint()` in memory: old 10.33 s, new 0.91 s, 11.4x. From disk: old 10.36 s, new 1.13 s, 9.2x. All identical.
- B: old 2.59 s, new 0.71 s, 3.6x. Identical.
- Across the runs today the same case moved about 20% (in memory: 9.45, 9.69, 10.33 s old), so prose quotes "about 10 s to about 1 s".

## What triggers the edge-on-grid difference (after code-check round 4)

The probe compared rasterize onto the crop itself with `extract(crop, v)`: 1,500 axis-aligned frames per grid, seed 17, edges at `origin + (i + off) * res`.

| grid | every edge on a centre (off 0.5) | edges on boundaries and centres mixed (off 0 or 0.5) |
|---|---|---|
| bundled dem.tif | 0 | 28 |
| the same in EPSG:4326 | 0 | 21 |

Round 4 found that "an edge exactly on a row of cell centres" mis-described the trigger, one rewording after round 3 introduced it. Per the skill, the sentence was cut back to a conservative bound rather than reworded again: "some frames with an edge exactly on the cell grid". The sweeps are now described by how their code draws frames. The edge-on-grid exception was measured on the snapped-out crop only, so the amendment to fly#59's near-snap sentence at R/fly_footprint.R was reverted. All five copies of that sentence now say what fly#59 measured.

## Code-check round 5 (2026-12-04)

Round 5's enumeration found every sentence the round-4 fixes touched supported. One fixture gap: with seed 21, the edge-on-grid test's 300 lon/lat frames drew none where rasterize onto the crop differs from `extract()`, so its lon/lat half passed for nothing. Counts of differing frames per seed (bundled / lon/lat): 21: 2/0, 22: 3/2, 23: 4/1, 24: 1/3, 25: 0/2. The test now uses seed 22, and a separate block asserts the premise (at least one differing frame per grid). That block skips on CI, because whether a frame on the grid trips the difference depends on floating-point rounding, measured here on macOS arm64 only. "Up to 2.4e-11" is now stated as the maximum of a 40-frame sample.

## Code-check round 6 (2026-12-04)

Round 6 found that round 5's premise block counted frames whose raw value vectors differ, while the parity test sees only elev, spread and coverage. A frame whose difference sits only in NA cells passed the premise and moved no output. Under seed 23 that let the premise pass while the lon/lat parity test stayed blind. The premise now compares mean, SD and non-NA count. Recounted per seed (bundled / lon/lat): 21: 1/0, 22: 2/2, 23: 3/0, 24: 1/3, 25: 0/2.

Checked in scratch worktrees:
- with the first version restored (R/fly_footprint.R at 119d670), the edge-on-grid parity test fails twice under seed 22, once per grid;
- with seed 23, the premise test fails.

Round 6 also found "a sample of 40 frames" with no producer here. It was the second plan-mode probe (`sapply(1:40, ...)`), now recorded under the plan-mode measurements, and its unmeasured "(summation order)" note is gone.

## Errors Encountered

| Error | Resolution |
|-------|------------|
| Timing script built 18 of 19 synthetic frames empty: `fly_rectangles()` takes one half-side per frame, and a scalar builds only the first | `rep(side / 2, 19)`, and the script asserts no empty geometry |
| Timing script's remote check compared `""` with `""`: `strsplit()` on a line that `format()` had padded with spaces | Results go through RDS files and are compared with `identical()` |
| `dem_read_frames()` drew `NaN` centres on the 60 x 40 anisotropic grid: an interior frame up to 60 cells wide does not fit, so `runif(e1 + w, e2 - w)` had min > max | Cap `w` at 0.3 of the extent |
