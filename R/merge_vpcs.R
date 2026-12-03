#' Merge multiple Virtual Point Cloud (VPC) files
#'
#' `merge_vpcs()` reads one or more `.vpc` files, merges their features,
#' and removes duplicate tiles (based on storage location). Optionally, the merged
#' VPC can be written to a file.
#'
#' Unlike other functions of the package, `merge_vpcs()` only works on existing
#' VPCs: directories are searched for `.vpc` files (not LAS/LAZ/COPC files), and
#' the features are kept as they are, so additional metadata (e.g. written by
#' [raw_to_processed()]) is preserved.
#'
#' @param path Character vector of `.vpc` files and/or directories containing
#'   `.vpc` files (non-recursive), or a list that may also contain VPC objects
#'   already loaded in R.
#' @param out_file Optional. Path to write the merged `.vpc` file. If `NULL`
#'   (default), nothing is written.
#' @param overwrite Logical. If `TRUE`, overwrite the output file if it exists.
#'
#' @return Invisibly, a list representing the merged VPC (STAC
#'   FeatureCollection). If `out_file` is provided, the merged VPC is also
#'   written there as `.vpc` JSON.
#'
#' @examples
#' folder <- system.file("extdata", package = "managelidar")
#' las_files <- list.files(folder, full.names = TRUE, pattern = "[.]laz$")
#'
#' # create two separate VPC files to merge
#' vpc_dir <- tempfile()
#' dir.create(vpc_dir)
#' vpc_file1 <- file.path(vpc_dir, "a.vpc")
#' vpc_file2 <- file.path(vpc_dir, "b.vpc")
#' invisible(lasR::exec(lasR::write_vpc(vpc_file1, absolute_path = TRUE), on = las_files[1:2]))
#' invisible(lasR::exec(lasR::write_vpc(vpc_file2, absolute_path = TRUE), on = las_files[3:5]))
#'
#' # merge files ...
#' merged <- merge_vpcs(c(vpc_file1, vpc_file2))
#'
#' # ... or all VPCs in a directory
#' merged <- merge_vpcs(vpc_dir)
#'
#' @export
merge_vpcs <- function(path, out_file = NULL, overwrite = FALSE) {
  if (length(path) == 0) cli::cli_abort("No VPC files provided.")

  # a single VPC object is a list itself
  if (is_vpc_object(path)) path <- list(path)

  is_obj <- vapply(path, is_vpc_object, logical(1))
  vpc_objects <- path[is_obj]
  paths <- unlist(path[!is_obj], use.names = FALSE)

  # ------------------------------------------------------------------
  # Expand directories to the .vpc files they contain
  # ------------------------------------------------------------------
  vpc_files <- character()
  if (length(paths) > 0) {
    if (!is.character(paths)) {
      cli::cli_abort("{.arg path} must contain file/directory paths or VPC objects.")
    }
    paths <- fs::path_norm(fs::path_expand(paths))
    vpc_files <- unlist(lapply(paths, function(p) {
      if (fs::dir_exists(p)) {
        files <- fs::dir_ls(p, type = "file", regexp = "(?i)\\.vpc$")
        if (length(files) == 0) cli::cli_abort("No VPC files found in directory: {.path {p}}")
        return(as.character(files))
      }
      if (!fs::file_exists(p)) cli::cli_abort("VPC file not found: {.path {p}}")
      if (tolower(fs::path_ext(p)) != "vpc") {
        cli::cli_abort(c(
          "Not a VPC file: {.path {p}}",
          "i" = "{.fn merge_vpcs} only merges existing VPCs, write a VPC for LASfiles first."
        ))
      }
      as.character(p)
    }), use.names = FALSE)
  }

  # ------------------------------------------------------------------
  # Read all VPC files
  # ------------------------------------------------------------------
  vpcs_from_files <- lapply(vpc_files, function(f) {
    # hrefs may be relative to each input VPC, which would break in the
    # merged VPC (other location) and make deduplication ambiguous
    absolutize_hrefs(yyjsonr::read_json_file(f), f)
  })

  merged_vpc <- merge_vpc_objects(c(vpc_objects, vpcs_from_files))

  # ------------------------------------------------------------------
  # Optionally write to file
  # ------------------------------------------------------------------
  if (!is.null(out_file)) {
    if (file.exists(out_file) && !overwrite) {
      cli::cli_abort("Output file exists: {out_file}")
    }
    yyjsonr::write_json_file(merged_vpc, out_file, pretty = TRUE, auto_unbox = TRUE)
    message("Wrote merged VPC: ", out_file)
  }

  invisible(merged_vpc)
}


#' Merge VPC objects
#'
#' Row-binds the features of VPC objects (columns may differ between VPCs, e.g.
#' enriched and plain VPCs) and removes duplicate tiles based on their asset
#' href. Top-level fields are taken from the first VPC.
#'
#' @param vpcs List of VPC objects with absolute hrefs.
#'
#' @return A VPC object.
#' @keywords internal
merge_vpc_objects <- function(vpcs) {
  merged <- vpcs[[1]]
  features <- dplyr::bind_rows(lapply(vpcs, `[[`, "features"))

  if (nrow(features) > 0) {
    hrefs <- vapply(features$assets, function(x) {
      href <- x$data$href
      if (is.null(href)) NA_character_ else as.character(href[1])
    }, character(1))
    features <- features[is.na(hrefs) | !duplicated(hrefs), , drop = FALSE]
  }

  merged$features <- features
  merged
}


#' Check whether an object is a VPC loaded in R
#'
#' @param x Any object.
#' @return `TRUE` if `x` is a list with `type = "FeatureCollection"`.
#' @keywords internal
is_vpc_object <- function(x) {
  is.list(x) && identical(x[["type"]], "FeatureCollection")
}
