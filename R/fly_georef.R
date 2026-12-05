#' Georeference airphoto images to footprint polygons
#'
#' Warps images to their estimated ground footprint using GCPs (ground control
#' points) derived from [fly_footprint()]. Produces georeferenced GeoTIFFs in
#' BC Albers (EPSG:3005). Works with thumbnails and full-resolution scans.
#'
#' @param fetch_result A tibble returned by [fly_fetch()], with columns
#'   `airp_id`, `dest`, and `success`.
#' @param photos_sf The same sf object passed to `fly_fetch()`, with a
#'   `scale` column for footprint estimation. If a `rotation` column is
#'   present, per-photo rotation values are used (see **Rotation** below).
#'   Geometry must be POINT — the ground footprint is estimated *from* a
#'   centroid, so passing footprints back in is refused rather than coerced.
#' @param dest_dir Directory for output GeoTIFFs. Created if it does not
#'   exist.
#' @param overwrite If `FALSE` (default), skip files that already exist. Any existing
#'   file is trusted: see **Output files** for one left by a killed run of an earlier version.
#' @param mask How to handle the black collar around the exposed frame. `"border"`
#'   (default) masks it with [fly_mask()]; `"none"` warps unmasked, applying `srcnodata`
#'   to every frame as before v0.11.0. Output carries an alpha band either way.
#' @param mask_threshold How close to black a pixel must be to count as collar. Passed
#'   to [fly_mask()]; the default is measured, see there.
#' @param srcnodata Source nodata value passed to GDAL warp, matched **exactly**, or
#'   `NULL` (default). With `mask = "none"` it applies to every frame. With
#'   `mask = "border"` it is the **fallback**: it applies only to a frame whose mask
#'   [fly_mask()] declined, and never alongside a mask that ran (see **Nodata handling**).
#'   On its own it is close to useless as a collar mask: scanned black runs 3-12, so
#'   `"0"` masked a median of 0.16% of a frame against the 3.11% actually there, and 128
#'   of 264 measured frames had under a tenth of their collar removed.
#' @param dem Optional elevation raster passed to [fly_footprint()], sizing each
#'   frame from its height above ground instead of the reported scale. See the
#'   **Terrain** section of [fly_footprint()].
#' @param rotation Image rotation in degrees clockwise. One of `"auto"`,
#'   `0`, `90`, `180`, or `270`. **Applies only to frames whose footprint was
#'   drawn axis-aligned**, which since v0.9.0 means only frames for which no
#'   flight bearing could be computed — a single frame, or one whose
#'   neighbours are not adjacent by `frame_number`. Every frame that *was*
#'   rotated onto a bearing takes its mapping from the ring instead, so this
#'   argument does not reach it. `"auto"` (default) derives a 90°-quantized
#'   rotation from the bearing; with the bearing now carried by the geometry,
#'   that formula only ever sees bearingless frames and returns its `NA`
#'   default of 180. A `rotation` column in `photos_sf` overrides everything,
#'   rotated or not, including the measured film table (see **Rotation**).
#'   Carrying a film-era `rotation` column into a batch of
#'   digital frames overrides the correct mapping with the wrong one — drop
#'   the column, or set it to `NA` for those rows.
#' @return A tibble with columns `airp_id`, `source`, `dest`, and `success`.
#'
#' @details
#' Each image's four corners are mapped to the corresponding footprint
#' polygon corners computed by [fly_footprint()] in BC Albers. GDAL
#' translates the image with GCPs then warps to the target CRS using
#' bilinear resampling.
#'
#' **Rotation:** the corner mapping depends on whether [fly_footprint()] rotated
#' the ring onto a flight bearing, which `footprint_bearing` records. It is not
#' decidable from the geometry — a rectangle rotated onto a due-north heading is
#' still axis-parallel, and a square gives nothing away at any bearing.
#'
#' A **rotated non-square** footprint — a digital frame with a bearing — uses a
#' fixed mapping: the top-left pixel maps to the ring's rear-left corner, so the
#' top of the image points 270° round from the heading. Measured in fly#38 on
#' both bundled cameras by three independent routes, which agree.
#'
#' A **rotated square** footprint — a film frame with a bearing — takes its
#' **roll's measured rotation**, and is **skipped with a warning** when there is
#' none. There is no film constant: the mapping is flight-relative but differs
#' between rolls, and fly#53 measured it per roll by adjacent-frame overlap over
#' a stratified sample of the catalogue. `inst/extdata/film_rotations.csv` ships
#' the 57 rolls that met the rule — 44 at 90, 11 at 270, 2 at 0 — and
#' `film_rotations_excluded.csv` lists every other film roll in the catalogue
#' snapshot with the reason it is not shipped, which the warning names. A roll in
#' neither was added to the catalogue since.
#'
#' The shipped values fall into eras (270 for the 305 mm rolls of 1964-73, 0 for
#' the two 153 mm rolls of 1967-68, 90 from 1974) with an exception — bcc00116
#' (2000) is 270 — and three unshipped rolls each have a decisive leg against their
#' era too, so nothing is inferred for a roll that was not measured. A wrong mapping
#' writes a valid GeoTIFF over the right ground with the picture turned a quarter
#' or half turn, which nothing downstream would report, so the frame is refused
#' instead, as fly refuses an unknown recording format in [fly_footprint()].
#'
#' For a roll the table does not cover, measure it with [fly_rotation_calibrate()]
#' and join the result, or set the column yourself after checking one frame against
#' known ground:
#' ```
#' cal <- fly_rotation_calibrate(roll)            # the roll's catalogue rows
#' roll$rotation <- cal$rotation[match(roll$film_roll, cal$film_roll)]
#' ```
#'
#' **Precedence** for a rotated film frame: a non-`NA` `rotation` column value, then
#' the shipped table, then refusal. The scalar `rotation` argument never reaches it.
#' Values were measured on the public thumbnails; a full-resolution scan delivered in
#' another orientation is not covered.
#'
#' Every non-`NA` value in that column must be 0, 90, 180 or 270; anything else
#' is an error naming the value, rather than a rotation silently applied as
#' something other than what was written. **The column's meaning changed in
#' v0.9.0**: it used to shift corners on an axis-aligned square, and now shifts
#' them on a ring already rotated onto the bearing, so a value calibrated by eye
#' against an older release no longer means the same thing and must be
#' re-checked.
#'
#' An **unrotated** footprint — no bearing could be computed — keeps the old
#' behaviour: axis-aligned, with `rotation` (or its `"auto"` default of 180)
#' choosing which edge the top of the image maps to. `0` is north, `90` east,
#' `180` south, `270` west. It is warned about, because an axis-aligned
#' footprint is only correct if the flight line happened to run cardinally.
#'
#' A frame whose delivered image aspect disagrees with its footprint's by more
#' than 8% is **skipped with a warning** rather than written stretched — the
#' failure a wrong mapping produces is a valid GeoTIFF over the right ground,
#' squashed by the aspect ratio squared, which nothing downstream would report.
#' The threshold sits between the largest disagreement a legitimate frame
#' produces (a full-resolution 9-inch scan carrying the negative's rebate, about
#' 6.7%) and the smallest that must be caught (a Leica DMC II frame sized through
#' `format_size` onto a square footprint, 9.95%). It applies to square footprints
#' too: a square one has no pairing to get wrong, but a digital frame sized
#' through `format_size` lands on one, and that is the unknown-camera case — so
#' gating on shape would switch the check off exactly where it is needed.
#'
#' A footprint built without a flight bearing is drawn axis-aligned and is
#' therefore georeferenced as though the flight line ran due north.
#' [fly_bearing()] needs a frame that is **adjacent by `frame_number`** on the
#' same roll, so this is the ordinary result of georeferencing a single frame on
#' its own, or a sample of a roll rather than a contiguous run. It is warned
#' about, for film as well as digital.
#'
#' **Nodata handling:** two sources of unwanted black pixels, handled separately.
#'
#' 1. **Warp fill** — GDAL creates pixels outside the rotated source frame. Every output
#'    carries an alpha band (`-dstalpha`) marking them, so **grayscale is written as 2
#'    bands and RGB as 4** for a Byte grayscale or RGB source. Grayscale used
#'    `-dstnodata 0` before v0.19.0, and GDAL kept a genuine 0 inside the frame from
#'    reading as fill by rewriting it as 1 — silently on sf's GDAL 3.8.5 — or, where
#'    `srcnodata = "0"` was also given, deleted it. A value cannot be both content and
#'    the fill marker.
#' 2. **The frame collar** — film holder edges, fiducial marks and chamfered corners.
#'    Since v0.11.0 this is [fly_mask()]: a flood fill seeded from the image border, so
#'    only darkness *reachable from the edge* is masked and interior dark water survives.
#'
#' **What this replaced, and why the old paragraph here was wrong.** Until v0.11.0 the
#' collar was handled by `srcnodata = "0"`, documented as masking the borders at the cost
#' of losing real black pixels. Measured over 264 thumbnails, **both halves were false**:
#' exact-zero matching removed a median of 0.16% of a frame where 3.11% of collar was
#' present, so it did not mask the borders — and the real black it was said to cost is a
#' median 0.16% of the frame, which *is* the collar rather than shadow.
#'
#' **`srcnodata` with `mask = "border"` is a per-frame fallback, never a second mask.**
#' [fly_mask()] declines some frames — among them an unreadable or non-8-bit source, and a
#' mask that floods into the interior; `fly_mask()`'s `reason` column lists every path —
#' and a declined frame is warped unmasked. Given no
#' `srcnodata`, its collar is written as opaque data. Given one, the declined frame is
#' warped with `-srcnodata` and every masked frame with `-srcalpha` alone. The two are
#' never handed to GDAL together, because GDAL would apply both and the mask would lose:
#' on a synthetic frame carrying an 11x11 block of true black, adding `-srcnodata "0 0 0"`
#' to the masked warp removed exactly those 121 pixels. Before v0.19.0 this pair was
#' refused on the premise that both reached GDAL; they never did.
#'
#' "Declined" means [fly_mask()] returned `masked = FALSE`; an error inside it fails the
#' frame instead. A declined frame given no `srcnodata` is warned about, since its collar
#' reaches the output as data. The fallback is a weak last resort: it matches **exact**
#' values only, so it catches a collar written at exactly 0 and misses one scanned at
#' 3-12, and on the frame it reaches it also removes any true black inside the frame. On
#' all 10,105 public thumbnails measured (the 264 `mask_threshold` was calibrated on among
#' them), the mask declined none.
#'
#' **Accuracy:** footprints assume a nadir camera angle, and without `dem`
#' they also assume flat terrain. Passing `dem` sizes each frame from its
#' height above ground, which on steep ground is the larger of the two error
#' terms — but the images stay approximate either way, useful for visual
#' context rather than survey-grade positioning. See the **Terrain** section
#' of [fly_footprint()].
#'
#' **Output files:** each frame is warped to a hidden temporary GeoTIFF
#' (`.<name>.partial.<random>.tif`) in `dest_dir`, and renamed to its final name only once
#' the warp has finished, so a GeoTIFF at the final name is always complete (fly#114). Where
#' an existing output is a symlink, the temporary file goes beside the file it points at,
#' which is replaced, and the link is kept; on Windows only where [normalizePath()] resolves
#' the link, which it does not on a mapped network drive. A warp that errors
#' or is interrupted removes its temporary file. A process killed outright (an OOM kill,
#' `kill -9`) can leave one behind, which nothing reads and which is safe to delete.
#' Re-running a frame with `overwrite = TRUE` also takes the new footprint's grid; before
#' this, the warp was written into the existing file, which kept its old extent. A file cut
#' short by an earlier version of fly still sits at its final name, and `overwrite = FALSE`
#' reuses it: re-run with `overwrite = TRUE` if an earlier run was killed.
#'
#' @examples
#' centroids <- sf::st_read(system.file("testdata/photo_centroids.gpkg", package = "fly"))
#'
#' # Frames 231 and 232 of bc5282 are adjacent, so they get a flight bearing and
#' # their footprints are rotated onto it. bc5282 is a measured roll, so its
#' # rotation comes from the shipped table; an unmeasured roll would be refused.
#' pair <- centroids[centroids$film_roll == "bc5282" &
#'                     centroids$frame_number %in% c(231, 232), ]
#'
#' fetched <- fly_fetch(pair, type = "thumbnail", dest_dir = tempdir())
#' georef <- fly_georef(fetched, pair, dest_dir = tempdir())
#' georef
#'
#' @export
fly_georef <- function(fetch_result, photos_sf,
                       dest_dir = "georef", overwrite = FALSE,
                       mask = c("border", "none"),
                       mask_threshold = fly_mask_threshold(),
                       srcnodata = NULL, rotation = "auto", dem = NULL) {
  if (!all(c("airp_id", "dest", "success") %in% names(fetch_result))) {
    stop("`fetch_result` must be output from `fly_fetch()`.", call. = FALSE)
  }

  mask <- match.arg(mask)
  # `srcnodata` alongside `mask = "border"` is the fallback for frames whose mask declines,
  # not a second mask: `fly_georef_warp_opts()` emits one or the other per frame, never
  # both. Refused before v0.19.0 on the mistaken premise that both reached GDAL (fly#69).
  if (identical(mask, "border")) fly_check_threshold(mask_threshold, "mask_threshold")

  auto_rotation <- identical(rotation, "auto")
  if (!auto_rotation) {
    rotation <- as.integer(rotation)
    if (!rotation %in% c(0L, 90L, 180L, 270L)) {
      stop("`rotation` must be one of \"auto\", 0, 90, 180, 270.", call. = FALSE)
    }
  }

  # Before dir.create(), so a rejected input does not leave an empty output
  # directory behind. Guarded here as well as inside fly_footprint() so the
  # message names the argument this caller actually typed. See fly#37.
  fly_check_points(photos_sf, "photos_sf")

  dir.create(dest_dir, recursive = TRUE, showWarnings = FALSE)

  # Build footprints in BC Albers
  footprints <- fly_footprint(photos_sf, dem = dem) |> sf::st_transform(3005)
  fly_warn_unsized(footprints, "georeferencing")

  # Classify every footprint once, before any per-row work, and three ways rather than
  # two. `fly_is_square()` reports an EMPTY geometry as square — defensible, since a
  # shapeless thing has no unequal sides — so squareness alone cannot stand in for
  # "has ground control". Keeping empty separate means neither branch below inherits the
  # other's answer, and `georef_one()` is never handed a ring it cannot index.
  empty_fp   <- sf::st_is_empty(sf::st_geometry(footprints))
  non_square <- !empty_fp & !fly_is_square(footprints)

  # Whether the ring was rotated onto a flight bearing, which since fly#26 is the fact
  # the corner mapping turns on. Squareness used to stand in for it and no longer can:
  # film is rotated too now, so square and unrotated have come apart.
  #
  # Read from the column rather than re-inferred from the geometry, because the geometry
  # cannot answer it — a rectangle rotated onto a due-north heading is still
  # axis-parallel, and a square gives nothing away at any bearing. `fly_footprint()` NAs
  # this wherever it drew no ring, so `is.finite()` means "was rotated" by construction.
  rotated <- if ("footprint_bearing" %in% names(footprints)) {
    is.finite(footprints$footprint_bearing)
  } else {
    rep(FALSE, nrow(footprints))
  }

  # A non-square footprint that never got a bearing is drawn axis-aligned, so it is
  # georeferenced as though the aircraft flew due north. `fly_bearing()` needs a
  # neighbour, so this is the ordinary result of georeferencing one frame on its own —
  # not an exotic case. Named rather than left to be discovered from a rotated image.
  # Read from `rotated` and `empty_fp` rather than by grepping `width_source`, which was
  # gated on `non_square` and so never fired for film — and film is now rotated, so it
  # needs the warning as much as digital does. A frame with no ring is not mentioned:
  # it is covered by `fly_warn_unsized()` above and has no orientation to be wrong about.
  no_bearing <- !rotated & !empty_fp
  if (any(no_bearing)) {
    warning(
      sum(no_bearing), " of ", nrow(footprints), " frames have a footprint but no ",
      "flight bearing, so they are drawn axis-aligned and georeferenced as though the ",
      "flight line ran due north. `fly_bearing()` needs a frame whose `frame_number` is ",
      "ADJACENT on the same roll, so pass neighbouring frames rather than a sample.",
      call. = FALSE
    )
  }

  # Match fetch results to photos by airp_id
  ids <- fetch_result$airp_id

  # Per-photo rotation: column overrides auto/default

  # `has_rotation_col` is set again by the auto path below, after which nothing can tell
  # a user-supplied column from a bearing-derived one. Capture the distinction here,
  # while it still exists: a user value overrides the measured digital rotation, a
  # bearing-derived one must not.
  user_rotation_col <- "rotation" %in% names(photos_sf)
  has_rotation_col <- user_rotation_col

  # The argument is checked above; the column never was, and this function now makes it
  # the highest-precedence input for a digital frame. `rotation %/% 90` turns 360 into a
  # five-element shift and `fly_georef_gcps()` then indexes out of bounds — swallowed by
  # the per-frame `tryCatch` below into a message naming neither the column nor the
  # value. 45 and -90 are worse: they shift by zero and georeference silently wrong.
  # Normalised once, here, and read from this vector everywhere below. `as.character()`
  # first because `as.integer()` on a factor returns its level code — a `rotation` column
  # read from a CSV as a factor would otherwise validate as 180 and then be *applied* as
  # 1. Converting in two places is how those come apart.
  user_rot <- NULL
  if (user_rotation_col) {
    raw <- as.character(photos_sf[["rotation"]])
    user_rot <- suppressWarnings(as.integer(raw))
    # A value that was supplied but did not parse must be refused, not quietly turned
    # into NA. `is.na(user_rot) & !is.na(raw)` is that case; excluding it from `bad`
    # would let "ninety" through as "no preference", which is a different instruction.
    bad <- (!is.na(user_rot) & !user_rot %in% c(0L, 90L, 180L, 270L)) |
      (is.na(user_rot) & !is.na(raw))
    if (any(bad)) {
      stop("`photos_sf$rotation` must be NA or one of 0, 90, 180, 270. Got: ",
           paste(unique(raw[bad]), collapse = ", "), ".", call. = FALSE)
    }
    # Written back so there is exactly ONE parse. Leaving the raw column in place and
    # converting again at the read sites is how a factor validates as 180 and is then
    # applied as its level code — the read below is not the only one.
    photos_sf[["rotation"]] <- user_rot
  }

  # Auto-compute bearing → rotation when needed
  if (auto_rotation && !has_rotation_col) {
    if (all(c("film_roll", "frame_number") %in% names(photos_sf))) {
      photos_sf <- fly_bearing(photos_sf)
      photos_sf$rotation <- bearing_to_rotation(photos_sf$bearing)
      has_rotation_col <- TRUE
    } else {
      message("No film_roll/frame_number columns for auto rotation, using 180")
      rotation <- 180L
      auto_rotation <- FALSE
    }
  }

  # The measured per-roll film rotations (fly#53), consulted only for a rotated square
  # footprint that carries no user value. Read once, matched once.
  film_rolls <- if ("film_roll" %in% names(photos_sf)) {
    as.character(photos_sf[["film_roll"]])
  } else {
    rep(NA_character_, nrow(photos_sf))
  }
  film_tab <- fly_film_rotation_table()
  table_rot <- film_tab$rotation[match(film_rolls, film_tab$film_roll)]

  results <- dplyr::tibble(
    airp_id = ids,
    source  = fetch_result$dest,
    dest    = NA_character_,
    success = FALSE
  )

  for (i in seq_len(nrow(results))) {
    if (!fetch_result$success[i]) next
    src <- results$source[i]
    if (is.na(src) || !file.exists(src)) next

    out_file <- file.path(dest_dir,
                          sub("\\.[^.]+$", ".tif", basename(src)))
    results$dest[i] <- out_file

    if (!overwrite && file.exists(out_file)) {
      results$success[i] <- TRUE
      next
    }

    # Find matching footprint
    fp_idx <- which(photos_sf[["airp_id"]] == results$airp_id[i])
    if (length(fp_idx) == 0) next
    j <- fp_idx[1]

    # No footprint means no ground control to warp onto; leave success = FALSE rather
    # than writing a GeoTIFF positioned by a format we could not resolve. Checked before
    # anything reads the ring.
    if (empty_fp[j]) next
    fp <- footprints[j, ]

    # A user-supplied `rotation` column overrides everything, square or not — the
    # documented escape hatch. Everything else depends on the footprint's shape:
    # a non-square ring already carries its bearing (see `fly_rectangles()`), so
    # applying `bearing_to_rotation()` on top would count it twice.
    user_val <- if (user_rotation_col) user_rot[j] else NA_integer_

    # A rotated SQUARE footprint — film — takes the roll's measured rotation from the
    # shipped table, and is refused when the table has none and the caller supplied none.
    # Handled here as its own statement rather than as a branch of the `rot <-` chain
    # below, because a refusal does not produce a rotation: it skips the frame, and a
    # `next` buried inside an assigned `if` reads as though it returned one.
    film_branch <- rotated[j] && !non_square[j]
    if (is.na(user_val) && film_branch && is.na(table_rot[j])) {
      warning(fly_film_refusal(basename(src), footprints$footprint_bearing[j],
                               film_rolls[j], photos_sf[["media"]][j]),
              call. = FALSE)
      next
    }

    rot <- if (!is.na(user_val)) {
      user_val
    } else if (film_branch) {
      table_rot[j]
    } else if (rotated[j] && non_square[j]) {
      fly_digital_rotation()
    } else if (has_rotation_col) {
      val <- as.integer(photos_sf[["rotation"]][j])
      if (is.na(val)) {
        if (auto_rotation) 180L else rotation
      } else {
        val
      }
    } else {
      rotation
    }

    results$success[i] <- tryCatch(
      georef_one(src, fp, out_file, srcnodata = srcnodata, rotation = rot,
                 mask = mask, mask_threshold = mask_threshold),
      error = function(e) {
        message("Failed to georef ", basename(src), ": ", e$message)
        FALSE
      }
    )
  }

  n_ok <- sum(results$success)
  message("Georeferenced ", n_ok, " of ", nrow(results), " images")
  results
}

#' Georeference a single image to a footprint polygon
#' @noRd
georef_one <- function(src, fp, out_file, srcnodata = NULL, rotation = 180,
                       mask = "border", mask_threshold = fly_mask_threshold()) {
  # Footprint ring, in the order `fly_rectangles()` guarantees: rows 1-4 are BL, BR, TR,
  # TL **in the rectangle's own frame**. For a rotated (non-square) footprint that frame
  # is the flight line's, so they are rear-left, rear-right, front-right, front-left.
  coords <- sf::st_coordinates(fp)[1:4, , drop = FALSE]

  # Read image dimensions and band count via GDAL, through the same two helpers
  # `fly_mask()` uses — a second regex here is the same fact parsed twice, and the naive
  # band count reports ONE band for a file with none (`gregexpr()` returns -1).
  info <- fly_gdal_info(src)
  px <- fly_gdal_dim(info)
  if (is.null(px)) return(FALSE)
  ncol_px <- px[1]
  nrow_px <- px[2]

  n_bands <- fly_gdal_bands(info)
  is_rgb <- n_bands >= 3

  # Build GCP args from the pixel-to-ground correspondence.
  gcp <- fly_georef_gcps(ncol_px, nrow_px, coords, rotation)
  # Refuse a mapping that pairs the image's axes with the wrong footprint edges. It
  # would still produce a valid GeoTIFF, in the right CRS, over the right ground — just
  # squashed by the aspect ratio squared, which nothing downstream would report. Catches
  # a camera delivering an orientation this was not measured on, and a frame sized from
  # an inferred format that does not match the camera that actually took it.
  #
  # The tolerance is what makes this safe on film, and it is set from measurements
  # rather than picked. A square footprint has no pairing to get wrong, but a scan
  # carrying the negative's rebate is genuinely a few percent off square, and a gate on
  # shape would switch the check off for a digital frame sized through `format_size`
  # into a square footprint — exactly the unknown-camera case this exists to catch.
  #
  #   |log| off isotropic     what it is
  #   0.0000                  bundled film thumbnails, 1250 x 1250
  #   0.0645                  a full-resolution 9-inch scan at 9600 x 9000
  #   0.0770                  this tolerance
  #   0.0949                  the TIGHTEST case that must be caught — a Leica DMC II
  #                           frame sized through `format_size` onto a square footprint
  #   0.1898                  the tightest mispairing on a frame's own footprint,
  #                           the same DMC II at 1.0995 squared
  #   0.4421                  a portrait UltraCam frame on a square footprint
  #
  # The admissible band is narrow — (1.0667, 1.0995) — because a square-footprint DMC II
  # frame is only slightly more eccentric than a badly rebated film scan. Checked against
  # every row of `camera_formats.csv`, fallback rows included, not just the two cameras
  # the bundled fixture happens to carry.
  aniso <- fly_gcp_anisotropy(gcp, ncol_px, nrow_px)
  if (!is.finite(aniso) || abs(log(aniso)) > log(fly_gcp_stretch_max())) {
    warning(basename(src), ": image is ", round(ncol_px / nrow_px, 3),
            ":1 but the corner mapping would stretch it by ", round(aniso, 3),
            "x. Skipped rather than written squashed. ",
            "See `inst/notes/georeferencing.md`.",
            call. = FALSE)
    return(FALSE)
  }

  # `unname()` matters: the ring arrives from `sf::st_coordinates()` carrying X/Y
  # dimnames, and without it the option vector handed to GDAL is named. Harmless to
  # GDAL, but it makes the args unequal to a plain character vector under `identical()`,
  # which is what the parity test compares.
  gcp_args <- character(0)
  for (j in seq_len(nrow(gcp))) {
    gcp_args <- c(gcp_args, "-gcp", as.character(unname(gcp[j, ])))
  }

  # Step 1: mask the frame collar, if asked. Done on the SOURCE, before any GCP or warp
  # step touches it: the mask fraction is a property of the photograph, and measuring it
  # after the warp would count GDAL's fill outside the rotated frame — nearly half the
  # output on a 45-degree bearing. `fly_mask_one()` warns and declines on its own guards,
  # and a declined mask simply leaves the unmasked source in place.
  masked   <- FALSE
  warp_src <- src
  if (identical(mask, "border")) {
    mask_file <- tempfile(fileext = ".tif")
    on.exit(unlink(mask_file), add = TRUE)
    res <- fly_mask_one(src, mask_file, mask_threshold)
    if (isTRUE(res$masked) && file.exists(mask_file)) {
      warp_src <- mask_file
      masked <- TRUE
    } else if (is.null(srcnodata)) {
      # The worst of the four mask x srcnodata outcomes (fly#69): no mask and no fallback,
      # so the collar is warped in as opaque data. Not every decline path warns inside
      # `fly_mask_one()` — a non-Byte source returns quietly — so it is named here.
      warning(basename(src), ": the frame-border mask declined (", res$reason, ") and ",
              "no `srcnodata` was given, so the collar is written as image data. Pass ",
              "`srcnodata` as a fallback for such frames. ",
              "See `inst/notes/border-masking.md`.", call. = FALSE)
    }
  }

  # Step 2: translate with GCPs. A VRT rather than a GeoTIFF — it carries a `<GCPList>`
  # that gdalwarp reads, and at 9600 x 9000 x 4 it is the difference between roughly
  # 350 MB and 700 MB of scratch per frame, since masking already materialises one copy.
  tmp_file <- tempfile(fileext = ".vrt")
  on.exit(unlink(tmp_file), add = TRUE)

  sf::gdal_utils("translate",
    source = warp_src,
    destination = tmp_file,
    options = c("-of", "VRT", "-a_srs", "EPSG:3005", gcp_args)
  )

  # Step 3: warp to the target CRS, into a temporary file, and rename it into place only
  # once gdalwarp has returned (fly#114). Written straight to `out_file`, a warp killed
  # partway left a file that read as zeros, and `overwrite = FALSE` then reused it as a
  # success. The temporary file sits beside the file being replaced, so the rename stays on
  # one filesystem, where it is atomic. Unique per call, never a fixed name: gdalwarp writes
  # INTO an existing destination and keeps its grid, so a fixed name would inherit a
  # leftover from a killed run, exactly as warping onto an existing `out_file` under
  # `overwrite = TRUE` used to. A `.tif` extension and `-of GTiff` so the format is never
  # guessed.
  #
  # An existing `out_file` is resolved first, so a symlink's target is what gets replaced:
  # renaming onto the link itself would swap the link for a plain file and leave the file it
  # pointed at stale, while reporting success (code-check round 1). `normalizePath()`, not
  # `Sys.readlink()`, which is "" for every path on Windows (code-check round 3). A dangling
  # link does not exist, so it is replaced like a plain file.
  dest <- out_file
  if (file.exists(out_file)) dest <- normalizePath(out_file, mustWork = TRUE)
  tmp_out <- tempfile(
    pattern = paste0(".", tools::file_path_sans_ext(basename(dest)), ".partial."),
    tmpdir = dirname(dest), fileext = ".tif"
  )
  # A sidecar GDAL may write beside it would not travel with the rename, so it goes too.
  on.exit(unlink(c(tmp_out, paste0(tmp_out, ".aux.xml"))), add = TRUE)

  # `sf::gdal_utils()` raises when GDAL reports failure, so a failed warp never reaches the
  # rename.
  sf::gdal_utils("warp",
    source = tmp_file,
    destination = tmp_out,
    options = c("-of", "GTiff", fly_georef_warp_opts(n_bands, srcnodata, masked))
  )

  if (!(file.exists(tmp_out) && file.size(tmp_out) > 0)) return(FALSE)
  # A rename gives `dest` the new file's permissions, so a group-writable output would come
  # back without group write (code-check round 3). Carry the old mode over.
  if (file.exists(dest)) Sys.chmod(tmp_out, file.info(dest)$mode, use_umask = FALSE)
  if (!fly_rename_into(tmp_out, dest)) return(FALSE)
  file.exists(out_file) && file.size(out_file) > 0
}

#' Move a finished file onto its final name
#'
#' `file.rename()` replaces an existing target where permissions allow, and within one
#' directory it is atomic on Unix. No delete-then-rename fallback: where a rename fails
#' (a target held open on Windows), deleting first would only destroy a previous good
#' output, leaving the frame worse off than reporting failure. Split out so the failure
#' path is testable: base functions cannot be mocked.
#'
#' @param from The finished temporary file.
#' @param to The final path.
#' @return `TRUE` if the rename succeeded, `FALSE` (with a warning) otherwise, in which
#'   case `to` is left as it was.
#' @noRd
fly_rename_into <- function(from, to) {
  if (suppressWarnings(file.rename(from, to))) return(TRUE)
  warning("Could not move the finished warp onto ", basename(to), "; it is left as it ",
          "was.", call. = FALSE)
  FALSE
}

#' The warp options for one frame
#'
#' The pure half of the warp step: no GDAL, no I/O. Split out for the same reason
#' [fly_georef_gcps()] is — it is a thing that can be wrong while everything around it
#' looks healthy, and an option vector is checkable offline where a warped GeoTIFF is not.
#'
#' Three rules:
#'
#' * a masked source is read through `-srcalpha`, which forces the LAST band to be the
#'   alpha band and excludes it from the warped band list, so masking does not change the
#'   output band count.
#' * `-srcnodata` is emitted only when there is no mask. This `else if` is what makes
#'   `srcnodata` a safe fallback under `mask = "border"`: GDAL given both applies both,
#'   and `-srcnodata` then deletes the interior black the mask kept.
#' * warp fill is always `-dstalpha`, so grayscale is 2 bands and RGB 4 (fly#56). Nothing
#'   is marked by value on the output. A genuine 0 still becomes transparent on the
#'   `-srcnodata` leg, which reads it as source nodata; that is the fallback's known cost.
#'
#' @param n_bands Band count of the source, before any alpha band is appended.
#' @param srcnodata The `srcnodata` argument, or `NULL`.
#' @param masked Whether the source carries a mask alpha band.
#' @return A character vector of gdalwarp options.
#' @noRd
fly_georef_warp_opts <- function(n_bands, srcnodata, masked) {
  is_rgb <- n_bands >= 3
  opts <- c("-t_srs", "EPSG:3005", "-r", "bilinear")

  if (masked) {
    opts <- c(opts, "-srcalpha")
  } else if (!is.null(srcnodata)) {
    src_val <- if (is_rgb) paste(rep(srcnodata, n_bands), collapse = " ") else srcnodata
    opts <- c(opts, "-srcnodata", src_val)
  }

  c(opts, "-dstalpha")
}

#' Convert flight bearing to GCP rotation
#'
#' Formula calibrated on BC aerial photos (1968–2019).
#' @param bearing Numeric vector of bearings (degrees, 0–360).
#' @return Integer vector of rotations (0, 90, 180, or 270). NA bearings
#'   return 180 (most common default).
#' @noRd
bearing_to_rotation <- function(bearing) {
  rot <- (floor((bearing + 91) / 90) * 90L) %% 360L
  rot[is.na(rot)] <- 180L
  as.integer(rot)
}

#' Map image pixel corners onto footprint ground corners
#'
#' The pure half of [georef_one()] — no GDAL, no file I/O, no `sf`. Split out
#' because it is the part that can be wrong, and a GCP correspondence is
#' checkable offline in a way a warped GeoTIFF is not.
#'
#' `coords` is the footprint's ring as [fly_footprint()] builds it, whose vertex
#' order is a contract: rows 1-4 are BL, BR, TR, TL **in the rectangle's own
#' frame**. For a non-square footprint that frame is the flight line's, so those
#' are rear-left, rear-right, front-right, front-left — the same meaning whether
#' or not the ring was rotated onto a bearing. See `fly_rectangles()`.
#'
#' @param ncol_px,nrow_px Image dimensions in pixels.
#' @param coords A 4-row matrix of footprint ring coordinates, x in column 1
#'   and y in column 2.
#' @param rotation Image rotation, one of 0, 90, 180, 270. Cyclically shifts
#'   which ground corner the top-left pixel maps to.
#' @return A 4-row numeric matrix with columns `pixel_x`, `pixel_y`,
#'   `ground_x`, `ground_y`, one row per corner in the order TL, TR, BR, BL.
#' @noRd
fly_georef_gcps <- function(ncol_px, nrow_px, coords, rotation) {
  # Pixel corners: TL, TR, BR, BL
  pixel <- matrix(
    c(0, 0,
      ncol_px, 0,
      ncol_px, nrow_px,
      0, nrow_px),
    ncol = 2, byrow = TRUE
  )

  # Footprint corners in the same order: TL, TR, BR, BL
  ground <- coords[c(4, 3, 2, 1), 1:2, drop = FALSE]

  # Rotation shifts the footprint corner mapping:
  #   0   pixel TL → footprint TL (north-up on a square; front-left on a rectangle)
  #   90  pixel TL → footprint TR
  #   180 pixel TL → footprint BR
  #   270 pixel TL → footprint BL
  n_shifts <- rotation %/% 90
  if (n_shifts > 0) {
    ground <- ground[c((n_shifts + 1):4, 1:n_shifts), , drop = FALSE]
  }

  out <- cbind(pixel, ground)
  dimnames(out) <- list(NULL, c("pixel_x", "pixel_y", "ground_x", "ground_y"))
  out
}

#' The rotation a digital frame's corner mapping needs
#'
#' 270 degrees: the top-left pixel maps to the footprint ring's rear-left corner, or
#' equivalently image columns run in the flight direction and image rows run
#' flight-right. Measured in fly#38 on both bundled cameras by three independent routes
#' — published exterior orientation, adjacent-frame overlap correlation, and FWA lake
#' darkness. They agree, so this is one constant rather than a per-camera column.
#'
#' Do not re-derive it by reasoning. See `inst/notes/georeferencing.md`, and
#' `data-raw/georef_calibrate-corner_mapping.R` to reproduce the measurement.
#' @noRd
fly_digital_rotation <- function() 270L

#' How far a corner mapping may stretch an image before it is refused
#'
#' Set between the largest stretch a legitimate frame produces and the smallest a wrong
#' corner mapping can. A full-resolution 9-inch film scan carrying the negative's rebate
#' runs about 6.7% off square; the tightest case that must be caught is a Leica DMC II
#' frame sized through `format_size` onto a square footprint, at 9.95%. The admissible
#' band is therefore (1.0667, 1.0995) and this sits near the middle of it. Checked
#' against every row of `camera_formats.csv`. See `georef_one()` for the full table.
#' @noRd
fly_gcp_stretch_max <- function() 1.08

#' How far a corner mapping stretches an image
#'
#' Metres per pixel along the image's width axis, divided by metres per pixel along its
#' height axis. An isotropic mapping gives 1; a mapping that pairs the image's long axis
#' with the footprint's short edge gives the footprint's aspect ratio squared.
#'
#' Computed from the correspondence itself rather than from the footprint, so it measures
#' what GDAL will actually be asked to do.
#' @param gcp A matrix from [fly_georef_gcps()].
#' @param ncol_px,nrow_px Image dimensions in pixels.
#' @return A single numeric ratio, or `NA_real_` if either dimension is degenerate.
#' @noRd
fly_gcp_anisotropy <- function(gcp, ncol_px, nrow_px) {
  if (!is.finite(ncol_px) || !is.finite(nrow_px) || ncol_px <= 0 || nrow_px <= 0) {
    return(NA_real_)
  }
  g <- gcp[, c("ground_x", "ground_y"), drop = FALSE]
  w <- sqrt(sum((g[2, ] - g[1, ])^2)) / ncol_px
  h <- sqrt(sum((g[3, ] - g[2, ])^2)) / nrow_px
  if (!is.finite(w) || !is.finite(h) || h == 0) return(NA_real_)
  w / h
}


# The measured per-roll film rotations (fly#53): one row per roll that met the rule in
# `fly_rotation_calibrate()`, produced by `data-raw/georef_calibrate-film_rotations.R`. Every
# other film roll in the catalogue snapshot is in `film_rotations_excluded.csv` with its state,
# so an unlisted film roll is one added to the catalogue since — not an omission.
fly_film_rotation_table <- function() {
  path <- system.file("extdata/film_rotations.csv", package = "fly")
  if (!nzchar(path)) {
    stop("`film_rotations.csv` is missing from the installed package.", call. = FALSE)
  }
  utils::read.csv(path, colClasses = c(film_roll = "character", rotation = "integer"))
}

fly_film_rotation_ledger <- function() {
  path <- system.file("extdata/film_rotations_excluded.csv", package = "fly")
  if (!nzchar(path)) {
    stop("`film_rotations_excluded.csv` is missing from the installed package.",
         call. = FALSE)
  }
  utils::read.csv(path, colClasses = c(film_roll = "character", state = "character",
                                       retrieved = "character"))
}

# What each ledger state means, for the refusal warning. Kept beside the reader so a state
# the generator writes and this does not name fails a test rather than printing NA.
fly_film_rotation_states <- function() {
  c(
    legs_disagree          = "measured, and its legs named different rotations",
    single_direction       = paste("its lines all fly within 90 degrees of each other, which",
                                   "cannot separate a flight-relative mapping from a fixed one"),
    single_direction_measured = paste("measured, and the legs that decided all fly within",
                                      "90 degrees of each other"),
    one_decisive_leg       = "measured, and only one leg decided",
    no_decisive_leg        = "measured, and no leg decided",
    thumbnails_unavailable = "its thumbnails could not be fetched",
    legs_unscorable        = "its legs could not be scored",
    no_qualifying_leg      = "it has no run of 6 or more adjacent frames on one line",
    one_qualifying_leg     = "it has only one line long enough to measure",
    not_sampled            = "it is measurable but was not in the sample"
  )
}

# The warning for a rotated square footprint `fly_georef()` will not write.
fly_film_refusal <- function(file, bearing, roll, media) {
  head <- paste0(file, ": square footprint rotated onto a flight bearing of ",
                 round(bearing, 1), " degrees. ")
  tail <- paste0(" Skipped rather than written a quarter turn out. ",
                 "See `inst/notes/georeferencing.md`.")
  if (!is.null(media) && !is.na(media) && !grepl("^Film", media)) {
    return(paste0(head, "It is not film (`media` is \"", media, "\"), so neither the ",
                  "digital mapping nor the measured film table applies to it. Set a ",
                  "`rotation` column for it once checked against known ground.", tail))
  }
  why <- if (is.na(roll)) {
    "It has no `film_roll`, and the film corner mapping is a per-roll property."
  } else {
    led <- fly_film_rotation_ledger()
    k <- match(roll, led$film_roll)
    if (is.na(k)) {
      # The snapshot date is on the UNMEASURED rows; a measured row carries the day that
      # roll was calibrated, which is later and would move "added since" forward.
      snap <- led$retrieved[!led$measured]
      if (!length(snap)) snap <- led$retrieved
      snap <- if (length(snap)) max(snap) else "the snapshot"
      paste0("Roll ", roll, " is not in fly's film rotation ledger, which covers every ",
             "film roll in the catalogue as of ", snap, ", so it was added since.")
    } else {
      # `[` rather than `[[`: an absent name is NA under `[` and an error under `[[` on an
      # atomic vector, and a state the generator writes that this map lacks must not abort
      # the batch from inside a warning. The test pins the map against the ledger.
      key <- led$state[k]
      # One state name is reached two ways, and the explanation differs: unmeasured, the
      # roll's lines all fly within 90 degrees; measured, only its DECISIVE legs do.
      if (identical(key, "single_direction") && isTRUE(as.logical(led$measured[k]))) {
        key <- "single_direction_measured"
      }
      means <- unname(fly_film_rotation_states()[key])
      paste0("Roll ", roll, " has no measured rotation: ",
             if (is.na(means)) led$state[k] else means, ".")
    }
  }
  paste0(head, "The film corner mapping is a per-roll property. ", why,
         " Measure the roll with `fly_rotation_calibrate()` and join its `rotation`, ",
         "or set a `rotation` column after checking one frame against known ground.", tail)
}
