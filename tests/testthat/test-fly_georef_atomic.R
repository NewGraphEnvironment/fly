# fly#114: `georef_one()` must never leave a file at `out_file` that it did not finish.
# A warp killed partway (Ctrl-C, an OOM kill, a killed worker) used to leave a GeoTIFF at
# `out_file` that read as zeros, and `fly_georef(overwrite = FALSE)` then reused it as a
# success. The warp now goes to a temporary file beside the file it replaces (a symlink's
# target, where `out_file` is one) and is renamed into place.
#
# Every fixture here is a synthetic image written locally, so none of this needs the network.

atomic_src <- function(value = 200L) {
  src <- tempfile(fileext = ".tif")
  terra::writeRaster(terra::rast(nrows = 100, ncols = 100, vals = value), src,
                     datatype = "INT1U", overwrite = TRUE)
  src
}

atomic_ring <- function(x0 = 1e6, h = 500) {
  sf::st_sf(geometry = sf::st_sfc(sf::st_polygon(list(matrix(
    c(-h, -h, h, -h, h, h, -h, h, -h, -h), ncol = 2, byrow = TRUE
  ) + rep(c(x0, 1e6), each = 5))), crs = 3005))
}

# Stand in for gdalwarp being killed: the destination is left behind as a valid but
# zero-filled GeoTIFF (what a cut-short warp reads as), and then the call dies. Every other
# GDAL utility runs for real.
local_killed_warp <- function(env = parent.frame()) {
  real <- sf::gdal_utils
  seen <- new.env()
  seen$dest <- character(0)
  testthat::local_mocked_bindings(
    gdal_utils = function(util, source, destination, ...) {
      if (identical(util, "warp")) {
        seen$dest <- c(seen$dest, destination)
        terra::writeRaster(terra::rast(nrows = 10, ncols = 10, vals = 0L,
                                       crs = "EPSG:3005"),
                           destination, datatype = "INT1U", overwrite = TRUE)
        stop("killed partway through the warp")
      }
      real(util, source, destination, ...)
    },
    .package = "sf",
    .env = env
  )
  seen
}

partials <- function(dir) {
  list.files(dir, pattern = "\\.partial\\.", all.files = TRUE)
}

test_that("a warp killed partway leaves nothing at out_file", {
  skip_if_no_terra()
  src <- atomic_src()
  dir <- withr::local_tempdir()
  out <- file.path(dir, "frame.tif")

  seen <- local_killed_warp()
  expect_error(georef_one(src, atomic_ring(), out, rotation = 0, mask = "none"),
               "killed partway")

  expect_length(seen$dest, 1L)                                       # premise: the warp ran
  expect_false(file.exists(out))
  expect_length(partials(dir), 0L)        # the temporary file is cleaned up on the error
})

test_that("fly_georef(overwrite = FALSE) re-warps a frame whose earlier warp was killed", {
  skip_if_no_terra()
  centroids <- sf::st_read(testdata_path("photo_centroids.gpkg"), quiet = TRUE)[1, ]
  src_dir <- withr::local_tempdir()
  src <- file.path(src_dir, "frame.tif")
  file.copy(atomic_src(), src)
  fetched <- dplyr::tibble(airp_id = centroids$airp_id, dest = src, success = TRUE)
  dir <- withr::local_tempdir()

  local({
    local_killed_warp()
    # One frame has no neighbour, so no bearing: `fly_georef()` warns it is drawn
    # axis-aligned. Not the subject here.
    res <- suppressWarnings(suppressMessages(
      fly_georef(fetched, centroids, dest_dir = dir, mask = "none")
    ))
    expect_false(res$success)
  })

  # The mock is gone; the second call is a fresh run against whatever the first left.
  res2 <- suppressWarnings(suppressMessages(
    fly_georef(fetched, centroids, dest_dir = dir, mask = "none")
  ))
  expect_true(res2$success)
  # Reused, the zero-filled stand-in would read 0 everywhere. Warped, the image's 200
  # comes through.
  r <- terra::rast(res2$dest)
  expect_equal(terra::global(r[[1]], "max", na.rm = TRUE)[[1]], 200)
})

test_that("the warp writes to a temporary .tif beside out_file, never to out_file", {
  skip_if_no_terra()
  src <- atomic_src()
  dir <- withr::local_tempdir()
  out <- file.path(dir, "frame.tif")

  real <- sf::gdal_utils
  dests <- character(0)
  testthat::local_mocked_bindings(
    gdal_utils = function(util, source, destination, ...) {
      if (identical(util, "warp")) dests <<- c(dests, destination)
      real(util, source, destination, ...)
    },
    .package = "sf"
  )
  expect_true(georef_one(src, atomic_ring(), out, rotation = 0, mask = "none"))

  expect_length(dests, 1L)
  expect_false(identical(normalizePath(dests, mustWork = FALSE),
                         normalizePath(out, mustWork = FALSE)))
  expect_identical(normalizePath(dirname(dests)), normalizePath(dir))  # same filesystem
  expect_match(basename(dests), "\\.tif$")      # so GDAL picks the GeoTIFF driver
  expect_true(file.exists(out))
  expect_length(partials(dir), 0L)
})

test_that("each warp gets its own temporary name, and a leftover is left alone", {
  skip_if_no_terra()
  # Unique per call, never fixed: gdalwarp writes INTO an existing destination and keeps its
  # grid, so a fixed temporary name would inherit a leftover from a killed run. Two warps
  # onto one `out_file` must use two names; a fixed name fails here (code-check round 3).
  src <- atomic_src()
  dir <- withr::local_tempdir()
  out <- file.path(dir, "frame.tif")
  stale <- file.path(dir, ".frame.partial.stale.tif")
  writeLines("not a raster", stale)

  real <- sf::gdal_utils
  dests <- character(0)
  testthat::local_mocked_bindings(
    gdal_utils = function(util, source, destination, ...) {
      if (identical(util, "warp")) dests <<- c(dests, destination)
      real(util, source, destination, ...)
    },
    .package = "sf"
  )
  expect_true(georef_one(src, atomic_ring(), out, rotation = 0, mask = "none"))
  expect_true(georef_one(src, atomic_ring(), out, rotation = 0, mask = "none"))

  expect_length(dests, 2L)
  # Base names: the second call resolves the existing `out_file` with `normalizePath()`, so
  # its directory can be spelled differently (`/private/var` on macOS) under a fixed name too.
  expect_false(basename(dests[1]) == basename(dests[2]))
  expect_identical(readLines(stale), "not a raster")
})

test_that("re-warping keeps an existing output's file mode", {
  skip_if_no_terra()
  skip_on_os("windows")   # no POSIX modes
  # A rename gives the final name the new file's permissions; a group-writable output
  # came back 0644 under umask 022 (code-check round 3).
  src <- atomic_src()
  dir <- withr::local_tempdir()
  out <- file.path(dir, "frame.tif")
  expect_true(georef_one(src, atomic_ring(), out, rotation = 0, mask = "none"))
  Sys.chmod(out, "664", use_umask = FALSE)

  old <- Sys.umask("022")
  withr::defer(Sys.umask(old))
  expect_true(georef_one(src, atomic_ring(), out, rotation = 0, mask = "none"))
  expect_identical(format(file.info(out)$mode), "664")
})

test_that("re-warping over an existing out_file takes the new footprint's grid", {
  skip_if_no_terra()
  # gdalwarp writes INTO an existing destination and keeps its grid. Before fly#114,
  # `overwrite = TRUE` deleted nothing first, so a frame re-run with a new footprint kept
  # the old extent and the old pixels, and still reported success.
  src <- atomic_src()
  dir <- withr::local_tempdir()
  out <- file.path(dir, "frame.tif")

  expect_true(georef_one(src, atomic_ring(1e6, 500), out, rotation = 0, mask = "none"))
  expect_true(georef_one(src, atomic_ring(1.01e6, 1000), out, rotation = 0, mask = "none"))

  expect_equal(as.vector(terra::ext(terra::rast(out))),
               c(xmin = 1009000, xmax = 1011000, ymin = 999000, ymax = 1001000))
})

test_that("a rename that fails reports failure and leaves nothing at out_file", {
  skip_if_no_terra()
  src <- atomic_src()
  dir <- withr::local_tempdir()
  out <- file.path(dir, "frame.tif")

  testthat::local_mocked_bindings(fly_rename_into = function(from, to) FALSE,
                                  .package = "fly")
  expect_false(georef_one(src, atomic_ring(), out, rotation = 0, mask = "none"))
  expect_false(file.exists(out))
  expect_length(partials(dir), 0L)
})

test_that("a failed rename leaves an earlier out_file as it was", {
  skip_if_no_terra()
  # No delete-then-rename fallback: deleting first would destroy a good earlier output and
  # still fail. A failure reports FALSE and keeps whatever `out_file` held.
  src <- atomic_src()
  dir <- withr::local_tempdir()
  out <- file.path(dir, "frame.tif")
  expect_true(georef_one(src, atomic_ring(1e6, 500), out, rotation = 0, mask = "none"))
  before <- tools::md5sum(out)

  testthat::local_mocked_bindings(fly_rename_into = function(from, to) FALSE,
                                  .package = "fly")
  expect_false(georef_one(src, atomic_ring(1.01e6, 1000), out, rotation = 0, mask = "none"))
  expect_identical(tools::md5sum(out), before)
  expect_length(partials(dir), 0L)
})

test_that("fly_rename_into() warns and leaves the target alone when the rename fails", {
  dir <- withr::local_tempdir()
  to <- file.path(dir, "frame.tif")
  writeLines("earlier output", to)
  expect_warning(ok <- fly_rename_into(file.path(dir, "missing.tif"), to),
                 "left as it was")
  expect_false(ok)
  expect_identical(readLines(to), "earlier output")

  from <- file.path(dir, ".frame.partial.x.tif")
  writeLines("new output", from)
  expect_true(fly_rename_into(from, to))
  expect_identical(readLines(to), "new output")
  expect_false(file.exists(from))
})

test_that("a symlinked out_file keeps its link, and the file it points at is replaced", {
  skip_if_no_terra()
  skip_on_os("windows")   # file.symlink() needs privileges there
  # Renamed onto the link itself, the link became a plain file and the file it pointed at
  # kept its old extent and pixels, while the frame reported success (code-check round 1).
  src <- atomic_src()
  dir <- withr::local_tempdir()
  store <- withr::local_tempdir()
  target <- file.path(store, "frame.tif")
  expect_true(georef_one(src, atomic_ring(1e6, 500), target, rotation = 0, mask = "none"))
  out <- file.path(dir, "frame.tif")
  expect_true(file.symlink(target, out))

  expect_true(georef_one(src, atomic_ring(1.01e6, 1000), out, rotation = 0, mask = "none"))

  expect_true(nzchar(Sys.readlink(out)))                         # still a link
  expect_equal(as.vector(terra::ext(terra::rast(target))),
               c(xmin = 1009000, xmax = 1011000, ymin = 999000, ymax = 1001000))
  expect_length(partials(dir), 0L)
  expect_length(partials(store), 0L)
})
