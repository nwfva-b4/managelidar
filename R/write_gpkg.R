#' Create a Geopackage containing metadata of LASfiles
#'
#' `write_gpkg()` converts the metadata of a Virtual Point Cloud (.vpc) or a collection of LAS/LAZ/COPC
#' files into Geopackage. VPCs can be read and visualized by QGIS, however individual tiles (features) can not be queried as is.
#' To do this we convert it to a Geopackage, which can easily be explored in any GIS.
#' Each LAS tile becomes a feature with its spatial extent and some metadata.
#'
#' Summary metrics (optional) can be included by setting `metrics = TRUE` for default metrics
#' or providing a character vector of custom metrics. Computing metrics requires reading the actual point data,
#' und thus can be much slower. See `get_summary()` for details.
#'
#' @param path Character. Path to a LAS/LAZ/COPC file, a directory containing LASfiles,
#'   or a Virtual Point Cloud (.vpc) file.
#' @param out_file Path to the output Geopackage (.gpkg) file (default: tempfile).
#' @param overwrite Logical. If TRUE, overwrite the output file if it exists (default: FALSE).
#' @param crs Integer. Optional EPSG code to reproject the VPC (default: 25832).
#' @param metrics `NULL` (default, no metrics), `TRUE` for default summary
#'   metrics, or a character vector of custom metrics passed to
#'   [get_summary()].
#'
#' @return Invisibly returns an `sf` object representing the tiles written to the Geopackage.
#' @export
#'
#' @examples
#' folder <- system.file("extdata", package = "managelidar")
#' las_files <- list.files(folder, full.names = TRUE, pattern = "*20240327.laz")
#' las_files |> write_gpkg()
#'
write_gpkg <- function(path, out_file = tempfile(fileext = ".gpkg"), overwrite = FALSE, crs = 25832, metrics = NULL) {
  # ------------------------------------------------------------------
  # Resolve LASfiles and build VPC if not provided
  # ------------------------------------------------------------------
  vpc_file <- resolve_vpc(path, out_file = tempfile(fileext = ".vpc"))

  # Check if resolve_vpc returned NULL
  if (is.null(vpc_file)) {
    return(invisible(NULL))
  }

  # ------------------------------------------------------------------
  # Read VPC as sf
  # ------------------------------------------------------------------
  vpc_sf <- sf::st_read(vpc_file, quiet = TRUE)

  # Drop non-exportable / redundant columns
  vpc_sf <- dplyr::select(
    vpc_sf,
    -dplyr::any_of(c("pc.count", "pc.type", "proj.wkt2"))
  )

  # ------------------------------------------------------------
  # Expand proj:bbox (list column → numeric columns)
  # ------------------------------------------------------

  bbox_df <- as.data.frame(do.call(rbind, vpc_sf$`proj:bbox`))
  names(bbox_df) <- c("xmin", "ymin", "xmax", "ymax")

  vpc_sf <- dplyr::bind_cols(
    vpc_sf |> dplyr::select(-`proj:bbox`),
    bbox_df
  )

  # ------------------------------------------------------------------
  # Flatten any remaining list-columns to JSON text
  # ------------------------------------------------------------------
  # GDAL's GeoJSON/VPC reader can't flatten nested/irregular properties
  # (e.g. `pc:statistics`, an array of per-attribute stat blocks with
  # nested class-count maps) into a scalar column, so they come back as
  # list-columns. sf::st_write() to GeoPackage only accepts list-columns
  # that hold raw/blob content - anything else fails at write time with
  # "list columns are only allowed with raw vector contents". Rather than
  # maintaining a growing, fragile list of specific field names to drop
  # (which breaks again the next time a new nested field is added
  # upstream), any list-column still present at this point is generically
  # serialized to a JSON string instead - the data stays inspectable as a
  # text field in the GeoPackage rather than crashing the write or
  # silently disappearing.
  #
  # Deliberately runs *after* the proj:bbox expansion above, not before -
  # proj:bbox is itself a list-column (one numeric vector per row) with
  # its own dedicated handling there; flattening it first would turn it
  # into a JSON string and break do.call(rbind, ...) in that step.
  vpc_sf <- flatten_list_columns(vpc_sf)

  # ------------------------------------------------------------------
  # Reproject if requested
  # ------------------------------------------------------------------
  if (!is.null(crs)) {
    vpc_sf <- sf::st_transform(vpc_sf, crs)
  }

  # ------------------------------------------------------------------
  # Optional: add summary metrics
  # ------------------------------------------------------------------
  if (!is.null(metrics)) {
    if (isTRUE(metrics)) {
      # use default metrcis
      summary <- get_summary(
        vpc_file,
        iwbin = 0,
        zwbin = 0
      )
    } else {
      # use custom metrics
      summary <- get_summary(
        vpc_file,
        iwbin = 0,
        zwbin = 0,
        metrics = metrics
      )
    }


    # Normalize names to match VPC id
    names(summary) <- fs::path_ext_remove(names(summary))

    # files whose points could not be read keep NA metrics instead of
    # failing the whole export
    failed <- vapply(summary, function(x) !is.null(x$error), logical(1))
    if (any(failed)) {
      cli::cli_warn(c(
        "Metrics could not be computed for {sum(failed)} file{?s}; their metric columns are NA:",
        stats::setNames(utils::head(names(summary)[failed], 5), rep("*", min(5, sum(failed))))
      ))
    }

    # convert to data frame
    summary_df <- purrr::map_dfr(names(summary)[!failed], function(id) {
      x <- summary[[id]]

      out <- data.frame(
        id = id,
        npoints = x$npoints,
        nsingle = x$nsingle,
        nwithheld = x$nwithheld,
        nsynthetic = x$nsynthetic,
        stringsAsFactors = FALSE
      )

      if (!is.null(x$metrics)) {
        out <- cbind(out, x$metrics)
      }

      out
    })

    if (nrow(summary_df) > 0) {
      vpc_sf <- dplyr::left_join(vpc_sf, summary_df, by = "id")
    }


    # Convert temporal metrics t_* (GPS seconds) to POSIXct
    gps_epoch <- as.POSIXct("1980-01-06 00:00:00", tz = "UTC")

    vpc_sf <- vpc_sf |>
      dplyr::mutate(
        dplyr::across(
          dplyr::starts_with("t_"),
          ~ gps_epoch + .x + LAS_ADJUSTED_GPSTIME_OFFSET,
          .names = "{.col}"
        )
      )
  }


  # ------------------------------------------------------------------
  # Write Geopackage
  # ------------------------------------------------------------------
  if (tools::file_ext(out_file) == "") {
    out_file <- fs::path_ext_set(out_file, "gpkg")
  }

  if (file.exists(out_file) && !overwrite) {
    cli::cli_abort(
      "Output file already exists. Use {.code overwrite = TRUE} to replace it: {out_file}"
    )
  }

  sf::st_write(vpc_sf, out_file, quiet = TRUE)
  message("Wrote Geopackage: ", out_file)

  invisible(vpc_sf)
}

#' Flatten any list-columns in a data frame / sf object to JSON text
#'
#' Leaves the geometry column (and any plain atomic column) untouched;
#' every other list-column gets serialized element-wise to a JSON string,
#' with `NULL`/length-zero entries becoming `NA`.
#'
#' @param df A data frame or sf object
#' @return The same object with list-columns replaced by character columns
#' @keywords internal
flatten_list_columns <- function(df) {
  geom_col <- attr(df, "sf_column")

  for (col in names(df)) {
    if (identical(col, geom_col)) next
    if (!is.list(df[[col]])) next

    df[[col]] <- vapply(df[[col]], function(x) {
      if (is.null(x) || length(x) == 0) {
        return(NA_character_)
      }
      yyjsonr::write_json_str(x, auto_unbox = TRUE)
    }, character(1))
  }

  df
}