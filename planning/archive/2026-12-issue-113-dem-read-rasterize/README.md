## Outcome

`fly_dem_sample()` now takes the cells under each footprint from `terra::rasterize()` instead of two `terra::extract()` calls per frame. Output is unchanged, and a test holds it so: `tests/testthat/test-fly_footprint_dem_read.R` keeps the old function verbatim as an oracle and compares elev, spread and coverage with `expect_identical()`.

`extract()`'s time was cell finding in C++, not building data frames, so neither `cells()` nor `fun = mean` helps. `fun = mean` is also not byte-identical.

The first version rasterized onto the crop. The Plan review found that it picked different cells from `extract()` on some axis-aligned frames with edges on the cell grid. Rasterizing onto the crop re-cropped to the polygon's own extent removed every such difference measured. Why the two windows differ was not established, so the code says it was chosen by measurement. Where `rasterize()` finds no cell, the frame still goes to `extract()`.

Scope was speedup only (owner, 2026-12-04): no `fly_georef(footprints =)` argument and no issue filed for one.

The review took seven `/code-check` rounds and ended by enumeration. Every round from 2 on found its defect inside the previous round's prose or fixture fix. Round 3 named the mechanism: a sentence written from the story of the change with the nearest number attached, instead of read off a producer line naming what it measured.

Two sentences that were reworded and found short again were cut back to a conservative bound instead of reworded a third time. The edge-on-grid exception now reads "some frames with an edge exactly on the cell grid", and the near-snap sentence of fly#59 is back to its measured wording. They are listed here for the owner:

- R/fly_footprint.R, the fly#59 window comment ("except on some frames with an edge exactly on the cell grid");
- inst/notes/terrain-correction.md, the fly#59 parity paragraphs and the fly#113 subsection;
- CLAUDE.md, the fly#59 DEM-read decision and the fly#113 bullet.

## Measurement

From `data-raw/dem_measure-sample_speed.R`, one run at 16:58Z (terra 1.9.46, GDAL 3.8.5, macOS arm64). Each case stops unless old and new are `identical()`:

- `fly_dem_sample()` on 19 frames at 1:60,000 (209,030 to 209,034 cells each), synthetic 3574 x 3059 DEM at 30 m in memory: 5.21 s to 0.57 s.
- `fly_footprint()` on those frames, DEM in memory: 10.33 s to 0.91 s. DEM from a tiled DEFLATE GeoTIFF on disk: 10.36 s to 1.13 s.
- `fly_footprint()` on the 20 bundled frames and `dem.tif`: 2.59 s to 0.71 s.
- Against MRDEM-30 over `/vsicurl/` on the bundled frames, two runs gave 10.16 s to 8.19 s, then 13.09 s to 16.29 s. The network sets the time there, and the runs disagreed on which version was faster.
- The same case varied run to run on this machine: the in-memory `fly_footprint()` case read 9.45, 9.69 and 10.33 s old across today's runs.

Planning-mode probes (findings.md) gave the reasons:
- `extract()` was 97.5% `.External`;
- `cells()` took 0.12 s against `extract()`'s 0.13 s;
- `fun = mean` was as much as 2.4e-11 off over 40 frames;
- `extract()`'s touched-cells fallback fired only on frames where `rasterize()` found no cell: 0 of 3,258 frames across three grids had a fallback with cells found.

**Edge-on-grid difference.** Over 1,500 axis-aligned frames per grid, each edge placed on a cell boundary, a centre or a quarter-cell between, the crop-rasterize version differed from `extract()` on 9 frames (bundled 30.45 m grid) and 7 (lon/lat), and the shipped window on 0. It needs edges on both boundaries and centres: with every edge on a centre, 0 of 1,500 differed on each grid, and with boundaries and centres mixed, 28 and 21 did.

**Wrong turns.** Each is kept in findings.md:
- a fallback probe that counted `extract()`'s NA row as a touched-cells fallback;
- a timing script whose remote identity check compared two empty fields;
- causes (float origin, centimetre rounding, summation order) written without a measurement and later cut.

Closed by: the pull request for branch 113-fly-footprint-with-a-dem-spends-94-of-it
