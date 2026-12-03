#' Create enriched Virtual Point Cloud with outlines and summary metadata (deprecated)
#'
#' @description
#' `create_vpc_enriched()` is deprecated. It expects `metadata/<id>.json`
#' summaries and `outlines/<id>.geojson` files, which
#' \code{\link{raw_to_processed}} no longer creates. Instead,
#' \code{\link{raw_to_processed}} writes a per-file VPC to `metadata/` that
#' already contains densities, statistics and the overview asset. Merge these
#' into a collection VPC with \code{\link{merge_vpcs}}:
#'
#' ```r
#' vpc_files <- list.files("processed/metadata", pattern = "[.]vpc$",
#'                         full.names = TRUE, recursive = TRUE)
#' merge_vpcs(vpc_files, out_file = "processed/collection.vpc")
#' ```
#'
#' The function still works with JSON summaries created by
#' \code{\link{get_summary}} and user-supplied outlines.
#'
#' @param path Character. Path to LAS/LAZ/COPC file(s), directory, VPC file(s),
#'   or VPC object.
#' @param outlines Character or logical. Directory containing outline GeoJSON files.
#'   If NULL (default), looks for an 'outlines' directory adjacent to the input files.
#'   If FALSE, geometry will not be updated from outlines.
#' @param metadata Character or logical. Directory containing summary JSON files.
#'   If NULL (default), looks for a 'metadata' directory adjacent to the input files.
#'   If FALSE, metadata properties will not be added.
#' @param out_file Character. Output VPC file path. If NULL (default), returns
#'   the enriched VPC as an R object.
#' @param verbose Logical. Print progress messages (default: TRUE).
#'
#' @return If \code{out_file} is NULL, returns the enriched VPC as a list.
#'   If \code{out_file} is provided, saves to file and returns the file path.
#'
#' @details
#' This function enriches VPC features with:
#' \itemize{
#'   \item Detailed outline geometries (WGS84 polygons instead of bounding boxes)
#'   \item Point and pulse density statistics
#'   \item Per-dimension statistics (Z, Intensity, GpsTime)
#'   \item Classification and return number distributions
#' }
#'
#' **Auto-detection:** When \code{outlines} or \code{metadata} are NULL, the function
#' looks for directories named 'outlines' and 'metadata' in the parent directory
#' of the input files.
#'
#' **Selective enrichment:** Set \code{outlines = FALSE} to skip geometry enrichment,
#' or \code{metadata = FALSE} to skip metadata enrichment.
#'
#' The enriched VPC follows the STAC pointcloud extension specification
#' (`pc:density`, `pc:statistics`), with `pc:pulse_density` as additional
#' property. Densities are based on the outline area if available, otherwise
#' on the bounding box area reported in the summary.
#'
#' @seealso \code{\link{merge_vpcs}}, \code{\link{raw_to_processed}}
#' @keywords internal
#' @export
#'
#' @examples
#' \donttest{
#' # Replacement: merge the per-file VPCs written by raw_to_processed()
#' folder <- system.file("extdata", package = "managelidar")
#' out_dir <- tempfile("processed_")
#' raw_to_processed(folder, out_dir = out_dir, region = "ni")
#' vpc_files <- list.files(file.path(out_dir, "metadata"),
#'   pattern = "[.]vpc$", full.names = TRUE
#' )
#' merge_vpcs(vpc_files)
#' }
create_vpc_enriched <- function(path, outlines = NULL, metadata = NULL, out_file = NULL, verbose = TRUE) {
  cli::cli_warn(
    c(
      "{.fn create_vpc_enriched} is deprecated.",
      "i" = "{.fn raw_to_processed} writes per-file VPCs with all metadata to {.path metadata/}; merge them with {.fn merge_vpcs}."
    ),
    class = "lifecycle_warning_deprecated"
  )

  # Create/resolve VPC
  vpc <- resolve_vpc(path, out_file = NULL)

  if (is.null(vpc) || nrow(vpc$features) == 0) {
    cli::cli_warn("No valid VPC features found")
    return(invisible(NULL))
  }

  n_features <- nrow(vpc$features)

  if (verbose) {
    message(sprintf(
      "Create enriched VPC with %d feature%s",
      n_features, if (n_features != 1) "s" else ""
    ))
  }

  # Auto-detect directories if NULL
  if (is.null(outlines) || is.null(metadata)) {
    # Get parent directory from first LAS file
    first_las <- vpc$features$assets[[1]]$data$href
    parent_dir <- fs::path_dir(fs::path_dir(first_las))

    if (is.null(outlines)) {
      candidate_outline <- fs::path(parent_dir, "outlines")
      if (fs::dir_exists(candidate_outline)) {
        outlines <- candidate_outline
        if (verbose) message(sprintf("Auto-detected outline directory: %s", outlines))
      } else {
        outlines <- FALSE
        if (verbose) message("No outline directory found - skipping geometry enrichment")
      }
    }

    if (is.null(metadata)) {
      candidate_metadata <- fs::path(parent_dir, "metadata")
      if (fs::dir_exists(candidate_metadata)) {
        metadata <- candidate_metadata
        if (verbose) message(sprintf("Auto-detected metadata directory: %s", metadata))
      } else {
        metadata <- FALSE
        if (verbose) message("No metadata directory found - skipping metadata enrichment")
      }
    }
  }

  # Check what enrichment to perform
  enrich_geometry <- !isFALSE(outlines)
  enrich_metadata <- !isFALSE(metadata)

  if (!enrich_geometry && !enrich_metadata) {
    cli::cli_warn("Both outlines and metadata are FALSE - nothing to enrich")
    return(vpc)
  }

  enriched_count <- 0

  # Process each feature
  for (i in seq_len(n_features)) {
    feature_id <- vpc$features$id[i]

    # Variables to store
    outline_sf <- NULL
    outline_area <- NULL
    metadata_content <- NULL

    # Read outline if requested
    if (enrich_geometry) {
      outline_file <- fs::path(outlines, fs::path_ext_set(feature_id, ".geojson"))

      if (fs::file_exists(outline_file)) {
        outline_sf <- sf::st_read(outline_file, quiet = TRUE)
        outline_area <- as.numeric(sf::st_area(outline_sf))
      } else {
        if (verbose) message(sprintf("  Skip %s - outline not found", feature_id))
      }
    }

    # Read metadata if requested
    if (enrich_metadata) {
      metadata_file <- fs::path(metadata, fs::path_ext_set(feature_id, ".json"))

      if (fs::file_exists(metadata_file)) {
        metadata_content <- yyjsonr::read_json_file(metadata_file)
      } else {
        if (verbose) message(sprintf("  Skip %s - metadata not found", feature_id))
      }
    }

    # Skip if nothing to add
    if (is.null(outline_sf) && is.null(metadata_content)) {
      next
    }

    # Update geometry if outline exists
    if (!is.null(outline_sf)) {
      # Transform to WGS84 for geometry
      outline_wgs84 <- sf::st_transform(outline_sf, 4326)
      geom_obj <- sf::st_geometry(outline_wgs84)[[1]]

      # Convert to GeoJSON coordinates
      if (inherits(geom_obj, "MULTIPOLYGON")) {
        coords <- lapply(geom_obj, function(poly) {
          lapply(poly, function(ring) {
            lapply(seq_len(nrow(ring)), function(j) round(ring[j, 1:2], 7))
          })
        })
        vpc$features$geometry[[i]] <- list(type = "MultiPolygon", coordinates = coords)
      } else {
        coords <- lapply(geom_obj, function(ring) {
          lapply(seq_len(nrow(ring)), function(j) round(ring[j, 1:2], 7))
        })
        vpc$features$geometry[[i]] <- list(type = "Polygon", coordinates = coords)
      }
    }

    # Add metadata if exists
    if (!is.null(metadata_content)) {
      new_props <- list()

      # Point and pulse density (first returns per square meter)
      # prefer the outline area (actual coverage); otherwise fall back to the
      # bounding-box based densities reported by lasR::summarise() (lasR >= 0.22)
      if (!is.null(outline_area)) {
        new_props$`pc:density` <- round(metadata_content$npoints / outline_area, 2)
        first_returns <- metadata_content$npoints_per_return[["1"]]
        # pulse density not yet in the STAC pointcloud extension, as suggested in https://github.com/stac-extensions/pointcloud/issues/18
        new_props$`pc:pulse_density` <- round(first_returns / outline_area, 2)
      } else {
        if (!is.null(metadata_content$density)) {
          new_props$`pc:density` <- round(metadata_content$density, 2)
        }
        if (!is.null(metadata_content$pulse_density)) {
          new_props$`pc:pulse_density` <- round(metadata_content$pulse_density, 2)
        }
      }

      # Statistics array (STAC pointcloud extension), same as raw_to_processed()
      new_props$`pc:statistics` <- pc_statistics(metadata_content)

      # Merge with existing properties
      current_props <- vpc$features$properties[[i]]
      vpc$features$properties[[i]] <- c(current_props, new_props)
    }

    enriched_count <- enriched_count + 1

    if (verbose) {
      parts <- c(
        if (!is.null(outline_sf)) "geometry",
        if (!is.null(metadata_content)) "metadata"
      )
      message(sprintf("  \u2713 %s (%s)", feature_id, paste(parts, collapse = " + ")))
    }
  }

  if (verbose) {
    message(sprintf("\nEnriched: %d / %d", enriched_count, n_features))
  }

  # Return or save
  if (is.null(out_file)) {
    return(vpc)
  } else {
    yyjsonr::write_json_file(vpc, out_file, pretty = TRUE, auto_unbox = TRUE)
    if (verbose) message(sprintf("Saved to: %s", out_file))
    return(out_file)
  }
}
