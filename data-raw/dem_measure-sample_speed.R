# dem_measure-sample_speed.R — what reading the DEM through rasterize() saves (fly#113)
#
# fly_dem_sample() took the cells under each footprint from two terra::extract() calls
# per frame: one on the crop for the values, one on a template of 1s for the count.
# fly#113 replaced both with terra::rasterize(), which takes the same cells by centre
# in the same order, and kept extract() only where a polygon covers no cell centre.
# This script times the old and new implementations against each other and checks
# that they agree byte for byte on everything it timed. It writes nothing.
#
# The old implementation is read from git at 327e34a (fly 0.24.1), not retyped, and
# evaluated in the package namespace so it calls the same fly_dem_grid().
#
# Usage, from the repo root:
#   Rscript data-raw/dem_measure-sample_speed.R
#
#   (a) a synthetic 3574 x 3059 DEM at 30 m, the size of the crop fly#113 profiled,
#       with 19 frames at 1:60,000 along one line at 60% overlap; fly_dem_sample()
#       alone, then fly_footprint() with the DEM in memory and from a GeoTIFF on disk
#   (b) the 20 bundled frames on inst/testdata/dem.tif, through fly_footprint()
#   (c) FLY_SPEED_REMOTE=1 adds the bundled frames against MRDEM-30 over /vsicurl/,
#       one fresh R process per implementation so the GDAL block cache cannot carry
#       from one to the other

args <- commandArgs(trailingOnly = TRUE)

pkgload::load_all(quiet = TRUE)
suppressMessages({
  library(sf)
  library(terra)
})

old_sha <- "327e34a"
mrdem <- "/vsicurl/https://canelevation-dem.s3.ca-central-1.amazonaws.com/mrdem-30/mrdem-30-dtm.tif"

# fly_dem_sample() as it stood at old_sha, parsed out of git.
old_dem_sample <- local({
  src <- system2("git", c("show", paste0(old_sha, ":R/fly_footprint.R")), stdout = TRUE)
  stopifnot(is.null(attr(src, "status")))
  exprs <- parse(text = src, keep.source = FALSE)
  is_it <- vapply(exprs, function(e) {
    is.call(e) && identical(e[[1]], as.name("<-")) &&
      identical(e[[2]], as.name("fly_dem_sample"))
  }, logical(1))
  stopifnot(sum(is_it) == 1L)
  ns <- asNamespace("fly")
  f <- eval(exprs[[which(is_it)]][[3]], ns)
  environment(f) <- ns
  f
})
new_dem_sample <- fly:::fly_dem_sample
stopifnot(!identical(deparse(body(old_dem_sample)), deparse(body(new_dem_sample))))

swap_in <- function(f) {
  utils::assignInNamespace("fly_dem_sample", f, "fly")
}

# Median of `reps` timings of `expr`, in seconds, run with `f` as fly_dem_sample().
time_with <- function(f, expr, reps = 3) {
  swap_in(f)
  on.exit(swap_in(new_dem_sample))
  e <- substitute(expr)
  pf <- parent.frame()
  res <- NULL
  secs <- vapply(seq_len(reps), function(i) {
    t0 <- proc.time()[["elapsed"]]
    res <<- eval(e, pf)
    proc.time()[["elapsed"]] - t0
  }, numeric(1))
  list(secs = stats::median(secs), result = res)
}

if (identical(args[1], "--remote-one")) {
  # One implementation, in this process only: called by (c) below.
  f <- if (identical(args[2], "old")) old_dem_sample else new_dem_sample
  centroids <- sf::st_read(system.file("testdata", "photo_centroids.gpkg", package = "fly"),
                           quiet = TRUE)
  t <- time_with(f, suppressWarnings(fly_footprint(centroids, dem = mrdem)), reps = 1)
  # The whole result goes back through a file, so the parent compares it with identical()
  # rather than a printed rendering of it.
  saveRDS(t$result, args[3])
  cat(sprintf("REMOTE %s %.2f\n", args[2], t$secs))
  quit(save = "no")
}

cat("terra", as.character(utils::packageVersion("terra")), "GDAL", terra::gdal(),
    "R", as.character(getRversion()), "\n")

# (a) ---------------------------------------------------------------------------------
dem_a <- terra::rast(nrows = 3059, ncols = 3574, xmin = 1e6, xmax = 1e6 + 3574 * 30,
                     ymin = 1e6, ymax = 1e6 + 3059 * 30, crs = "EPSG:3005")
withr::with_seed(113, terra::values(dem_a) <- stats::runif(terra::ncell(dem_a), 500, 1500))

side <- 9 * 0.0254 * 60000                 # a 9-inch negative at 1:60,000, metres
step <- side * 0.4                         # 60% forward overlap
bearing <- 60                              # keeps all 19 frames inside the DEM
k <- 0:18
cx <- 1e6 + 10000 + k * step * sin(bearing * pi / 180)
cy <- 1e6 + 10000 + k * step * cos(bearing * pi / 180)
rects_a <- fly:::fly_rectangles(cbind(cx, cy), rep(side / 2, 19), rep(side / 2, 19),
                                rep(bearing, 19))
rects_a <- sf::st_set_crs(rects_a, 3005)
stopifnot(length(rects_a) == 19, !any(sf::st_is_empty(rects_a)))

old_a <- time_with(old_dem_sample, old_dem_sample(dem_a, rects_a))
new_a <- time_with(new_dem_sample, new_dem_sample(dem_a, rects_a))
stopifnot(identical(old_a$result, new_a$result))
stopifnot(all(new_a$result$covered == 1))
cells_a <- vapply(seq_along(rects_a), function(i) {
  v <- terra::vect(rects_a[i])
  length(fly:::fly_dem_centres(terra::crop(dem_a, terra::ext(v), snap = "out"), v))
}, integer(1))
cat(sprintf("A cells per frame %d to %d, over all 19\n", min(cells_a), max(cells_a)))
cat(sprintf("A fly_dem_sample, 19 frames at 1:60,000: old %.2f s, new %.2f s, %.1fx; identical TRUE\n",
            old_a$secs, new_a$secs, old_a$secs / new_a$secs))
cat(sprintf("A per frame: old %.3f s, new %.4f s\n", old_a$secs / 19, new_a$secs / 19))

# The same window end to end through fly_footprint(), which samples twice per frame. The
# centroids carry the fields the DEM route reads, with a flying height that agrees with
# scale x focal length over ground near 1,000 m, so every frame is sized from the DEM.
centroids_a <- sf::st_sf(
  scale = "1:60000", media = "Film - BW", focal_length = 153,
  flying_height = 60000 * 0.153 + 1000,
  geometry = sf::st_sfc(lapply(seq_along(cx), function(i) sf::st_point(c(cx[i], cy[i]))),
                        crs = 3005)
)
old_a2 <- time_with(old_dem_sample, suppressWarnings(fly_footprint(centroids_a, dem = dem_a)))
new_a2 <- time_with(new_dem_sample, suppressWarnings(fly_footprint(centroids_a, dem = dem_a)))
stopifnot(identical(old_a2$result, new_a2$result))
stopifnot(all(new_a2$result$footprint_terrain == "dem_agl"))
cat(sprintf("A fly_footprint, the same 19 frames, DEM in memory: old %.2f s, new %.2f s, %.1fx; identical TRUE\n",
            old_a2$secs, new_a2$secs, old_a2$secs / new_a2$secs))

# The same DEM read from a tiled, compressed GeoTIFF on local disk rather than held in memory.
dem_file <- tempfile(fileext = ".tif")
terra::writeRaster(dem_a, dem_file, gdal = c("TILED=YES", "COMPRESS=DEFLATE"))
dem_af <- terra::rast(dem_file)
stopifnot(!terra::inMemory(dem_af))
old_a3 <- time_with(old_dem_sample, suppressWarnings(fly_footprint(centroids_a, dem = dem_af)))
new_a3 <- time_with(new_dem_sample, suppressWarnings(fly_footprint(centroids_a, dem = dem_af)))
stopifnot(identical(old_a3$result, new_a3$result))
cat(sprintf(paste("A fly_footprint, the same 19 frames, DEM from a GeoTIFF on disk:",
                  "old %.2f s, new %.2f s, %.1fx; identical TRUE\n"),
            old_a3$secs, new_a3$secs, old_a3$secs / new_a3$secs))

# (b) ---------------------------------------------------------------------------------
dem_b <- terra::rast(system.file("testdata", "dem.tif", package = "fly"))
centroids <- sf::st_read(system.file("testdata", "photo_centroids.gpkg", package = "fly"),
                         quiet = TRUE)
old_b <- time_with(old_dem_sample, suppressWarnings(fly_footprint(centroids, dem = dem_b)))
new_b <- time_with(new_dem_sample, suppressWarnings(fly_footprint(centroids, dem = dem_b)))
stopifnot(identical(old_b$result, new_b$result))
cat(sprintf("B fly_footprint, 20 bundled frames on dem.tif: old %.2f s, new %.2f s, %.1fx; identical TRUE\n",
            old_b$secs, new_b$secs, old_b$secs / new_b$secs))

# (c) ---------------------------------------------------------------------------------
if (identical(Sys.getenv("FLY_SPEED_REMOTE"), "1")) {
  me <- "data-raw/dem_measure-sample_speed.R"
  out <- lapply(c("old", "new"), function(form) {
    rds <- tempfile(fileext = ".rds")
    o <- system2("Rscript", c(me, "--remote-one", form, rds), stdout = TRUE)
    stopifnot(is.null(attr(o, "status")), file.exists(rds))
    line <- grep("^REMOTE ", o, value = TRUE)
    stopifnot(length(line) == 1L)
    list(secs = strsplit(line, " ")[[1]][3], result = readRDS(rds))
  })
  stopifnot(nrow(out[[1]]$result) == 20L)
  stopifnot(identical(out[[1]]$result, out[[2]]$result))
  cat(sprintf(paste("C fly_footprint, 20 bundled frames on MRDEM-30 over /vsicurl/:",
                    "old %s s, new %s s; identical TRUE\n"),
              out[[1]]$secs, out[[2]]$secs))
}
