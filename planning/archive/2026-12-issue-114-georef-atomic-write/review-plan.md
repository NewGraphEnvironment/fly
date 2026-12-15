# Plan review for #114 (Plan agent, 2026-12-05, run in the background beside Phase 1)

Blockers raised: 1
Owner forks: 0

Each finding was probed against the landed code (commits 8dfc74c, c5c4768) before acting.

| finding | verdict |
|---|---|
| B1 `on.exit(unlink(tmp_out))` without `add = TRUE` cancels the mask and VRT cleanup | Already right in c5c4768 (`add = TRUE`). The plan's wording was loose. No change |
| G1 `sf::gdal_utils()` raises on failure and never returns FALSE | Confirmed by printing its body (`if (ret) stop(...)`). The code does not branch on the return value. The size check on the temp file is a sanity check, and the docs do not claim it catches truncation. No change |
| G2 there is no bundled image, so tests need synthetic frames | Already done: the tests write terra rasters and use `skip_if_no_terra()`. No change |
| G3 the `sf::gdal_utils` mock must pass other calls through | Already done: `real <- sf::gdal_utils`, and only `"warp"` is intercepted |
| G4 base `file.rename` cannot be mocked | Already done: `fly_rename_into()` wrapper |
| G5 a `.aux.xml` sidecar beside the temp file would be orphaned; `list.files()` hides dotfiles | Accepted: the sidecar is added to the `unlink`. The tests' `partials()` already uses `all.files = TRUE` |
| A1 not every test can fail on main | Accepted, and recorded in findings.md: five of six fail; the leftover-file test guards the design |
| A2 / S1 CI cannot exercise the delete-then-rename fallback; `file.rename` already replaces the target, and the fallback destroys the previous good output when the second rename fails | Accepted: the fallback is removed, and the rename is checked only. On failure `out_file` keeps whatever it held, and the frame reports FALSE with a warning |
| S2 the `overwrite = TRUE` grid claim | Measured in Phase 1 (findings.md): confirmed |
| S3 file mode is unchanged | Agreed. No change |
| S4 the source can be a `.tif` in `dest_dir`, so `out_file == src` | Noted in findings.md. Out of scope |
| SC1 `fly_mask_one()` copies across filesystems | Confirmed at R/fly_mask.R (`file.copy` fallback after `file.rename` from tempdir). Filed as #119 |
| SC2 the `overwrite = FALSE` shortcut has no size check | Declined: it would not catch a zero-filled file, which is the defect here |
| O1 create the temp file right before the warp | Already the case in c5c4768 |
