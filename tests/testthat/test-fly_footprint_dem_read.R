# fly#113. fly_dem_sample() takes the cells under each footprint from
# terra::rasterize() rather than from two terra::extract() calls per frame. That is
# about 40 times faster and must change nothing, so every test here compares it with
# the implementation it replaced, byte for byte, and never with a tolerance.
# fly_footprint() quotes footprints to the centimetre, so a last-bit change in a mean
# elevation is a change in output.
#
# `ref_dem_sample()` is fly_dem_sample() as it stood at 327e34a (fly 0.24.1): the code
# copied verbatim, with its comments left out. Do not "update" it to follow the code.
# It is the oracle, and an oracle that moves with the code checks nothing.
ref_dem_sample <- function(dem, rects) {
  elev <- rep(NA_real_, length(rects))
  covered <- rep(NA_real_, length(rects))
  spread <- rep(NA_real_, length(rects))
  ok <- !sf::st_is_empty(rects)
  if (!any(ok)) {
    return(list(elev = elev, covered = covered, spread = spread))
  }
  in_dem <- sf::st_transform(sf::st_sf(geometry = rects[ok]),
                             sf::st_crs(terra::crs(dem)))
  per <- vapply(seq_len(nrow(in_dem)), function(i) {
    vi <- terra::vect(in_dem[i, ])
    tmpl <- fly_dem_grid(dem, in_dem[i, ])

    ei <- terra::align(terra::ext(vi), dem, snap = "out")
    ed <- terra::ext(dem)
    on_dem <- ei[1] < ed[2] && ei[2] > ed[1] && ei[3] < ed[4] && ei[4] > ed[3]
    vals <- if (!on_dem) NA_real_ else terra::extract(terra::crop(dem, ei), vi)[, 2]

    terra::values(tmpl) <- 1L

    c(elev = mean(vals, na.rm = TRUE),
      spread = if (sum(!is.na(vals)) > 1L) stats::sd(vals, na.rm = TRUE) else NA_real_,
      got = sum(!is.na(vals)),
      expected = sum(!is.na(terra::extract(tmpl, vi)[, 2])))
  }, numeric(4))

  elev[ok] <- per["elev", ]
  spread[ok] <- per["spread", ]
  covered[ok] <- ifelse(per["expected", ] > 0,
                        pmin(1, per["got", ] / per["expected", ]), 0)

  elev[is.nan(elev)] <- NA_real_
  spread[is.nan(spread)] <- NA_real_
  list(elev = elev, covered = covered, spread = spread)
}

# A w x h rectangle centred on (x0, y0), turned `b` degrees, closed by copying the first
# vertex (CLAUDE.md, "Close a rotated ring by copying the first vertex").
dem_read_rect <- function(x0, y0, w, h = w, b = 0) {
  xy <- cbind(c(-1, 1, 1, -1, -1) * w / 2, c(-1, -1, 1, 1, -1) * h / 2)
  r <- b * pi / 180
  xy <- xy %*% matrix(c(cos(r), -sin(r), sin(r), cos(r)), 2)
  xy[, 1] <- xy[, 1] + x0
  xy[, 2] <- xy[, 2] + y0
  xy[5, ] <- xy[1, ]
  sf::st_polygon(list(xy))
}

# A synthetic DEM with a hole of NA cells in it, so `covered` is tested below 1 inside
# the extent as well as at the edge.
dem_read_dem <- function(nc, nr, rx, ry = rx, x0 = 1e6, y0 = 1e6, seed = 1) {
  d <- terra::rast(nrows = nr, ncols = nc, xmin = x0, xmax = x0 + nc * rx,
                   ymin = y0, ymax = y0 + nr * ry, crs = "EPSG:3005")
  withr::with_seed(seed, terra::values(d) <- stats::runif(terra::ncell(d), 0, 2500))
  hole <- terra::cellFromRowColCombine(d, round(nr * 0.4):round(nr * 0.5),
                                       round(nc * 0.6):round(nc * 0.7))
  d[hole] <- NA
  d
}

# Frames of every kind the read meets, drawn on `dem`: interior frames of any size and
# bearing, frames straddling each edge and corner, slivers whose overlap with the DEM
# covers no cell centre, frames under a cell across, and frames off the DEM.
dem_read_frames <- function(dem, n = 60, seed = 2) {
  e <- terra::ext(dem)
  rx <- terra::res(dem)[1]
  ry <- terra::res(dem)[2]
  withr::with_seed(seed, {
    lapply(seq_len(n), function(i) {
      kind <- i %% 4
      w <- if (kind == 3) stats::runif(1, 0.05, 1) * rx else
        stats::runif(1, 2, 60) * rx
      w <- min(w, 0.3 * (e[2] - e[1]), 0.3 * (e[4] - e[3]))  # an interior frame must fit
      h <- if (stats::runif(1) < 0.5) w else w * stats::runif(1, 0.4, 1.6)
      b <- if (stats::runif(1) < 0.3) 0 else stats::runif(1, 0, 360)
      x0 <- switch(kind + 1,
                   stats::runif(1, e[1] + w, e[2] - w),        # interior
                   e[2] + w / 2 - stats::runif(1, 0, 1.5) * rx, # over the east edge
                   e[1] - w / 2 + stats::runif(1, 0, 1.5) * rx, # over the west edge
                   stats::runif(1, e[1], e[2]))                 # anywhere, tiny
      y0 <- switch(kind + 1,
                   stats::runif(1, e[3] + h, e[4] - h),
                   stats::runif(1, e[3], e[4]),
                   e[4] + h / 2 - stats::runif(1, 0, 1.5) * ry, # and the north corner
                   stats::runif(1, e[3], e[4]))
      dem_read_rect(x0, y0, w, h, b)
    })
  })
}

expect_dem_read_parity <- function(dem, rects) {
  expect_identical(fly_dem_sample(dem, rects), ref_dem_sample(dem, rects))
}

test_that("the DEM read matches the extract() it replaced on the bundled frames", {
  skip_if_no_terra()
  dem <- terra::rast(testdata_path("dem.tif"))
  centroids <- sf::st_read(testdata_path("photo_centroids.gpkg"), quiet = TRUE)
  rects <- sf::st_geometry(sf::st_transform(fly_footprint(centroids), 3005))
  expect_length(rects, 20)
  expect_dem_read_parity(dem, rects)
})

test_that("the DEM read matches extract() at two resolutions and on anisotropic cells", {
  skip_if_no_terra()
  # Each grid with frames of every kind, and the premise checked: the fallback cases
  # (overlap covering no cell centre) and frames off the DEM must actually be drawn,
  # or the parity says nothing about them.
  grids <- list(
    dem_read_dem(400, 300, 30),
    dem_read_dem(120, 90, 100, seed = 3),
    dem_read_dem(60, 40, 120, 904, seed = 4)
  )
  for (dem in grids) {
    rects <- sf::st_sfc(dem_read_frames(dem), crs = 3005)
    ref <- ref_dem_sample(dem, rects)
    expect_true(any(ref$covered > 0 & ref$covered < 1, na.rm = TRUE))
    expect_true(any(ref$covered == 1, na.rm = TRUE))
    expect_identical(fly_dem_sample(dem, rects), ref)
  }
})

test_that("the DEM read falls back to extract()'s touched cells where no centre is covered", {
  skip_if_no_terra()
  # Where a frame's overlap with the DEM covers no cell centre, extract() takes the
  # cells the polygon touches instead (inst/notes/terrain-correction.md, fly#59), and
  # rasterize() with touches = FALSE finds nothing. The overlap depths here are all
  # under half a cell, on each edge and both ways round a corner, so every frame
  # reaches the fallback; the premise is asserted from the centres themselves.
  rr <- 100
  dem <- terra::rast(terra::ext(c(0, 1000, 0, 1000)), resolution = rr,
                     crs = "EPSG:3005")
  terra::values(dem) <- seq_len(terra::ncell(dem)) + 0.25
  side <- 343
  d <- seq(0.05, 0.45, length.out = 5) * rr
  rects <- sf::st_sfc(c(
    lapply(d, function(dp) dem_read_rect(1000 + side / 2 - dp, 500, side)), # east
    lapply(d, function(dp) dem_read_rect(-side / 2 + dp, 420, side)),       # west
    lapply(d, function(dp) dem_read_rect(610, 1000 + side / 2 - dp, side)), # north
    lapply(d, function(dp) dem_read_rect(1000 + side / 2 - dp,
                                         -side / 2 + dp, side)),            # SE corner
    lapply(d, function(dp) dem_read_rect(300, 700, dp / 2, dp / 3, 20))     # sub-cell
  ), crs = 3005)

  xy <- terra::xyFromCell(dem, seq_len(terra::ncell(dem)))
  centres <- sf::st_as_sf(data.frame(x = xy[, 1], y = xy[, 2]),
                          coords = c("x", "y"), crs = 3005)
  expect_true(all(lengths(sf::st_intersects(rects, centres)) == 0))

  ref <- ref_dem_sample(dem, rects)
  # and the fallback returned something, which a frame missing the DEM would not
  expect_true(all(!is.na(ref$elev)))
  expect_identical(fly_dem_sample(dem, rects), ref)
})

test_that("the DEM read matches extract() where frame edges fall exactly on cell centres", {
  skip_if_no_terra()
  # The boundary rule: a centre lying exactly on the polygon's edge is in for one
  # algorithm and out for another unless both use the same one. Axis-aligned frames
  # on round metres, over a grid whose centres are on round metres too.
  dem <- terra::rast(terra::ext(c(0, 2000, 0, 2000)), resolution = 100,
                     crs = "EPSG:3005")
  terra::values(dem) <- seq_len(terra::ncell(dem)) * 1.5
  rects <- sf::st_sfc(list(
    sf::st_polygon(list(rbind(c(250, 250), c(750, 250), c(750, 750),
                              c(250, 750), c(250, 250)))),
    sf::st_polygon(list(rbind(c(50, 50), c(1950, 50), c(1950, 1950),
                              c(50, 1950), c(50, 50)))),
    sf::st_polygon(list(rbind(c(1850, 850), c(2350, 850), c(2350, 1150),
                              c(1850, 1150), c(1850, 850)))),
    dem_read_rect(1050, 1050, 700, 700, 45)
  ), crs = 3005)
  expect_dem_read_parity(dem, rects)
})

test_that("the DEM read matches extract() for frames that abut, miss or straddle the DEM", {
  skip_if_no_terra()
  dem <- dem_read_dem(200, 200, 30)
  e <- terra::ext(dem)
  w <- 1500
  rects <- sf::st_sfc(list(
    dem_read_rect(e[2] + w / 2, mean(e[3:4]), w),   # abuts the east edge
    dem_read_rect(e[2] + 7e5, mean(e[3:4]), w),     # 700 km away
    dem_read_rect(mean(e[1:2]), mean(e[3:4]), w),
    dem_read_rect(e[1], e[3], w, w, 30),            # straddles a corner
    sf::st_polygon(),                               # empty, among real ones
    dem_read_rect(mean(e[1:2]) + 900, mean(e[3:4]), w, w * 0.6, 200)
  ), crs = 3005)
  expect_dem_read_parity(dem, rects)
  expect_dem_read_parity(dem, sf::st_sfc(list(sf::st_polygon()), crs = 3005))
})

test_that("the DEM read matches extract() on a geographic-CRS DEM and a multi-layer DEM", {
  skip_if_no_terra()
  dem <- terra::rast(testdata_path("dem.tif"))
  centroids <- sf::st_read(testdata_path("photo_centroids.gpkg"), quiet = TRUE)
  rects <- sf::st_geometry(sf::st_transform(fly_footprint(centroids), 3005))

  geo <- terra::project(dem, "EPSG:4326")
  expect_true(terra::is.lonlat(geo))
  expect_dem_read_parity(geo, rects)

  # extract()[, 2] read the first layer; so must the replacement.
  layered <- c(dem, dem * 2 + 1)
  expect_identical(terra::nlyr(layered), 2)
  expect_dem_read_parity(layered, rects)
})

test_that("an interior frame is read without calling terra::extract()", {
  skip_if_no_terra()
  # The speedup, pinned by structure rather than by timing: extract() is reached only
  # through the fallback, which an interior frame never takes.
  dem <- dem_read_dem(400, 300, 30)
  e <- terra::ext(dem)
  rects <- sf::st_sfc(list(
    dem_read_rect(e[1] + 3000, e[3] + 2500, 2000, 2000, 30),
    dem_read_rect(e[1] + 3000, e[3] + 6500, 1500, 900, 110)
  ), crs = 3005)
  calls <- 0L
  real_extract <- terra::extract
  testthat::local_mocked_bindings(
    extract = function(x, y, ...) {
      calls <<- calls + 1L
      real_extract(x, y, ...)
    },
    .package = "terra"
  )
  got <- fly_dem_sample(dem, rects)
  expect_true(all(got$covered == 1))
  expect_identical(calls, 0L)
})
