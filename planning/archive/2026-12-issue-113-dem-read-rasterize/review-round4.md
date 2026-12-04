# Code-check round 4 — fly#113 (branch diff against origin/main 327e34a, HEAD 51be5c0)

## Checklist read

- code-check-python.md: in full (nothing in this diff is Python).
- code-check.md: the prose of all fourteen H3s under `## Mechanisms` (table rows and evidence
  blocks skipped). Rules that stand alone, Security, Spreadsheets not read (none applies).
- code-check-r.md, full sections (7 of 136): "`on.exit()` at a script's top level never fires";
  "A `data-raw/` script must load the source tree, not the installed package"; "`identical()` on
  two reader results tests the reader, not the file"; "Under `R CMD check`, tests run from a temp
  dir against the INSTALLED package"; "`system2(stdout = TRUE)` warns on a non-zero exit…"; "A
  `function(...)` mock hides arguments the real callee no longer accepts"; "A `pkg::` call in a
  test passes `devtools::test()` and fails `R CMD check` if `pkg` is undeclared". 129 not read.
- code-check-spatial.md, full sections (4 of 101): "terra: `extract()` returns no row for ground
  beyond the raster, and counts cells by centre"; "terra: `align()` defaults to `snap = "near"`…";
  "`terra::rast()` on a SpatRaster returns an empty template, not a copy" (with the integer-raster
  section after it); "`terra::cells(r, lines, touches = FALSE)`…". 97 not read.
- code-check-shell.md: no heading applies (no shell in the diff); none read (77).

## Probes run (read-only; the one defect restoration ran in a detached worktree at HEAD, removed)

All on terra 1.9.46, GDAL 3.8.5, R on aarch64 (`.Machine$sizeof.longdouble` 8). Scripts in the
session scratchpad, not committed.

- **Q1, oracle verbatim.** `ref_dem_sample()` parsed from the test file against `fly_dem_sample`
  parsed from `git show 327e34a:R/fly_footprint.R`: body and formals `deparse()` identical.
- **Q2, rotated edges through centres.** 1,000 frames per grid (bundled `dem.tif`, the same DEM
  in EPSG:4326) built as 45-degree rectangles with every vertex on a cell centre, so each edge
  passes through a centre at every step: windowed `extract()` vs whole-DEM `extract()` 0 differ;
  shipped `fly_dem_read()` vs `extract(cr)` 0 differ, on both grids.
- **Q3, tiny frames with edges on centres.** 1,500 frames per grid, sides 0.1 to 1.5 cells, edges
  placed on a centre, ending on a centre, or off it (bundled, lon/lat, a 100 m integer grid):
  `fly_dem_sample()` against the oracle, `elev`, `covered`, `spread` identical on all 4,500.
- **Q4, restore the first window.** `win <- cr` in `fly_dem_read()` (rasterize onto the crop
  itself), test file run with `test_file(package = "fly", load_package = "none")`: "edges on cell
  centres match extract() on a non-integer and a lon/lat grid" goes red (1 failed); every other
  test green. So the test reaches the defect it was written for.
- **Q5, which edge triggers the edge-on-centre difference.** The test's own generator
  (`dem_read_on_centres()` shape: each edge at `origin + (i + {0, 0.25, 0.5}) * res`), 1,500
  frames per grid, frames with at least one rasterize cell only:

  | offsets drawn from | grid | rasterize(crop) ≠ extract(crop) | extract(crop) ≠ extract(whole DEM) | shipped ≠ extract(crop) |
  |---|---|---|---|---|
  | {0.5} (every edge on a centre row/column) | bundled / lon/lat | 0 / 0 | 0 / 0 | 0 / 0 |
  | {0} (every edge on a cell boundary) | bundled / lon/lat | 0 / 0 | 0 / 0 | 0 / 0 |
  | {0.25}, {0.25, 0.75} | bundled / lon/lat | 0 / 0 | 0 / 0 | 0 / 0 |
  | {0, 0.5} | bundled / lon/lat | 24 / 19 | 28 / 26 | 0 / 0 |
  | {0, 0.25, 0.5} (the test's and findings.md's) | bundled / lon/lat | 7 / 8 | 7 / 9 | 0 / 0 |

  In the {0, 0.25, 0.5} sweep, 1,200 (bundled) and 1,197 (lon/lat) of 1,500 frames have any edge
  on a centre. Moving one edge by 0.1 cell on each differing frame (seeds 99 and 98): on the
  bundled grid every one of 11 stops differing when an **x** edge (a column) moves, 9 of 11 are
  unaffected by moving either y edge, and the necessary edge is the one at offset 0, a cell
  boundary; on the lon/lat grid all 10 stop differing when a **y** edge at offset 0 moves (8 of
  10), or none single-handedly (2 of 10).
- **Q6, why `extract(fun = mean)` differs from `mean()`.** 20 rotated frames, 500 to 6,900 m
  half-side, on case (a)'s synthetic DEM: `extract(cr, v, fun = mean, na.rm = TRUE)` equals
  `sum(x) / length(x)` on 20 of 20 and equals a plain double loop over `x` in cell order on 20 of
  20 (in reverse order on 4 of 20); it equals `mean(x)` on 1 of 20, difference -2.46e-11 to
  2.50e-11.
- **Q7, `cells()` and `extract()` internals.** `getMethod("extract", c("SpatRaster",
  "SpatVector"))` calls `x@pntr$extractVectorFlat()`; `getMethod("cells", …)` calls
  `x@pntr$vectCells()`. Two C++ entry points; nothing recorded measures whether they share a
  cell finder.
- **Q8, the generator's edges.** `dem_read_frames()` with the test's three grids and seed 2,
  classed by which DEM extent edges each frame's bbox crosses: E 12/8/13, NW corner 14/14/15,
  NE 1/3/1, SE 2/4/1, W alone 1/1/0, none 30/30/30. No frame crosses the south edge alone, the
  north edge alone, or the SW corner.
- Copies of changed facts, by `grep -rn` over `*.R`, `*.md`, `*.Rmd`, `*.Rd` outside `planning/`
  and `.git/` for the figures and for "never what is counted", "covers at least one cell centre",
  "no cell centre", "diverge", "only where".

The code change is clean. `fly_dem_read()`, `fly_dem_centres()` and the template branch matched
`extract(crop)` (and the oracle) on every probe above: 18,000 frames of Q5, 2,000 of Q2, 4,500 of
Q3. Every finding below is prose, one is a test-fixture premise.

## Findings

- **[severity: fragile]** The edge-on-centre exception added by 51be5c0 names the wrong ingredient
  and, in four copies, the wrong axis. CLAUDE.md:270-271 ("no frame edge lies exactly on a row of
  cell centres"), CLAUDE.md:276-278 ("frames with an edge exactly on a row of cell centres took
  different cells on 9 of 1,500 on the bundled grid"), R/fly_footprint.R:449 ("frame edges lying
  exactly on a row of cell centres"), inst/notes/terrain-correction.md:97-98 ("a frame edge lying
  exactly on a row of cell centres"). On the bundled grid the differing frames are driven by an x
  edge, a **column**, and the y edges are irrelevant on 9 of 11 (Q5); the lon/lat grid is the one
  driven by rows. The three copies that say "row or column" (R:345, R:393-394, note:163, note:213)
  have the axis right. Separately, and in all copies, an edge on a centre is not what was found to
  trigger it: frames whose every edge lies on a centre row or column differ 0 of 1,498 and 0 of
  1,497; the differences appear only where a frame has edges on centres **and** on cell boundaries
  ({0, 0.5}: 28 of 1,495 and 26 of 1,492 windowed against whole-DEM), and the edge whose move
  removes the difference is usually the one on a boundary (Q5). As a bound on fly#59's parity the
  written condition is conservative (every measured difference has an edge on a centre), so no
  parity claim is falsified; but "Over 1,500 frames per grid drawn with an edge exactly on a row or
  column of cell centres" (R:344-345, note:212-213, test:264 "such frames") describes a sweep in
  which about 300 of each 1,500 have no edge on a centre, and test:243's helper comment ("frames
  whose edges sit on rows and columns of cell centres") describes the fixture by the property that,
  built literally (offset 0.5 only), reaches the failure 0 times. The offset-0 draws are the
  load-bearing part of `dem_read_on_centres()` and nothing says so.
  - **Rule:** code-check.md "A fixture that cannot reach the failure mode"

- **[severity: fragile]** R/fly_footprint.R:406 ("`fun = mean` sums in a different order") and
  inst/notes/terrain-correction.md:209 ("sums in a different order"): a cause with no measurement,
  kept through 51be5c0's rewrite of both sentences, and Q6 contradicts it. `extract(fun = mean)`
  equals `sum(x) / n` and a plain double accumulation in cell order on 20 of 20 frames, so it sums
  in extract()'s own order; what differs is R's `mean()`, which makes a second, correcting pass
  over the data (equal on 1 of 20). On this aarch64 build long double is 8 bytes, so it is not a
  wider accumulator either. Same class, smaller: note:208, "`terra::cells()` costs what `extract()`
  costs, since it is the same cell finding": the cost was measured (0.119 s against 0.126 s,
  findings.md), the "since" was not, and the two call different C++ entry points (Q7). Drop the
  causes, as 51be5c0 did for the float origin, or replace them with what Q6 measured.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies"

- **[severity: fragile]** 51be5c0 amended R/fly_footprint.R:449 ("Apart from frame edges lying
  exactly on a row of cell centres (fly#113), the read diverges only where extract() abandons the
  centre rule") but not that sentence's twins, which still say "only": inst/notes/terrain-correction.md:125-127
  ("The read can only diverge where `extract()` abandons the centre rule … which fires when the
  frame's overlap with the DEM covers no cell centre at all"), tests/testthat/test-fly_footprint.R:717-719
  ("The read diverges only where extract() abandons the centre rule"), CLAUDE.md:717-718 (Gotchas,
  "what triggers it is the frame's *overlap with the DEM* covering no cell centre") and
  inst/notes/terrain-correction.md:1919 (the test-shape table: "Divergence needs `extract()`'s
  touched…"). Round 3 listed R:447-449 among the stale copies and the fix amended exactly the
  listed ones. Either the amendment applies to the near-snapped read these sentences describe
  (it was measured only on the snapped-out crop, Q5 / findings.md) and the twins are stale, or it
  does not and R:449 overreaches; the branch should say one thing in all five places. NEWS.md:185
  is a past release note and stays.
  - **Rule:** code-check.md "Written data outlives the fix"

- **[severity: fragile]** Test comments claiming geometry the fixtures do not draw.
  tests/testthat/test-fly_footprint_dem_read.R:72, `dem_read_frames()` draws "frames straddling
  each edge and corner": on the three grids it draws the east edge and the north-west corner, a
  few NE and SE corners, and never the south or north edge alone or the SW corner (Q8); kind 2
  always offsets x over the west edge and y over the north edge together. test:139, "on each edge
  and both ways round a corner": the frames are east, west, north, one SE corner series and
  sub-cell; no south edge. test:310, "so it does cover a row of centres": the frames overlap the
  east edge by 0.55 to 0.95 cells, so they cover a **column** of centres. Today the suite still
  reaches the south side elsewhere only through corner frames; the comments are what a reader
  would trust when trimming the generator.
  - **Rule:** code-check.md "A fixture that cannot reach the failure mode"

## Mechanism

Round 3's mechanism holds and 51be5c0 fixed most of what it named: causes were cut, the disk case
was timed, quantifiers narrowed. What is left is the same shape one step removed. A sentence the
fix kept (`fun = mean` "sums in a different order", `cells()` "since it is the same cell finding")
was left standing because the round-3 table checked its figure, not its "since". And the
exception the fix added was written from the sweep's description ("edges on centres") rather
than from what separates the differing frames from the rest, which no producer had measured, so
the axis came out as "row" where the quoted grid's frames turn on columns, and the necessary
offset-0 edges went unnamed. The fix also amended the copies of fly#59's "only" that round 3
listed, not the copies that exist.

## Enumeration

Every claim-bearing sentence the branch wrote or changed (figure, quantifier, comparison, cause),
plus each copy elsewhere of a fact it changed. "findings.md" is planning/active/findings.md.

| file:line | claim | producer | verdict |
|---|---|---|---|
| NEWS.md:3 | about ten times faster on large frames | findings.md 16:58Z: 9.1x (dem_sample), 11.4x (in memory), 9.2x (disk) | supported |
| NEWS.md:3 | with identical output | test parity sweeps; script `identical()` on (a), (a) disk, (b), (c); Q2-Q3, Q5 | supported (swept shapes) |
| NEWS.md:3 | cells now come from rasterize() rather than two extract() calls | code; extract kept as fallback | supported |
| NEWS.md:3 | 19 frames at 1:60,000 over a 30 m DEM: about 1 s where about 10 s, in memory or GeoTIFF on disk | findings.md 16:58Z: 10.33/0.91, 10.36/1.13 | supported |
| NEWS.md:3 | over /vsicurl/ only the 20 smaller bundled frames were timed | script (c) | supported |
| NEWS.md:3 | the network set the time; two runs disagreed | findings.md 10.16/8.19, 13.09/16.29; same frames local 2.12/0.73 | supported |
| NEWS.md:3 | a test holds every elevation, spread and coverage byte for byte | expect_identical on fly_dem_sample's list | supported (over the test's frames) |
| NEWS.md:3 | fly_georef() sizes through fly_footprint() before it warps, same saving | round 3: R/fly_georef.R passes `dem` | supported (for a `dem` caller) |
| NEWS.md:3 | the script produces the timings; edge cases in the note | script prints timings and identical() only | supported |
| CLAUDE.md:270-271 (fly#59 copy, amended) | parity wherever a centre is covered and no edge lies on a row of centres | Q5: bundled grid differences turn on columns; all-centre frames 0 differ | wrong axis; conservative as a bound (finding 1) |
| CLAUDE.md:273-274 | held byte for byte to the extract() code | Q1; tests | supported |
| CLAUDE.md:274-275 | 19 frames, about 10 s to about 1 s, in memory or on disk | findings.md 16:58Z | supported |
| CLAUDE.md:275-276 | values rasterized onto the crop re-cropped to the polygon's extent, chosen by measurement | R:361; findings.md table | supported |
| CLAUDE.md:276-278 | onto the crop, frames with an edge on a row of centres differed on 9 of 1,500 on the bundled grid | count: findings.md; axis: Q5 (columns on that grid) | wrong axis (finding 1) |
| CLAUDE.md:278 | the cause was not established | findings.md | supported |
| CLAUDE.md:278-279 | a polygon covering no centre still goes to extract() | code R:358-366 | supported |
| CLAUDE.md:279 | keeps the old function verbatim as its oracle | Q1 | supported |
| CLAUDE.md:717-718 (fly#59 copy) | what triggers divergence is overlap covering no cell centre | not amended; R:449 amended | stale or inconsistent (finding 3) |
| note:96-98 (fly#59 copy, amended) | window alters what is read and not what is counted; exception: edge on a row of centres | Q5 | wrong axis / incomplete ingredient (finding 1) |
| note:125-127 (fly#59 copy) | the read can only diverge where extract's fallback fires | not amended | stale or inconsistent (finding 3) |
| note:162-164 (fly#59 copy, amended) | parity holds where a centre is covered and no edge lies on a row or column of centres | Q5: no difference without a centre edge | supported (conservative bound) |
| note:182 | windowing fixed the read but not the counting | issue profile on windowed 0.24.1 | supported |
| note:183-184 | almost all remaining time was extract() finding cells in C++ | issue 94%; findings.md Rprof | supported |
| note:184-185 | Rprof 97.5% in .External, about 2.5% building the data frame | findings.md:43 | supported |
| note:185-186 | each frame paid this twice | code at 327e34a | supported |
| note:186-187 | rasterize takes cells by centre in extract's order, in a few milliseconds | findings.md 0.003 / 0.0071 s; order test | supported (window deferred to the list) |
| note:189-190 | script reads old code from git at 327e34a, stops unless identical(); versions, date | script; findings.md | supported |
| note:194 | 19 frames, 209,030 to 209,034 cells, in memory: 5.21 / 0.57 s | cells: findings.md 16:38Z (deterministic geometry); times 16:58Z | supported |
| note:195 | fly_footprint in memory, two passes: 10.33 / 0.91 s | findings.md 16:58Z | supported |
| note:196 | from a tiled DEFLATE GeoTIFF on local disk: 10.36 / 1.13 s | findings.md 16:58Z; script asserts !inMemory | supported |
| note:197 | 20 bundled frames on dem.tif: 2.59 / 0.71 s | findings.md 16:58Z | supported |
| note:199 | one run, 16:58Z; same case varies by about 20% run to run | findings.md:121-123; spreads across today's runs 9% (A old) to 42% (A new dem_sample), and findings.md:123's own example is 9% | loose (accepted convention; not a finding) |
| note:201-202 | script runs the remote case, one process each, checks identical() | script (c) | supported (first run predates the RDS check; times unaffected) |
| note:202-205 | 10.16 vs 8.19, then 13.09 vs 16.29; network set the time; large frames not timed | findings.md; script | supported |
| note:208 | cells() costs what extract() costs | findings.md 0.119 vs 0.126 s | supported |
| note:208 | since it is the same cell finding | none; Q7 different C++ entry points | unsupported cause (finding 2) |
| note:209 | fun = mean sums in a different order | Q6: same cell order; mean() differs by its second pass | contradicted (finding 2) |
| note:209-210 | moved the mean by up to 2.4e-11 | findings.md; Q6 2.5e-11 | supported |
| note:210-211 | far below a centimetre of footprint; not byte-identical; numerator needs a count | round 3 P1; code | supported |
| note:212 | rasterizing onto the crop was the first version shipped on the branch | git log (39fc506 changed it) | supported |
| note:212-215 | over 1,500 frames per grid drawn with an edge on a row or column of centres, 9 and 7 differ | counts: findings.md; Q5: ~1,200 of 1,500 have such an edge, and the difference needs offset-0 edges too | denominator overstated (finding 1) |
| note:215 | why the windows differ was not established | findings.md | supported |
| note:216-217 | each matched a whole-DEM extract; the old read departed from fly#59's oracle | findings.md; round 3 P7 | supported |
| note:218-219 | re-cropped window differed on none of the 3,000 | findings.md; Q5 0 of 18,000 | supported |
| note:219-221 | a catalogue frame is very unlikely to put an edge exactly on a centre | reasoning | supported as reasoning |
| note:223-225 | extract takes touched cells or returns its NA row | findings.md G2 | supported |
| note:225-226 | every touched-cells frame was one where rasterize found nothing | findings.md 0 of 3,258; Q3 | supported (over the sweeps) |
| note:226-228 | converse fails: bbox-overlap rotated frame gets the NA row as before | findings.md 34/45/33; test enclose/diagonal | supported |
| note:228-230 | template rasterized as is; count matched on every frame of those sweeps; re-crop errored on 51 of 1,500 | findings.md:86 (edge-on-centre sweeps; 51, 39, 51) | supported ("those sweeps" reads as the fallback sweep; the producer is the edge-on-centre one) |
| note:232-233 | the test holds the parity, not the rates; rates from probes in findings | test file; findings.md | supported |
| note:233-235 | oracle verbatim, expect_identical over the hostile shapes this note lists, edges on centres, order | Q1; note:155-160 list vs test file: all eleven shapes present | supported |
| note:236 | on a long-double platform mean() alone might not see a change of order | reasoning, hedged | supported as reasoning |
| note:1919 (fly#59 copy) | divergence needs extract()'s touched-cells fallback | not amended | stale or inconsistent (finding 3) |
| R:332-335 | rasterize gives centre cells in cell order, extract's rule and order; empty where none covered | tests; Q3 | supported |
| R:339-340 | fly_dem_read returns extract(cr, v)[, 2]'s cells and order | order test; Q2, Q3, Q5 | supported |
| R:342-348 | chosen by measurement; over 1,500 frames per grid with an edge on a row or column of centres, 9 and 7 on the crop, none re-cropped | findings.md; Q5 | counts supported; denominator description overstated (finding 1) |
| R:350-352 | extract only where rasterize finds none; there it takes touched cells or an NA row | code; findings.md G2 | supported |
| R:352-354 | every touched-cells frame is one where rasterize finds nothing, so this changes nothing | findings.md 0 of 3,258; Q3 4,500 | supported (over the sweeps) |
| R:354-356 | overlap test keeps crop() from erroring; such a frame gets NA as before | code; round 1 800 frames | supported |
| R:391-394 (fly#59 copy, amended) | the crop changes what is read and not what is counted, except edges on a row or column of centres | Q5 | supported (conservative) |
| R:401-403 | once windowed, nearly all remaining time was extract finding cells | issue; findings.md | supported |
| R:403-405 | 0.13 s values, 0.17 s count, 211,601 cells, 0.003 s rasterize | findings.md 0.126 / 0.165 (includes `values<-`) / 0.003 | supported |
| R:405 | cells() costs what extract() does | findings.md | supported |
| R:406 | fun = mean sums in a different order | Q6 | contradicted (finding 2) |
| R:406-408 | moved the mean by up to 2.4e-11, so not byte-identical; the count needs a second call | findings.md; code | supported |
| R:408-410 | rasterize(touches = FALSE) takes cells by centre in extract's order | default touches = FALSE in fly_dem_centres; order test; restored defect C | supported |
| R:410-411 | the test holds elev, spread and coverage byte for byte | expect_identical | supported |
| R:411-414 | no-centre polygons go to extract as before | code | supported |
| R:477-479 | re-cropped template: crop() errored on 51 of 1,500 frames of an edge-on-centre sweep | findings.md:86 | supported |
| R:479-481 | as is, its count matched the old extract on every frame, on three grids | findings.md:86 | supported |
| R:449 (fly#59 copy, amended) | apart from edges on a row of centres, the read diverges only at the fallback | Q5 axis; twins not amended | wrong axis (finding 1); inconsistent with twins (finding 3) |
| test:1-6 | faster; each parity test compares with the replaced implementation byte for byte; a tolerance would pass a different cell set | test file; reasoning | supported |
| test:8-10 | ref_dem_sample is 327e34a verbatim, comments left out | Q1 | supported |
| test:48-49 | ring closed by copying the first vertex | code | supported |
| test:60 | synthetic DEM with a hole of NA cells | code | supported |
| test:71-73 | frames straddling each edge and corner | Q8 | overstated (finding 4) |
| test:115-117 | premise checked: partial, full coverage and no-elevation frames drawn; fallback has its own test | assertions match | supported |
| test:136-141 | overlaps under half a cell on each edge and round a corner; every frame reaches the fallback; asserted from centres | frames E, W, N, SE, sub-cell; assertion on centres | "each edge" overstated (finding 4); rest supported |
| test:168-170 | boundary rule; axis-aligned frames on round metres | 3 of 4 axis-aligned, one at 45 degrees | supported loosely |
| test:221-222 | extract reached only through the fallback, which an interior frame never takes | mock count 0 | supported |
| test:243-244 | frames whose edges sit on rows and columns of centres; carry the grid's float origin | construction: offsets {0, 0.25, 0.5}; Q5 | overstated; offset 0 is the necessary part (finding 1) |
| test:262-264 | integer grid did not reach this; 9 and 7 of 1,500 such frames on the crop | findings.md; Q4 test goes red | counts supported; "such frames" (finding 1) |
| test:264-266 | built in the DEM's CRS, reach fly_dem_sample untransformed | round 3 probe | supported |
| test:278-280 | mean/sd see order only through rounding; long double may hide it; NaN and NA both missing | reasoning; code normalises is.na | supported as reasoning |
| test:304-306 | 45-degree square off the NE corner: bbox overlaps, polygon misses, NA row | assertions | supported |
| test:310-311 | overlaps 0.5 to 1 cell deep, so it covers a row of centres | east-edge overlap covers a column | wrong word (finding 4) |
| tests/testthat/test-fly_footprint.R:717-719 (fly#59 copy) | the read diverges only where extract abandons the centre rule | not amended | stale or inconsistent (finding 3) |
| data-raw:3-6 | old: two extracts; new: same cells by centre in the same order, extract only where no centre is covered | code at 327e34a and HEAD; Q5 shipped 0 differ | supported |
| data-raw:6-7 | the script checks byte agreement on everything it timed | stopifnot(identical()) on (a), (a) footprint, (a) disk, (b), (c) | supported |
| data-raw:9-10 | old code read from git at 327e34a (fly 0.24.1), evaluated in the namespace | script; round 3 | supported |
| data-raw:15-17 | (a) 3574 x 3059 at 30 m, the size fly#113 profiled; 19 frames, 60% overlap; dem_sample, then footprint in memory and from disk | issue / findings.md:7; script | supported |
| data-raw:18-20 | (b) bundled frames; (c) one fresh process per implementation so the block cache cannot carry | script | supported |
| data-raw:117-119 | flying height agrees with scale x focal over ground near 1,000 m, so every frame is DEM-sized | runif(500, 1500); assertion `footprint_terrain == "dem_agl"` | supported |
| NEWS.md:185 (fly#59 release note) | parity "wherever" | past release | history, leave |

index, diff and changed files read from file
