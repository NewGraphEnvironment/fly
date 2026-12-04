# Plan review — #113 (Plan agent, delivered 2026-12-04, after Phases 1–2 had landed)

Findings, then the verdict each got after probing.

| id | class | finding | verdict |
|---|---|---|---|
| B1 | Blocker (of the claim) | Where frame edges lie exactly on cell centres, rasterize onto the crop picked different cells than `extract()`, on non-integer and lon/lat grids | **Reproduced and fixed.** Crop-rasterize differed from the old read on 9 of 1,500 frames (bundled 30.45 m grid) and 7 of 1,500 (bundled DEM in EPSG:4326); every one of those matched a whole-DEM extract. Rasterizing onto a re-crop of the polygon's own extent (`fly_dem_read()`) differed on 0 of 1,500 on both. Adopted |
| G1 | Gap | The boundary test used an integer grid, which cannot reach B1 | **Accepted.** Added a test on the bundled grid and in lon/lat, 300 frames each, with edges on centres. It goes red when the values are rasterized onto the crop itself |
| G2 | Gap | The fallback probe counted extract's NA placeholder row as a touched-cells fallback, so "exactly" overclaims; fallback ⊆ zero rasterize cells | **Accepted.** The code comment now says every touched-cells frame has zero rasterize cells, and that the rest get extract's NA row as before. findings.md corrected. Added a rotated frame whose bbox overlaps the DEM while its polygon does not |
| G3 | Gap | Cell order is pinned only through mean/sd, which long double can mask | **Accepted.** Added a direct values-order test with unique cell values. Reversing the order turns 7 tests red |
| G4 | Gap | Missing shapes: a frame enclosing the DEM; an overlap 0.5–1 cell deep that covers a centre | **Accepted.** Both added |
| O1 | Ordering | Amend the "identical" claim before Phase 3 prose | **Accepted.** Done before any note or NEWS text |
| A1–A5 | Assumption | Value types, NaN vs NA, categorical DEMs, multi-layer, no extra reads or temp files | **Recorded.** A2 is handled in the order test by comparing `is.na()`. A3 (a categorical DEM gives a numeric mean where extract gave NA) is not acted on: no DEM the package documents is categorical |
| A6 | Assumption | No terra version floor | **Not acted on.** Parity is measured against the installed terra on both sides |
| AC1 | Acceptance | "About 40 times" in the test header had no producer | **Accepted.** Figure removed; the header points at the script |
| AC2 | Acceptance | Compare full `fly_footprint()` output, not only `fly_dem_sample()` | **Accepted.** The script now compares `fly_footprint()` with `identical()` on the 19-frame window and on the bundled frames |
| AC3 | Acceptance | The existing mocks still hold | **Confirmed** by the full suite |

One finding was not reproduced: the review reported template-count mismatches on a synthetic 30.45 m grid and in lon/lat. Over 1,500 frames per grid with edges on centres, every fifth one sub-cell, the template count matched the old extract every time. Re-cropping the template, as the values side does, made `crop()` error on 51 of 1,500 frames, so the template is rasterized as it is.
