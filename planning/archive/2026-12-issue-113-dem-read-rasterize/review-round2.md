# Code-check round 2 — fly#113 (branch diff against origin/main 327e34a)

## Checklist read

- code-check-python.md: in full (nothing in this diff is Python).
- code-check.md: the prose of every H3 under `## Mechanisms`, all fourteen (table rows and
  evidence blocks skipped). Rules that stand alone, Security, Spreadsheets not read.
- code-check-r.md, full sections: "`system2(stdout = TRUE)` warns on a non-zero exit…"; "A
  `data-raw/` script must load the source tree…"; "`identical()` on two reader results tests the
  reader, not the file"; "A `pkg::` call in a test passes `devtools::test()`…"; "A `function(...)`
  mock hides arguments…"; "`on.exit()` at a script's top level never fires"; "Under `R CMD check`,
  tests run from a temp dir…". About 150 headings not read.
- code-check-spatial.md, full sections: "terra: `extract()` returns no row…"; "terra: `align()`
  defaults to `snap = "near"`…"; "terra integer rasters…"; "`terra::cells(r, lines, touches =
  FALSE)`…"; "`parallel::mclapply()` over a remote raster…". About 100 headings not read.
- code-check-shell.md: no heading applies (no shell in the diff); none read.

## Probes run (read-only)

- Round 1's fix to the remote check (`data-raw/dem_measure-sample_speed.R`, (c)): each child
  writes its whole `fly_footprint()` result to a fresh `tempfile()` RDS, the parent refuses on a
  non-NULL `status` attribute or a missing file, then compares with `identical()`. The file is
  fresh per run, so a stale one cannot stand in; the old/new swap reaches `fly_footprint()` (the
  same mechanism gives 9.69 s against 0.75 s in (a)); `secs` parses from an unpadded
  `sprintf("%.2f")`. Its one unasserted premise, that the DEM route ran, holds today: the 20
  bundled frames on MRDEM-30 over `/vsicurl/` came back 20 `dem_agl`, `dem_coverage` 1. No
  finding on the check itself.
- A file-backed `terra::crop()` comes back in memory (`inMemory()` TRUE, `sources()` ""), so
  `fly_dem_read()`'s re-crop and `values()` read no more from a remote source than the old
  extract did.
- Edge-on-centre parity with a seed unlike the test's (99), 1,500 frames each on `dem.tif` and on
  it in EPSG:4326: the shipped `fly_dem_read()` matched `extract()` on 3,000 of 3,000. Rasterizing
  onto the crop itself differed on 11 and 4, in both directions (from 80 cells fewer to 53 more).
  The prose says only that it "can take a cell extract() leaves out". That is true, so not a finding.
- Bundled frame sizes on `dem.tif`: 8,115 cells (1:12,000) and 56,561 (1:31,680), against
  209,030 to 209,034 in case (a).

## Findings

- **[severity: fragile]** NEWS.md:3 ("Over `/vsicurl/` the network sets the time, and the change is
  lost in its variation") and inst/notes/terrain-correction.md:332-333 ("The gain is where the DEM
  is local and the frames are large, since that is where extract()'s cost grew with frame area").
  The producer, run (c), measured only the 20 bundled frames over `/vsicurl/`. Those frames are
  8,115 to 56,561 cells, a quarter of case (a)'s area at most, and on a local DEM their whole saving
  is 1.39 s (2.12 s to 0.73 s, case (b)). That is smaller than the 2.9 s the old code alone moved
  between the two remote runs (10.16 s, then 13.09 s). Large frames over `/vsicurl/` were never
  run. Both reads work on the crop, which terra holds in memory (probed above), so the CPU saving
  should not depend on where the DEM lives. Case (a) saved 8.94 s on 19 large frames, which is more
  than the remote spread, so a remote caller with large frames would plausibly see the gain. The
  NEWS sentence states the remote result for every `/vsicurl/` use, and the note sentence makes it
  a rule ("the gain is where the DEM is local") on a sample whose frames all share one value of
  the variable that matters. The causal "since that is where extract()'s cost grew with frame
  area" also has no producer: no timing at more than one frame size on the same DEM is recorded in
  findings.md or the script, and cases (a) and (b) differ in both DEM and frame size. Narrow both
  sentences to what was run (the 20 bundled frames, up to about 57,000 cells, over `/vsicurl/`), or
  run (c) on the case (a) frames.
  - **Rule:** code-check.md "A fixture that cannot reach the failure mode"

index, diff and changed files read from file
