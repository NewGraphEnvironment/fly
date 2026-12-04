# Code-check round 3 — fly#113 (branch diff against origin/main 327e34a, HEAD db1d54e)

## Checklist read

- code-check-python.md: in full (nothing in this diff is Python).
- code-check.md: the prose of all fourteen H3s under `## Mechanisms` (table rows and evidence
  blocks skipped). Rules that stand alone, Security, Spreadsheets not read (none applies).
- code-check-r.md, full sections: "`system2(stdout = TRUE)` warns on a non-zero exit…"; "A
  `data-raw/` script must load the source tree…"; "`on.exit()` at a script's top level never
  fires"; "A `function(...)` mock hides arguments…"; "`tempfile()` lives in the session tempdir…";
  "`identical()` on two reader results tests the reader…"; "Under `R CMD check`, tests run from a
  temp dir…". About 150 headings not read.
- code-check-spatial.md, full sections: "terra: `extract()` returns no row…"; "terra: `align()`
  defaults to `snap = "near"`…"; "terra integer rasters…"; "`terra::cells(r, lines, touches =
  FALSE)`…"; "`terra::rast()` on a SpatRaster returns an empty template…"; "terra: `mask()` is
  `touches = TRUE`…". About 100 headings not read.
- code-check-shell.md: no heading applies (no shell in the diff); none read.

## Probes run (read-only; experiments in a detached worktree at HEAD, removed afterwards)

- **Oracle verbatim.** `ref_dem_sample()` parsed from the test file against `fly_dem_sample` parsed
  from `git show 327e34a:R/fly_footprint.R`: `deparse(body())` and `deparse(formals())` identical.
  327e34a's DESCRIPTION reads 0.24.1.
- **P1, the centimetre argument.** Adding a constant to every `elev` from `fly_dem_sample()` on the
  20 bundled frames over `dem.tif`, then `fly_footprint()`, coordinates in EPSG:3005:
  +2.4e-11 m: output not `identical()`, max vertex shift 0 m, 0 of 200 cm-rounded coordinates
  change; -2.4e-11 m: max shift 1.51e-09 m, 0 of 200; 1e-6 m: 0 of 200; 1e-4 m: 5 of 200;
  1e-3 m: 18; 1e-2 m: 142. `extract(fun = mean, na.rm = TRUE)` on the bundled frames gave an
  output `identical()` to the shipped one.
- **P2, "local DEM".** Case (a)'s synthetic DEM written to local disk, the same 19 frames through
  `fly_footprint()`, old (from git) against new, both `identical()`: LZW strip GeoTIFF
  10.15 s / 1.38 s (7.4x), again 10.38 s / 1.34 s (7.8x); tiled DEFLATE 9.72 s / 1.05 s (9.3x). The
  in-memory raster, same sessions, new: 0.85 s and 0.74 s.
- **P5, DEM types.** INT2S file (the bundled DEM is INT2S), an INT2S file with scale/offset, and a
  FLT4S file with a -9999 NAflag: `fly_dem_sample()` `identical()` to the oracle on all three on the
  bundled frames. `values()` and `extract()` both return integer on the INT2S crop.
- **P6, counts.** In the three grids of the "two resolutions" test, frames with `got > expected`
  (so `covered` is clipped to 1 by `pmin()` and `expected` is invisible): 6, 9, 8 of 60; `got ==
  expected` 24, 20, 21.
- **P7, the floating-point-origin explanation.** `dem.tif`, `dem_read_on_centres(dem, 1500, 99)`:
  rasterize onto the crop differs from `extract(crop)` on 11 frames. On the four inspected:
  extract(cr) 336 / rasterize(cr) 350 / whole-DEM extract 350 / shipped 336; 2886 / 2849 / 2849 /
  2886; 6160 / 6083 / 6083 / 6160; 384 / 432 / 432 / 384. The crop's x offset from the DEM origin
  is 724.0000000000011 cells on the first; the shipped re-cropped window's is 725.0000000000028,
  further off the grid, and it is the one that matches `extract(cr)`.
- **P8/P9, test premises.** In the "two resolutions" grids: touched-cells fallback (`small = TRUE`
  vs `small = FALSE` cells differ) on 18, 18, 27 of 60 frames; NA `elev` on 9, 9, 4; frames wholly
  inside the DEM extent with 0 < covered < 1 (the hole) on 0, 1, 1.
- Same-CRS `st_transform()` leaves coordinates `identical()` for the bundled DEM's CRS and for
  EPSG:4326 (backs test:267).

The code change itself is clean: no bug found in `fly_dem_read()`, `fly_dem_centres()` or the
template branch, and the probes above add integer, scaled and NAflag DEMs to the parity already
tested. Every finding below is prose that says more, or other, than its producer.

## Findings

- **[severity: fragile]** NEWS.md:3 ("about 13 times faster on large frames"; "On 19 frames at
  1:60,000 over a local 30 m DEM, `fly_footprint()` took 0.75 s where it took 9.69 s") and
  CLAUDE.md:274-275 ("13x on `fly_footprint()` … on a local DEM"). The producer, case (a) of
  `data-raw/dem_measure-sample_speed.R`, builds the DEM with `terra::rast()` and `values<-`, so it is
  in memory and the per-frame `crop()` reads no file. Written to local disk, the same frames give
  7.4x and 7.8x (LZW strip) and 9.3x (tiled DEFLATE), new 1.05 to 1.38 s against 0.74 to 0.85 s in
  memory (P2). The file read is paid by both versions and dilutes the ratio, so "a local DEM" is
  exactly the variable the sample held at one value. Say "an in-memory 30 m DEM" (and in the note's
  table row, :192), or time a file-backed DEM and quote that.
  - **Rule:** code-check.md "A fixture that cannot reach the failure mode"

- **[severity: fragile]** inst/notes/terrain-correction.md:184-185 — "`terra::rasterize()` of the
  same polygon onto the same window finds the same cells, by centre and in the same order". The
  note's own :207-213, findings.md ("Edge-on-centre parity" table) and P7 say otherwise: onto the
  same window (the crop) it differed on 9 and 7 of 1,500 edge-on-centre frames, which is why the
  shipped code rasterizes onto a different window. The opening sentence carries the first shipped
  version's claim.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies"

- **[severity: fragile]** R/fly_footprint.R:406-407 ("moves the mean by ~1e-11, which changes a
  footprint quoted to the centimetre"), inst/notes/terrain-correction.md:205 ("A footprint is quoted
  to the centimetre, so that is an output change"), tests/testthat/test-fly_footprint_dem_read.R:6-7
  ("fly_footprint() quotes footprints to the centimetre, so a last-bit change in a mean elevation is
  a change in output"). The cause is backwards. A 2.4e-11 m elevation change moves no vertex by more
  than 1.5e-9 m and changes 0 of 200 cm-rounded coordinates; cm-rounded output first moves at about
  1e-4 m (P1). What a ~1e-11 change does break is `identical()` on the unrounded output (it does:
  P1), which is the contract this branch holds. `fly_footprint()` rounds nothing. Give the real
  reason (byte parity with the old output; the coverage count needed anyway), or drop the clause.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies"

- **[severity: fragile]** R/fly_footprint.R:344-346, CLAUDE.md:276-277, inst/notes/terrain-correction.md:208,
  tests/testthat/test-fly_footprint_dem_read.R:265-266 — the cause given for the re-crop, "a crop's
  origin carries floating-point error", does not separate the window that fails from the one that
  works: the shipped window's origin is further off the DEM grid (725.0000000000028 cells against the
  crop's 724.0000000000011, P7) and it is the one that matches. No producer measures the origin as the
  cause; findings.md records only that the counts differ. The discriminating fact is what commit
  39fc506's title says, that the re-crop is the polygon's own extent snapped out, the window that
  reproduces `extract()`'s cells; state that, as what was measured. Separately, the test comment's
  "took a cell extract() left out on 9 and 7 of 1,500" claims a direction and a size for frames
  findings.md records only as "differ": with seed 99, rasterize on the crop took 37 and 77 fewer
  cells than `extract(cr)` on two of four inspected frames and 14 and 48 more on the other two.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies"

- **[severity: fragile]** Copies of fly#59's condition that this branch's measurement falsified,
  left unamended: CLAUDE.md:270-271 ("identical `elev` and `covered` … wherever the frame covers at
  least one cell centre"), inst/notes/terrain-correction.md:161-162 ("It holds wherever the frame
  covers at least one cell centre") and :96-97 ("the window alters what is *read* and never what is
  counted"), R/fly_footprint.R:392-394 ("the crop changes what is *read* and never what is counted")
  and :447-449 ("The read diverges only where extract() abandons the centre rule"). On edge-on-centre
  frames covering hundreds of centres, the windowed `extract()` departs from the whole-DEM one by
  14 to 77 cells (P7; findings.md "all 9 equal to a whole-DEM extract()"), and the shipped code
  keeps the windowed answer by design (shipped column in P7). The new subsection says so at :211-212,
  but the present-tense statements of the condition still say "wherever" and "only". NEWS.md:185 is
  a release note and stays as written.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies"

- **[severity: fragile]** NEWS.md:3 — "Figures and the edge cases are in
  `inst/notes/terrain-correction.md`; `data-raw/dem_measure-sample_speed.R` produces them." The
  script produces the timing table, the remote timings and their `identical()` checks, nothing
  else. The edge-case figures (9 and 7 of 1,500; none of 3,000; 51 of 1,500; 2.4e-11; 97.5% / 2.5%;
  0.13 / 0.17 / 0.003 s) come from planning-mode `Rscript -e` probes recorded in findings.md, with no
  committed script. In the same family, inst/notes/terrain-correction.md:227 says the test "holds all
  of this": it holds parity on its sweeps (300 frames per grid for edges on centres), not those rates
  or the timings. Attribute the timings to the script and the rest to the probes, or say what the test holds.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies"

- **[severity: fragile]** tests/testthat/test-fly_footprint_dem_read.R:3-5 — "every test here
  compares it with the implementation it replaced": the structural test at :220 ("an interior frame
  is read without calling terra::extract()") compares with nothing. And R/fly_footprint.R:409-410 —
  the test "holds values, mean, SD and both counts to the old code byte for byte": the counts are not
  returned, only `covered = pmin(1, got / expected)`, which hides `expected` wherever `got >=
  expected`, 30, 29 and 29 of the 60 frames in each grid of the "two resolutions" test (P6).
  - **Rule:** code-check.md "A proxy is not the property"

- **[severity: fragile]** tests/testthat/test-fly_footprint_dem_read.R:118-120 — the comment says
  "the premise checked: the fallback cases … and frames off the DEM must actually be drawn", but the
  assertions at :129-130 check only that some frame has partial and some full coverage, and edge
  frames satisfy both. Today the sweep does draw them (fallback 18, 18, 27 of 60; NA `elev` 9, 9, 4;
  P8), but nothing goes red if a change to `dem_read_frames()` stops drawing them. Likewise :61-62,
  the hole exists "so `covered` is tested below 1 inside the extent": frames wholly inside the
  extent with 0 < covered < 1 number 0, 1 and 1 on the three grids (P9), unasserted. Elsewhere in the
  file the fallback test (:162) and the 700 km frame do cover these, so this is the comment
  claiming an assertion it does not make.
  - **Rule:** code-check.md "A fixture that cannot reach the failure mode"

## Mechanism

One assumption under all three rounds: **a figure was taken to describe the thing the sentence
is about, when it was measured on a narrower artifact, and the artifact was dropped when the
sentence was written.** Round 1: one frame's cell count written as "each", and a check whose
operand was an empty split field. Round 2: remote timings on 20 small frames written as a rule
for all `/vsicurl/` use. This round: an in-memory raster written as "a local DEM"; the first
shipped window's result kept as the subsection's opening; an explanation (float origin, cm
quoting) written as a cause with no measurement that separates it from the alternative; a
script credited with figures that came from ad hoc probes; a comment saying a premise is asserted
when only a neighbouring one is; and a fact this branch disproved (fly#59's "wherever") left
standing in its older copies. The sentence is written from the story of the change, and the
nearest number is attached to it. The number is not read off a producer line naming what it
was taken on.

Where it reaches: every sentence in NEWS.md:3; the CLAUDE.md fly#113 bullet and the fly#59
bullet above it; the new note subsection and the fly#59 section's condition and licence
sentences (:96-97, :161-162); the R comment blocks at R/fly_footprint.R:332-357, :392-394,
:401-413, :447-449, :474-478; the test header and every test comment that states a premise or a
cause. The table below walks them.

## Enumeration

Every claim-bearing sentence the branch wrote or changed, plus the copies elsewhere of a fact it changed.

| file:line | claim | producer | verdict |
|---|---|---|---|
| NEWS.md:3 | about 13 times faster on large frames | script (a): 9.69 / 0.75 s, 12.8x, in-memory DEM; P2 file DEM 7.4–9.3x | overstated (in-memory only) |
| NEWS.md:3 | with identical output | test-fly_footprint_dem_read.R parity sweeps; script identical() on (a), (b), (c); P5 | supported (over the swept shapes; categorical DEMs out of scope) |
| NEWS.md:3 | cells now come from rasterize() rather than two extract() calls | code; extract kept as fallback | supported |
| NEWS.md:3 | 19 frames at 1:60,000 over a local 30 m DEM, 0.75 s vs 9.69 s | findings.md rerun 16:38Z; DEM is in memory | overstated ("local") |
| NEWS.md:3 | over /vsicurl/ only the 20 smaller bundled frames were timed | script (c) | supported |
| NEWS.md:3 | there the network set the time: two runs disagreed | findings.md: 10.16/8.19 then 13.09/16.29; same frames local 2.12/0.73 | supported |
| NEWS.md:3 | a test holds every elevation, spread and coverage byte for byte | expect_identical on fly_dem_sample's elev, covered, spread | supported (over the test's frames) |
| NEWS.md:3 | fly_georef() sizes through fly_footprint() before it warps, same saving | R/fly_georef.R:219 passes `dem` | supported (for a `dem` caller) |
| NEWS.md:3 | the script produces the figures and edge cases | script prints timings and identical() only | overstated |
| CLAUDE.md:273-274 | held byte for byte to the extract() code it replaced | tests; oracle verbatim (probe) | supported |
| CLAUDE.md:274-275 | 13x on fly_footprint() for 19 frames at 1:60,000 on a local DEM | script (a), in memory; P2 | overstated |
| CLAUDE.md:275-276 | values rasterized onto the crop re-cropped to the polygon's extent | R/fly_footprint.R:362 | supported |
| CLAUDE.md:276-277 | the crop's float origin moved cells on 9 of 1,500 frames | count: findings.md; cause: none, P7 contradicts | count supported; cause unsupported |
| CLAUDE.md:277-278 | a polygon covering no centre still goes to extract() | code :364-368 | supported |
| CLAUDE.md:278 | keeps the old function verbatim as its oracle | probe: bodies and formals identical | supported |
| CLAUDE.md:270-271 (copy, fly#59) | identical elev/covered wherever the frame covers at least one centre | falsified by findings.md edge-on-centre table and P7 | stale |
| note:180 | windowing fixed the read but not the counting | issue: 94% in extract on 0.24.1, which is windowed | supported |
| note:181-182 | almost all remaining time was extract() finding cells in C++ | issue profile; findings.md Rprof | supported |
| note:182-183 | Rprof 97.5% in .External, about 2.5% building the data frame | findings.md plan-mode | supported |
| note:183-184 | each frame paid this twice | code at 327e34a | supported |
| note:184-185 | rasterize onto the same window finds the same cells, same order | findings.md: crop differs 9 and 7 of 1,500 | overstated |
| note:185 | in a few milliseconds | findings.md 0.003 s; 0.0071 s re-cropped | supported |
| note:187-188 | script reads old code from git at 327e34a, stops unless identical() | script lines 175-194, 249, 271, 282, 298 | supported |
| note:188 | terra 1.9.46, GDAL 3.8.5, 2026-12-04 | findings.md; installed versions | supported |
| note:192 | 19 frames, 209,030 to 209,034 cells, synthetic DEM: 4.89 / 0.46 s | findings.md rerun | supported (table should say in memory, see finding 1) |
| note:193 | fly_footprint same frames, two passes: 9.69 / 0.75 s | findings.md rerun; two fly_dem_sample calls at :1263, :1366 | supported |
| note:194 | 20 bundled frames on dem.tif: 2.12 / 0.73 s | findings.md rerun | supported |
| note:196-197 | script also runs the remote case, one fresh process each, checks identical() | script (c) | supported |
| note:197-198 | two runs 10.16 vs 8.19, then 13.09 vs 16.29 | findings.md (first run under the old, vacuous check; timings unaffected) | supported |
| note:198-199 | network set the time; runs disagreed | as NEWS | supported |
| note:199-200 | large frames over /vsicurl/ were not timed | script | supported |
| note:202 | three nearby forms were measured and not used | findings.md | supported |
| note:203 | cells() costs what extract() costs, since it is the same cell finding | findings.md 0.119 vs 0.126 s | supported |
| note:204-205 | fun = mean moved the mean by up to 2.4e-11 | findings.md | supported |
| note:205 | a footprint is quoted to the centimetre, so that is an output change | P1: 0 of 200 cm-rounded coords move | unsupported (cause) |
| note:205-206 | coverage numerator needs a count besides | code | supported |
| note:208-209 | the crop's float origin can let rasterize take a cell extract leaves out | P7: shipped window further off grid and matches | unsupported (cause); direction incomplete |
| note:209-210 | differed on 9 (bundled) and 7 (lon/lat) of 1,500 | findings.md | supported |
| note:211-212 | each matched a whole-DEM extract; the old read departed from fly#59's oracle | findings.md; P7 | supported |
| note:212-214 | re-cropped window differed on none of the 3,000 | findings.md; round 1 9,000; round 2 3,000 | supported |
| note:214-216 | catalogue-derived frame very unlikely to put an edge on a centre | reasoning | supported as reasoning |
| note:219-220 | extract takes touched cells or returns its NA row | findings.md G2 sweep | supported |
| note:220-221 | every touched-cells frame was one where rasterize found nothing | findings.md: 0 of 3,258 | supported (over the sweep) |
| note:221-223 | converse fails: bbox-overlap rotated frame gets NA row as before | findings.md 34/45/33; test :303-322 | supported |
| note:223-224 | template rasterized as is; count matched on every frame of those sweeps | findings.md (edge-on-centre sweeps, 1,500 each) | supported |
| note:224-225 | re-cropping it made crop() error on 51 of 1,500 | findings.md 51, 39, 51 | supported |
| note:227 | the test holds all of this | test holds parity, not the rates | overstated |
| note:227-229 | oracle verbatim, expect_identical over the listed hostile shapes, edges on centres, order | test file; probe | supported |
| note:230 | long double might hide a change of order | reasoning, hedged | supported as reasoning |
| note:96-97 (copy, fly#59) | the window alters what is read and never what is counted | falsified on edge-on-centre frames (P7) | stale |
| note:161-162 (copy, fly#59) | parity holds wherever the frame covers at least one centre | same | stale |
| R/fly_footprint.R:332-334 | rasterize finds centre cells in cell order, extract's rule and order where a centre is covered | tests; but differs on the crop for edges on centres | supported for the windows it is called on |
| R:339-340 | fly_dem_read returns extract(cr, v)[, 2]'s cells and order | order test :276-298; P7 | supported |
| R:342-344 | the two windows cover the same cells | win ⊆ cr ⊇ cells under v | supported |
| R:344-346 | a crop's origin carries float error, so rasterize on cr can take a cell extract leaves out | P7 | unsupported (cause) |
| R:346-349 | 9 of 1,500 bundled, 7 of 1,500 lon/lat; none on the re-crop | findings.md | supported |
| R:351-355 | extract only where rasterize finds none; touched-cells frames all have zero cells; changes nothing | findings.md G2; tests | supported |
| R:355-357 | overlap test keeps crop() from erroring; such a frame gets NA as before | code; round 1 800 frames, 0 errors | supported |
| R:392-394 (copy, fly#59) | the crop changes what is read and never what is counted | P7 | stale |
| R:401-403 | once windowed, nearly all remaining time was extract finding cells | as note:181 | supported |
| R:403-405 | 0.13 s values, 0.17 s count, 211,601 cells, 0.003 s rasterize | findings.md 0.126 / 0.165 / 0.003 | supported |
| R:405 | cells() costs what extract() does | findings.md | supported |
| R:406 | fun = mean moves the mean by ~1e-11 | findings.md up to 2.4e-11 | supported |
| R:406-407 | which changes a footprint quoted to the centimetre | P1 | unsupported |
| R:407-409 | rasterize(touches = FALSE) takes cells by centre, in extract's order | tests; restored defect C (findings.md) | supported |
| R:409-410 | test holds values, mean, SD and both counts byte for byte | counts held only through pmin-clipped covered (P6) | overstated |
| R:410-413 | no-centre frames go to extract as before | code | supported |
| R:447-449 (copy, fly#59) | the read diverges only where extract abandons the centre rule | P7 | stale |
| R:474-475 | re-cropped template: crop() errored on 51 of 1,500 | findings.md | supported |
| R:476-478 | as is, count matched on every frame of that sweep on three grids | findings.md | supported |
| test:1-5 | rasterize is faster; every test compares with the replaced implementation, byte for byte | structural test :220 compares with nothing | overstated |
| test:6-7 | fly_footprint quotes to the cm, so a last-bit change is an output change | P1 | unsupported (cause; conclusion true via identical()) |
| test:9-11 | ref_dem_sample is the 327e34a code verbatim, comments left out | probe | supported |
| test:49-50 | ring closed by copying the first vertex | code :57 | supported |
| test:61-62 | the hole tests covered below 1 inside the extent | P9: 0, 1, 1 frames, unasserted | weak (finding 8) |
| test:73-75 | sweep draws interior, edge, corner, sub-cell, off-DEM frames | P8: fallback 18–27, NA 4–9 | supported today |
| test:118-120 | premise checked: fallback and off-DEM frames drawn | assertions :129-130 check other premises | overstated |
| test:137-141 | overlaps under half a cell on each edge and round a corner; every frame reaches the fallback; asserted from centres | assertions :159, :163 | supported |
| test:169-171 | boundary rule; axis-aligned frames on round metres | frames :174-182 (one rotated) | supported |
| test:222-223 | extract reached only through the fallback, which an interior frame never takes | mock counts 0 | supported |
| test:244-245 | frames carry the grid's floating-point origin | construction | supported |
| test:263-264 | the integer grid cannot reach this; every coordinate exact | findings.md synthetic integer grid 0 | supported |
| test:265-266 | crop origin's float error; rasterize took a cell extract left out on 9 and 7 | counts: findings.md; cause and direction: P7 | unsupported (cause, direction) |
| test:266-267 | built in the DEM's CRS, so they reach fly_dem_sample untransformed | probe: same-CRS st_transform identical | supported |
| test:279-281 | mean/sd see order only through rounding; long double may hide it; NaN and NA both missing | reasoning; code compares is.na | supported |
| test:305-306 | 45-degree square off the NE corner: bbox overlaps, polygon misses, NA row | assertions :317-320 | supported |
| test:311-312 | overlaps 0.5–1 cell deep covers a row of centres | geometry (west edge at e2 − dp·rx, dp ≥ 0.55) | supported |
| data-raw:3-6 | old code took two extract calls; new takes the same cells by centre in the same order, extract only for no-centre polygons | code at 327e34a and HEAD | supported |
| data-raw:6-7 | the script checks byte agreement on everything it timed | stopifnot(identical()) at 249, 271, 282, 298 | supported |
| data-raw:9-10 | old implementation read from git at 327e34a (fly 0.24.1), evaluated in the namespace | lines 175-192; DESCRIPTION 0.24.1 | supported |
| data-raw:15-17 | (a) synthetic 3574 x 3059 DEM at 30 m, the size fly#113 profiled; 19 frames, 60% overlap | issue body; lines 232-245 | supported |
| data-raw:17 | its two passes are what fly_footprint() pays | :1263, :1366 | supported |
| data-raw:19-21 | (c) one fresh process per implementation so the GDAL block cache cannot carry | lines 288-296 | supported |

index, diff and changed files read from file
