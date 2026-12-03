#' Check for tiles with multi-temporal coverage in LASfiles
#'
#' Analyzes tiles for multi-temporal coverage.
#' Returns a data frame with tile information including whether each tile
#' has multiple observations and how many.
#'
#' @param path Character. Path to a LAS/LAZ/COPC file, a directory containing LASfiles,
#'   or a Virtual Point Cloud (.vpc) referencing LASfiles.
#' @param entire_tiles Logical. If TRUE, only considers tiles that are exactly 1000x1000 m
#'   and aligned to a 1000m grid (default: TRUE)
#' @param tolerance Numeric. Tolerance in coordinate units for snapping extents to grid
#'   (default: 1, submeter inaccuaries are ignored). If > 0, coordinates within this distance of a grid line will be
#'   snapped before processing. Set to 0 to disable snapping.
#' @param full.names Logical. Whether to return full file paths (default: FALSE)
#' @param multitemporal_only Logical. If TRUE, only returns tiles with multiple
#'   observations (default: FALSE)
#'
#' @return A data.frame with columns:
#'   \item{filename}{Name or path of the file}
#'   \item{tile}{Tile identifier (xmin_ymin in km)}
#'   \item{date}{Date of observation}
#'   \item{multitemporal}{Logical indicating if tile has multiple observations}
#'   \item{observations}{Number of observations for this tile}
#'
#' @details
#' This function identifies tiles that have been observed multiple times (multi-temporal
#' coverage). It reads extent and date information from a VPC (Virtual Point Cloud) file,
#' optionally snaps coordinates to a regular grid, and groups observations by spatial extent.
#'
#' When \code{entire_tiles = TRUE}, only tiles that are 1000x1000 m and
#' aligned to a 1000 m grid are included in the analysis.
#'
#' Dates are taken from the VPC `datetime` as is (for raw files: GPS time of
#' the first point, or the header date). VPCs written by
#' \code{\link{raw_to_processed}} contain the corrected acquisition date. A
#' warning is given for dates caused by wrong GPS time encoding (2011-09-14 to
#' 2011-09-21); \code{\link{get_temporal_extent}} corrects these.
#'
#' When \code{tolerance > 0}, coordinates within that distance of a grid line are
#' snapped to handle minor inaccuracies.
#'
#' @examples
#' folder <- system.file("extdata", package = "managelidar")
#' las_files <- list.files(folder, full.names = TRUE, pattern = "*.laz")
#'
#' las_files |> is_multitemporal(tolerance = 10)
#'
#' @seealso \code{\link{filter_multitemporal}}
#'
#' @export
is_multitemporal <- function(path, entire_tiles = TRUE, tolerance = 1, full.names = FALSE, multitemporal_only = FALSE) {
  # ------------------------------------------------------------------
  # Resolve files and build VPC if not provided
  # ------------------------------------------------------------------
  vpc <- resolve_vpc(path)

  # Check if VPC has features
  if (is.null(vpc) || nrow(vpc$features) == 0) {
    return(data.frame(
      filename = character(0),
      tile = character(0),
      date = as.Date(character(0)),
      multitemporal = logical(0),
      observations = integer(0)
    ))
  }

  # ------------------------------------------------------------------
  # Read bbox and date info from VPC
  # ------------------------------------------------------------------

  # Get extents and date per file
  # (from proj:bbox instead of geometry or bbox to reduce inaccuracies from reprojections)
  extents <- data.frame(
    filename = sapply(vpc$features$assets, function(x) x$data$href),
    xmin = sapply(vpc$features$properties, function(x) x$`proj:bbox`[1]),
    ymin = sapply(vpc$features$properties, function(x) x$`proj:bbox`[2]),
    xmax = sapply(vpc$features$properties, function(x) x$`proj:bbox`[3]),
    ymax = sapply(vpc$features$properties, function(x) x$`proj:bbox`[4]),
    crs = sapply(vpc$features$properties, function(x) x$`proj:epsg`),
    date = as.Date(sapply(vpc$features$properties, function(x) x$`datetime`)),
    stringsAsFactors = FALSE,
    row.names = NULL
  )

  # dates are taken from the VPC as is; flag ones that are certainly wrong
  warn_week_second_dates(extents$date, extents$filename)

  # Check if CRS is consistent across all files
  unique_crs <- unique(extents$crs)
  if (length(unique_crs) > 1) {
    cli::cli_abort(
      "Multiple CRS detected in files: {paste(unique_crs, collapse = ', ')}. All files must have the same CRS."
    )
  }

  # If tolerance > 0, snap extent to grid to overcome minor inaccuracies
  if (tolerance > 0) {
    cols <- c("xmin", "ymin", "xmax", "ymax")
    snap_round <- function(x, tilesize = 1000) {
      snapped <- round(x / tilesize) * tilesize
      x[abs(x - snapped) <= tolerance] <- snapped[abs(x - snapped) <= tolerance]
      as.integer(x)
    }
    extents[cols] <- lapply(extents[cols], snap_round)
  }

  # If entire_tiles = TRUE, check if tiles are 1x1 km and in regular grid
  if (entire_tiles) {
    is_valid_tile <- function(tile, tilesize = 1000) {
      dx <- tile$xmax - tile$xmin
      dy <- tile$ymax - tile$ymin

      size_ok <- dx == tilesize & dy == tilesize

      grid_ok <- tile$xmin %% tilesize == 0 &
        tile$ymin %% tilesize == 0 &
        tile$xmax %% tilesize == 0 &
        tile$ymax %% tilesize == 0

      size_ok & grid_ok
    }

    extents <- extents[is_valid_tile(extents), ]
  }

  # TODO
  # handle cases if entire_tiles = FALSE where tiles overlap partially

  # Group by tile and identify multi-temporal coverage
  tiles <- extents |>
    dplyr::mutate(tile = paste0((xmin / 1000), "_", (ymin / 1000))) |>
    dplyr::arrange(date) |>
    dplyr::group_by(tile) |>
    dplyr::mutate(
      observations = dplyr::n(),
      multitemporal = observations > 1
    ) |>
    dplyr::select(filename, tile, date, multitemporal, observations) |>
    dplyr::ungroup()

  # Filter to only multi-temporal tiles if requested
  if (multitemporal_only) {
    tiles <- tiles |> dplyr::filter(multitemporal)
  }

  # Adjust filenames
  if (!full.names) {
    tiles$filename <- basename(tiles$filename)
  }

  tiles
}
