#' Check whether LASfiles are classified
#'
#' `is_classified()` determines whether LAS point cloud files contain
#' point classifications other than class `0` (unclassified).
#'
#' Unlike header-based functions, this function reads actual point data.
#' To reduce I/O overhead, only a *subset* of points is sampled:
#'
#' * For LAS/LAZ files, points are sampled from a small circular region (10m radius)
#'   around the spatial center of the file.
#' * For COPC files, only the first two hierarchy levels (0,1) are read.
#'
#' If the sample contains no points (e.g. the file center lies in a water body
#' or data gap), the entire file is read instead.
#'
#' As a result, classification status is inferred from the sampled points
#' and may not reflect the full contents of the file. To determine if a LASfile is
#' classified this is usually sufficient, but to get class abundances consider using
#' \code{\link{get_summary}}.
#'
#' VPCs written by \code{\link{raw_to_processed}} contain the point counts per
#' class of the entire file (`pc:statistics`). If `path` contains such VPCs,
#' these counts are used and the files are not read (see `from_vpc`).
#'
#' @param path Character. Path to a LAS/LAZ/COPC file, a directory containing
#'   such files, or a Virtual Point Cloud (`.vpc`).
#' @param sample_based Logical. If `TRUE` (default), reads only a spatial subsample of each file.
#' @param from_vpc Logical. If `TRUE` (default), use the class counts stored
#'   in input VPCs where available, instead of reading the points.
#' @param full.names Logical. If `TRUE`, return full file paths; otherwise
#'   return base filenames only (default).
#' @param add_classes Logical. If `TRUE`, include a list-column with the
#'   detected classification codes present in the sampled points.
#'
#' @return A `data.frame` with columns:
#' \describe{
#'   \item{file}{Filename of the LASfile.}
#'   \item{classified}{Logical indicating whether classified points
#'   (class > 0) are present. `NA` if the file contains no points.}
#'   \item{classes}{(Optional) List column of detected class codes.}
#' }
#'
#' @seealso \code{\link{get_summary}}
#'
#' @export
#'
#' @examples
#' folder <- system.file("extdata", package = "managelidar")
#' las_files <- fs::dir_ls(folder, glob = "*20240327.laz")
#'
#' las_files |> is_classified(add_classes = TRUE)
#'
is_classified <- function(path, sample_based = TRUE, from_vpc = TRUE, full.names = FALSE, add_classes = FALSE) {
  # -------------------------------
  # Resolve all LASfiles
  # -------------------------------
  files <- resolve_las_paths(path)

  if (length(files) == 0) {
    cli::cli_warn("No LAS/LAZ/COPC files found.")
    return(invisible(NULL))
  }

  # class counts of entire files from VPC statistics (no reading needed)
  vpc_counts <- if (from_vpc) vpc_class_counts(path) else list()

  # classified unless all points are class 0; NA if there are no points
  classification_result <- function(file, classes) {
    classified <- if (length(classes) == 0) NA else !identical(classes, 0L)
    if (!full.names) file <- basename(file)
    if (add_classes) {
      data.frame(file = file, classified = classified, classes = I(list(classes)))
    } else {
      data.frame(file = file, classified = classified)
    }
  }

  # -------------------------------
  # Worker function for a single file
  # -------------------------------
  is_classified_per_file <- function(file) {
    tryCatch(
      {
        # ---- Reader selection ----
        reader <- if (sample_based) {
          if (endsWith(file, ".copc.laz")) {
            lasR::reader(depth = 1)
          } else {
            header <- lidR::readLASheader(file)
            xc <- (header$`Min X` + header$`Max X`) / 2
            yc <- (header$`Min Y` + header$`Max Y`) / 2
            lasR::reader_circles(xc, yc, 10)
          }
        } else {
          lasR::reader()
        }

        # ---- lasR pipeline ----
        pipeline <- reader + lasR::summarise()
        ans <- lasR::exec(pipeline, on = file, with = list(ncores = 1))

        # the sample circle can be empty (e.g. tile center in a water body);
        # fall back to reading the entire file in that case
        if (sample_based && ans$npoints == 0) {
          ans <- lasR::exec(lasR::reader() + lasR::summarise(), on = file, with = list(ncores = 1))
        }

        classes <- if (ans$npoints == 0) integer(0) else as.integer(names(ans$npoints_per_class))
        classification_result(file, classes)
      },
      error = function(e) {
        filename <- if (full.names) file else basename(file)
        message("ERROR processing ", filename, ": ", conditionMessage(e))

        if (add_classes) {
          data.frame(
            file = filename,
            classified = NA,
            classes = I(list(integer(0))),
            error = conditionMessage(e)
          )
        } else {
          data.frame(
            file = filename,
            classified = NA,
            error = conditionMessage(e)
          )
        }
      }
    )
  }

  # -------------------------------
  # Map over files
  # -------------------------------
  keys <- normalizePath(files, winslash = "/", mustWork = FALSE)
  known <- keys %in% names(vpc_counts)

  results <- vector("list", length(files))
  results[known] <- lapply(which(known), function(i) {
    counts <- vpc_counts[[keys[i]]]
    classification_result(files[i], sort(as.integer(names(counts)[counts > 0])))
  })
  if (any(!known)) {
    results[!known] <- map_las(files[!known], is_classified_per_file)
  }

  combine_file_results(results)
}
