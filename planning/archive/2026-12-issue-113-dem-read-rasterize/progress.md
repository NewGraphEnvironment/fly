# Progress — fly_footprint() with a DEM spends ~94% of its time in two terra::extract() calls per frame (#113)

## Session 2026-12-04

- Plan-mode exploration — phases approved by user
- Created branch `113-fly-footprint-with-a-dem-spends-94-of-it` off origin/main
- Scaffolded PWF baseline from issue #113 with approved phases
- Next: start Phase 1

## Phases 1–3 and review, 2026-12-04

- Phase 1 (parity tests first): a61d8c4. Phase 2 (rasterize read): 119d670, lint 4f743b9. Plan review folded in: 39fc506, which rasterizes onto a re-cropped window and adds edge-on-grid, order and enclosing-frame tests. Phase 3 (timing script and docs): d9d78a3.
- `/code-check branch`: 7 rounds, ended by enumeration (review-verdict.md). Fixes: 8c3bdbf, 82d9f86, db1d54e, 51be5c0, 976ff04, d108fa3, a6db1a1, 30aa974, 527ee5c, 761b57f, 62bf67b.
- Full suite on 527ee5c: FAIL 0, PASS 5837.
- Next: /planning-archive, /gh-pr-push.
