# Task: fly_footprint() with a DEM spends ~94% of its time in two terra::extract() calls per frame (#113)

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

## Context

With a DEM, almost all of `fly_footprint()`'s time goes to `fly_dem_sample()` (`R/fly_footprint.R:338`). That function calls `terra::extract()` twice per frame:
- once on `crop(dem, ei)` to get the values;
- once on a `fly_dem_grid()` template filled with 1s, to count the cells expected.

Each call returns every cell under the footprint as a data frame, about 210,000 cells at 1:60,000. The issue measured 94% of an 18.6 s call inside `extract()`. `fly_georef()` runs `fly_footprint()` on the whole input before it warps anything, so stac_airphoto_bc pays this cost for ~10,000 frames per build.

**Measured during planning** (synthetic 3574 x 3059 DEM at 30 m, matching the issue's crop; terra 1.9.46, GDAL 3.8.5):

| form, one 1:60,000 frame (211,601 cells) | s |
|---|---|
| `extract(crop, v)`, the values | 0.126 |
| `values(tmpl) <- 1L` + `extract(tmpl, v)`, the count | 0.165 |
| `cells(crop, v)` | 0.119 (same C++ cost, so no gain) |
| `rasterize(v, crop)` | **0.003** |

`Rprof` puts 97.5% of `extract()`'s time in `.External`, the C++ cell finding, and only about 2% in building the data frame. So `fun = mean` and `cells()` do not help. `rasterize()` does.

Over 60 random rotated frames, 10 m to 7 km half-side:
- `values(crop)[which(!is.na(values(rasterize(v, crop))))]` was `identical()` to `extract(crop, v)[, 2]`, with the same cells in the same order.
- So the mean and SD were byte-identical.
- The `rasterize(v, tmpl)` count equalled the template-extract count every time.

`extract(fun = mean)` differed from the old code's mean by as much as 2.4e-11 over 40 frames (findings.md; no cause measured), so it is not used.

## Decided at the gate

- **Scope: speedup only** (owner, 2026-12-04). No `fly_georef(footprints =)` argument and no issue filed for one. With the footprint about 20x cheaper, paying for it twice costs little.
- **Mechanism: `rasterize()` onto the crop and onto the template, with the current `extract()` kept as the fallback where `rasterize()` finds no cell.** This matters at the edges. Where a frame's overlap with the DEM covers no cell centre, `extract()` switches to a touched-cells rule (`inst/notes/terrain-correction.md`, fly#59). `rasterize()` with `touches = FALSE` has no such switch. Keeping `extract()` for that case keeps today's output there exactly. Phase 1 measures that the fallback fires on exactly the cases `extract()` itself handles that way. If it does not, the condition follows the measurement.
- **Unchanged:** the windows (read `snap = "out"`, template `snap = "near"` through `fly_dem_grid()`), the `on_dem` guard, and one window per frame. The tests that mock `fly_dem_grid()` and `terra::crop()` keep their premise.
- **Parity is a permanent test.** The current implementation is kept verbatim in the test file as the reference, so the result is not a one-off `/tmp` harness as in fly#59. Comparisons use `expect_identical()`, not tolerance.
- **Bump: patch.** No API or output change.

## Phase 1: Parity tests first (reference = current code)

- [x] `tests/testthat/test-fly_footprint_dem_read.R`: `ref_dem_sample()` = today's `fly_dem_sample()` body verbatim, with a comment naming the commit it came from.
- [x] Shapes, each compared with `expect_identical()` on `elev`, `covered` and `spread`:
  - the 20 bundled frames on `inst/testdata/dem.tif`;
  - random rotated frames on synthetic DEMs at two resolutions;
  - anisotropic cells;
  - a geographic-CRS DEM;
  - a truncating extent;
  - two frames ~700 km apart;
  - overlap with the DEM under one cell, which triggers the touched-cells fallback;
  - frames 0.05 to 60 cells across;
  - a frame that only abuts the DEM;
  - a frame off the DEM;
  - an empty geometry among real ones, and all-empty input;
  - a DEM hole (NA cells);
  - a multi-layer DEM;
  - axis-aligned frames whose edges fall exactly on cell centres (the boundary rule).
- [x] Structural assertion: count calls through a mocked `terra::extract` and require none on interior frames. That pins the speedup without timing anything.
- [x] Probe and record in findings: does `rasterize()` returning zero cells coincide exactly with `extract()` taking its touched fallback, on the crop and on the template? Sweep sliver depths 0-1.5 cells on all four edges and corners.

## Phase 2: Implement

- [x] In `fly_dem_sample()`:
  - values come from `rasterize(vi, crop)` masking `values(crop[[1]])`;
  - expected comes from the non-NA count of `rasterize(vi, tmpl)`;
  - either side falls back to the current `extract()` form when `rasterize()` finds no cell;
  - drop `values(tmpl) <- 1L` outside the fallback.
- [x] Rewrite the comment block ("Cropping rather than `fun = mean`…") with the measured reason and the fallback's condition. Keep the snap/window comments.
- [x] Restore the bug and prove the guard fires: remove the fallback, then use `touches = TRUE`. Each must turn the parity test red. Record what failed.
- [x] `devtools::test()` (full suite), `lintr` per-file diff against `origin/main`, `devtools::document()`.

## Phase 3: Measure and document

- [x] `data-raw/dem_measure-sample_speed.R` writes nothing. It loads the old `fly_dem_sample` from `git show 327e34a:R/fly_footprint.R` and the new one from the source tree, and times both on:
  - (a) the synthetic 3574 x 3059 30 m DEM with 19 frames at 1:60,000;
  - (b) the bundled 20 frames;
  - (c) optionally, with `FLY_SPEED_REMOTE=1`, MRDEM-30 over `/vsicurl/`, one fresh process per form.

  It prints a producer line for every figure quoted and checks parity on what it timed.
- [x] `inst/notes/terrain-correction.md`: add a fly#113 paragraph under "The DEM is read through one window per frame". It says why `rasterize()` and not `fun = mean` or `cells()`, gives the parity and its condition, and quotes figures from the script.
- [x] `NEWS.md` under a development heading. `CLAUDE.md`: amend the fly#59 DEM-read key decision with one line on fly#113. Check the roxygen in `fly_footprint()`'s Terrain section for any mention of `extract()`.

## Validation

- [ ] Tests pass
- [ ] `/code-check` clean (once over the branch with `/code-check branch`)
- [ ] PWF checkboxes match landed work
- [ ] `/planning-archive` on completion

How each change is proved:
- the parity test: `identical()` against the verbatim reference over the hostile shapes above;
- the restore-the-bug runs turn it red;
- the mocked-`extract` count shows interior frames never reach `extract()`;
- the timing figures come from `data-raw/dem_measure-sample_speed.R`'s printed lines;
- the full suite passes locally, and R CMD check passes on CI's three platforms.

