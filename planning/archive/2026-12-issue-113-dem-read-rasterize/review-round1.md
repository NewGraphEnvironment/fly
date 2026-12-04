# Code-check round 1 — fly#113 (branch diff against origin/main 327e34a)

## Checklist read

- code-check-python.md: in full (nothing in this diff is Python).
- code-check.md: the prose of every H3 under `## Mechanisms` (A guard that fails toward pass;
  A fixture that cannot reach the failure mode; A proxy is not the property; Verification that
  reads its own output; A guard's scope, escape hatches, and remedies; A fix lands in one of two
  callers that share a harness; Restore the bug and prove the guard fires; A shared working
  tree; A wrapper's exit is not the work; Zero-length, empty, and unset; The probe is broken
  before the world is; Written data outlives the fix; Serialization loses meaning silently; One
  fact derived twice), table rows and evidence blocks skipped. Rules that stand alone,
  Security and Spreadsheets sections not read (none applies).
- code-check-spatial.md, by heading: "terra: `extract()` returns no row for ground beyond the
  raster, and counts cells by centre"; "terra: `align()` defaults to `snap = "near"`, so the
  aligned window need not contain the input"; "`terra::cells(r, lines, touches = FALSE)` gives
  each line's own cells, so a shared cell can belong to both"; "terra integer rasters:
  `rasterize(filename =)` writes the background as 0, and `project()` keeps NoData as data";
  "terra: `mask()` is `touches = TRUE`, so two "clip to the polygon" routines disagree by a cell
  ring". About 95 other headings not read.
- code-check-r.md, by index line only for the headings this diff touches (`system2(stdout = TRUE)`,
  `A function(...) mock hides arguments`, `A data-raw/ script must load the source tree`,
  `local_mocked_bindings` pin in r-packages.md); full sections not opened. About 150 headings not read.
- code-check-shell.md: no heading applies (no shell in the diff); none read.

## Probes run (read-only, scratch worktree removed afterwards)

- Edge-on-centre parity, `fly_dem_sample()` vs the verbatim `ref_dem_sample()`: 1,500 frames
  each on the bundled DEM, the bundled DEM in EPSG:4326, and four synthetic grids with
  non-integer resolutions and origins (projected and 1/1200 degree geographic), seeds unlike the
  test's. 0 mismatches of 9,000.
- Frames entering the DEM by 1e-13 to 1e-1 of a cell, axis-aligned and rotated, on all four
  edges, bundled and lon/lat DEM: 800 frames, 0 mismatches, 0 errors from the re-crop in
  `fly_dem_read()`.
- Restored the first shipped form (rasterize onto `cr` itself) in a scratch worktree: the test
  "edges on cell centres match extract() on a non-integer and a lon/lat grid" goes red (1 failure),
  so that test reaches its defect.

The code change itself is clean. Two findings are in the measurement script and the prose it
backs.

## Findings

- **[severity: fragile]** data-raw/dem_measure-sample_speed.R:78 and :145-147 — the (c) parity
  check between the old and new remote runs is vacuous. Line 78 writes
  `paste(format(sf::st_area(t$result), digits = 15), collapse = ",")`; `format()` pads every area
  to a common width with leading spaces and `units` appends ` [m^2]`, so the line contains
  `"REMOTE old 10.16  8756362.01261622 [m^2], ..."`. Splitting on `" "` at line 145 makes
  field 4 the empty string in both processes (probed: the bundled 20 frames give
  `f[4] == ""`, area in `f[5]`), so `identical(out[[1]][4], out[[2]][4])` at line 147 is
  `identical("", "")` and cannot fail. The printed "areas identical TRUE", the
  `inst/notes/terrain-correction.md` line 188 sentence that the script "stops unless the outputs
  are `identical()`" as it covers the table's `/vsicurl/` row (line 195), and findings.md's
  "C: ... areas identical" therefore have no working producer. Compare the whole vector
  (e.g. `format(as.numeric(area), digits = 15)` with no padding, or `sprintf("%.17g", ...)`, and
  split on a separator the payload cannot contain), and see the guard fail once on a perturbed area.
  - **Rule:** code-check.md "A guard that fails toward pass"

- **[severity: fragile]** inst/notes/terrain-correction.md:192 and :182 — two figures the producers
  do not support as written. (1) "209,031 cells each": `dem_measure-sample_speed.R` prints the count
  for frame 1 only (`cells_a`, "(frame 1)"), and the 19 frames hold 209,030 to 209,034 cells
  (probed: 1, 7, 8, 2, 1 frames at those counts). "each" is a quantifier the script never
  computed; "about 209,000 cells each" or "209,031 in frame 1" is what it supports. (2) "about 2% in
  building the data frame": findings.md, the producer, records ~2.5%. Small, but this note's
  tables are the record the CLAUDE.md bullet and NEWS point to.
  - **Rule:** code-check.md "A guard's scope, escape hatches, and remedies"

index, diff and changed files read from file
