# Catalogue `media` values recorded on film, and so sized by `negative_size`.
# Digital media are deliberately absent: a sensor's width is not in the centroid
# metadata, so those frames are left unresolved rather than guessed. See fly#30.
#
# The infrared stocks are here because their format was measured, not assumed (fly#89):
# adjacent-frame spacing on 27 of their 32 rolls fits the 9-inch negative and excludes 5 in
# and 70 mm, the 4 rolls with thumbnails match BW/colour film in aspect and collar, and every
# logbook page that writes a format writes 9 x 9 or names an RC 10.
# `test-fly_footprint_infrared.R` holds this list to that measurement.
fly_film_media <- function() {
  c("Film - BW", "Film - Colour", "Film - BW IR", "Film - Colour IR")
}

# Refuse anything that is not one point per frame.
#
# Every function that sizes ground coverage reads centroid positions with
# `sf::st_coordinates()`, which returns one row per feature for POINT and one row
# per *vertex* for everything else. Handed its own output, `fly_footprint()`
# therefore built five geometries per closed rectangle and `st_sf()` recycled the
# attribute frame up to match — 20 frames in, 100 rows out, no warning, and 80 of
# them carrying another photo's attributes (fly#37). Three of the functions that
# call it were quietly wrong rather than merely wrong-sized: `fly_overlap()`
# reported pairs over the corrupted set, and `fly_select()` and
# `fly_filter(method = "footprint")` indexed a 20-row frame with a length-100
# logical. Only `fly_coverage()` errored, and only by accident of how it assigns.
#
# POINT is not a proxy for "one coordinate row per feature", it is exactly
# equivalent to it: sf keeps an ALIGNED NA row for an empty POINT, so n features
# always yield n rows and no separate row-count assertion is needed behind this
# one. (Measured. The empty geometries `fly_footprint()` itself emits are empty
# POLYGONs and are refused on type, so they are not an instance of this — an
# earlier draft of this comment claimed they were.)
#
# An empty POINT is therefore ACCEPTED here and then fails further down with
# `!anyNA(x) is not TRUE`, from `st_polygon()` on the all-NA ring. That is
# pre-existing and deliberately left alone: this guard is about geometry *shape*,
# and refusing the whole batch for one unlocatable frame would contradict the
# per-frame reporting #30 established, where an unsizeable frame gets an empty
# footprint and a `footprint_basis` rather than aborting its neighbours. Tracked
# as fly#47; do not "fix" it by widening this guard.
#
# MULTIPOINT is excluded deliberately, against the suggestion in fly#37: it
# expands one row per constituent point exactly as a POLYGON does, so admitting
# it would reintroduce the bug. This is knowingly *stronger* than the invariant —
# a MULTIPOINT holding one point each would be harmless — because a cardinality
# check would admit a shape nothing downstream expects. Do not relax it to one.
#
# The type test is per *feature* rather than on the sfc's class, because a
# GEOMETRY-typed column can hold a mix and only the per-feature view sees it. An
# XYZ point passes and should — `st_coordinates()` gains a Z column but not a
# row, and only columns 1:2 are ever read.
#
# A `sfc_GEOMETRY` column is refused even when every feature in it is a POINT,
# because nothing downstream can read one. WHERE it fails depends on its
# contents, which is why this is checked here rather than left to surface:
#
#   all-POINT GEOMETRY   st_transform()   -> Not compatible with STRSXP: [type=NULL]
#   mixed GEOMETRY       st_transform()   -> works, then
#                        st_coordinates() -> not implemented for class sfc_GEOMETRY
#
# Neither message names the argument, the function or the package. An earlier
# draft of this comment blamed `st_coordinates()` alone; that is the *second*
# failure and the all-POINT case never reaches it. Both facts were individually
# true and the causal claim joining them was not — do not relax this clause on
# the strength of sf gaining an `st_coordinates.sfc_GEOMETRY` method, because
# `st_transform()` independently requires it.
#
# ORDER MATTERS, and this is the second bug in this clause rather than a style
# point. Checked BEFORE the per-feature test, it also swallowed a GEOMETRY column
# holding polygons, and told that caller to `st_cast(x, "POINT")` — which takes a
# polygon's FIRST VERTEX, not its centroid. Measured on a half-footprint,
# half-centroid column: 20 rows in, 20 rows out, guard then ACCEPTED, and ten
# frames relocated 1,940 m. Following this guard's own advice reintroduced
# exactly the silent corruption it exists to stop. The type test runs first so a
# mixed column is told it "must be points, not POLYGON" instead.
#
# The `nrow()` clause keeps zero-row input legal: `st_sf(geometry = st_sfc())`
# also carries an `sfc_GEOMETRY` column, and an empty query is a documented
# input. `st_coordinates.sfc` returns early on length 0, so it is genuinely
# readable.
#
# An error rather than an `st_centroid()` coercion, because taking the centroid
# of an estimated footprint and re-estimating from it is not a meaningful
# operation; doing it quietly would hide the caller's real mistake. The message
# names the offending types and the one-line fix, because this also guards an
# assumption about the upstream catalogue — `bcdata::collect()` returns POINT
# today, and if that ever changes the error should be ten seconds to resolve
# rather than a wall.
fly_check_points <- function(x, arg) {
  if (!inherits(x, "sf")) {
    stop("`", arg, "` must be an sf object.", call. = FALSE)
  }
  got <- as.character(sf::st_geometry_type(x))
  if (!all(got == "POINT")) {
    # `st_cast(x, "POINT")` is offered ONLY where it provably keeps one row per
    # feature, and this condition is the whole point of the clause rather than
    # defensive noise. The guard tests *shape*, and `st_cast()` always produces
    # the right shape — so recommending it unconditionally hands the caller a
    # remedy that walks straight back through the guard. Measured on the bundled
    # footprints: 20 rows in, `st_cast()`, 100 rows out, guard ACCEPTS, 80
    # duplicated `airp_id`. That is fly#37 verbatim, reproduced by following the
    # message written to prevent it. On a mixed column it instead moves each
    # polygon to its first ring vertex — 1,940 m — with the row count unchanged.
    #
    # The property wanted is PER FEATURE — each feature holds exactly one
    # coordinate — and the coordinate count alone tests it in aggregate, so it is
    # blind to any redistribution that conserves the total. An earlier draft
    # asserted the two were equivalent ("safe exactly when the counts match");
    # they are not, and the counterexample is reachable: a MULTIPOINT column
    # where one frame was digitised twice and one frame has no location recorded
    # sums to n coordinates over n features, so the cast was offered, and taking
    # it shifted every frame's geometry one place against its attributes — 18 of
    # 19 wrong by up to 20.4 km, row count preserved, no duplicated `airp_id`,
    # and the guard ACCEPTED the result. Both ingredients are in this package's
    # own record: MULTIPOINT is what fly#37 proposed admitting, and an empty
    # geometry is fly#47, seen from a GeoPackage round trip.
    #
    # The emptiness clause closes it by construction rather than by enumeration:
    # a non-empty feature contributes at least one coordinate, so "no empties"
    # plus "total equals the feature count" forces exactly one each.
    #
    # `st_coordinates()` throws on a column it cannot read, which is a "no"
    # rather than an error to propagate — we are already on the error path, and
    # every such throw means the cast cannot be reasoned about.
    cast_keeps_rows <- isTRUE(tryCatch(
      nrow(sf::st_coordinates(x)) == nrow(x) &&
        !any(sf::st_is_empty(sf::st_geometry(x))),
      error = function(e) FALSE
    ))
    stop(
      "`", arg, "` must be points, not ",
      paste(unique(got[got != "POINT"]), collapse = "/"),
      ". Ground coverage is estimated *from* a centroid; passing footprints ",
      "back in silently multiplies the rows by the vertex count. If you meant ",
      "to filter footprints against an area, use `sf::st_filter()`.",
      if (cast_keeps_rows) {
        paste0(" If these really are centroids in another form, `sf::st_cast(",
               arg, ", \"POINT\")`.")
      },
      call. = FALSE
    )
  }
  if (nrow(x) > 0 && inherits(sf::st_geometry(x), "sfc_GEOMETRY")) {
    stop(
      "`", arg, "` stores its points in a mixed-geometry (GEOMETRY) column, ",
      "which sf cannot read even though every feature in it is a point. ",
      "Use `sf::st_cast(", arg, ", \"POINT\")`.",
      call. = FALSE
    )
  }
  invisible(x)
}

# Report frames excluded from an operation because they have no footprint.
#
# An empty geometry fails every sf predicate quietly: st_intersects() returns
# FALSE and st_area() returns 0. The arithmetic is right, since an unsized frame
# genuinely covers nothing we can claim — but without this the exclusion is
# invisible, which is how a fifth of a query disappears from a coverage number
# with nothing to show it happened.
fly_warn_unsized <- function(footprints, operation) {
  unsized <- sf::st_is_empty(sf::st_geometry(footprints))
  if (any(unsized)) {
    warning(
      sum(unsized), " of ", length(unsized),
      " frames have no footprint and are excluded from ", operation,
      ". See `footprint_basis`, and `format_size` in ?fly_footprint.",
      call. = FALSE
    )
  }
  invisible(footprints)
}

# Coverage below which a footprint's mean elevation stops being trustworthy.
#
# 0.95 was chosen so the warning would stay quiet on reprojection slivers — a frame near
# a reprojected DEM's margin is routinely a fraction of a percent short through no fault
# of the caller, and a guard that fires on the bundled 99.96% frame stops being read.
# fly#58 measured what it is worth, and it survives for a better reason than it was
# picked for.
#
# 11,520 truncations of 120 real frames, cut from eight directions at eight depths and
# compared against the same frame's full-coverage answer: the WORST linear error over
# every frame at or above 0.95 coverage is 0.794%, and it is still 0.794% at 0.94. It
# first passes 1% at 0.92 (1.221%) and reaches 2.520% by 0.85. One percent of width is
# about two percent of area, which is what `inst/notes/terrain-correction.md` records as
# the cost of the per-corner ray-casting this model defers — so 0.95 is very nearly the
# point at which a truncated frame's worst case stops being smaller than the error
# already accepted in every frame. Below it the cost is real: a median ABSOLUTE error of
# 0.34% at 0.6-0.8 coverage and 1.49% under 0.2, with a maximum of 23.6%.
#
# The threshold is NOT moved down, though the median SIGNED error stays under 0.05% all
# the way to 0.8 — truncation is unbiased in aggregate, which is why the signed median is
# near zero everywhere and is the wrong summary for a caller holding one frame. The
# spread at a fixed coverage is 13 to 52 times, so the median is not what a caller is
# exposed to — and the warning's own remedy, buffering the DEM, is correct at every
# coverage. See `dem_elev_sd`, which is what separates the frames inside a band.
fly_dem_coverage_min <- function() 0.95

# The factor the catalogue's `FLYING_HEIGHT` is too large by on 1,589 film frames (fly#54).
#
# `3.28084^2`: a feet-to-metres conversion applied the wrong way round, so a height already
# in metres was multiplied by 3.28084 where feet should have been divided by it, and then
# read as feet again. Not fitted — it is the only candidate that survives the terrain.
# Dividing by it puts all 1,589 frames between 0.80 and 1.32 of the height their own scale
# implies. Reading the value as plain feet instead leaves them at 3.0 to 4.7 times it, and
# not one of the 1,589 inside the band.
#
# That the band accepts it does not make it the defect on every roll (fly#71). x10 and
# x10.764 are 7.6% apart and both land all 1,589 inside the band, so the terrain cannot
# choose between them. The logbooks can: on five of the six rolls before 2003 whose
# slipped frames a page covers, the crew's height is the catalogue's divided by 10, to 0.9%
# (the sixth is a one-frame typo no factor fits), and the roll-heights that also pass the
# spacing check are carried in `flying_height_rolls.csv`, which is consulted first. Two more
# are settled there by the same roll's adjacent frames (fly#74): `bc5596` 204-211, ten times
# frame 203, and that one-frame typo. What reaches this factor is the 2003-2005 rolls, which
# have no logbook (the 2003 ones carry measured per-frame heights and fit 10.764 better;
# `bcc05001` is undecided), plus the 10 frames of `bc79027` whose spacing rejects its
# logbook, each listed with its reason in `flying_height_rolls_excluded.csv`.
fly_height_slip_factor <- function() 3.28084^2

# How far a frame's height above ground may sit from `scale x focal_length` before the DEM
# route stops trusting `flying_height`.
#
# Measured over MRDEM, not chosen: 99.2% of a random 2,500 of the 1.42 million film frames
# whose reported height is at most twice what their scale implies sit inside this band
# (98.7% of all 1.44 million, weighting in the strata above that), and the 1,589 slipped
# frames land at 0.80-1.32 once repaired against 10.0-15.8 before. The UPPER edge sits in
# the trough between that mass and the next one out, centred on 2.0. That mass is two
# defects that read alike here (fly#72). On some rolls it is a 305 mm lens catalogued as
# 153, which the DEM route would draw at twice its true width and the nominal route gets
# right because it never reads `focal_length`: the logbooks write a 12" lens on 21 sampled
# roll-heights. On others the height and lens are right and `scale` is recorded at half its
# denominator, which the nominal route draws at half width: those roll-heights, settled by
# the logbooks and frame spacing, are carried in `flying_height_rolls.csv` at factor 1.
# Neither reading is safe to apply unwitnessed, so the band stays where it is and the
# table decides per roll. The lower edge is that factor inverted, because the error is a
# ratio either way; it is set by symmetry and not by a trough, since ordinary frames
# simply thin out below 0.8 with no second mass at 0.5.
# See `inst/notes/terrain-correction.md`.
fly_height_ratio_band <- function() c(1 / 1.6, 1.6)

# No survey aircraft flies above this, in metres above sea level.
#
# A backstop, not a discriminator, and the distinction matters: the highest legitimate
# `flying_height` in the catalogue is 14,630 m (1:90000 film) and the highest digital one
# 7,513 m, but slipped roll `bc78065` reads 4,115 m — so no ceiling separates good heights
# from bad. It exists for the frames the ratio check cannot reach, a camera-table digital
# frame having no reported scale worth comparing against, and for those it is judged before
# a DEM window is ever built from the height in question.
fly_flying_height_max <- function() 16000

# Roll-heights whose `flying_height` disagreement was settled by measurement (fly#60).
#
# fly#54 left the lower tail — film frames reading under half the height their scale
# implies — refused, because pooled, x10.764, x10 and x2 each explained a comparable share.
# Per roll they do not: the lower tail is 42 rolls, nearly each carrying one height, and two
# instruments that read none of the disputed fields settle 22 roll-heights — the scanned
# logbooks at `flight_log_url`, whose TRUE HEIGHT column the catalogue transcribed, and the
# spacing between frames adjacent by number, which must imply the ~60% forward overlap the
# flight was designed to. `factor` names the defect: 10 or 100 where digits were dropped (a
# logbook "20.0", thousands of feet, catalogued as 2,000 ft), 1 where the logbook confirms
# the height and the SCALE is the wrong field, and 0.1 where the height is ten times too
# LARGE. That last case is fly#71: rolls flown before 2003 that #54 divides by 10.764. `tail` records
# which side of the band the roll-height came from: `lower`, `upper` (#54's slipped frames), or
# `near_upper` (fly#72) — the r ~ 2 mass, where a factor of 1 is the same `scale_wrong` cause
# reached from above the band, and the only factor named there — or `terrain` (fly#91 for
# infrared, fly#93 for BW and colour), frames in band above sea level and out of it only through
# the ground beneath them, under the same rule and with the same single factor. `height_m` is
# the height used — the logbook's, converted, since the catalogue's rounding survives
# multiplying by the factor.
#
# fly#74 added a third witness where no logbook settles a roll-height: a frame adjacent by
# number on the same roll, lens and scale, itself in band, whose height the catalogue's stands
# in an EXACT relation to (x10, /10, /100 to what storing whole metres of a 0.3048 m/ft
# conversion, rounded or truncated, can move a figure, or one leading digit).
# `witness` says which settled a row; a sibling row ships the sibling's catalogued height,
# names it in `sibling_frame`, and has no `logbook_ft`. A leading-digit row's `factor` is the
# ratio it implies rather than a named slip; only `factor != 1` is read from it here.
#
# Keyed on roll, height, lens and scale together, so the table reaches only the roll-heights
# it was measured on. Every lower-tail roll-height it does not correct, every #54-slipped one
# it does not reach, and every near_upper or terrain one it leaves on nominal scale, is listed
# with its reason in `flying_height_rolls_excluded.csv`: an unlisted roll is unmeasured, not
# clean. The BW/colour near_upper rows come from a 600-frame sample of that stratum, not a
# census; the infrared rows (fly#91) from a census of every IR frame outside the band, and the
# BW/colour terrain rows (fly#93) from a census of every BW/colour frame below the band only
# through the ground.
# Produced by `data-raw/height_calibrate-lower_tail_rolls.R`; see
# `inst/notes/terrain-correction.md`.
fly_height_roll_table <- function() {
  path <- system.file("extdata/flying_height_rolls.csv", package = "fly")
  if (!nzchar(path)) {
    stop("`flying_height_rolls.csv` is missing from the installed package.", call. = FALSE)
  }
  utils::read.csv(path, colClasses = c(film_roll = "character", cause = "character",
                                       tail = "character", witness = "character"))
}

# The roll-heights whose catalogue centroids fly#97 labelled `misplaced`, read straight from
# that measurement's own output rather than copied into a ledger, so `location` lives in one
# file (`test-fly_footprint_image_overlap.R` recomputes it). Keyed like the roll table. Only
# roll-heights fly#97 labelled `misplaced` are here, 5 of the 9 it measured, so an unlisted one is
# not thereby clean: most were never measured, and `bc7718`, `bc80117`, `bc5715` and `bcc325`
# were measured and given another label.
# Produced by `data-raw/height_measure-image_overlap.R`; see `inst/notes/terrain-correction.md`.
fly_height_misplaced_table <- function() {
  path <- system.file("extdata/flying_height_image_overlap_keys.csv", package = "fly")
  if (!nzchar(path)) {
    stop("`flying_height_image_overlap_keys.csv` is missing from the installed package.",
         call. = FALSE)
  }
  keys <- utils::read.csv(path, colClasses = c(film_roll = "character",
                                               location = "character"))
  keys[keys$location %in% "misplaced",
       c("film_roll", "flying_height", "focal_length", "scale_n", "location")]
}

# The DEM-aligned grid a single footprint is counted against.
#
# Named and separate so the "one frame at a time" invariant can be asserted
# rather than merely intended: the size of this grid is the whole difference
# between a bounded allocation and one scaled to the distance between photos.
fly_dem_grid <- function(dem, geom) {
  terra::rast(
    terra::align(terra::ext(terra::vect(geom)), dem),
    resolution = terra::res(dem),
    crs = terra::crs(dem)
  )
}

# Indices of the cells of `r` whose centres fall inside polygon `v`, in cell
# order, which is the rule and the order terra::extract() uses for a polygon
# that covers at least one centre. Empty where it covers none (fly#113).
fly_dem_centres <- function(r, v) {
  which(!is.na(terra::values(terra::rasterize(v, r), mat = FALSE)))
}

# The first layer's values under polygon `v` in the crop `cr`: the cells and the
# order terra::extract(cr, v)[, 2] returns (fly#113).
#
# The cells are rasterized onto a window re-cropped from `cr` to the polygon's
# own extent, snapped out, and not onto `cr` itself. That is chosen by
# measurement, not derived. Over 1,500 axis-aligned frames per grid, with
# each edge placed at random on a cell boundary, a cell centre or a
# quarter-cell between, rasterize() onto `cr` picked a different set of cells
# from extract() on 9 frames on the bundled DEM's 30.45 m grid and 7 on that
# DEM in lon/lat, and onto the re-cropped window on none of either.
#
# extract() is called only where rasterize() finds no cell. There the polygon
# covers no cell centre, and extract() returns the cells it touches, or an NA
# row where it touches none. Every frame where extract() takes touched cells
# is one where rasterize() finds nothing, so handing those frames to extract()
# changes nothing. The overlap test keeps crop() from erroring on a polygon
# that misses `cr`: such a frame goes to extract(), which returns NA for it as
# before.
fly_dem_read <- function(cr, v) {
  ev <- terra::ext(v)
  ec <- terra::ext(cr)
  if (ev[1] < ec[2] && ev[2] > ec[1] && ev[3] < ec[4] && ev[4] > ec[3]) {
    win <- terra::crop(cr, ev, snap = "out")
    hit <- fly_dem_centres(win, v)
    if (length(hit) > 0L) {
      return(terra::values(terra::subset(win, 1), mat = FALSE)[hit])
    }
  }
  terra::extract(cr, v)[, 2]
}

# Mean ground elevation under each rectangle, with the fraction of the
# rectangle the DEM actually described.
#
# `covered` matters because averaging with na.rm = TRUE cannot tell a
# fully-sampled frame from one hanging half off the edge of the data — both
# yield a number, and only one of them means what it appears to.
fly_dem_sample <- function(dem, rects) {
  elev <- rep(NA_real_, length(rects))
  covered <- rep(NA_real_, length(rects))
  spread <- rep(NA_real_, length(rects))
  ok <- !sf::st_is_empty(rects)
  if (!any(ok)) {
    return(list(elev = elev, covered = covered, spread = spread))
  }
  in_dem <- sf::st_transform(sf::st_sf(geometry = rects[ok]),
                             sf::st_crs(terra::crs(dem)))
  # One window per frame, with both counts read off the same values.
  #
  # The window is what makes a remote DEM usable. terra::extract() handed the
  # whole vector and no `fun` reads the raster a way that cost 64.59 s for a
  # single 1:15000 frame against MRDEM-30 over /vsicurl/, where the same frame
  # read through a crop of its own window takes 0.69 s — and returns the
  # identical 12,616 cells and the identical mean, so the crop changes what is
  # *read* and not what is counted, except on some frames with an edge exactly
  # on the cell grid (fly#113). Measured 2026-09-20 on a quiet link,
  # one form per fresh R process: 4 HTTP GETs against 158.
  #
  # Cropping rather than `fun = mean`, which is just as quick (0.66 s):
  # the coverage numerator needs every cell, and an aggregating extract returns
  # one number per frame.
  #
  # The cells under the footprint come from terra::rasterize(), not extract()
  # (fly#113). Once the read was windowed, nearly all of the remaining time was
  # extract() finding cells in C++. That took 0.13 s for the values and 0.17 s
  # for the count on one 1:60,000 frame of 211,601 cells, against 0.003 s for
  # rasterize() of the same polygon. terra::cells() costs what extract() does.
  # `fun = mean` returned means as much as 2.4e-11 away from the old code's in
  # a sample of 40 frames, so it is not byte-identical to it, and the count
  # would need a second call.
  # rasterize() with touches = FALSE takes a cell by its centre, as extract()
  # does, and returns the cells in the order extract() returns them.
  # test-fly_footprint_dem_read.R holds elev, spread and coverage to the old
  # code byte for byte. Where a polygon covers no cell centre, the frame goes
  # to extract() as before; see fly_dem_read() for that, and for why the
  # values side rasterizes onto a re-cropped window.
  #
  # The denominator has to be counted the way the numerator is. extract() takes
  # a cell when its *centre* falls inside the polygon, so dividing by the
  # footprint's area in cell units compares two different measurements and runs
  # about 2/k low for a footprint k cells wide — on a DEM with nothing missing
  # that reported 91% coverage and warned.
  #
  # So count cells on a grid aligned to the DEM's own, per frame. align() snaps
  # to the DEM's cell boundaries, which is what puts both counts on the same
  # centres — and it returns the same window whether it is handed the DEM or a
  # crop of it, which is what lets the numerator be read off the crop.
  #
  # Per frame, not once over their union, and that now governs the *read* as
  # well as the template. The union's bounding box spans the whole photo set,
  # and one frame away from the rest sizes it to the gap between them: on a
  # fixture in this package's own suite that is 243 million cells against 16
  # thousand for the same two frames counted separately. Cropping once to what
  # we are about to sample would be that same allocation arriving through the
  # read. Bounded by one footprint costs 1.23 s against 1.00 s for
  # eight contiguous frames and cannot reproduce it. The read window and the
  # counting template are snapped differently — see below — but both are one
  # footprint, so the bound holds either way.
  per <- vapply(seq_len(nrow(in_dem)), function(i) {
    vi <- terra::vect(in_dem[i, ])
    tmpl <- fly_dem_grid(dem, in_dem[i, ])

    # The read window is NOT the counting template, and must not be. align()
    # defaults to snap = "near", which moves each edge to the *nearest* cell
    # boundary — so the template can be smaller than the footprint, and cropping
    # to it drops cells the whole-DEM read returned. Measured on the bundled
    # Frame *width* is not the condition, though a first draft of this comment
    # said it was: interior frames 3.8 cells across diverge 0 of 200 times. A
    # near-snap only discards a column whose own centre is outside the polygon,
    # and extract() takes a cell by its centre, so discarding it changes
    # nothing. The read diverges only where extract() abandons the centre rule
    # for its touched-cells fallback — where the frame's OVERLAP WITH THE DEM
    # covers no cell centre at all. That is a frame of any size at the edge of
    # coverage, i.e. the ordinary AOI-cropped DEM: with the defect restored,
    # 100 of 100 overlap depths under half a cell diverge and 0 of 100 once the
    # overlap passes a whole cell.
    #
    # snap = "out" is a superset of both the footprint and the template, since
    # the nearest boundary is never outside the boundary outside. The template
    # keeps snap = "near", because fly#9 measured dem_coverage against that grid
    # and a faster read must not move what is counted.
    #
    # A frame with no DEM beneath it at all is the one place the two reads
    # differ in kind: extract() returns an NA placeholder row and crop()
    # *errors*. Unguarded, one unlocatable frame aborts the batch.
    #
    # Tested on the extents rather than by catching the error, because
    # "crop() failed" is a proxy for "no DEM here" and the two come apart: a
    # tryCatch here would turn a transient read failure on a remote DEM into a
    # frame that silently reports no coverage and falls back to nominal scale.
    # Overlap is the property; strict inequality, so extents that merely touch
    # along an edge share no cell and count as no overlap.
    ei <- terra::align(terra::ext(vi), dem, snap = "out")
    ed <- terra::ext(dem)
    on_dem <- ei[1] < ed[2] && ei[2] > ed[1] && ei[3] < ed[4] && ei[4] > ed[3]
    vals <- if (!on_dem) NA_real_ else fly_dem_read(terra::crop(dem, ei), vi)

    # The template is rasterized as it is. Re-cropped as fly_dem_read() crops,
    # crop() errored on 51 of 1,500 axis-aligned frames, each edge placed on a
    # cell boundary, a cell centre or a quarter-cell between and every fifth
    # frame under a cell across. As it is, its count matched the old extract
    # on every one of those frames, on the bundled grid, the same DEM in
    # lon/lat and a synthetic 30.45 m grid.
    expected <- length(fly_dem_centres(tmpl, vi))
    if (expected == 0L) {
      terra::values(tmpl) <- 1L
      expected <- sum(!is.na(terra::extract(tmpl, vi)[, 2]))
    }

    # The spread of the cells that were read, from the values already in hand (fly#58).
    # `covered` says how much of the footprint is missing; this says how much that could
    # matter, and nothing else on the row does. At a FIXED coverage the frames above the
    # median spread come back 2.3 to 4.1 times further from the full-coverage answer than
    # those below it, measured on held-out frames.
    c(elev = mean(vals, na.rm = TRUE),
      spread = if (sum(!is.na(vals)) > 1L) stats::sd(vals, na.rm = TRUE) else NA_real_,
      got = sum(!is.na(vals)),
      expected = expected)
  }, numeric(4))

  elev[ok] <- per["elev", ]
  spread[ok] <- per["spread", ]
  covered[ok] <- ifelse(per["expected", ] > 0,
                        pmin(1, per["got", ] / per["expected", ]), 0)

  elev[is.nan(elev)] <- NA_real_
  spread[is.nan(spread)] <- NA_real_
  list(elev = elev, covered = covered, spread = spread)
}

# Build rectangles of `half_cross` by `half_along` metres about each coordinate pair.
#
# `half_cross` spans the across-flight axis and `half_along` the along-flight one. Film
# is square, so the two are equal and the distinction costs nothing; a digital sensor is
# not — the Leica DMC III is 100.3 x 56.9 mm — and drawing it square would be 76% too
# deep. Defaulting `half_along` to `half_cross` keeps every film caller unchanged.
#
# A half-dimension that is NA, non-finite **or zero** yields an empty polygon. Zero
# matters as much as the others and is easy to miss: `is.finite(0)` is TRUE, so a zero
# would build a rectangle with five identical vertices, which `st_is_empty()` reports as
# FALSE and `fly_warn_unsized()` therefore never mentions, while it silently covers
# nothing downstream. That is strictly worse than the empty geometry #30 chose, and it
# is reachable — `ground_sample_distance` is 0 on every frame of some digital rolls.
#
# `bearing` rotates the rectangle to the flight line, wherever one is finite. Until
# fly#26 this was gated on the two half-dimensions differing, which left film
# axis-aligned and its output byte-identical. That gate was wrong about the ground: a
# film camera is mounted square-on to the flight line just as a digital one is, so the
# frame's real footprint is a square ROTATED onto the bearing. An axis-aligned square is
# only correct on a cardinal heading, and at 45 degrees it overlaps the true footprint by
# about 83% — which `fly_coverage()` was reporting as covered ground. Removing the gate
# moves every diagonal film footprint, deliberately.
#
# Vertex order is preserved as BL, BR, TR, TL, BL in the rectangle's own frame, because
# `fly_georef()` maps image corners onto footprint corners positionally and that order
# is its contract.
fly_rectangles <- function(coords, half_cross, half_along = half_cross, bearing = NULL) {
  sf::st_sfc(lapply(seq_len(nrow(coords)), function(i) {
    hc <- half_cross[i]
    ha <- half_along[i]
    if (!is.finite(hc) || !is.finite(ha) || hc <= 0 || ha <= 0) {
      return(sf::st_polygon())
    }
    cx <- coords[i, 1]
    cy <- coords[i, 2]
    # FOUR vertices. The closing fifth is appended below as a COPY of the first, after
    # any rotation, rather than carried through the arithmetic as a fifth row.
    #
    # `xy %*% rot` computes each row independently, and an optimised BLAS does not
    # guarantee bit-identical results for identical rows — it may block or vectorise
    # them differently. Measured at bearing 230 on a 1000 m half-side: rows 1 and 5 came
    # back 2.8e-14 apart in y. `sf::st_polygon()` requires EXACT closure and raises
    # "polygons not (all) closed", which is an error rather than a warning, so a single
    # unlucky frame aborts the whole batch.
    #
    # Data-dependent, and therefore invisible to a fixture that happens not to hit it:
    # the bundled centroids do not, and 1338 tests passed over this. Closing by copy
    # removes the possibility rather than narrowing it.
    xy <- matrix(
      c(-hc, -ha, hc, -ha, hc, ha, -hc, ha),
      ncol = 2, byrow = TRUE
    )

    b <- if (is.null(bearing)) NA_real_ else bearing[i]
    if (is.finite(b)) {
      # `bearing` is degrees clockwise from north, so the along-track axis is the local
      # +y. Rotating (x, y) by b clockwise sends (0, 1) to (sin b, cos b) — the heading
      # itself — which is what puts the long axis across the flight line rather than
      # along it.
      #
      # The whole vertex matrix is rotated at once, so row k means the same
      # flight-relative corner before and after. That is what keeps the ring-order
      # contract intact for a square as it already was for a rectangle.
      rad <- b * pi / 180
      rot <- matrix(c(cos(rad), sin(rad), -sin(rad), cos(rad)), nrow = 2)
      xy <- xy %*% rot
    }

    xy <- rbind(xy, xy[1, , drop = FALSE])
    sf::st_polygon(list(cbind(xy[, 1] + cx, xy[, 2] + cy)))
  }), crs = 3005)
}

# Which footprints are squares.
#
# This is the predicate `fly_georef()` needs, and "is it axis-aligned" is not — that is
# a proxy for "was it rotated", and a flight line running exactly north or east produces
# a rotated footprint whose edges are still axis-parallel, so the proxy misses it.
#
# Squareness is the property that actually matters. `georef_one()` maps image corners
# onto footprint corners positionally and then shifts that mapping by a
# 90-degree-quantized bearing, a scheme calibrated against north-up 9x9 negatives. With
# a square footprint a wrong-by-90 shift is harmless; with a 1.76:1 rectangle it maps a
# landscape image onto a portrait quad. And only non-square footprints are rotated, so
# this catches the double-rotation case too.
fly_is_square <- function(footprints) {
  g <- sf::st_geometry(sf::st_transform(footprints, 3005))
  vapply(seq_along(g), function(i) {
    if (sf::st_is_empty(g[i])) return(TRUE)
    xy <- sf::st_coordinates(g[[i]])[, 1:2, drop = FALSE]
    d <- sqrt(rowSums(diff(xy)^2))
    isTRUE(all.equal(max(d), min(d)))
  }, logical(1))
}

#' Estimate photo footprint polygons from centroids and scale
#'
#' Creates rectangular polygons representing the estimated ground coverage
#' of each airphoto, based on film negative dimensions and the reported scale.
#'
#' @param centroids_sf An sf point object with a `scale` column (e.g. "1:31680").
#'   A `media` column (e.g. `"Film - BW"`, `"Digital - Colour"`) selects the
#'   recording format per frame when present.
#'   Geometry must be POINT. `sf::st_coordinates()` returns one row per *vertex*
#'   for anything else, so a POLYGON input silently multiplies the rows by the
#'   vertex count; this is refused rather than coerced, because re-estimating a
#'   footprint from the centroid of an estimated footprint is not meaningful.
#' @param negative_size Negative dimension in inches (default 9 for standard
#'   9" x 9"). Applies to film frames — `media` `"Film - BW"`, `"Film - Colour"`,
#'   `"Film - BW IR"` and `"Film - Colour IR"` — and to every frame when there is no
#'   `media` column. It never sizes a digital frame — see `format_size`.
#' @param format_size Named numeric vector of recording-format widths in inches,
#'   keyed by `media` value, merged over the shipped film defaults. Frames it names are
#'   sized from the reported `scale`, as film is, and it takes precedence over the
#'   shipped camera table — it is the escape hatch for a camera `fly` does not know.
#'   See Details.
#' @param dem Optional elevation raster used to size each frame from its true
#'   height above ground rather than the reported scale. A `terra::SpatRaster`,
#'   a file path, or a `/vsicurl/` URL. Requires `flying_height` and
#'   `focal_length` columns, and the `terra` package. `NULL` (default) keeps the
#'   flat-terrain behaviour — see **Terrain** below.
#' @return An sf polygon object in the same CRS as input, with footprint
#'   rectangles, a `footprint_basis` column recording how each was sized, a
#'   `footprint_terrain` column recording which terrain treatment was applied,
#'   `footprint_bearing` giving the flight azimuth each rectangle was rotated
#'   onto (`NA` where it was drawn axis-aligned because no bearing could be
#'   computed), `height_agl` giving the metres above ground each was sized from,
#'   `height_source` recording where that height came from or why there is none
#'   (see Terrain), `dem_coverage` giving the fraction of each footprint the
#'   DEM actually covered (`0` where it covered none, `NA` only where there is no
#'   footprint), `dem_elev_sd` giving the standard deviation in metres of the
#'   DEM values under that footprint — `NA` wherever `dem_coverage` is, and also
#'   wherever the DEM described **fewer than two** cells, since a spread needs
#'   two. The common case of the second is a frame the DEM does not reach at all,
#'   which has `dem_coverage` of `0` rather than `NA` and so is the one place the
#'   two columns differ. And `dem_shortfall_m` giving the metres the DEM would
#'   have to extend to contain that footprint, where **`0` is an answer**: the DEM
#'   already spans the frame, so any missing cells are nodata inside its extent and
#'   no re-crop will recover them.
#'   Frames whose format could not be resolved get an empty geometry. Every
#'   class the input carries is carried through, so a tibble-backed sf — which
#'   is what `bcdata::collect()` returns — comes back tibble-backed. The order
#'   is not preserved: `sf::st_transform()` moves `sf` to the front, so a
#'   `bcdc_sf` input returns `sf, bcdc_sf, ...`, as it always has.
#'
#' @details
#' Ground coverage is computed as `negative_size * scale_number * 0.0254` metres
#' per side. Rectangles are constructed in BC Albers (EPSG:3005) for accurate
#' metric distances, then transformed back to the input CRS.
#'
#' The scale denominator is parsed from the `scale` column string (e.g.
#' `"1:12000"` becomes `12000`).
#'
#' **Film and digital are not the same measurement.** The 9-inch default
#' reflects the standard 228 mm negative used by BC aerial survey cameras
#' (e.g. Wild RC-10, Zeiss RMK). A digital frame has no negative, and the
#' catalogue mixes the two in one layer — roughly a fifth of frames in a
#' sampled area are `Digital - Colour`. Ground width scales with the recording
#' format, so applying a negative dimension to a sensor produces a rectangle
#' that is wrong by an unknown factor while still drawing, still overlapping
#' neighbours, and still yielding a coverage percentage.
#'
#' Each row is therefore sized from its `media` value, and `footprint_basis`
#' records the outcome:
#'
#' \describe{
#'   \item{the `media` value}{format resolved from the format table: one of the
#'     four film values, sized from `negative_size` (infrared film since fly#89,
#'     measured to be the same 9-inch negative); a value named in `format_size`; or
#'     a digital frame whose camera the shipped table resolved by calibration or
#'     PAT-B identity}
#'   \item{`"inferred_format"`}{digital frame with no calibration and no camera
#'     named in its PAT-B file, sized from a format inferred from its `focal_length`}
#'   \item{`"assumed_default"`}{no `media` column; `negative_size` applied}
#'   \item{`"unknown_format"`}{`media` present but unknown; empty geometry}
#' }
#'
#' @section Digital frames:
#'
#' A digital frame has no negative, and the catalogue mixes film and digital in one
#' layer — 223,667 of 1,670,471 frames province-wide are `Digital - Colour`. Sensor
#' dimensions are not in the centroid metadata, but they are recoverable from the
#' calibration report each frame links to through `camera_calibration_url`, and `fly`
#' ships them (`inst/extdata/camera_formats.csv`, built by
#' `data-raw/make_camera_formats.R`).
#'
#' Digital frames are sized as `pixel count x ground_sample_distance`, which needs
#' neither `scale` nor a DEM. **`scale` is never used for a digital frame `fly` sized
#' itself.** That field is not the true image scale for digital: measured against
#' terrain on 40 UltraCam Eagle frames it gives 34% of true width, because it is a
#' derived nominal figure — the pixel pitch it implies is about 12.5 um for every
#' camera regardless of model, against real pitches of 3.9 to 12 um.
#' `ground_sample_distance` is in centimetres.
#'
#' Where a frame carries no `camera_calibration_url` — about a fifth of digital frames —
#' there are two remaining routes, in this order.
#'
#' The catalogue publishes the camera that flew the frame in the per-frame
#' georeferencing file it links through `patb_georef_url`. [fly_camera_patb()] fetches
#' and parses those and attaches `camera_serial`, `camera_name` and `patb_gsd`; where
#' those columns are present, `fly_footprint()` sizes the frame from the named sensor on
#' the ordinary `px x GSD` route, needing no DEM, and `width_source` records
#' `patb_serial=` or `patb_camera=`. `patb_gsd` is used only where the catalogue's own
#' `ground_sample_distance` is absent or zero, which it is for whole years of digital
#' imagery. This function never reaches the network itself.
#'
#' Failing that, the format is inferred from `focal_length` and `footprint_basis` records
#' `"inferred_format"`. Sensor width spreads only 1-3% at a given focal length, but
#' pixel count spreads 32-83%, so an inferred frame can only be sized through a DEM
#' (`width x height above ground / focal length`) and never from its GSD.
#'
#' `width_source` names the calibration file, camera or fallback rule per row, so every
#' footprint traces back to a source — and so does every refusal. Calibrations that could
#' not be corroborated are listed in `inst/extdata/camera_formats_excluded.csv` with the
#' reason, and frames naming one are refused rather than inferred (`withheld:`). A camera
#' identity the shipped table does not recognise is likewise refused rather than guessed
#' from the model string beside it (`unknown_serial:`, `unknown_camera:`,
#' `ambiguous_serial:`); unlike a withheld calibration, that refusal does not block the
#' focal-length inference, because it says nothing about the sensor's size.
#'
#' **Every footprint is rotated onto the flight line** using [fly_bearing()], and
#' `footprint_bearing` records the azimuth each was rotated onto. Where no bearing can
#' be computed — a single-frame roll, or absent `film_roll` / `frame_number` columns —
#' the rectangle stays axis-aligned, `footprint_bearing` is `NA` and `width_source`
#' says so.
#'
#' Digital sensors are not square, running from 1.10:1 (Leica DMC II) to 1.80:1
#' (Intergraph DMC), so rotating them is visibly load-bearing. Film is square, which is
#' why rotating it was deferred until fly#26 — but a square rotated 45 degrees overlaps
#' its axis-aligned self by only about 83%, so leaving film alone was not neutral. It
#' was reporting coverage of ground the frame does not photograph. Film footprints on
#' off-cardinal headings therefore **move** as of v0.9.0.
#'
#' Supply `format_size` to size a frame `fly` cannot, or to override it:
#'
#' ```r
#' fly_footprint(photos, format_size = c("Digital - Colour" = 3.54))
#' ```
#'
#' Filter on `footprint_basis` to keep only frames sized from a known format.
#'
#' **Focal length and flying height are available.** `FOCAL_LENGTH`,
#' `FLYING_HEIGHT` and `SCALE` are fully populated in
#' `WHSE_IMAGERY_AND_BASE_MAPS.AIMG_PHOTO_CENTROIDS_SP` and carried through to
#' the bundled test data. Note the field is `SCALE`, not `PHOTO_SCALE` — the
#' latter returns all `NULL`, which reads as missing data rather than a wrong
#' field name.
#'
#' @section Terrain:
#'
#' Without `dem`, footprints are sized from the reported scale, which assumes
#' flat ground at whatever elevation the scale was computed for. That assumption
#' costs more than it looks: on the bundled Upper Bulkley AOI the reported scale
#' **understates footprint area by a median 14%, ranging to 26%** — and always in
#' the same direction, because the scale is referenced to an elevation above the
#' valley floor the photos actually cover.
#'
#' Supplying `dem` removes that bias. `FLYING_HEIGHT` is metres above sea level,
#' not height above ground, so subtracting terrain elevation is what turns it
#' into the height ground coverage actually scales with:
#'
#' ```
#' height above ground = flying_height - terrain elevation
#' ground width        = format width * (height above ground / focal length)
#' ```
#'
#' Elevation is the **mean under the whole footprint**, not a reading at the
#' centroid — on a 7.2 km wide 1:31680 frame the two differ by up to 140 m.
#' That is measured in two passes, because the footprint being averaged over is
#' itself what the correction changes: the first pass averages over the
#' nominal-scale rectangle, the second over the rectangle the first produced.
#' The second pass is a refinement rather than the substance — it moves area by
#' at most 0.5% against the correction's own 14% — and a third moves it by
#' 0.03%, so two is where this settles.
#'
#' `footprint_terrain` records what happened to each frame:
#'
#' \describe{
#'   \item{`"nominal_scale"`}{sized from the reported scale (no `dem`, or a
#'     fallback — see below)}
#'   \item{`"gsd_scaled"`}{digital frame sized from its pixel count and ground
#'     sample distance; used neither the reported scale nor a DEM, so `height_agl`
#'     and `dem_coverage` are `NA`}
#'   \item{`"dem_agl"`}{sized from height above ground}
#'   \item{`"no_dem_coverage"`}{`dem` supplied but does not cover the frame}
#'   \item{`NA`}{no footprint to place — see `footprint_basis`}
#' }
#'
#' A frame the DEM cannot correct falls back to nominal scale with a warning,
#' rather than being dropped. The same applies where the DEM puts terrain at or
#' above the aircraft, which means `flying_height` is not in metres ASL.
#'
#' Or that the frame is not where the catalogue puts it. On five roll-heights
#' (`bc77026` 2042 m, `bc77070` 1158 m, `bc77072` 1829 m and 1981 m, `bc77087`
#' 1158 m) the logbook pages write the catalogued height above sea level for at
#' least 90% of the frames they read, and the photos show the catalogue's step
#' between centroids is
#' longer than the air base (fly#97), so a second warning names any of their frames
#' that land under the terrain, keyed on `film_roll`, `flying_height`,
#' `focal_length` and `scale`. The label is per roll-height: not every frame on
#' them is read by the logbook, `bc77087`'s page rests on a digit settled by a read
#' that was not blind (fly#101), and `bc77070`'s step margin is at the instrument's
#' resolution. The footprint is unchanged, still drawn at the centroid, and nothing
#' is added to the output. The list is the roll-heights labelled so far, read from
#' `inst/extdata/flying_height_image_overlap_keys.csv`, not a census: an unlisted
#' roll-height is not thereby clean. Most were never measured, and four that fly#97
#' measured carry another label. Which frames are named depends on your DEM,
#' and only frames under the terrain are. Of the 311 frames on these roll-heights
#' that fly#93's census holds (those in band above sea level but below it over the
#' ground, and those under the terrain),
#' 112 are under MRDEM's terrain; the other 199 are below the band and refused by
#' the height check with its own warning. Frames in band are sized from the DEM as
#' usual. Without `dem`, nothing is named.
#'
#' **`flying_height` is checked before it is believed.** Sizing from it means
#' inheriting whatever is wrong with it, and the catalogue's is about 10.76 times
#' (3.28084 squared) too large on 1,589 film frames from 13 rolls flown between
#' 1974 and 2005 — a feet-to-metres conversion applied the wrong way round, which
#' draws a 1:35000 frame 110 km across. On six roll-heights flown 1978-2000 the flight
#' logbooks show the factor is exactly 10 instead (fly#71), and those frames are
#' carried in the roll table below, as are two more that the same roll's
#' adjacent frames settle (fly#74). A film frame states its height above
#' ground twice, as `flying_height` minus terrain and as scale times focal length,
#' so the two are compared, and `height_source` records the outcome:
#'
#' \describe{
#'   \item{`"reported"`}{the two agree to within a factor of 1.6, as 99% of frames
#'     do; sized from `flying_height` as supplied}
#'   \item{`"corrected_unit_slip"`}{they disagree, and dividing `flying_height` by
#'     10.76 brings them back into agreement; sized from the corrected height.
#'     `height_agl` is the height used. Your `flying_height` column is **not**
#'     overwritten, so on these rows `flying_height - height_agl` is not the ground
#'     elevation}
#'   \item{`"corrected_roll_table"`}{they disagree, and the frame sits on one of
#'     the roll-heights in `inst/extdata/flying_height_rolls.csv`, which the
#'     province's flight logbooks, or failing them an adjacent frame on the same
#'     roll in an exact named relation, together with the spacing between adjacent
#'     frames, settled (fly#60, fly#71, fly#72, fly#74, fly#91): a height with one
#'     or two digits dropped (a logbook "20.0",
#'     thousands of feet, catalogued as 2,000 ft), a height recorded ten times too
#'     large, a leading digit added, or a correct height beside a wrong `scale` —
#'     on either side of the band, including frames around twice their nominal
#'     scale whose `scale` is recorded at half its denominator. Checked before the
#'     10.76 slip above. Sized from the measured height; matched on `film_roll`,
#'     `flying_height`, `focal_length` and `scale` together, so it needs a
#'     `film_roll` column. As with the slip, `flying_height` is not overwritten}
#'   \item{`"implausible"`}{they disagree some other way, or `flying_height` is
#'     above 16,000 m or below the terrain. Nothing can say whether the height, the
#'     scale or the focal length is the wrong one — a 305 mm lens catalogued as
#'     153 and a scale recorded at half its denominator look the same from here,
#'     and the roll table separates them only where it was measured — so the
#'     height is not used: a film frame
#'     falls back to nominal scale, and a digital frame with no other route has no
#'     footprint}
#'   \item{`NA`}{no height was judged: no `dem`, a frame the DEM route does not
#'     size (one sized from its ground sample distance, or with no footprint at
#'     all for another reason), one the DEM does not cover, or `flying_height` or
#'     `focal_length` missing — except that a height above 16,000 m is
#'     `"implausible"` even where `focal_length` is missing}
#' }
#'
#' Measured over the whole catalogue, the two corrections for a height that is too
#' large apply to those 1,589 frames and to nothing else: 308 by the roll table,
#' the rest by 10.76. (The table's factor-1 rows correct a scale, not a height, so
#' they are not among them.) A digital frame's `scale` is a nominal figure, not
#' its image scale, so it is not compared: only the 16,000 m ceiling, or terrain at
#' or above the aircraft, can refuse one. To list the frames worth a second look:
#' `dplyr::filter(fp, height_source != "reported")`.
#'
#' **Still assumed, with or without a DEM:** the camera points straight down.
#' The BC catalogue carries no tilt, roll or crab, so footprints stay
#' axis-aligned rectangles and corner rays are not projected individually. On
#' this AOI that per-corner refinement is worth roughly 2%, against the 14% the
#' DEM addresses.
#'
#' **DEM sources.** Any raster `terra` can open works. Three that suit BC:
#'
#' \itemize{
#'   \item **MRDEM-30** — NRCan's 30 m bare-earth DTM, all of Canada, public
#'     and unauthenticated. A good default, and what the bundled `dem.tif` is
#'     cut from:
#'     `/vsicurl/https://canelevation-dem.s3.ca-central-1.amazonaws.com/mrdem-30/mrdem-30-dtm.tif`
#'     Reading it over `/vsicurl/` needs no download: the DEM is sampled
#'     through one window per frame, so two frames take seconds rather than
#'     the minutes a whole-vector read cost before 0.13.0.
#'   \item **LidarBC** — sub-10 m where coverage exists; query the
#'     `stac-elevation-bc` STAC catalogue and pass an item's COG URL.
#'   \item **BC TRIM** — 25 m provincial DEM via the `bcdata` CLI
#'     (`bcdata get-dem`).
#'  }
#'
#' **Bare earth or surface model.** Over forest the camera images the canopy, so
#' a bare-earth DEM draws a frame slightly too wide. Measured against MRDEM's own
#' DSM (`mrdem-30-dsm.tif`, on the DTM's grid), that is a weighted median 0.17%
#' of width and 0.46% at the 95th percentile, with 2.1% of fine-scale frames over
#' 1% — under what the package acts on, so the DTM stays the recommendation.
#' Either surface works; note that a canopy also feeds the `flying_height` check,
#' so a frame near the edge of the band can change `height_source` between them.
#' See `inst/notes/terrain-correction.md` (fly#80).
#'
#' Resolution matters less here than extent. A 30 m DEM resolves a 2.7 km
#' footprint's mean elevation perfectly well; a DEM that stops short of the
#' frame edges does not, and this is the ordinary failure rather than an exotic
#' one — a DEM cropped to an AOI simply stops. `no_dem_coverage` is reached only
#' when a footprint finds no elevation at all. A footprint that is merely
#' truncated is still corrected, from the mean of the part the DEM described,
#' and warns once that falls below 95%. `dem_coverage` reports the fraction per
#' frame — measured against the cells the footprint should have covered, not the
#' cells that came back — so a truncated footprint can be filtered rather than
#' merely noticed.
#'
#' **Two remedies, and the column that tells them apart.** Partial coverage has
#' two causes that `dem_coverage` reports identically. A DEM whose extent stops
#' short of the frame can be re-cropped and the frame recovered exactly, and
#' `dem_shortfall_m` says by how much — `max(fp$dem_shortfall_m)` is the buffer
#' that would contain every footprint in the batch. A DEM with nodata *inside* its
#' extent cannot be re-cropped at all, and reports `0`. Against a remote MRDEM
#' read the shortfall is always `0`, because the window is fetched per frame;
#' the first case is what a DEM cropped to an area of interest produces.
#'
#' **What truncation costs, and why two columns report it.** Measured over 11,520
#' truncations of 120 real frames against each frame's own full-coverage answer:
#' the error is exactly the elevation bias divided by the height above ground, so
#' it is a median 0.18% of footprint width at 80-90% coverage, 0.34% at 60-80%,
#' and 1.5% below 20% — but it reaches 24% on broken ground. **The median is not
#' what one frame is exposed to:** at a fixed `dem_coverage` the error spans 13 to
#' 52 times between frames, which is why `dem_elev_sd` ships beside it. Frames
#' above the median spread for their coverage sit 2.3 to 4.1 times further from the
#' full-coverage answer than those below it. Read the pair together — coverage
#' says how much is missing, `dem_elev_sd` says how much that could be worth — and
#' see `inst/notes/terrain-correction.md` for the distribution and its limits.
#' Falling back to nominal scale is **not** the better answer at any coverage: the
#' DEM route beats it in the median even below 20% covered.
#'
#' **A coastal frame is sized from land and sea together.** MRDEM carries
#' near-shore sea at about 0.14 m, not nodata, so the mean takes in the sea
#' surface the photo images and `dem_coverage` stays near 1. Against a ray-cast
#' of the true footprint on bare earth, that is closer on area than the
#' land-only mean, and the land-only mean places the land edge better. The first
#' holds, to first order, under the canopy BC actually has (fly#80), and matched for
#' relief the sea does make the land edge worse than it is inland. LidarBC was mostly nodata over sea where probed, so
#' there the same frame is sized nearer the land-only mean. See `inst/notes/terrain-correction.md` (fly#65).
#'
#' Buffer past the **corner** of the widest footprint, not its half-side: the
#' far point of a square is `half_side * sqrt(2)`, which at 1:31680 is 5.1 km
#' rather than 3.6 km. Allow more again for the correction itself, which
#' enlarges footprints before the second pass samples them.
#'
#' A remote DEM is read a window at a time, and each window is one footprint —
#' so cost scales with the number of frames and never with the distance
#' between them. Cropping a `/vsicurl/` raster to your AOI first still saves a
#' little where the frames are close together (measured: 1.00 s against 1.23 s
#' for eight contiguous frames), but it allocates for the whole AOI rather than
#' one footprint, and it stops paying as the frames spread out — a crop of the
#' bundled extent costs 4.4 s on its own. Worth doing to work offline; not
#' worth doing for speed.
#'
#' Coverage and overlap downstream (e.g. [fly_coverage()], [fly_overlap()])
#' accept the same `dem` argument and inherit whichever basis you give them.
#'
#' @examples
#' centroids <- sf::st_read(system.file("testdata/photo_centroids.gpkg", package = "fly"))
#' footprints <- fly_footprint(centroids)
#' plot(sf::st_geometry(footprints))
#'
#' # How each footprint was sized
#' table(footprints$footprint_basis)
#'
#' # Keep only frames sized from a known recording format
#' sized <- footprints[footprints$footprint_basis != "unknown_format", ]
#' nrow(sized)
#'
#' # Terrain-adjusted: size each frame from its height above ground instead of
#' # the reported scale. On this AOI every footprint grows, by a median 14%.
#' # terra is Suggests-only, so the DEM path is guarded here.
#' if (requireNamespace("terra", quietly = TRUE)) {
#'   terrain <- fly_footprint(
#'     centroids,
#'     dem = system.file("testdata/dem.tif", package = "fly")
#'   )
#'   print(round(100 * (as.numeric(sf::st_area(sf::st_transform(terrain, 3005))) /
#'     as.numeric(sf::st_area(sf::st_transform(footprints, 3005))) - 1), 1))
#'   print(table(terrain$footprint_terrain))
#' }
#'
#' @export
fly_footprint <- function(centroids_sf, negative_size = 9, format_size = NULL,
                          dem = NULL) {
  if (!inherits(centroids_sf, "sf")) {
    stop("`centroids_sf` must be an sf object.", call. = FALSE)
  }
  fly_check_points(centroids_sf, "centroids_sf")
  if (!"scale" %in% names(centroids_sf)) {
    stop("`centroids_sf` must have a `scale` column (e.g. '1:31680').", call. = FALSE)
  }

  if (!is.null(format_size)) {
    if (!is.numeric(format_size) || is.null(names(format_size))) {
      stop("`format_size` must be a named numeric vector of widths in inches.",
           call. = FALSE)
    }
  }

  if (!is.null(dem)) {
    rlang::check_installed("terra", "for terrain-adjusted footprints.")
    missing_cols <- setdiff(c("flying_height", "focal_length"), names(centroids_sf))
    if (length(missing_cols)) {
      stop(
        "`dem` needs ", paste0("`", missing_cols, "`", collapse = " and "),
        " on `centroids_sf`. Ground coverage scales with height above ground, ",
        "which is `flying_height` (metres above sea level) minus terrain ",
        "elevation \u2014 without it there is nothing for the DEM to correct.",
        call. = FALSE
      )
    }
    if (!inherits(dem, "SpatRaster")) {
      dem <- terra::rast(dem)
    }
    if (!nzchar(terra::crs(dem))) {
      stop(
        "`dem` has no CRS, so its cells cannot be located against the photo ",
        "centroids. Set one with `terra::crs(dem) <- \"EPSG:3005\"` (or ",
        "whichever it is) before passing it.",
        call. = FALSE
      )
    }
  }

  input_crs <- sf::st_crs(centroids_sf)
  pts_3005 <- sf::st_transform(centroids_sf, 3005)
  coords <- sf::st_coordinates(pts_3005)
  # An unparseable `scale` is an expected input, not an exception: it yields NA, the
  # frame gets no footprint, and that is reported by name below. Base R's
  # "NAs introduced by coercion" would arrive alongside that as a second, vaguer warning
  # pointing at no column in particular.
  scale_num <- suppressWarnings(
    as.numeric(stringr::str_remove(centroids_sf$scale, "1:"))
  )

  n <- nrow(centroids_sf)
  film <- fly_film_media()
  formats <- rep(negative_size, length(film))
  names(formats) <- film
  formats[names(format_size)] <- format_size

  if (!"media" %in% names(centroids_sf)) {
    width_in <- rep(negative_size, n)
    basis <- rep("assumed_default", n)
  } else {
    media <- as.character(centroids_sf$media)
    width_in <- unname(formats[media])
    # `as.character()` is load-bearing on empty input: `ifelse(logical(0), ...)`
    # returns `logical(0)`, so a query that matched no frames would report its
    # basis as a logical column. Binding that to a populated result — the
    # per-AOI ledger this reporting surface exists for — fails on the type
    # rather than yielding an empty block of rows.
    basis <- as.character(ifelse(is.na(width_in), "unknown_format", media))
  }

  # Sensor dimensions for digital frames, from the shipped camera table. Consulted only
  # where `formats` did not already resolve the row, so a caller's own `format_size`
  # still wins \u2014 it is the documented escape hatch for a camera `fly` does not know.
  fmt <- fly_camera_format(centroids_sf)
  from_table <- is.na(width_in) & !is.na(fmt$width_mm)

  width_source <- rep(NA_character_, n)
  width_source[from_table] <- fmt$width_source[from_table]
  # A frame that resolved to nothing is not `from_table`, so without this its refusal is
  # computed and then dropped, and the frame is indistinguishable from one whose media
  # was simply unknown.
  #
  # Written as "any row the format table declined to size, whichever way it declined"
  # rather than as a list of prefixes. A second `startsWith` would have been the obvious
  # shape when fly#50 added `unknown_serial:` and `ambiguous_serial:`, and it is the shape
  # that loses the third one.
  refused <- is.na(width_in) & !from_table & !is.na(fmt$width_source)
  width_source[refused] <- fmt$width_source[refused]
  basis[from_table] <- ifelse(fmt$inferred[from_table], "inferred_format",
                              as.character(centroids_sf$media)[from_table])

  unresolved <- is.na(width_in) & !from_table
  if (any(unresolved)) {
    unknown <- sort(unique(as.character(centroids_sf$media)[unresolved]))
    warning(
      sum(unresolved), " of ", n, " frames have no known recording format (",
      paste(unknown, collapse = ", "), "). ",
      "Ground width scales with format, so no footprint was estimated for them",
      " \u2014 see the `format_size` argument. Filter on `footprint_basis`.",
      call. = FALSE
    )
  }

  # Film, and anything `format_size` names: ground width is the format width times the
  # reported scale, and the negative is square.
  half_cross <- width_in * scale_num * 0.0254 / 2
  half_along <- half_cross

  # Digital: ground width is the pixel count times the ground sample distance. This uses
  # neither `scale` nor a DEM.
  #
  # `scale` is deliberately not used. Measured against terrain on 40 UltraCam Eagle
  # frames, sizing a digital frame from the catalogue's `SCALE` gives 34% of its true
  # width, because that field is a derived nominal figure rather than the image scale \u2014
  # the pixel pitch it implies is ~12.5 um for every camera regardless of model, against
  # real pitches of 3.9 to 12 um. A third-size footprint would still draw, still overlap
  # its neighbours and still yield a coverage percentage, which is the failure #30 was
  # written to prevent.
  gsd_m <- rep(NA_real_, n)
  if ("ground_sample_distance" %in% names(centroids_sf)) {
    gsd_m <- fly_gsd_m(as.numeric(centroids_sf$ground_sample_distance))
  }

  # The catalogue's own GSD is 0 on whole years of digital imagery — measured, all 24,742
  # frames of 2011 and 2012 — so resolving the camera for those frames still leaves them
  # unsizeable. Their PAT-B files carry the number, and `fly_camera_patb()` returns it as
  # `patb_gsd`.
  #
  # Used ONLY where the catalogue has nothing. The catalogue column is never overwritten:
  # where both are present they agree (25 on every 2015-2016 frame), and preferring the
  # PAT-B value would make the footprint depend on whether the caller happened to have run
  # `fly_camera_patb()`. Same units — centimetres — see `fly_gsd_m()`.
  gsd_from_patb <- rep(FALSE, n)
  if ("patb_gsd" %in% names(centroids_sf)) {
    pg <- fly_gsd_m(suppressWarnings(as.numeric(centroids_sf$patb_gsd)))
    use_pg <- (is.na(gsd_m) | gsd_m <= 0) & !is.na(pg) & pg > 0
    gsd_m[use_pg] <- pg[use_pg]
    gsd_from_patb[use_pg] <- TRUE
  }

  by_gsd <- from_table & !is.na(fmt$px_cross) & !is.na(fmt$px_along) &
    !is.na(gsd_m) & gsd_m > 0
  # Only where it was actually used to size the frame — a `patb_gsd` on a row that took
  # another route says nothing about that row's footprint.
  gsd_from_patb <- gsd_from_patb & by_gsd
  if (any(gsd_from_patb)) {
    width_source[gsd_from_patb] <- ifelse(
      is.na(width_source[gsd_from_patb]),
      "gsd=patb",
      paste0(width_source[gsd_from_patb], "; gsd=patb")
    )
  }
  half_cross[by_gsd] <- fmt$px_cross[by_gsd] * gsd_m[by_gsd] / 2
  half_along[by_gsd] <- fmt$px_along[by_gsd] * gsd_m[by_gsd] / 2

  # Flight-line azimuth, for rotating the footprint onto the flight line.
  #
  # Computed for EVERY frame since fly#26. Until then it was gated on the format being
  # non-square, and that gate carried a `non_square` local computed here from the
  # FORMAT's aspect ratio rather than from the half-dimensions — because the
  # half-dimensions are NA for every camera-table row until a sizing route fills them,
  # and the DEM route fills them after this point. That reasoning is preserved in
  # `fly_rectangles()`, which is where the rotation now happens unconditionally; the
  # local itself is gone rather than left computed and unread.
  #
  # `fly_bearing()` stops rather than returning NA when its columns are absent, and
  # `fly_footprint()` requires only `scale`, so the guard belongs here.
  bearing <- rep(NA_real_, n)
  if (all(c("film_roll", "frame_number") %in% names(centroids_sf))) {
    bearing <- fly_bearing(centroids_sf)$bearing
  }
  # The `axis_aligned_no_bearing` tag is applied further down, once `no_geom` is known.
  # It describes a rectangle that was drawn, so a frame that got no rectangle must not
  # carry it — and whether a frame gets one is not decidable here, because the DEM route
  # fills the half-dimensions after this point.

  # Keyed on the half-dimensions, not on width_in: an unparseable `scale` also leaves a
  # frame with no footprint, and a frame with no footprint has had no terrain treatment
  # to report.
  #
  # A frame sized from its ground sample distance did not come from the reported scale
  # and did not come from a DEM, so it gets its own value rather than borrowing
  # `nominal_scale` \u2014 which is documented as "sized from the reported scale" and would
  # be a false claim about the one route that deliberately avoids it.
  terrain <- as.character(ifelse(is.na(half_cross), NA_character_, "nominal_scale"))
  terrain[by_gsd] <- "gsd_scaled"
  height_agl <- rep(NA_real_, n)
  dem_coverage <- rep(NA_real_, n)
  # How much the terrain under the footprint varies, for the frames the DEM sized (fly#58).
  # `dem_coverage` says how much of the footprint the DEM described; this says how much the
  # missing part could be worth, which coverage alone cannot: at a fixed coverage the
  # measured error spans 13 to 52 times between frames.
  dem_elev_sd <- rep(NA_real_, n)
  # How far the DEM would have to extend to contain the footprint, in metres (fly#58).
  # The actionable half of the pair: `dem_coverage` says how much is missing, this says
  # what to do about it. **Zero is an answer** — the DEM already spans the frame, so the
  # missing cells are interior nodata and no re-crop will help.
  dem_shortfall_m <- rep(NA_real_, n)
  # Where `height_agl` came from, or why there is none. NA wherever no DEM height was
  # judged at all: no `dem`, a frame sized from its ground sample distance, a frame the DEM
  # does not cover, or `flying_height` / `focal_length` simply missing.
  height_source <- rep(NA_character_, n)
  # The frames the "implausible" warning counted. Kept as a logical beside the column,
  # because the column also says "implausible" for terrain at or above the aircraft, which
  # is reported by a different warning with different words.
  height_refused <- rep(FALSE, n)

  if (!is.null(dem)) {
    focal_m <- centroids_sf$focal_length / 1000
    fh <- as.numeric(centroids_sf$flying_height)

    # Format width in metres, whichever way the row was resolved: `negative_size` is
    # inches, the camera table is millimetres.
    fmt_cross_m <- ifelse(is.na(width_in), fmt$width_mm / 1000, width_in * 0.0254)
    fmt_along_m <- ifelse(is.na(width_in), fmt$height_mm / 1000, width_in * 0.0254)

    # `h` is the height the frame is sized from, which is `flying_height` except where the
    # checks below replace or withhold it. Passed in rather than closed over, so nothing
    # downstream can reach past a repaired height to the raw column.
    resize <- function(e, h) {
      k <- (h - e) / focal_m
      list(cross = fmt_cross_m * k / 2, along = fmt_along_m * k / 2)
    }

    # Two passes. The first averages the DEM over the nominal-scale rectangle,
    # which yields a height above ground and so a better rectangle; the second
    # averages over that one, since the window being averaged is itself what
    # the correction changes.
    #
    # Keep the size of this in proportion. The correction as a whole moves area
    # by a median 14%; the second pass moves it by at most a further 0.53%, and
    # a third by 0.03%. It is worth one more extract, not the emphasis a bare
    # "iterates until it converges" would imply.
    # The sampling windows are built exactly as the returned footprint is — same two
    # half-dimensions, same rotation. Sampling an unrotated rectangle and returning a
    # rotated one would make `dem_coverage` and the mean elevation describe a shape the
    # caller never receives, which is the returned-versus-measured mismatch this
    # function already guards against elsewhere.
    # Which frames the DEM route may size.
    #
    # NOT `!is.na(half_cross)`. That is the nominal-scale half-side, and it is NA for
    # every row resolved from the camera table — `width_in` is NA there by definition —
    # so keying on it makes the DEM route unreachable for exactly the frames it exists
    # to serve. An inferred-format frame carries no pixel count and so has no GSD route
    # at all; the DEM is its only route, and it would have come back empty with a DEM
    # supplied and no warning.
    dem_eligible <- !by_gsd & (!is.na(half_cross) | from_table)

    # A camera-table frame has no nominal rectangle to sample the first pass over, so
    # seed one from the whole flying height — terrain at sea level, which is the largest
    # plausible window and therefore certain to contain the true footprint. The second
    # pass then averages over the rectangle the first produced, as it does for film.
    #
    # Not from a height no aircraft reaches, though. The window is as wide as the height is
    # tall, so seeding one from a `flying_height` of 75 km asks the DEM for 100 km of
    # terrain in order to discover that the height was wrong. `flying_height` is an input,
    # known before any route runs, so it is judged here and the window is never built.
    over_ceiling <- dem_eligible & is.finite(fh) & fh > fly_flying_height_max()
    seed_cross <- half_cross
    seed_along <- half_along
    need_seed <- dem_eligible & is.na(seed_cross) & !over_ceiling
    if (any(need_seed)) {
      at_sea_level <- resize(0, fh)
      seed_cross[need_seed] <- at_sea_level$cross[need_seed]
      seed_along[need_seed] <- at_sea_level$along[need_seed]
    }

    first <- fly_dem_sample(dem, fly_rectangles(coords, seed_cross, seed_along, bearing))

    # Is the height believable? (fly#54)
    #
    # The catalogue's `FLYING_HEIGHT` is 3.28084^2 too large on 1,589 film frames, which
    # this route turned into footprints 110 km across. A film frame carries a second,
    # independent statement of its height above ground — `scale x focal_length` — so the
    # two are compared, and a frame outside `fly_height_ratio_band()` is not sized from
    # its `flying_height` as it stands. Where dividing by `fly_height_slip_factor()` brings
    # it back inside, that is the slip and the corrected height is used; measured over the
    # whole catalogue the repair fires on the 1,589 and on nothing else, less the 308 the
    # roll table takes first: 299 on 1978-2000 rolls whose logbooks say x10 (fly#71), and 9
    # an adjacent frame on the same roll settles (fly#74).
    # Anywhere else the two disagree and nothing here can say which is wrong, so the frame
    # falls back to nominal scale, exactly as one with unusable metadata does.
    #
    # Judged after the FIRST pass and before the second, because the second pass samples
    # the rectangle this height implies and that is the expensive half of the mistake.
    #
    # `comparable` is keyed on the recording format and on inputs, never on `half_cross`:
    # a digital frame's `scale` is a nominal figure about a third of its true image scale,
    # so holding its height against it would refuse most of them (measured on height above
    # sea level, 94% of the catalogue's digital frames sit outside the band), and media named in
    # `format_size` may be digital too. No `media` column at all is documented as assumed
    # film, so it is compared as film.
    film_like <- if ("media" %in% names(centroids_sf)) {
      as.character(centroids_sf$media) %in% fly_film_media()
    } else {
      rep(TRUE, n)
    }
    nominal_agl <- scale_num * focal_m
    comparable <- dem_eligible & film_like & is.finite(nominal_agl) & nominal_agl > 0
    band <- fly_height_ratio_band()
    in_band <- function(r) is.finite(r) & r >= band[1] & r <= band[2]

    r_reported <- (fh - first$elev) / nominal_agl
    r_repaired <- (fh / fly_height_slip_factor() - first$elev) / nominal_agl
    # `r_reported > 0`: terrain at or above the aircraft is already its own case below,
    # with its own warning, and stays there.
    disputed <- comparable & is.finite(r_reported) & r_reported > 0 & !in_band(r_reported)

    # A frame on a roll-height the logbooks and frame spacing have settled (fly#60).
    # Consulted before #54's repair, since it names the cause for these frames rather than
    # inferring one. A height slip must still reconcile THIS frame's ratio, as #54's does;
    # a factor of 1 says the scale is the wrong field, so the ratio against that scale is
    # exactly what cannot be asked of it — but that height must still clear the ground.
    # A factor below 1 is a height recorded too LARGE (fly#71: the 1978-2000 rolls #54
    # divides by 10.764, whose logbooks read ten times less) and is held to the band like
    # any other slip. The test is `!= 1`, not `> 1`: the gate once read `> 1`, which handed
    # those frames silently to #54's repair.
    #
    # Not only `disputed` frames: a height with two digits dropped sits BELOW the terrain
    # (bc7280 is catalogued at 60 m), which `disputed` hands to the terrain-above-aircraft
    # case, so the table would never reach the frames it was measured on.
    out_of_band <- comparable & is.finite(r_reported) & !in_band(r_reported)
    # Every number in a roll-height key formatted the same way on both sides, here and for the
    # misplaced-centroid ledger below. `read.csv()` gives a table's columns as integers and the
    # frame's arrive as doubles, and `paste()` writes those differently once they are round
    # enough: 100000L is "100000", 100000 is "1e+05".
    num <- function(x) formatC(as.numeric(x), format = "f", digits = 3)
    tab_factor <- rep(NA_real_, n)
    tab_height <- rep(NA_real_, n)
    if ("film_roll" %in% names(centroids_sf) && any(out_of_band)) {
      tab <- fly_height_roll_table()
      tab_key <- paste(tab$film_roll, num(tab$flying_height), num(tab$focal_length),
                       num(tab$scale_n))
      frame_key <- paste(as.character(centroids_sf$film_roll), num(fh),
                         num(centroids_sf$focal_length), num(scale_num))
      hit <- match(frame_key, tab_key)
      # `match()` pairs NA with NA, and `paste()` turns NA into the string "NA", so a frame
      # missing any key column is kept off the table explicitly rather than by luck.
      keyed <- !is.na(centroids_sf$film_roll) & is.finite(fh) &
        is.finite(centroids_sf$focal_length) & is.finite(scale_num)
      hit[!keyed | !out_of_band] <- NA_integer_
      tab_factor <- tab$factor[hit]
      tab_height <- tab$height_m[hit]
    }
    # The logbook's height, converted — not the catalogue's times the factor, which carries
    # the catalogue's rounding: bc7280's 20,000 ft is catalogued as 60 m, and x100 of that
    # is 96 m short.
    r_tabled <- (tab_height - first$elev) / nominal_agl
    tabled <- out_of_band & is.finite(tab_factor) &
      ((tab_factor == 1 & r_reported > 0) | (tab_factor != 1 & in_band(r_tabled)))

    slipped <- disputed & !tabled & in_band(r_repaired)
    fh_used <- fh
    fh_used[tabled] <- tab_height[tabled]
    fh_used[slipped] <- fh[slipped] / fly_height_slip_factor()
    # The ceiling needs no terrain, so it applies whether or not the DEM covers the frame \u2014
    # except to a frame that HAS a scale to be held against and could not be, because the
    # DEM stops short of it. Every slipped frame on the 2003 rolls is over the ceiling (they
    # read 75 km), so without this a slipped frame off the edge of an AOI-cropped DEM is
    # told that no correction explains it when none could be tried, and stops being
    # findable as `no_dem_coverage`, which is the documented way to learn the DEM needs to
    # be bigger.
    untested <- comparable & !is.finite(first$elev)
    implausible <- (disputed & !slipped & !tabled) |
      (dem_eligible & !untested & is.finite(fh_used) & fh_used > fly_flying_height_max())
    height_refused <- implausible

    r1 <- resize(first$elev, fh_used)
    r1$cross[implausible] <- NA_real_
    r1$along[implausible] <- NA_real_
    second <- fly_dem_sample(dem, fly_rectangles(coords, r1$cross, r1$along, bearing))

    # Keep the first pass wherever the second could not improve on it, so a
    # frame is never lost to the resize alone.
    elev <- ifelse(is.na(second$elev), first$elev, second$elev)
    agl <- fh_used - elev
    candidate <- resize(elev, fh_used)

    # Classify on the half-side we would actually use, not on the inputs that
    # feed it. An NA or zero `focal_length`, or an NA `flying_height`, yields a
    # non-finite half-side that would otherwise become an empty geometry — and
    # an empty geometry here is indistinguishable from one whose recording
    # format was never resolved, so the frame would vanish under a warning
    # pointing at `format_size` rather than at its own metadata.
    #
    # `!by_gsd` is what keeps the DEM from overwriting a frame already sized from its
    # ground sample distance. Without it, passing `dem` would silently switch a digital
    # frame onto a different route — and every downstream consumer forwards `dem`, so
    # that is the ordinary path rather than an edge case. The two routes agree to about
    # 1%, but agreeing is not the same as being interchangeable: the GSD route is the
    # measurement and the DEM route is the estimate.
    #
    # `implausible` is excluded from all three by name. `unusable` is a residual — whatever
    # is eligible and neither corrected nor uncovered — so a frame taken out of `corrected`
    # for its height would otherwise land there and be reported as missing metadata.
    corrected <- dem_eligible & !implausible & is.finite(candidate$cross) &
      candidate$cross > 0 & is.finite(candidate$along) & candidate$along > 0
    uncovered <- dem_eligible & !implausible & !corrected & is.na(elev)
    unusable <- dem_eligible & !implausible & !corrected & !uncovered

    # Coverage has to describe the footprint that is actually returned. A
    # corrected frame ships the second pass's rectangle, so it takes the second
    # pass's coverage; a frame that fell back ships the nominal one, so it takes
    # the first pass's. Reading the second pass for a fallback frame is not a
    # rounding difference — terrain above the aircraft gives a negative
    # half-side, which draws a mirrored rectangle somewhere else entirely, and
    # that measured 100% coverage for a footprint only 30% covered.
    covered <- ifelse(corrected, second$covered, first$covered)
    # Read off the same pass as `covered`, for the same reason: both describe the
    # rectangle the caller receives, and a corrected frame ships the second pass's.
    spread <- ifelse(corrected, second$spread, first$spread)

    # How far the DEM falls short of each footprint, in metres (fly#58).
    #
    # Computed here, once, on the rectangle the caller will actually receive — not on the
    # one the second pass sampled, and not separately for the warning and the column. It
    # is pure geometry and needs no DEM read, so there is no reason for it to lag a resize
    # behind the way `dem_coverage` must.
    #
    # ZERO IS AN ANSWER, not an absence. A DEM whose extent already spans the footprint
    # and still returns missing cells has nodata *inside* it, which no re-crop can fix.
    # The two causes need opposite remedies and `dem_coverage` cannot tell them apart,
    # which is most of what this column is for.
    fin_cross <- half_cross
    fin_along <- half_along
    fin_cross[corrected] <- candidate$cross[corrected]
    fin_along[corrected] <- candidate$along[corrected]
    final <- fly_rectangles(coords, fin_cross, fin_along, bearing)
    has_geom <- dem_eligible & !sf::st_is_empty(final)
    if (any(has_geom)) {
      fv <- terra::vect(sf::st_transform(sf::st_sf(geometry = final[has_geom]),
                                         sf::st_crs(terra::crs(dem))))
      ed <- terra::ext(dem)
      # A geographic DEM measures the gap in DEGREES, so it is converted at the
      # footprint's own latitude — an unconverted figure reads 0.010 where the answer is
      # about a kilometre. Approximate by design: this is one scalar distance along a
      # meridian or parallel, not a reprojected rectangle, so the convention against
      # transforming a projected bbox's corners does not apply.
      lonlat <- terra::is.lonlat(dem)
      dem_shortfall_m[has_geom] <- vapply(seq_along(fv), function(i) {
        fe <- terra::ext(fv[i])
        gap <- pmax(c(ed[1] - fe[1], fe[2] - ed[2], ed[3] - fe[3], fe[4] - ed[4]), 0)
        if (lonlat) {
          m <- 111320 * cos((fe[3] + fe[4]) / 2 * pi / 180)
          gap <- gap * c(m, m, 111320, 111320)
        }
        max(gap)
      }, numeric(1))
    }

    # Every fallback keeps the frame at nominal scale rather than dropping it:
    # a frame we cannot correct is still a frame.
    if (any(uncovered)) {
      warning(
        sum(uncovered), " of ", sum(dem_eligible), " frames fall outside the DEM's ",
        "coverage and were sized from nominal scale instead. See ",
        "`footprint_terrain`.",
        call. = FALSE
      )
    }
    if (any(unusable)) {
      warning(
        sum(unusable), " of ", sum(dem_eligible), " frames have `flying_height` or ",
        "`focal_length` values that give no usable height above ground \u2014 ",
        "missing, zero, or terrain at or above the aircraft. Check that ",
        "`flying_height` is metres above sea level. Sized from nominal scale ",
        "instead. See `footprint_terrain`.",
        call. = FALSE
      )
    }
    # Terrain at or above the aircraft: the subset of `unusable` that had a height to reject.
    under_terrain <- unusable & is.finite(fh) & is.finite(elev) & fh <= elev
    # The advice above is about the height's datum. On the roll-heights fly#97 labelled
    # misplaced, the logbook pages write the catalogued height above sea level for at least 90%
    # of the frames they read, so the advice may point the wrong way for those frames (fly#99).
    # The claim is per roll-height, as the label is: not every frame on them is read by the
    # logbook (`bc77026` reads 80 of its 118 census frames, `bc77072` 1829 12 of 17), and among
    # the `r <= 0` frames under MRDEM the unread ones are `bc77072` 225 and four of
    # `bc77026`'s; `bc77087`'s page, and so its step bound, rests on fly#101's non-blind
    # read, and `bc77070`'s step margin is at the instrument's resolution. The step sentence
    # holds because every `misplaced` key is `step_overstated`, which the tests assert; the
    # generator's rule would also label `consistent_nominal` and `disagrees` keys. Named, not
    # changed: the footprint stays where the catalogue puts it, since nothing measured says
    # where the frame really is.
    if (any(under_terrain) && "film_roll" %in% names(centroids_sf)) {
      mis <- fly_height_misplaced_table()
      mis_key <- paste(mis$film_roll, num(mis$flying_height), num(mis$focal_length),
                       num(mis$scale_n))
      roll <- as.character(centroids_sf$film_roll)
      on_mis <- under_terrain & !is.na(roll) & is.finite(scale_num) &
        paste(roll, num(fh), num(centroids_sf$focal_length), num(scale_num)) %in% mis_key
      if (any(on_mis)) {
        named <- table(paste(roll[on_mis], format(fh[on_mis], trim = TRUE), "m"))
        warning(
          sum(on_mis), " of those ", sum(unusable), " frames sit on roll-heights labelled ",
          "`misplaced` in `flying_height_image_overlap_keys.csv`: ",
          paste0(names(named), " (", named, ifelse(named == 1, " frame", " frames"), ")",
                 collapse = ", "),
          ". On each of these roll-heights the logbook pages write the catalogued height ",
          "above sea level for at least 90% of the frames they read, so either it is not ",
          "above sea level as written or the frames are not where the catalogue puts them; ",
          "the photos also show the ",
          "catalogue's step between centroids is longer than the air base. Across the five ",
          "roll-heights so labelled, not every frame is read by the logbook, one rests on ",
          "a page digit settled by a read that was not blind, and one has a step margin at ",
          "the instrument's resolution. The footprint is still drawn at the catalogue's ",
          "centroid. ",
          "The list holds the roll-heights labelled so far, not a census: in a probe of ",
          "older rolls, 64-77% of consecutive catalogue steps were equal to within 0.5%. See ",
          "`inst/notes/terrain-correction.md`, \"What the frames under the terrain covered\".",
          call. = FALSE
        )
      }
    }

    repaired <- corrected & slipped
    if (any(repaired)) {
      warning(
        sum(repaired), " of ", sum(dem_eligible), " frames carry a `flying_height` about ",
        format(round(fly_height_slip_factor(), 2), nsmall = 2), " times what their scale ",
        "and `focal_length` imply \u2014 a feet-to-metres conversion applied the wrong way ",
        "round in the catalogue \u2014 and were sized from the corrected height. ",
        "`flying_height` is left as supplied; `height_agl` is the height used. ",
        "See `height_source`.",
        call. = FALSE
      )
    }
    roll_tabled <- corrected & tabled
    if (any(roll_tabled)) {
      warning(
        sum(roll_tabled), " of ", sum(dem_eligible), " frames sit on a roll whose ",
        "`flying_height` disagreement was settled by the flight logbooks or an adjacent ",
        "frame on the same roll, and the spacing between frames ",
        "(`flying_height_rolls.csv`): a height with dropped digits, recorded ten times ",
        "too large or with a leading digit added, or a ",
        "correct height beside a wrong `scale`. Sized from the measured height; ",
        "`flying_height` is left as supplied and `height_agl` is the height used. ",
        "See `height_source`.",
        call. = FALSE
      )
    }
    if (any(implausible)) {
      warning(
        sum(implausible), " of ", sum(dem_eligible), " frames have a `flying_height` that ",
        "cannot be reconciled with their reported scale and `focal_length` (more than ",
        format(band[2]), " times apart, either way), or that is above ",
        format(fly_flying_height_max()), " m, and no single correction explains it. ",
        "Nothing here can say which value is wrong, so the height was not used: they are ",
        "sized from nominal scale instead, and a frame with no reported scale to fall ",
        "back on has no footprint. Marked \"implausible\" in `height_source`.",
        call. = FALSE
      )
    }

    # A footprint hanging off the edge of the DEM still yields a mean, taken
    # from whichever part had data. That is the best estimate available and is
    # kept — but it is not the full-frame mean it would otherwise be taken for,
    # so it is reported rather than passed off silently.
    partial <- corrected & !is.na(covered) & covered < fly_dem_coverage_min()
    if (any(partial)) {
      # Two causes, two remedies, and the number that tells them apart. A DEM that stops
      # short can be re-cropped and the frame recovered exactly; one with interior nodata
      # cannot, and there is nothing for the caller to do but decide whether to keep the
      # frame. Reporting only the coverage fraction left both looking the same.
      short <- dem_shortfall_m[partial]
      need <- max(short, na.rm = TRUE)
      msg <- paste0(
        sum(partial), " of ", sum(corrected), " corrected frames are less than ",
        round(100 * fly_dem_coverage_min()), "% covered by the DEM (as little as ",
        round(100 * min(covered[partial])), "% of one footprint). Their ground ",
        "elevation is the mean of the covered part, which need not represent the whole ",
        "\u2014 measured over 11,520 truncations that costs a median 0.34% of footprint ",
        "width at 60-80% coverage and 1.5% below 20%, but up to 24% on broken ground. ")
      msg <- paste0(msg, if (need > 0) {
        paste0("The DEM stops short of ", sum(short > 0, na.rm = TRUE), " of them; ",
               "extending it by ", format(ceiling(need)), " m would contain every ",
               "footprint. See `dem_shortfall_m` for the figure per frame.")
      } else {
        paste0("The DEM already spans every one of them, so the gaps are nodata ",
               "*inside* its extent and no re-crop will help. See `dem_elev_sd` for how ",
               "much the terrain under each varies, which is what separates a costly ",
               "gap from a free one.")
      })
      warning(msg, call. = FALSE)
    }

    # From the same locals the shortfall was measured on, so the reported figure and the
    # returned geometry cannot come apart.
    half_cross <- fin_cross
    half_along <- fin_along
    height_agl[corrected] <- agl[corrected]
    # Reported for every frame that had a footprint to sample, not only the
    # corrected ones: `no_dem_coverage` is a measured zero, and leaving it NA
    # makes the documented "filter on dem_coverage" workflow impossible.
    #
    # Excluding `by_gsd`, though. A DEM was sampled under those frames, but the number
    # describes a window that had no bearing on the geometry returned — the footprint
    # came from the pixel count and the ground sample distance. Reporting it would be a
    # coverage figure for a shape the caller never receives.
    dem_coverage[dem_eligible] <- covered[dem_eligible]
    dem_elev_sd[dem_eligible] <- spread[dem_eligible]
    terrain[dem_eligible] <- "nominal_scale"
    terrain[corrected] <- "dem_agl"
    terrain[uncovered] <- "no_dem_coverage"
    terrain[unusable] <- "nominal_scale"

    height_source[corrected] <- "reported"
    height_source[repaired] <- "corrected_unit_slip"
    height_source[roll_tabled] <- "corrected_roll_table"
    height_source[implausible] <- "implausible"
    # Terrain at or above the aircraft is a height that was supplied and rejected, so it is
    # findable the same way. Missing or zero metadata is not: there was no height to doubt.
    height_source[under_terrain] <- "implausible"
  }

  # A frame with no rectangle has had no terrain treatment to report, whichever route
  # failed to produce one. Keeping the invariant "footprint_terrain is NA exactly where
  # the geometry is empty" is what lets a caller read the column at all.
  no_geom <- is.na(half_cross) | is.na(half_along) | half_cross <= 0 | half_along <= 0

  # Now, not up beside `bearing`: the tag describes a rectangle that was actually drawn
  # axis-aligned, and only here is it known which frames got a rectangle at all. Tagging
  # earlier put "; axis_aligned_no_bearing" on withheld and unsizeable frames, which have
  # no footprint to be aligned with anything. `bearing` itself was final up there; what
  # was not was `no_geom`, since the DEM route fills the half-dimensions in between.
  drawn_no_bearing <- !no_geom & !is.finite(bearing)
  if (any(drawn_no_bearing)) {
    # `ifelse()`, not `paste0()`: film never touches the camera table, so its
    # `width_source` is `NA_character_`, and `paste0(NA_character_, "; x")` returns the
    # literal string "NA; x" rather than NA. That would ship the four characters "NA; "
    # in a user-facing column on every bearingless film frame.
    width_source[drawn_no_bearing] <- ifelse(
      is.na(width_source[drawn_no_bearing]),
      "axis_aligned_no_bearing",
      paste0(width_source[drawn_no_bearing], "; axis_aligned_no_bearing")
    )
  }

  terrain[no_geom] <- NA_character_
  height_agl[no_geom] <- NA_real_
  dem_coverage[no_geom] <- NA_real_
  dem_elev_sd[no_geom] <- NA_real_
  dem_shortfall_m[no_geom] <- NA_real_
  # `height_source` names the height `height_agl` came from, so it goes with it — except
  # "implausible", which says why a frame has NO height and, like `width_source` on a
  # refused camera, is the only thing on the row explaining the empty geometry.
  height_source[no_geom & !(height_source %in% "implausible")] <- NA_character_
  # And the bearing, for the same reason #30 gave for the other three: a frame that was
  # never placed has no rotation to report. Without this, `is.finite(footprint_bearing)`
  # — which `fly_georef()` uses to mean "this ring was rotated" — is TRUE for a frame
  # that has no ring at all, and is correct only because `fly_georef()` happens to skip
  # empty footprints first. Make the predicate true by construction, not by luck.
  bearing[no_geom] <- NA_real_

  # A frame whose format resolved but which could not be sized is the quiet case: its
  # `footprint_basis` names a real format and `width_source` names a calibration, so
  # nothing about the row says the geometry is empty. It is not covered by the
  # unknown-format warning above, and with no `dem` it is covered by none of the terrain
  # warnings either.
  # Split by cause: a film frame reaches this state through an unparseable `scale`, and
  # telling its owner to supply a ground sample distance points at the wrong column.
  #
  # Not a frame whose height was refused: it was given every column this asks for, and has
  # already been reported by the warning that says what was wrong with one of them and
  # that it has no footprint. Keyed on the frames THAT warning counted, not on
  # `height_source == "implausible"`: terrain above the aircraft carries the same label
  # but is reported as "sized from nominal scale instead", which for a camera-table frame
  # is not true, so this warning is the only one telling its owner the frame is gone.
  unsized_digital <- from_table & no_geom & !height_refused
  unsized_film <- !is.na(width_in) & no_geom
  if (any(unsized_digital)) {
    warning(
      sum(unsized_digital), " of ", n, " frames have a known recording format but no ",
      "way to size it, so they have no footprint. A digital frame needs either a ",
      "`ground_sample_distance` and a calibrated pixel count, or `dem` together with ",
      "`flying_height` and `focal_length`. See `footprint_basis` and `width_source`.",
      call. = FALSE
    )
  }
  if (any(unsized_film)) {
    warning(
      sum(unsized_film), " of ", n, " frames have a known recording format but no ",
      "usable `scale`, so they have no footprint. Expected a value like \"1:12000\".",
      call. = FALSE
    )
  }

  # Assign the reporting columns onto the attribute frame rather than passing
  # them to `st_sf()` as trailing arguments. `st_sf()` builds its attribute
  # frame with `else if (inherits(x[[1]], c("tbl_df", "tbl"))) x[[1]]`, so a
  # tibble first argument means every trailing named column is silently
  # discarded — and `bcdata::collect()` returns a tibble, which is to say the
  # package's own documented data source (#35). Inside `x[[1]]` they survive,
  # and the caller keeps the class they passed in.
  attrs <- sf::st_drop_geometry(pts_3005)
  attrs$footprint_basis <- basis
  attrs$footprint_terrain <- terrain
  attrs$width_source <- width_source
  # The azimuth the ring was rotated onto, or NA where it was drawn axis-aligned. This
  # is the fact `fly_georef()` needs, and it is not derivable from the geometry: a
  # rectangle rotated onto a due-north heading is still axis-parallel, and a square gives
  # nothing away at all. Recorded rather than re-inferred.
  attrs$footprint_bearing <- bearing
  attrs$height_agl <- height_agl
  attrs$dem_coverage <- dem_coverage
  attrs$dem_elev_sd <- dem_elev_sd
  attrs$dem_shortfall_m <- dem_shortfall_m
  attrs$height_source <- height_source

  result <- sf::st_sf(
    attrs,
    geometry = fly_rectangles(coords, half_cross, half_along, bearing)
  )

  sf::st_transform(result, input_crs)
}
