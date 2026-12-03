#' Resolve shared naming components from a VPC
#'
#' Computes the CRS/zone, grid-snapped spatial extent, region, and year for
#' every feature in a VPC - the data needed by both the AdV and NWFVA
#' filename builders ([adv_filename()], [nwfva_filename()]). Standard-agnostic:
#' the two builders differ only in how they assemble these components into a
#' filename string.
#'
#' @param vpc A VPC object as returned by [resolve_vpc()].
#' @param region Optional character vector of two-letter region codes. If
#'   `NULL`, the region is automatically inferred from file bounding boxes via
#'   [detect_region()].
#' @param from_csv Optional path to CSV file for year determination.
#' @param epsg Integer. EPSG code used as fallback CRS when a file does not
#'   contain a valid CRS.
#'
#' @return A list with `files`, `zone`, `minx`/`miny`/`maxx`/`maxy`,
#'   `tilesize`, `region`, `date` (acquisition date), `year` (reference year,
#'   see [reference_year()]), `date_source`, `ext_suffix` - one value per
#'   file (recycled for scalar inputs like an explicit `region`).
#' @keywords internal
resolve_naming_components <- function(vpc, region = NULL, from_csv = NULL, epsg = 25832L) {
  files <- sapply(vpc$features$assets, function(x) x$data$href)

  # ------------------------------------------------------------------
  # Get CRS and calculate zone
  # ------------------------------------------------------------------
  crs_data <- get_crs(vpc, full.names = TRUE)

  # Fall back to epsg parameter if CRS is missing or invalid
  effective_crs <- if (is_valid_crs(crs_data$crs[1])) crs_data$crs[1] else epsg

  # UTM zone, and the easting prefix of CRS with zone number in the easting
  # (e.g. EPSG:4647, x = 32547000 for 547 km), which is not part of filenames
  utm <- utm_zone(effective_crs)
  zone <- utm$zone

  # ------------------------------------------------------------------
  # Get spatial extent
  # ------------------------------------------------------------------
  ext <- get_spatial_extent(vpc, per_file = TRUE, full.names = TRUE, verbose = FALSE)

  # ------------------------------------------------------------------
  # Compute tile coordinates with snapping
  # ------------------------------------------------------------------
  max_error <- 10 # meters tolerance for snapping

  minx <- floor((ext$xmin - utm$x_prefix + max_error) / 1000)
  miny <- floor((ext$ymin + max_error) / 1000)
  maxx <- ceiling((ext$xmax - utm$x_prefix - max_error) / 1000)
  maxy <- ceiling((ext$ymax - max_error) / 1000)

  tilesize_x <- maxx - minx
  tilesize_y <- maxy - miny
  tilesize <- pmax(tilesize_x, tilesize_y)

  # ------------------------------------------------------------------
  # Determine region
  # ------------------------------------------------------------------
  if (is.null(region)) {
    region <- detect_region(ext, effective_crs)
  }

  # ------------------------------------------------------------------
  # Determine acquisition date and (reference) year
  # ------------------------------------------------------------------
  temporal_data <- get_temporal_extent(
    vpc,
    per_file = TRUE,
    full.names = TRUE,
    from_csv = from_csv,
    return_referenceyear = FALSE,
    fix_false_gpstime = TRUE,
    epsg = epsg,
    verbose = FALSE
  )

  # Match dates to files
  idx <- match(files, temporal_data$filename)
  date <- temporal_data$date[idx]
  year <- as.character(reference_year(date))
  date_source <- temporal_data$date_source[idx]

  list(
    files = files,
    zone = zone,
    minx = minx, miny = miny, maxx = maxx, maxy = maxy,
    tilesize = tilesize,
    region = region,
    date = date,
    year = year,
    date_source = date_source,
    ext_suffix = tools::file_ext(files)
  )
}


#' Auto-detect region (German federal state) from tile centroids
#'
#' Intersects each tile's centroid with German federal state boundaries
#' shipped with the package (`inst/extdata/de_states.gpkg`, derived from
#' VG2500, © BKG (2026) dl-de/by-2-0, see `inst/extdata/de_states.txt`) to find
#' its two-letter state code. Works offline; boundaries include coastal waters.
#'
#' @param ext data.frame with per-file spatial extent columns `xmin`/`xmax`/
#'   `ymin`/`ymax`, as returned by [get_spatial_extent()].
#' @param effective_crs Integer EPSG code the extent coordinates are expressed in.
#'
#' @return Character vector of two-letter region codes (`"de"` where no state matches).
#' @keywords internal
detect_region <- function(ext, effective_crs) {
  states_sf <- de_states()

  # Create points from tile centers for region lookup
  tile_centers <- sf::st_as_sf(
    data.frame(
      x = (ext$xmin + ext$xmax) / 2,
      y = (ext$ymin + ext$ymax) / 2
    ),
    coords = c("x", "y"),
    crs = effective_crs
  ) |>
    sf::st_transform(sf::st_crs(states_sf))

  # Find which state each tile center falls in
  state_match <- sf::st_join(tile_centers, states_sf, join = sf::st_within)

  ifelse(is.na(state_match$code), "de", state_match$code)
}


# cache for de_states(), filled on first use
.managelidar_cache <- new.env(parent = emptyenv())

#' German federal state boundaries
#'
#' Reads the state boundaries shipped with the package
#' (`inst/extdata/de_states.gpkg`, created by `data-raw/de_states.R` from
#' VG2500, © BKG (2026) dl-de/by-2-0) once per R session.
#'
#' @return `sf` object with columns `ars`, `name`, `code` (ETRS89 / UTM 32N).
#' @keywords internal
de_states <- function() {
  if (is.null(.managelidar_cache$de_states)) {
    states <- sf::st_read(
      system.file("extdata", "de_states.gpkg", package = "managelidar", mustWork = TRUE),
      quiet = TRUE
    )
    sf::st_agr(states) <- "constant"
    .managelidar_cache$de_states <- states
  }
  .managelidar_cache$de_states
}


#' Assemble a filename following the German AdV standard
#'
#' Pure filename assembly (no I/O): `product_zone_minx_miny_tilesize_region_year.ext`.
#'
#' @param product Character. Data-product token (AdV calls this a "prefix", e.g. `"3dm"`).
#' @param zone,minx,miny,tilesize,region,year Components as returned by [resolve_naming_components()].
#' @param ext Character. File extension (without leading dot).
#' @param copc Logical. Whether to insert a `.copc` suffix before the extension.
#'
#' @return Character vector of assembled filenames.
#' @keywords internal
adv_filename <- function(product, zone, minx, miny, tilesize, region, year, ext, copc = FALSE) {
  optional_copc <- if (copc) ".copc" else ""
  paste0(
    product, "_", zone, "_",
    minx, "_", miny, "_",
    tilesize, "_", region, "_",
    year, optional_copc, ".", ext
  )
}


#' Assemble a filename following the NWFVA standard
#'
#' Pure filename assembly (no I/O): `region_platform_year_campaign_product_x_y.ext`.
#'
#' @param region Character. Two-letter region code.
#' @param platform Character. Platform token (e.g. `"als"`).
#' @param year Character. Acquisition year.
#' @param campaign Character. `surveyarea_contractor` campaign label.
#' @param product Character. Data-product token (e.g. `"punktwolke"`).
#' @param x,y Numeric. Lower-left tile corner coordinates, in full meters,
#'   snapped to the 1000m tile grid (i.e. `minx`/`miny` from
#'   [resolve_naming_components()] multiplied by 1000).
#' @param ext Character. File extension (without leading dot).
#'
#' @return Character vector of assembled filenames.
#' @keywords internal
nwfva_filename <- function(region, platform, year, campaign, product, x, y, ext) {
  # as.integer() avoids paste0()/as.character() silently switching to
  # scientific notation for round coordinates (e.g. 600000 -> "6e+05",
  # since that's shorter than "600000" and R's default scipen has no bias)
  paste0(region, "_", platform, "_", year, "_", campaign, "_", product, "_", as.integer(x), "_", as.integer(y), ".", ext)
}


#' Resolve the NWFVA output directory for a given output kind
#'
#' NWFVA organises outputs under `{root}/{region}/{platform}/{year}/{campaign}/{product}/...`,
#' branching into `daten/` for point clouds, `doku/vpc/` for VPC metadata, and
#' `doku/overview/` for overview images.
#'
#' @param root Character. Root output directory (e.g. `raw_to_processed()`'s `out_dir`).
#' @param region,platform,year,campaign,product Character. Path components.
#' @param kind One of `"pointcloud"`, `"vpc"`, `"overview"`.
#'
#' @return Character scalar path (not yet created on disk).
#' @keywords internal
nwfva_output_dir <- function(root, region, platform, year, campaign, product,
                              kind = c("pointcloud", "vpc", "overview")) {
  kind <- match.arg(kind)
  sub_dir <- switch(kind,
    pointcloud = "daten",
    vpc = fs::path("doku", "vpc"),
    overview = fs::path("doku", "overview")
  )
  fs::path(root, region, platform, year, campaign, product, sub_dir)
}


#' Remove now-empty directories along a path, stopping at (not including) `stop_at`
#'
#' NWFVA's per-file directory nesting (`region/platform/year/campaign/product/...`)
#' can leave an empty subtree behind: the initial guess of `year` (from
#' first-point or header GPS time) may later be corrected from the median
#' GPS time once the point cloud is actually read, or a file's outputs may be
#' rolled back entirely after a failure - either way the directories created
#' for that attempt are never populated. This walks upward from `path`,
#' deleting each directory only while it is currently empty, so genuinely
#' populated directories (this file's own successful output, or another
#' concurrent worker's) are never touched.
#'
#' @param path Character. Leaf directory to start pruning from.
#' @param stop_at Character. Ancestor directory to stop at (never removed,
#'   even if empty - typically the shared `region/platform` level).
#'
#' @return `NULL`, invisibly. Best-effort: any failure to delete (e.g. a
#'   concurrent worker populated the directory between the emptiness check
#'   and the delete) simply stops the walk early.
#' @keywords internal
prune_empty_dirs <- function(path, stop_at) {
  if (!fs::dir_exists(path)) {
    return(invisible(NULL))
  }
  path <- fs::path_norm(fs::path_abs(path))
  stop_at <- fs::path_norm(fs::path_abs(stop_at))

  while (nchar(path) > nchar(stop_at) && startsWith(path, stop_at) && fs::dir_exists(path)) {
    if (length(fs::dir_ls(path, all = TRUE)) > 0) break
    ok <- !inherits(try(fs::dir_delete(path), silent = TRUE), "try-error")
    if (!ok) break
    path <- fs::path_dir(path)
  }
  invisible(NULL)
}


#' Get the UTM zone of a CRS
#'
#' Reads the zone from the CRS name (e.g. "ETRS89 / UTM zone 32N"), so it
#' works for all UTM variants, including those with the zone number prefixed
#' to the easting (e.g. EPSG:4647, "UTM zone 32N (zE-N)", false easting
#' 32 500 000 m).
#'
#' @param epsg Integer. EPSG code.
#'
#' @return A list with `zone` (integer) and `x_prefix` (numeric, the zone
#'   prefix in metres to subtract from eastings, `0` for regular UTM).
#'   Aborts for non-UTM CRS, since the naming standards require UTM.
#' @keywords internal
utm_zone <- function(epsg) {
  crs <- sf::st_crs(epsg)
  zone <- regmatches(crs$Name, regexec("UTM zone (\\d+)", crs$Name))[[1]][2]

  if (is.na(zone)) {
    cli::cli_abort(c(
      "Filenames require a UTM coordinate reference system.",
      "x" = "EPSG:{epsg} ({crs$Name}) is not a UTM CRS."
    ))
  }
  zone <- as.integer(zone)

  # false easting of 500 000 m (regular, "+proj=utm" without "+x_0") or
  # zone * 1e6 + 500 000 m (zE-N, "+proj=tmerc +x_0=32500000")
  x0 <- regmatches(crs$proj4string, regexec("\\+x_0=([0-9.]+)", crs$proj4string))[[1]][2]
  false_easting <- if (is.na(x0)) 500000 else as.numeric(x0)
  x_prefix <- if (false_easting > 1e6) zone * 1e6 else 0

  list(zone = zone, x_prefix = x_prefix)
}
