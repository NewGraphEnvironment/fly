# Code-check round 5 — fly#113 (branch diff against origin/main 327e34a, HEAD 30aa974)

## Checklist read

- code-check-python.md: in full (nothing in this diff is Python).
- code-check.md: under `## Mechanisms`, "A fixture that cannot reach the failure mode" and "Restore
  the bug and prove the guard fires" in full; the other twelve H3s by their opening paragraphs
  (about the first twelve prose lines each; table rows and evidence blocks skipped). Rules that
  stand alone, Security, Spreadsheets not read (none applies).
- code-check-r.md: by heading; full sections re-read for "A `pkg::` call in a test passes
  `devtools::test()` and fails `R CMD check` if `pkg` is undeclared" (checked against DESCRIPTION:
  terra, withr, testthat >= 3.2.0 present) and "`local_mocked_bindings(.package = )` needs testthat
  >= 3.2.0" (r-packages.md). The other headings were read in round 4 and nothing in
  `git diff 51be5c0..HEAD` touches code; not re-read (about 134).
- code-check-spatial.md: "terra: `extract()` returns no row for ground beyond the raster, and counts
  cells by centre"; "terra: `align()` defaults to `snap = "near"`…" (re-read for the near-snap
  copies). About 99 not read.
- code-check-shell.md: no heading applies (no shell in the diff); none read.

## Probes run (read-only except one defect restoration, in a detached worktree at HEAD, removed)

terra 1.9.46, GDAL 3.8.5. Scripts in the session scratchpad, not committed. `rc` = rasterize onto
the old crop `cr` itself (the restored first version); `ex` = `extract(cr, v)[, 2]`; `whole` =
`extract(dem, v)[, 2]`; shipped = `fly_dem_read(cr, v)`. NaN and NA treated alike.

- **P1, the test's own generator** (`dem_read_on_centres()` copied, offsets {0, 0.25, 0.5}):

  | sweep | grid | rc ≠ ex | shipped ≠ ex | ex ≠ whole | rc ≠ ex and rc = whole | differing frames with no edge at offset 0 |
  |---|---|---|---|---|---|---|
  | 1,500, seed 11 | bundled / lon/lat | 8 / 10 | 0 / 0 | 8 / 10 | 8 / 10 | 0 / 0 |
  | **300, seed 21 (the test's own draw)** | bundled / lon/lat | 2 / **0** | 0 / 0 | 2 / 0 | 2 / 0 | 0 / 0 |

  The generator's i/j/wh ranges are the test's; findings.md does not record the ranges its
  seed-11 sweep used, so its 9 / 7 is not expected to reproduce exactly. Same order of size.
- **P2, offsets {0, 0.5}, 400 frames, seed 7:** rc ≠ ex 6 (bundled) / 5 (lon/lat); every one has
  rc = whole and ex ≠ whole; shipped = ex on all 800. So the note's "matched a whole-DEM
  extract()… the old read departed" reproduces in kind, and "the two" reads the same whether it
  means rc against ex or the crop against the re-cropped window (shipped = ex throughout).
- **P3, the bound.** 1,500 frames per grid and offset set, both grids: offsets {0.25, 0.5}, {0.25,
  0.75}, `runif(4)` (no edge on the grid), {0, 0.25} (boundaries, no centres): rc ≠ ex 0, ex ≠
  whole 0, shipped ≠ ex 0 on all 12,000. With P1/P2, no difference anywhere without an edge on a
  cell boundary and one on a centre. The bound "some frames with an edge exactly on the cell grid"
  is true whether "the cell grid" is read as boundaries alone or as boundaries and centres.
- **P4, restore the first version** (`win <- cr` in `fly_dem_read()`, detached worktree at HEAD):
  on the test's own frames (`dem_read_on_centres(d, 300, 21)`), `identical(fly_dem_sample(),
  ref_dem_sample())` is FALSE on the bundled DEM and **TRUE on the lon/lat DEM**.
- **P5, template count on fallback-style draws** (sides 0.03 to 3 cells, edges, corners, interior;
  100 m projected, 120 x 30 m anisotropic, 1/1200 degree geographic, 1,213 / 1,197 / 1,213 frames
  past the extent guard): shipped count ≠ old template extract 0 on all; rasterize-alone count
  ≠ old where it found cells 0. So note:230's "every frame of those sweeps" holds under either
  antecedent.
- **P6, timing one 1:60,000 frame** (synthetic 3574 x 3059 at 30 m, median of 5):
  `extract(cr, v)` 0.13 s, `extract(cr, v, fun = mean)` 0.006 s, `cells(cr, v)` 0.126 s,
  `fly_dem_read(cr, v)` 0.01 s, 211,600 cells. "`extract(fun = mean)` is fast" holds.
- Test file at HEAD (`NOT_CRAN=true`, `test_file(package = "fly", load_package = "source")`):
  0 failed, no error, 0 skipped, 70 passed.
- Copies of changed facts: `grep -rn` over `*.R`, `*.md`, `*.Rd`, `*.Rmd` outside `planning/`
  for "1,500", "9 and 7", "9 and 6", "400 frames", "2.4e-11", "about 10 s", "ten times", "16:58",
  "0.12 s", "211,601", "cell grid", "row of cell centres", "row or column", "on centres",
  "edge-on-centre". No copy left saying "row of cell centres" or "row or column"; every
  "cell grid" copy is listed in the table.

The code is unchanged since round 4, which found it clean; P1-P3 add 15,400 frames with shipped =
`extract(cr)` on every one. One finding, on the test.

## Findings

- **[severity: fragile]** tests/testthat/test-fly_footprint_dem_read.R:273-277 — the lon/lat half of
  "edges on cell centres match extract() on a non-integer and a lon/lat grid" cannot reach the
  defect it was written for. With the first version restored (`win <- cr`), the test's own 300
  lon/lat frames at seed 21 still come out `identical()` to the oracle (P4); on those frames
  rasterize onto the crop differs from `extract()` 0 times (P1). Only the bundled half goes red,
  which is why round 4's Q4 saw exactly one failure from a two-iteration loop. At the rate the
  sweeps measured (7 to 10 of 1,500), 300 frames expect about 1.5 to 2 differing frames, so a zero
  draw is roughly a one-in-five outcome, and seed 21 drew it. The comment above the loop
  (test:265-268) cites the lon/lat rate, the test name says "and a lon/lat grid", and
  inst/notes/terrain-correction.md:235-236 lists "edges on the cell grid of the non-integer and
  lon/lat grids" among what the test holds. The comparison runs, but a change that broke edge
  parity only in lon/lat would pass. Remedy: draw enough lon/lat frames, or choose the seed, so
  that the defect is reached, and assert that premise in the test (for example, that rasterize
  onto `cr` differs from `extract(cr)` on at least one frame per grid), as the fallback test does
  for its own premise.
  - **Rule:** code-check.md "A fixture that cannot reach the failure mode"

## Mechanism

Round 4's fixes landed. Every sentence `git diff 51be5c0..HEAD` changed now has a producer and a
supported verdict, and the bound holds under P3. The one defect left is not in that diff's
prose. It is the class the prose rounds kept circling, a fixture described by what it draws
rather than by what it reaches. Round 4 restored the defect and saw the test go red, but it
counted failures and did not ask which grid failed. A loop over two grids with one red iteration
proves only the grid that went red.

## Enumeration

"findings.md" is planning/active/findings.md. Rows marked **(r5)** are sentences
`git diff 51be5c0..HEAD` wrote or changed.

| file:line | claim | producer | verdict |
|---|---|---|---|
| NEWS.md:3 | about ten times faster on large frames | findings.md 16:58Z: 9.1x, 11.4x, 9.2x | supported |
| NEWS.md:3 | with identical output | script `identical()` on every case; test parity; P1-P3 shipped = ex | supported (swept shapes) |
| NEWS.md:3 | cells come from rasterize() rather than two extract() calls per frame | code R:357-368, R:480-484 | supported |
| NEWS.md:3 | 19 frames at 1:60,000 over a 30 m DEM: about 1 s where about 10 s, in memory or on disk | findings.md 16:58Z: 10.33/0.91, 10.36/1.13 | supported |
| NEWS.md:3 | over /vsicurl/ only the 20 bundled frames were timed; network set the time; two runs disagreed | findings.md 10.16/8.19, 13.09/16.29 | supported |
| NEWS.md:3 | a test holds every elevation, spread and coverage byte for byte | `expect_identical` on fly_dem_sample's list | supported (over the test's frames) |
| NEWS.md:3 | fly_georef() sizes through fly_footprint() before it warps, same saving | round 3 (R/fly_georef.R passes `dem`) | supported (for a `dem` caller) |
| NEWS.md:3 | the script produces the timings; edge cases in the note | script; note subsection | supported |
| CLAUDE.md:268-271 (fly#59 copy) **(r5)** | identical elev/covered wherever a centre is covered and no edge is exactly on the cell grid | P1-P3: no difference without a grid edge (15,400 + 12,000 frames); round 4 Q2-Q3 | supported (conservative bound) |
| CLAUDE.md:273-274 | held byte for byte to the extract() code | round 4 Q1 (oracle verbatim); tests | supported |
| CLAUDE.md:274-275 | 19 frames, about 10 s to about 1 s, in memory or on disk | findings.md 16:58Z | supported |
| CLAUDE.md:275-276 | values rasterized onto the crop re-cropped to the polygon's extent, chosen by measurement | R:361; findings.md table | supported |
| CLAUDE.md:276-278 **(r5)** | onto the crop itself, axis-aligned frames with edges on the cell grid took different cells on 9 of 1,500 on the bundled grid | count: findings.md seed 11; P1 8 of 1,500 with the test's generator | supported. Loose: the note and R:344-346 say edges were also at quarter-cells; about 1 in 81 draws has no edge on the grid. Not material |
| CLAUDE.md:278 | the cause was not established | findings.md | supported; agrees with note:215-216 |
| CLAUDE.md:278-279 | a polygon covering no centre still goes to extract() | code R:363-367 | supported |
| CLAUDE.md:279-280 | keeps the old function verbatim as its oracle | round 4 Q1; test:8-46 | supported |
| CLAUDE.md:717-718 (Gotchas, fly#59) | what triggers divergence is overlap covering no cell centre | fly#59; left as measured (accepted convention) | out of scope, consistent with the four other copies |
| note:95-98 (fly#59 copy) **(r5)** | the window alters what is read, not what is counted; fly#113 found an exception on some frames with an edge exactly on the cell grid | findings.md 400-frame sweep (ex ≠ whole on the differing frames); P1, P2 | supported (bound) |
| note:122-127 (fly#59 copy) | read can only diverge where the touched-cells fallback fires | fly#59; near-snap read, not the snapped-out crop | left as measured (accepted convention) |
| note:162-164 (fly#59 copy) **(r5)** | parity holds where a centre is covered and no edge is exactly on the cell grid | P3: 0 of 12,000 without a grid edge; P1/P2 | supported (conservative bound) |
| note:182-184 | windowing fixed the read but not the counting; almost all remaining time was extract finding cells in C++ | issue profile 94%; findings.md Rprof; P6 (extract 0.13 s, rasterize read 0.01 s on the same cells) | supported |
| note:184-185 | Rprof 97.5% in .External, about 2.5% building the data frame | findings.md plan-mode Rprof | supported |
| note:185-186 | each frame paid this twice: values on the crop, count on a template of 1s | code at 327e34a (test:28, :35) | supported |
| note:186-187 | rasterize takes cells by centre in extract's order, in a few milliseconds | findings.md 0.003 / 0.0071 s; P6 0.01 s including the value read; order test | supported |
| note:189-190 | script reads old code from git at 327e34a, stops unless identical(); versions, date | script lines 31-45, stopifnot calls | supported |
| note:194-197 | timing table (5.21/0.57, 10.33/0.91, 10.36/1.13, 2.59/0.71; 209,030 to 209,034 cells) | findings.md 16:58Z and 16:38Z | supported |
| note:199 **(r5)** | one run, 16:58Z; the same case varies from run to run | findings.md (9.45, 9.69, 10.33 s across runs) | supported |
| note:201-205 | remote: one process each, identical(); 10.16/8.19 then 13.09/16.29; network set the time; large frames not timed | findings.md; script (c) | supported |
| note:207 | three nearby forms were measured and not used | findings.md plan-mode timings; edge sweeps | supported |
| note:208 **(r5)** | cells() took as long as extract(): 0.12 s against 0.13 s on the same frame | findings.md 0.119 / 0.126 s; P6 0.126 / 0.13 s | supported |
| note:209 **(r5)** | extract(fun = mean) is fast | P6: 0.006 s against 0.13 s for extract | supported |
| note:209 **(r5)** | its means were up to 2.4e-11 away from the old code's | findings.md "up to ~2.4e-11"; round 4 Q6 reached 2.50e-11 on another sample | supported as the maximum of its sample, not a bound. Not material to the sentence's point |
| note:210-211 | far below a centimetre of footprint; not byte-identical; the numerator needs a count | round 3 P1; code | supported |
| note:212 | rasterizing onto the crop was the first version shipped on the branch | git log (39fc506 changed it) | supported |
| note:212-215 **(r5)** | over 1,500 axis-aligned frames per grid, edges at random on boundary, centre or quarter-cell, 9 (bundled) and 7 (lon/lat) differed from extract() | findings.md seed 11 (described as `xmin + (i + {0, 0.25, 0.5}) * res`); P1 8 / 10 | supported |
| note:215-216 | why the crop and the re-cropped window differ was not established | findings.md | supported |
| note:216-218 **(r5)** | separate 400-frame sweep, edges on a boundary or a centre; the frames where the two differed (9 and 6) all matched a whole-DEM extract(); the old read departed from fly#59's oracle | findings.md seed 7; P2 6 / 5, every one rc = whole and ex ≠ whole | supported. "The two" reads the same either way, since shipped = ex (P2) |
| note:218-220 | values rasterized onto the crop re-cropped to the polygon's extent, snapped out | R:361 | supported |
| note:220 **(r5)** | in the 1,500-frame sweep that differed on none of the 3,000 | findings.md; P1 shipped ≠ ex 0 of 3,000 | supported |
| note:220-222 **(r5)** | a catalogue frame through st_transform() and trigonometry is very unlikely to put an edge exactly on the cell grid | reasoning | supported as reasoning |
| note:224-226 | where rasterize finds none, extract takes touched cells or returns its NA row | findings.md G2 | supported |
| note:226-227 | every touched-cells frame was one where rasterize found nothing | findings.md fallback table (0 in "fallback, cells > 0") | supported (over the sweeps) |
| note:227-229 | converse fails: bbox-overlap rotated frame gets the NA row as before | findings.md 34/45/33; test:308-324 | supported |
| note:229-231 | template rasterized as is; count matched on every frame of those sweeps; re-crop errored on 51 of 1,500 | findings.md template paragraph (51, 39, 51); P5 0 mismatches on fallback-style draws | supported under either antecedent |
| note:233-234 | the test holds the parity, not the rates; rates from probes in planning findings | test file; findings.md | supported |
| note:234-237 **(r5)** | oracle verbatim; expect_identical over the hostile shapes this note lists, plus edges on the cell grid of the non-integer and lon/lat grids, and order | test file; round 4 Q1; P4 | compares, but the lon/lat half cannot fail against the restored defect (finding) |
| note:238 | on a long-double platform mean() alone might not see a change of order | reasoning, hedged | supported as reasoning |
| R:332-334 | rasterize gives centre cells in cell order, extract's rule and order where a centre is covered; empty where none | tests; P1-P3 | supported for the windows it is called on |
| R:339-340 | fly_dem_read returns extract(cr, v)[, 2]'s cells and order | order test; P1-P3 shipped = ex on 27,400 frames | supported |
| R:342-348 **(r5)** | chosen by measurement; over 1,500 axis-aligned frames per grid, edges on boundary, centre or quarter-cell, 9 and 7 differed on the crop and none re-cropped | findings.md seed 11; P1 | supported; agrees with note:212-215 |
| R:350-356 | extract only where rasterize finds none; touched cells or NA row; changes nothing; overlap test keeps crop() from erroring | code; findings.md G2; round 1 | supported |
| R:388-395 (fly#59 copy) **(r5)** | the crop changes what is read and not what is counted, except on some frames with an edge exactly on the cell grid | P1-P3; findings.md 400-frame sweep | supported (bound); agrees with note:97-98 and CLAUDE.md:270-271 |
| R:402-405 | once windowed, nearly all remaining time was extract finding cells; 0.13 s values, 0.17 s count (with `values<-`), 211,601 cells, 0.003 s rasterize | findings.md plan-mode; P6 | supported |
| R:405 | cells() costs what extract() does | findings.md 0.119 / 0.126; P6 | supported |
| R:406-407 **(r5)** | fun = mean returned means up to 2.4e-11 away from the old code's, so not byte-identical; the count needs a second call | findings.md; code | supported (sample maximum, as note:209) |
| R:408-409 **(r5)** | rasterize(touches = FALSE) takes a cell by its centre, as extract() does, in extract's order | default `touches = FALSE` in fly_dem_centres; order test; round 2 restored defect C | supported |
| R:410-411 **(r5)** | the test holds elev, spread and coverage byte for byte | expect_identical | supported |
| R:411-413 **(r5)** | a polygon covering no centre goes to extract() as before; see fly_dem_read() | code | supported |
| R:444-453 (fly#59 copy, reverted) **(r5)** | the read diverges only where extract() abandons the centre rule | fly#59's near-snap measurement; left as measured (accepted convention) | consistent with its four copies |
| R:475-479 | template rasterized as is; re-cropped, crop() errored on 51 of 1,500 frames of an edge-on-centre sweep that drew every fifth frame under a cell across; as is, matched the old extract on every frame, on three grids | findings.md template paragraph | supported. Loose label: "edge-on-centre sweep" names a property, not how the sweep drew; the count and the grids are right |
| test:1-6 | faster; parity compares with the replaced implementation byte for byte; a tolerance would pass a different cell set | test file; reasoning | supported |
| test:8-10 | ref_dem_sample is 327e34a verbatim, comments left out | round 4 Q1 | supported |
| test:48-49 | rectangle turned b degrees, ring closed by copying the first vertex | code test:50-58 | supported |
| test:60 | synthetic DEM with a hole of NA cells | code test:61-69 | supported |
| test:71-74 **(r5)** | interior frames, frames over the east edge and over the north-west corner, slivers, frames under a cell across, frames off the DEM | code kinds 0-3 (test:81-96); round 4 Q8 | supported (describes how kinds draw; a few NE/SE corners also arise) |
| test:84 | an interior frame must fit | cap at 0.3 of the extent | supported |
| test:117-119 | premise checked: partial, full and no-elevation frames drawn; fallback has its own test | assertions test:128-130 | supported |
| test:137-142 **(r5)** | overlap depths under half a cell on the east, west and north edges and the SE corner, plus frames under a cell across inside the DEM; every frame reaches the fallback; asserted from the centres | frames test:150-154 (d = 5 to 45 m on 100 m cells; sub-cell 2.5-22.5 by 1.7-15 m at (300, 700)); assertion test:160 | supported |
| test:163 | the fallback returned something, which a frame missing the DEM would not | assertion test:164 | supported |
| test:170-172 | boundary rule; axis-aligned frames on round metres | three axis-aligned, one at 45 degrees (test:183) | supported loosely (unchanged since round 4) |
| test:215 | extract()[, 2] read the first layer; so must the replacement | `subset(win, 1)` R:364; round 2 restored defect D | supported |
| test:223-224 | extract reached only through the fallback, which an interior frame never takes | mock count 0 | supported |
| test:245-247 **(r5)** | axis-aligned frames, each edge at random on a boundary, centre or quarter-cell; edges all on centres did not reach the difference; the mix of boundaries and centres did | code test:255-257; findings.md "What triggers" (off 0.5: 0 / 0; off 0 or 0.5: 28 / 21); P3 ({0, 0.25}: 0) | supported |
| test:263 (test name) | edges on cell centres match extract() … and a lon/lat grid | P4 | the lon/lat half cannot fail (finding) |
| test:265-268 **(r5)** | integer grid did not reach this; on bundled and lon/lat, rasterize onto the crop differed on 9 and 7 of 1,500 frames drawn this way | findings.md seed 11; P1 8 / 10 with this generator | counts supported; the test's own lon/lat draw holds none of them (finding) |
| test:269-270 | frames built in the DEM's own CRS reach fly_dem_sample() untransformed | round 3 probe | supported |
| test:282-284 | mean() and sd() see order only through rounding; long double may hide it; NaN and NA both missing | reasoning; code test:296-297 | supported as reasoning |
| test:308-309 | 45-degree square off the NE corner: bbox overlaps, polygon misses, NA row | assertions test:320-324 | supported |
| test:314-315 **(r5)** | overlaps 0.5 to 1 cell deep, so it covers a column of centres | frames test:316-318 (0.55 to 0.95 cells over the east edge, 900 m tall); assertion test:325 | supported |
| tests/testthat/test-fly_footprint.R:717-719 (fly#59 copy) | the read diverges only where extract abandons the centre rule | fly#59 | left as measured (accepted convention) |
| data-raw:3-6 | old: two extracts, values on the crop and count on a template of 1s; new: same cells by centre in the same order; extract kept only where no centre is covered | code at 327e34a and HEAD; P1-P3 | supported |
| data-raw:7-8 | times old and new and checks byte agreement on everything it timed; writes nothing | stopifnot(identical()) on (a), (a) footprint, (a) disk, (b), (c); temp files only | supported |
| data-raw:10-11 | old code read from git at 327e34a (fly 0.24.1), evaluated in the namespace | script lines 31-45 | supported |
| data-raw:16-22 | (a) 3574 x 3059 at 30 m, the size fly#113 profiled; 19 frames at 60% overlap; dem_sample, then footprint in memory and from disk; (b) bundled; (c) one fresh process each so the block cache cannot carry | findings.md "What we saw"; script | supported |
| NEWS.md:185 (fly#59 release note) | parity "wherever" | past release | history, leave |

Agreement between the three surfaces. The edge-on-grid condition says the same thing in all five
places it appears (CLAUDE.md:270-271, note:97-98, note:162-164, R:393-394, and as the sweep's cause
in CLAUDE.md:276-278). The 9 / 7 / 1,500 / none-re-cropped figures agree across note:212-220,
R:344-348, test:265-268 and CLAUDE.md:277 (CLAUDE.md quotes only the bundled 9). "Cause not
established" agrees between CLAUDE.md:278 and note:215-216. The 2.4e-11 and cells() figures agree
between R:405-407 and note:208-209. The near-snap "only" sentence is unamended in all five copies.
The only disagreement is in description: CLAUDE.md:277 says "edges on the cell grid" where the note
and R name the quarter-cell draws too. That is loose, not wrong.

index, diff and changed files read from file
