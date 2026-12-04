# fly#113. fly_dem_sample() takes the cells under each footprint from
# terra::rasterize() rather than from two terra::extract() calls per frame. That is
# faster (data-raw/dem_measure-sample_speed.R) and must change nothing, so each parity
# test here compares it with the implementation it replaced, byte for byte, and never with
# a tolerance: the guarantee is no change in output at all, and a tolerance would pass a
# different set of cells whose mean happened to land close.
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

# A synthetic DEM with a hole of NA cells in it.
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
# bearing, frames over the east edge and over the north-west corner, slivers whose
# overlap with the DEM covers no cell centre, frames under a cell across, and frames off
# the DEM.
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
  testthat::expect_identical(fly_dem_sample(dem, rects), ref_dem_sample(dem, rects))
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
  # Each grid with frames of every kind, and the premise checked: partial and full
  # coverage, and frames left with no elevation, must actually be drawn, or the parity
  # says nothing about them. The touched-cells fallback has its own test below.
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
    expect_true(any(is.na(ref$elev)))
    expect_identical(fly_dem_sample(dem, rects), ref)
  }
})

test_that("the DEM read falls back to extract()'s touched cells where no centre is covered", {
  skip_if_no_terra()
  # Where a frame's overlap with the DEM covers no cell centre, extract() takes the
  # cells the polygon touches instead (inst/notes/terrain-correction.md, fly#59), and
  # rasterize() with touches = FALSE finds nothing. The overlap depths here are all
  # under half a cell, on the east, west and north edges and the south-east corner, plus
  # frames under a cell across inside the DEM, so every frame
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
    lapply(d, function(dp) dem_read_rect(1000 + side / 2 - dp, dp - side / 2, side)), # SE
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

# Axis-aligned frames on the grid of `dem` itself, each edge placed at random on a cell
# boundary, a cell centre or a quarter-cell between. Edges all on centres did not reach
# the difference this guards; the mix of boundaries and centres did.
dem_read_on_centres <- function(dem, n, seed) {
  e <- terra::ext(dem)
  rs <- terra::res(dem)
  withr::with_seed(seed, lapply(seq_len(n), function(k) {
    i <- sample(50:(terra::ncol(dem) - 100), 1)
    j <- sample(50:(terra::nrow(dem) - 100), 1)
    wh <- sample(1:80, 2)
    off <- sample(c(0, 0.25, 0.5), 4, replace = TRUE)
    x <- e[1] + (c(i, i + wh[1]) + off[1:2]) * rs[1]
    y <- e[3] + (c(j, j + wh[2]) + off[3:4]) * rs[2]
    sf::st_polygon(list(rbind(c(x[1], y[1]), c(x[2], y[1]), c(x[2], y[2]),
                              c(x[1], y[2]), c(x[1], y[1]))))
  }))
}

test_that("edges on cell centres match extract() on a non-integer and a lon/lat grid", {
  skip_if_no_terra()
  # Plan review of fly#113. The integer grid above did not reach this. On the bundled
  # DEM's 30.45 m grid, and on that DEM in lon/lat, rasterize() onto the crop itself
  # picked a different set of cells from extract() on 9 and 7 of 1,500 frames drawn
  # this way.
  # The frames are built in the DEM's own CRS, so they reach fly_dem_sample()
  # untransformed.
  dem <- terra::rast(testdata_path("dem.tif"))
  geo <- terra::project(dem, "EPSG:4326")
  for (d in list(dem, geo)) {
    crs <- sf::st_crs(terra::crs(d))
    rects <- sf::st_sfc(dem_read_on_centres(d, 300, 22), crs = crs)
    expect_dem_read_parity(d, rects)
  }
})

test_that("the values come back in extract()'s order, not only with its mean", {
  skip_if_no_terra()
  # mean() and sd() see order only through rounding, and on a platform that sums in
  # long double they may not see it at all. Values unique per cell make order visible
  # directly. NaN (from a projected DEM) and NA are both missing, so compare is.na().
  dem <- dem_read_dem(200, 150, 30)
  terra::values(dem) <- seq_len(terra::ncell(dem)) + 0.5
  rects <- sf::st_sfc(dem_read_frames(dem, n = 40, seed = 8), crs = 3005)
  for (i in seq_along(rects)) {
    vi <- terra::vect(rects[i])
    ei <- terra::align(terra::ext(vi), dem, snap = "out")
    ed <- terra::ext(dem)
    if (!(ei[1] < ed[2] && ei[2] > ed[1] && ei[3] < ed[4] && ei[4] > ed[3])) next
    cr <- terra::crop(dem, ei)
    got <- fly_dem_read(cr, vi)
    want <- terra::extract(cr, vi)[, 2]
    got[is.na(got)] <- NA_real_
    want[is.na(want)] <- NA_real_
    expect_identical(got, want)
  }
})

test_that("frames that enclose the DEM, miss it diagonally, or overlap under a cell match", {
  skip_if_no_terra()
  dem <- dem_read_dem(100, 80, 30)
  e <- terra::ext(dem)
  rx <- terra::res(dem)[1]
  w <- 900
  # A square turned 45 degrees off the north-east corner: its bounding box overlaps the
  # DEM, the polygon does not, and extract() returns its NA placeholder row there.
  off <- w / sqrt(2) / 2 + w / 2 * 0.6
  rects <- sf::st_sfc(c(
    list(dem_read_rect(mean(e[1:2]), mean(e[3:4]), 5 * (e[2] - e[1]), 5 * (e[4] - e[3]), 10),
         dem_read_rect(e[2] + off, e[4] + off, w, w, 45)),
    # overlaps 0.5 to 1 cell deep, so it does cover a column of centres: the far side of
    # the fallback boundary
    lapply(seq(0.55, 0.95, length.out = 5), function(dp) {
      dem_read_rect(e[2] + w / 2 - dp * rx, mean(e[3:4]), w)
    })
  ), crs = 3005)
  bb <- sf::st_bbox(rects[2])
  expect_true(bb[["xmin"]] < e[2] && bb[["ymin"]] < e[4])
  expect_false(sf::st_intersects(rects[2], sf::st_as_sfc(sf::st_bbox(dem)), sparse = FALSE)[1, 1])
  ref <- ref_dem_sample(dem, rects)
  expect_true(is.na(ref$elev[2]))
  expect_true(all(ref$covered[3:7] > 0))
  expect_identical(fly_dem_sample(dem, rects), ref)
})

test_that("the edge-on-grid draws reach the difference they guard against, on both grids", {
  skip_if_no_terra()
  # The premise of the edge-on-grid test above: on its own frames, rasterize() onto the
  # crop itself (the first version of this change) must change what that test compares
  # (the mean, the SD or the count of non-NA cells) on at least one frame per grid, or
  # that test passes for nothing on that grid. Seed 21 drew no such frame on lon/lat;
  # seed 22 draws 2 on each grid. Those counts were measured on macOS arm64 only, and no
  # other platform was measured, so this premise is checked off CI while the parity
  # itself runs everywhere.
  skip_on_ci()
  dem <- terra::rast(testdata_path("dem.tif"))
  geo <- terra::project(dem, "EPSG:4326")
  # What the parity test sees of a frame's values: elev, spread and the covered count.
  seen <- function(x) {
    k <- sum(!is.na(x))
    c(mean = if (k > 0L) mean(x, na.rm = TRUE) else NA_real_,
      sd = if (k > 1L) stats::sd(x, na.rm = TRUE) else NA_real_,
      k = k)
  }
  for (d in list(dem, geo)) {
    rects <- sf::st_sfc(dem_read_on_centres(d, 300, 22), crs = sf::st_crs(terra::crs(d)))
    differs <- vapply(seq_along(rects), function(i) {
      v <- terra::vect(rects[i])
      cr <- terra::crop(d, terra::align(terra::ext(v), d, snap = "out"))
      hit <- fly_dem_centres(cr, v)
      old <- terra::extract(cr, v)[, 2]
      first <- if (length(hit) > 0L) terra::values(cr, mat = FALSE)[hit] else old
      !identical(seen(old), seen(first))
    }, logical(1))
    expect_gt(sum(differs), 0)
  }
})
