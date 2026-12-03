#' Process LiDAR data to standardized format
#'
#' Converts incoming ALS data to quality-controlled, standardized point clouds with
#' comprehensive metadata and overview images.
#'
#' @param path Character. Path to LAS/LAZ/COPC file(s), directory, or VPC.
#' @param out_dir Character. Output directory where processed files and metadata
#'   will be saved.
#' @param log_dir Character. Output directory where logfiles and data summaries
#'   will be saved.
#' @param epsg Integer. EPSG code for the coordinate reference system.
#'   Default is 25832 (ETRS89 / UTM zone 32N).
#' @param standard Character. Output naming/path convention: `"adv"` (default)
#'   or `"nwfva"`. See [check_names()] for the exact filename schemas. For
#'   `"nwfva"`, output files are additionally organised into a nested
#'   `region/platform/year/campaign/product/` directory tree rather than
#'   `out_dir`'s flat `pointcloud/`/`overviews/`/`metadata/` folders - see
#'   **Output structure**. [process_nwfva()] wraps this standard with a
#'   simpler, NWFVA-only call signature.
#' @param region Character. Two-letter region code (federal states of Germany) for filename generation
#'   (e.g., "ni"). If NULL (default) region is automatically inferred from file bounding boxes.
#' @param from_csv Character. Path to CSV file containing acquisition dates used for
#'   year correction in filenames where data does not contain valid GPS time.
#' @param campaign Character. Required when `standard = "nwfva"`: a single
#'   `surveyarea_contractor` label (e.g. `"solling_sgb4"`); cannot be derived
#'   from the data.
#' @param platform Character. Platform token, only used for `standard =
#'   "nwfva"` (default `"als"`).
#' @param product Character. Data-product token embedded in the filename
#'   (the AdV standard calls this a "prefix"). Defaults to `"3dm"` for
#'   `standard = "adv"` and `"punktwolke"` for `standard = "nwfva"`.
#' @param workers Integer or `NULL`. Number of parallel workers.
#'   If `NULL` (default), workers are set to half of available logical cores
#'   when 20 or more files are detected, and sequential processing is used
#'   otherwise. Set to `1` to force sequential processing regardless of file
#'   count. Set to a positive integer to force that number of workers, up to
#'   the number of logical cores (100%). Requesting more than half of
#'   available cores triggers a warning, since each worker loads its own copy
#'   of the point cloud data and may exhaust available RAM.
#' @param reclassify Logical. Remap AdV/LGLN classification schemes to ASPRS
#'   (default `TRUE`). If `FALSE`, output classes may stay non-ASPRS, and
#'   ground classification (below) becomes slightly less precise. See
#'   **Processing steps**.
#' @param classify_noise Logical. Classify noise points (default `TRUE`).
#'   See **Processing steps**.
#' @param classify_ground Logical. Classify ground points (default `TRUE`).
#'   Density-dependent like `classify_noise`. See **Processing steps**.
#' @param normalize_intensity Logical. Normalize intensity range (default
#'   `TRUE`). See **Processing steps**.
#' @param verbose Logical. Print progress messages. Default is TRUE.
#'
#' @return Invisibly returns a list of output file paths (NULL for failed files).
#'
#' @details
#' This function performs a comprehensive quality assurance pipeline:
#'
#' **Processing steps:**
#' \itemize{
#'   \item Generate standard-compliant filenames
#'   \item Set CRS (if not present)
#'   \item Reclassify (AdV/LGLN to ASPRS scheme) - `reclassify`
#'   \item Fix synthetic data (ReturnNumber, NumberOfReturns, GPStime)
#'   \item Filter erroneous data (ReturnNumber, NumberOfReturns, GPStime)
#'   \item Drop unused attributes
#'   \item Correct overlap points
#'   \item Classify noise points - `classify_noise`
#'   \item Classify ground points - `classify_ground`
#'   \item Normalize intensity range - `normalize_intensity`
#'   \item Sort (optimize) point cloud
#'   \item Append spatial index
#'   \item Create overview image
#'   \item Create VPC file with additional metadata
#'   \item Create point cloud summaries
#'   \item Create log file
#' }
#'
#' The four steps marked above are density-dependent and can be turned off
#' individually (all default `TRUE`, i.e. current behavior).
#'
#' **Output structure:**
#' For `standard = "adv"` (default), the function creates the following flat
#' directory structure in `out_dir`:
#' \describe{
#'   \item{`pointcloud/`}{Processed LAZ files with embedded spatial index}
#'   \item{`metadata/`}{Individual VPC files with additional metadata}
#'   \item{`overviews/`}{WEBP overview images (max elevation)}
#' }
#' For `standard = "nwfva"`, outputs instead nest under `out_dir` as:
#' \describe{
#'   \item{`{region}/{platform}/{year}/{campaign}/{product}/daten/`}{Processed LAZ files}
#'   \item{`{region}/{platform}/{year}/{campaign}/{product}/doku/vpc/`}{VPC metadata}
#'   \item{`{region}/{platform}/{year}/{campaign}/{product}/doku/overview/`}{WEBP overview images}
#' }
#' For both standards, `log_dir` (independent of `out_dir`) gets the same flat structure:
#' \describe{
#'   \item{`logfiles/`}{Processing logs with timing and status information}
#'   \item{`logfiles/summaries_%Y-%m-%d_%H-%M-%S/files_in`}{Data summaries of input LASfiles}
#'   \item{`logfiles/summaries_%Y-%m-%d_%H-%M-%S/files_out`}{Data summaries of output LASfiles}
#' }
#'
#' **Filename generation:**
#' Output files follow either the German AdV naming convention
#' (`3dm_{zone}_{minx}_{miny}_{tilesize}_{region}_{year}.laz`) or the NWFVA
#' convention (`{region}_{platform}_{year}_{campaign}_{product}_{x}_{y}.laz`).
#'
#' The year is extracted from median GPS time to avoid errors from individual
#' erroneous points. It is the reference year: acquisitions in November and
#' December are assigned to the following year. Region can be specified or auto-detected from input filenames.
#'
#' **Performance:**
#' Processing runs in parallel (via mirai) when 20+ files are detected, using
#' half of available CPU cores. A comprehensive JSON log documents all processing
#' steps, timing, and any warnings or errors.
#'
#' @export
#'
#' @examples
#' \donttest{
#' # Basic usage with default settings (AdV naming convention)
#' folder <- system.file("extdata", package = "managelidar")
#' out_dir <- tempfile("processed_")
#' raw_to_processed(path = folder, out_dir = out_dir)
#'
#' # NWFVA naming convention
#' out_dir_nwfva <- tempfile("processed_nwfva_")
#' raw_to_processed(
#'   path = folder, out_dir = out_dir_nwfva,
#'   standard = "nwfva", region = "ni", campaign = "solling_sgb4"
#' )
#' }
raw_to_processed <- function(path,
                             out_dir = tempdir(),
                             log_dir = tempdir(),
                             epsg = 25832L,
                             standard = c("adv", "nwfva"),
                             region = NULL,
                             from_csv = NULL,
                             campaign = NULL,
                             platform = "als",
                             product = NULL,
                             workers = NULL,
                             reclassify = TRUE,
                             classify_noise = TRUE,
                             classify_ground = TRUE,
                             normalize_intensity = TRUE,
                             verbose = TRUE) {
  standard <- match.arg(standard)

  if (standard == "nwfva" && is.null(campaign)) {
    cli::cli_abort(
      "{.arg campaign} must be supplied when {.code standard = \"nwfva\"} (e.g. {.val solling_sgb4})."
    )
  }

  product <- product %||% if (standard == "adv") "3dm" else "punktwolke"

  # Initialize processing log
  processing_start <- Sys.time()

  # Helper function to create consistent file log entries
  create_file_log <- function(lasfile, pointcloud_file, status, file_start, warnings = character(0)) {
    list(
      input = normalizePath(lasfile, winslash = "/", mustWork = FALSE),
      output = normalizePath(pointcloud_file, winslash = "/", mustWork = FALSE),
      status = status,
      size_in = as.integer(file.info(lasfile)$size),
      size_out = if (fs::file_exists(pointcloud_file)) as.integer(file.info(pointcloud_file)$size) else NULL,
      duration_seconds = round(as.numeric(difftime(Sys.time(), file_start, units = "secs")), 1),
      warnings = if (length(warnings) > 0) warnings else NULL
    )
  }
  # ------------------------------------------------------------------
  # create directories if not existent
  # ------------------------------------------------------------------
  dir_logfiles <- fs::dir_create(log_dir, "logfiles")
  dir_summaries <- fs::dir_create(dir_logfiles, paste0("summaries_", format(processing_start, "%Y-%m-%d_%H-%M-%S")))
  dir_summary_original <- fs::dir_create(dir_summaries, "files_in")
  dir_summary_processed <- fs::dir_create(dir_summaries, "files_out")

  # For "adv", output paths never vary by file, so these are created once up
  # front. For "nwfva", the path depends on each file's own region/year, so
  # directories are instead created per-file inside raw_to_processed_per_file().
  if (standard == "adv") {
    dir_pointcloud <- fs::dir_create(out_dir, "pointcloud")
    dir_overviews <- fs::dir_create(out_dir, "overviews")
    dir_vpc <- fs::dir_create(out_dir, "metadata")
  }

  # ------------------------------------------------------------------
  # Resolve input files
  # ------------------------------------------------------------------
  files <- resolve_las_paths(path)

  if (length(files) == 0) {
    cli::cli_warn("No LAS/LAZ/COPC files found.")
    return(invisible(NULL))
  }


  # ------------------------------------------------------------------
  # Skip already processed files
  # ------------------------------------------------------------------
  # skip files that were successfully processed in a previous run
  # this is a first check which scans all logfiles for input files with the same path (same file processed from other directory is not skipped)
  log_entries <- read_log_entries(dir_logfiles)

  already_processed <- processed_inputs_from_logs(dir_logfiles)
  pending <- files[!fs::path_norm(files) %in% already_processed]

  n_skip <- length(files) - length(pending)
  if (n_skip > 0L && verbose) {
    message(sprintf("Skipping %d already processed file(s) (from log)", n_skip))
  }
  files <- pending

  if (length(files) == 0L) {
    if (verbose) message("All files already processed.")
    return(invisible(list()))
  }


  # ------------------------------------------------------------------
  # function to process LASfiles
  # ------------------------------------------------------------------
  raw_to_processed_per_file <- function(lasfile) {
    file_start <- Sys.time()

    # will be populated as outputs are created
    created_outputs <- character(0)

    # this ensures that either all or no outputs are generated
    on.exit(
      {
        # only roll back if not all outputs were validated successfully
        if (!isTRUE(outputs_validated)) {
          purrr::walk(
            created_outputs[fs::file_exists(created_outputs)],
            function(f) try(fs::file_delete(f), silent = TRUE)
          )
        }
      },
      add = TRUE
    )

    outputs_validated <- FALSE

    # Get original filename (for summary_original)
    original_filename <- fs::path_ext_remove(fs::path_file(lasfile))

    # Resolve naming components (region/year/zone/extent) and build the
    # expected filename from them, so the median-year correction below can
    # simply re-call the same builder with an updated year instead of
    # regex-splicing the assembled string.
    vpc_in <- resolve_vpc(lasfile, out_file = NULL)
    comp <- resolve_naming_components(vpc_in, region = region, from_csv = from_csv, epsg = epsg)
    date_source <- comp$date_source[1] %||% NA_character_

    build_filename <- function(year) {
      if (standard == "adv") {
        adv_filename(product, comp$zone, comp$minx, comp$miny, comp$tilesize, comp$region, year, comp$ext_suffix)
      } else {
        nwfva_filename(comp$region, platform, year, campaign, product, comp$minx * 1000L, comp$miny * 1000L, comp$ext_suffix)
      }
    }

    expected_filename <- fs::path_ext_remove(build_filename(comp$year))

    if (standard == "nwfva") {
      dir_pointcloud <- fs::dir_create(nwfva_output_dir(out_dir, comp$region, platform, comp$year, campaign, product, "pointcloud"))
      dir_overviews <- fs::dir_create(nwfva_output_dir(out_dir, comp$region, platform, comp$year, campaign, product, "overview"))
      dir_vpc <- fs::dir_create(nwfva_output_dir(out_dir, comp$region, platform, comp$year, campaign, product, "vpc"))
    }

    # Define output file path
    pointcloud_file <- fs::path(dir_pointcloud, fs::path_ext_set(expected_filename, ".laz"))

    # Guard against writing to a path that another parallel worker is currently writing to
    lock_file <- fs::path_ext_set(pointcloud_file, ".lock")

    if (fs::file_exists(lock_file)) {
      file_log <- create_file_log(lasfile, pointcloud_file, "skipped_locked", file_start)
      return(list(output = NULL, log = file_log))
    }

    # create lock, remove on exit regardless of success/failure
    fs::file_touch(lock_file)
    on.exit(try(fs::file_delete(lock_file), silent = TRUE), add = TRUE)

    # Ckeck if processed file already exists, skip rest of pipeline in this case
    # in this early stage we can only check for filename based on date of first point
    # another check is done later in the pipelin after pointcloud data is read and final filename is known
    if (fs::file_exists(pointcloud_file)) {
      logged_size_in <- if (!is.null(log_entries)) {
        matched <- normalizePath(log_entries$output, winslash = "/", mustWork = FALSE) == normalizePath(pointcloud_file, winslash = "/", mustWork = FALSE)
        log_entries$size_in[matched][1]
      }

      if (!is.null(logged_size_in) && file.info(lasfile)$size == logged_size_in) {
        file_log <- create_file_log(lasfile, pointcloud_file, "skipped_existing", file_start)
        if (verbose) {
          message(sprintf("Process %s", basename(lasfile)))
          message("  \u25B6 Already processed (skipped)")
        }
        return(list(output = pointcloud_file, log = file_log))
      }
    }

    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # read pointcloud in memory
    #
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    las_in_memory <- lasR::read_cloud(lasfile, progress = FALSE)

    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # calculate summaries on original data
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    summarise_original <- lasR::summarise(
      zwbin = 50, iwbin = 100,
      metrics = c(
        "x_min", "x_max", "y_min", "y_max",
        "t_min", "t_median", "t_max",
        "i_min", "i_mean", "i_median", "i_max", "i_p5", "i_p95", "i_sd",
        "z_min", "z_median", "z_max"
      )
    )
    summary_original <- lasR::exec(summarise_original, on = las_in_memory, with = list(progress = FALSE, ncores = 1))

    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # Update year in filename based on median GPS time
    # to overcome problems where gpstime of first point (used for date in VPC) is erroneous
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    generated_filename <- expected_filename

    warnings <- character(0)

    seconds_per_week <- 604800L

    # Try to get year from median GPS time
    if (!is.null(summary_original$metrics$t_median) &&
      summary_original$metrics$t_median > seconds_per_week) {
      # GPS time is seconds since 1980-01-06 00:00:00 UTC
      gps_epoch <- as.POSIXct("1980-01-06 00:00:00", tz = "UTC")
      date <- gps_epoch + summary_original$metrics$t_median + LAS_ADJUSTED_GPSTIME_OFFSET
      # same reference-year rule as the initial filename (Nov/Dec -> next year)
      year_from_median <- as.character(reference_year(date))

      if (year_from_median != comp$year) {
        stale_dirs <- if (standard == "nwfva") c(dir_pointcloud, dir_overviews, dir_vpc) else NULL

        comp$year <- year_from_median
        generated_filename <- fs::path_ext_remove(build_filename(comp$year))
        date_source <- "gpstime_median"

        if (standard == "nwfva") {
          dir_pointcloud <- fs::dir_create(nwfva_output_dir(out_dir, comp$region, platform, comp$year, campaign, product, "pointcloud"))
          dir_overviews <- fs::dir_create(nwfva_output_dir(out_dir, comp$region, platform, comp$year, campaign, product, "overview"))
          dir_vpc <- fs::dir_create(nwfva_output_dir(out_dir, comp$region, platform, comp$year, campaign, product, "vpc"))

          # the first-pass guess directory (based on first-point/header GPS
          # time, before this median-GPS-time correction) is now never
          # written to - prune it back up to (not including) region/platform
          # while each level is actually empty. The stale pointcloud
          # directory still holds this file's own .lock file at this point
          # (only removed at function exit, registered above), so it won't
          # be empty yet - retry once more at exit, after that deletion.
          stale_stop_at <- fs::path(out_dir, comp$region, platform)
          for (d in unique(stale_dirs)) prune_empty_dirs(d, stale_stop_at)
          on.exit(for (d in unique(stale_dirs)) prune_empty_dirs(d, stale_stop_at), add = TRUE)
        }
      }
    }

    # Update output file path with final filename
    pointcloud_file <- fs::path(dir_pointcloud, fs::path_ext_set(generated_filename, ".laz"))

    # Check again if file exists with updated filename (edge case where year changed)
    if (generated_filename != expected_filename && fs::file_exists(pointcloud_file)) {
      # Cleanup memory
      rm(las_in_memory)
      gc()

      file_log <- create_file_log(lasfile, pointcloud_file, "skipped_existing", file_start)

      if (verbose) {
        message(sprintf("Process %s", basename(lasfile)))
        message("  \u25B6 Already processed (skipped)")
      }
      return(list(output = pointcloud_file, log = file_log))
    }


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # initialize pipeline with reading stage
    # this does nothing here as data is already read in memory, its only purpose is to initialize a pipeline we can add other stages to
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    pipeline <- lasR::reader()

    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # set CRS
    # explicitly set the CRS if it is not set or cannot properly be read (https://github.com/r-lidar/lasR/issues/265)
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # Fall back to epsg parameter if CRS is missing or invalid
    set_crs <- lasR::set_crs(epsg)

    valid_crs <- is_valid_crs(summary_original$epsg)

    if (!valid_crs) {
      pipeline <- pipeline + set_crs
    }

    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # update classification
    # federal ALS data in Germany is classified in a different classification scheme than ASPRS
    # here we convert data to ASPRS standard (https://gist.github.com/wiesehahn/607930c73bb9472bb77e2e019b6a0be2)
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    class_counts_original <- summary_original$npoints_per_class

    # check if data is LGLN legacy classification scheme
    # if class 13 is present in high proportions it represents likely Non-ground points, DSM-relevant (legacy LGLN) rather than Shield wire points (AdV and ASPRS)
    classification_likely_legacy <- ("13" %in% names(class_counts_original)) && ((class_counts_original["13"] / sum(class_counts_original)) > 0.01)

    # check if data is AdV standard
    # if class 20 is present in high proportions it represents likely Non-ground points (AdV) rather than Ignored Ground points (ASPRS)
    classification_likely_adv <- ("20" %in% names(class_counts_original)) && ((class_counts_original["20"] / sum(class_counts_original)) > 0.1)

    # check if overlap_flag is missing (LAS version < 1.4) and add attribute in this case
    # we will mark overlap points as overlap using the flag, set class to 1 (uncalssified) and classify ground among them
    # class 12 is reserved in newer LAS specifications
    overlap_missing <- lidR::readLASheader(lasfile)$`Version Minor` < 4L
    if (overlap_missing) {
      pipeline <- pipeline +
        lasR::add_extrabytes("uchar", "Overlap", "Overlap flag")
    }

    if (reclassify) {
      if (classification_likely_legacy) {
        pipeline <- pipeline +
          lasR::edit_attribute(filter = "Classification %in% 20 22 23 25 26 27", attribute = "Overlap", value = TRUE) + # Overlap points -> Overlap flag
          lasR::edit_attribute(filter = "Classification %in% 20 22 23 25 26 27", attribute = "Classification", value = 1) + # Overlap points -> Unclassified
          lasR::edit_attribute(filter = "Classification == 11", attribute = "Synthetic", value = TRUE) + # Synthetic water points -> Synthetic_flag
          lasR::edit_attribute(filter = "Classification == 8", attribute = "Classification", value = 9) + # 	Measured water points -> Water
          lasR::edit_attribute(filter = "Classification == 11", attribute = "Classification", value = 9) + # Synthetic water points -> Water
          lasR::edit_attribute(filter = "Classification == 12", attribute = "Classification", value = 20) + # Subsurface/basement points -> Ignored Ground
          lasR::edit_attribute(filter = "Classification == 13", attribute = "Classification", value = 1) + # Non-ground points, DSM-relevant -> Unclassified
          lasR::edit_attribute(filter = "Classification == 15", attribute = "Classification", value = 22) + # Other/unclassified points -> Temporal Exclusion
          lasR::edit_attribute(filter = "Classification > 27", attribute = "Classification", value = 1) # all other undefined classes -> Unclassified
      } else if (classification_likely_adv) {
        pipeline <- pipeline +
          lasR::edit_attribute(filter = "Classification == 12", attribute = "Overlap", value = TRUE) + # Overlap points -> Overlap flag
          lasR::edit_attribute(filter = "Classification == 12", attribute = "Classification", value = 1) + # Overlap points -> Unclassified
          lasR::edit_attribute(filter = "Classification == 8", attribute = "Synthetic", value = TRUE) + # Synthetic water points -> Synthetic_flag
          lasR::edit_attribute(filter = "Classification == 8", attribute = "Classification", value = 9) + # Synthetic water points -> Water
          lasR::edit_attribute(filter = "Classification == 19", attribute = "Classification", value = 5) + # General vegetation -> High Vegetation (could be correctly assigned with HAG)
          lasR::edit_attribute(filter = "Classification == 20", attribute = "Classification", value = 1) + # Non-ground points -> Unclassified
          lasR::edit_attribute(filter = "Classification == 21", attribute = "Classification", value = 2) + # Ground excluding basements -> Ground
          lasR::edit_attribute(filter = "Classification == 22", attribute = "Classification", value = 2) + # Verified ground points -> Ground
          lasR::edit_attribute(filter = "Classification == 23", attribute = "Classification", value = 1) + # Power infrastructure points -> Unclassified
          lasR::edit_attribute(filter = "Classification == 24", attribute = "Classification", value = 20) + # Basement/light well points -> Ignored Ground
          lasR::edit_attribute(filter = "Classification == 25", attribute = "Classification", value = 1) + # Hydraulic structure points -> Unclassified
          lasR::edit_attribute(filter = "Classification == 26", attribute = "Classification", value = 1) + # Bridge foundation points -> Unclassified
          lasR::edit_attribute(filter = "Classification == 27", attribute = "Classification", value = 6) + # General structure points -> Building
          lasR::edit_attribute(filter = "Classification == 28", attribute = "Classification", value = 6) + # Building installations -> Building
          lasR::edit_attribute(filter = "Classification == 29", attribute = "Synthetic", value = TRUE) + # Synthetic points -> Synthetic_flag
          lasR::edit_attribute(filter = "Classification == 29", attribute = "Classification", value = 1) + # Synthetic points -> Unclassified
          lasR::edit_attribute(filter = "Classification == 30", attribute = "Synthetic", value = TRUE) + # Synthetic surface points -> Synthetic_flag
          lasR::edit_attribute(filter = "Classification == 30", attribute = "Classification", value = 1) + # Synthetic surface points -> Unclassified
          lasR::edit_attribute(filter = "Classification == 31", attribute = "Classification", value = 1) + # Filled points from ALS -> Unclassified
          lasR::edit_attribute(filter = "Classification > 31", attribute = "Classification", value = 1) # all other undefined classes -> Unclassified
      }
      # if classification scheme seems not AdV or legacy LGLN it is likely unclassified or ASPRS already
      else {
        pipeline <- pipeline +
          lasR::edit_attribute(filter = "Classification == 12", attribute = "Overlap", value = TRUE) + # Overlap points -> Overlap flag
          lasR::edit_attribute(filter = "Classification == 12", attribute = "Classification", value = 1) + # Overlap points -> Unclassified
          lasR::edit_attribute(filter = "Classification == 64", attribute = "Classification", value = 18) + # high noise: 64 -> 18  one campaign (Solling) high noise was classified as 64
          lasR::edit_attribute(filter = "Classification > 22", attribute = "Classification", value = 1) # all other undefined classes -> Unclassified
      }
    }


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # fix synthetic data
    # it often shows no/erroneous information about ReturnNumber, NumberOfReturns, gpstime
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    pipeline <- pipeline +
      # set ReturnNumber and NumberOfReturns of invalid synthetic data
      lasR::edit_attribute(filter = c("Synthetic == 1", "NumberOfReturns == 0"), attribute = "NumberOfReturns", value = 1) +
      lasR::edit_attribute(filter = c("Synthetic == 1", "ReturnNumber == 0"), attribute = "ReturnNumber", value = 1) +
      # set gpstime of invalid synthetic data
      lasR::edit_attribute(filter = c("Synthetic == 1", paste("gpstime <=", seconds_per_week)), attribute = "gpstime", value = summary_original$metrics$t_median)


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # filter erroneous data
    #-------------------------------------------------------------------------------------------------------------------------------------------------#

    # delete points with erroneous gpstime, if most points have gpstime higher than seconds_per_week, points with lower gpstime can be considered wrong
    filter_erroneous_gpstime <- lasR::delete_points(filter = paste("gpstime <=", seconds_per_week))

    erroneous_gpstime <- summary_original$metrics$t_min <= seconds_per_week &&
      summary_original$metrics$t_median > seconds_per_week
    if (erroneous_gpstime) {
      pipeline <- pipeline + filter_erroneous_gpstime
    }

    # points with ReturnNumber or NumberOfReturns smaller 1 are erroneous
    filter_erroneous_returns <-
      lasR::delete_points(filter = "ReturnNumber < 1") +
      lasR::delete_points(filter = "NumberOfReturns < 1")

    pipeline <- pipeline + filter_erroneous_returns

    # pulses with high ScanAngles are sensitive to errors
    # filter_erroneous_scanangles <-
    #   lasR::delete_points(filter = "ScanAngle < -30") +
    #   lasR::delete_points(filter = "ScanAngle > 30")

    # pipeline <- pipeline + filter_erroneous_scanangles


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # select attributes (drop unnecessary)
    # keeping all point cloud attributes according to LAS 1.4 point data record format (PDRF) 6
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    select_attributes <- lasR::keep_attributes(c(
      "X", # | 4 bytes | X coordinate (scaled integer)
      "Y", # | 4 bytes | Y coordinate (scaled integer)
      "Z", # | 4 bytes | Z coordinate (scaled integer)
      "Intensity", # | 2 bytes | Return signal strength
      "ReturnNumber", # | 4 bits  | Which return this point represents (1-15)
      "NumberOfReturns", # | 4 bits  | Total returns for this pulse (1-15)
      "Synthetic", # | 1 bit   | Point created other than direct LiDAR acquisition
      "Keypoint", # | 1 bit   | Significant point, should not be withheld in thinning
      "Withheld", # | 1 bit   | Point should be excluded from processing
      "Overlap", # | 1 bit   | Point is in overlap region of two or more swaths
      "ScannerChannel", # | 2 bits  | Channel of the multi-channel system (0-3)
      "ScanDirectionFlag", # | 1 bit   | Direction of scanner mirror (0 = neg, 1 = pos, where positive scan direction is a scan moving from the left side of the in-track direction to the right side and negative the opposite)
      "EdgeOfFlightline", # | 1 bit   | 1 = last point on a scan line
      "Classification", # | 1 byte  | Full ASPRS class code (0-255)
      "UserData", # | 1 byte  | User-defined field
      "ScanAngle", # | 2 bytes | Scaled in 0.006 deg increments (+/-30,000 = +/-180 deg)
      "PointSourceID", # | 2 bytes | File origin (e.g., flight line ID)
      "gpstime" # | 8 bytes | Standard GPS time
    ))

    pipeline <- pipeline + select_attributes

    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # classify noise
    #
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # cascading classification with ivf and multiple voxel sizes performed best in a small benchmark
    # https://gist.github.com/wiesehahn/59fd9c7037213cb058187b805912c5d5
    if (classify_noise) {
      noise_classification <-
        lasR::classify_with_ivf(res = 2, n = 2, class = 7, filter = lasR::drop_noise()) + # catch individual outliers with small voxels
        lasR::classify_with_ivf(res = 5, n = 10, class = 7, filter = lasR::drop_noise()) + # catch small groups of outliers
        lasR::classify_with_ivf(res = 10, n = 40, class = 7, filter = lasR::drop_noise()) # catch larger groups of outliers

      pipeline <- pipeline + noise_classification
    }


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # classify ground
    # if point cloud does not contain any ground points (class 2) classify ground for all points
    # otherwise classify ground among overlap points
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    if (classify_ground) {
      no_groundpoints <- !any(names(summary_original$npoints_per_class) == "2")

      if (no_groundpoints) {
        ground_classification <- lasR::classify_with_ptd(filter = "Classification %out% 7 18")

        pipeline <- pipeline + ground_classification
      } else if (
        # legacy classification and overlap points (20, 22, 23, 25, 26, 27) OR not legacy and overlap points (12)
        (classification_likely_legacy && (any(c(20, 22, 23, 25, 26, 27) %in% names(class_counts_original)))) ||
          (!classification_likely_legacy && (12 %in% names(class_counts_original)))
      ) {
        # we want to apply ground classification on all existing ground points and all overlap points (which are not noise)
        # since there is no option for OR filter (we can only filter for points which are Class 2 AND Overlap) we make use of temporary UserData
        ground_classification <- lasR::classify_with_ptd(filter = c("UserData == 99", "Classification %out% 7 18"))

        pipeline <- pipeline +
          lasR::edit_attribute(filter = c("Overlap == 1"), attribute = "UserData", value = 99) +
          lasR::edit_attribute(filter = c("Classification == 2"), attribute = "UserData", value = 99) +
          ground_classification +
          lasR::edit_attribute(filter = c("UserData == 99"), attribute = "UserData", value = 0)
      }
    }


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # normalize Intensity range
    # intensities are clipped to 0.025-0.975 percentile range and stretched to values of 0-65535
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    if (normalize_intensity) {
      normalize_intensity_range <- function(data) {
        lower_pct <- 0.025
        upper_pct <- 0.975
        min_val <- 0
        max_val <- 2^16 - 1

        i <- data$Intensity
        lower <- stats::quantile(i, probs = lower_pct, na.rm = TRUE)
        upper <- stats::quantile(i, probs = upper_pct, na.rm = TRUE)
        i <- (i - lower) / (upper - lower) * (max_val - min_val) + min_val
        i[i < min_val] <- min_val
        i[i > max_val] <- max_val
        data$Intensity <- as.integer(round(i))
        return(data)
      }

      intensity_range_normalization <- lasR::callback(normalize_intensity_range, expose = "i")
      pipeline <- pipeline + intensity_range_normalization
    }


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # add Height Above Ground
    # this might drop points at the edges (https://github.com/r-lidar/lasR/issues/270)
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # TODO
    # check whether we need HAG in the data. Advantage is we have min/max in summary, disadvantage is we delete edge points.
    # add_hag <- lasR::hag()
    # pipeline <- pipeline + add_hag


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # calculate summaries on processed data
    # summary and metrics per file
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    summarise_processed <- lasR::summarise(
      zwbin = 10, iwbin = 1000,
      metrics = c(
        "t_min", "t_median", "t_max",
        "i_min", "i_mean", "i_median", "i_max", "i_p5", "i_p95", "i_sd",
        "z_min", "z_median", "z_max"
        # ,"HAG_min", "HAG_median", "HAG_max"
      )
    )

    pipeline <- pipeline + summarise_processed

    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # sort points
    # (unnecessary if writing to COPC)
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    sort_points <- lasR::sort_points()
    pipeline <- pipeline + sort_points


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # create overview
    # more detailed overview primarily for human consumption, medium resolution, full spatial extent
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # get CHM with 1 m resolution to use as overview images (1000x1000 px)
    overview_file <- fs::path(dir_overviews, fs::path_ext_set(generated_filename, ".tif"))
    get_overview <- lasR::rasterize(res = 1, operators = c("z_max"), filter = lasR::drop_noise(), ofile = overview_file)
    pipeline <- pipeline + get_overview

    # TIFFs are converted to webp later, this ensures TIFF is cleaned up even if pipeline crashes later
    # (uses delete_with_retry(), never throws, so this safety net can't itself fail the file)
    on.exit(
      {
        delete_with_retry(overview_file)
        delete_with_retry(paste0(overview_file, ".aux.xml"))
      },
      add = TRUE
    )


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # write point cloud to disk
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    pointcloud_tmp <- fs::path_ext_set(pointcloud_file, ".tmp.laz")
    on.exit(try(fs::file_delete(pointcloud_tmp), silent = TRUE), add = TRUE)
    write_pointcloud <- lasR::write_las(ofile = pointcloud_tmp, version = 4, pdrf = 6)
    pipeline <- pipeline + write_pointcloud


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # apply processing pipeline
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    ans <- lasR::exec(pipeline, on = las_in_memory, with = list(progress = FALSE, ncores = 1))


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # create spatial index
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    lasR::exec(lasR::write_lax(embedded = TRUE), on = ans$write_las, with = list(progress = FALSE, ncores = 1))

    # move to final location now that lax is embedded
    fs::file_move(pointcloud_tmp, pointcloud_file)
    created_outputs <- c(created_outputs, pointcloud_file)


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # save summaries to disk
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    save_summary <- function(summary_list, out_file) {
      summary <- lapply(summary_list, function(x) {
        if (is.data.frame(x)) {
          return(x)
        }
        if (is.atomic(x) && !is.null(names(x))) {
          return(as.list(lapply(x, as.integer)))
        }
        if (is.numeric(x)) {
          # counts are whole numbers; area/density/pulse_density (lasR >= 0.22) are not
          if (all(is.na(x) | x == round(x))) {
            return(as.integer(x))
          }
          return(round(x, 2))
        }
        x
      })
      yyjsonr::write_json_file(summary, out_file, pretty = TRUE, auto_unbox = TRUE)
    }

    # Use ORIGINAL filename for original summary
    summary_original_json <- fs::path(dir_summary_original, fs::path_ext_set(original_filename, ".json"))
    summary_original |> save_summary(summary_original_json)

    created_outputs <- c(created_outputs, summary_original_json)

    # Use GENERATED filename for processed summary
    summary_processed <- ans$summary
    summary_processed_json <- fs::path(dir_summary_processed, fs::path_ext_set(generated_filename, ".json"))
    summary_processed |> save_summary(summary_processed_json)

    created_outputs <- c(created_outputs, summary_processed_json)


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # convert overview
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # get imgage statistics
    ds <- methods::new(gdalraster::GDALRaster, overview_file)
    on.exit(try(ds$close(), silent = TRUE), add = TRUE)
    ds$quiet <- TRUE
    mm <- ds$getStatistics(band = 1, approx_ok = FALSE, force = TRUE)
    ds$close()

    # scale image data
    tmp_byte <- "/vsimem/tmp_byte.tif"
    gdalraster::translate(overview_file, tmp_byte, quiet = TRUE, cl_arg = c(
      "-ot", "Byte", "-scale", mm[1], mm[2], "0", "255", "-of", "GTiff"
    ))

    # apply colour table
    ds <- methods::new(gdalraster::GDALRaster, tmp_byte, read_only = FALSE)
    on.exit(try(ds$close(), silent = TRUE), add = TRUE)
    cols <- viridis::viridis(256)
    rgb_mat <- grDevices::col2rgb(cols)
    colortable <- cbind(0:255, t(rgb_mat), 255L)
    ds$setColorTable(band = 1, col_tbl = colortable, palette_interp = "RGB")
    ds$close()

    # convert to webp
    overview_img <- fs::path(dir_overviews, fs::path_ext_set(generated_filename, ".webp"))
    gdalraster::translate(tmp_byte, overview_img, cl_arg = c("-of", "WEBP", "-expand", "rgb"), quiet = TRUE)

    # delete intermediate data
    gdalraster::vsi_unlink(tmp_byte)
    delete_with_retry(overview_file)

    created_outputs <- c(created_outputs, overview_img)


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # save vpc to disk
    # add summary metadata
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    vpc <- resolve_vpc(pointcloud_file, epsg = epsg, out_file = NULL)

    metadata_content <- ans$summary
    # Add metadata if exists
    if (!is.null(metadata_content)) {
      new_props <- list()

      # Point and pulse density (computed by lasR::summarise() on the bounding box area,
      # pulses = first returns)
      if (isTRUE(metadata_content$area > 0)) {
        new_props$`pc:density` <- round(metadata_content$density, 2)
        # pulse density not yet implemented, but as suggested in https://github.com/stac-extensions/pointcloud/issues/18
        new_props$`pc:pulse_density` <- round(metadata_content$pulse_density, 2)
      }

      new_props$date_source <- date_source

      # Statistics array
      stats <- list()

      # Handle metrics as data.frame or list
      if (is.data.frame(metadata_content$metrics)) {
        metrics <- metadata_content$metrics[1, ]
      } else {
        metrics <- metadata_content$metrics[[1]]
      }

      # Z statistics
      stats[[length(stats) + 1]] <- list(
        name = "Z",
        minimum = round(metrics$z_min, 2),
        maximum = round(metrics$z_max, 2),
        mean = round(metrics$z_median, 2)
      )

      # Intensity statistics
      stats[[length(stats) + 1]] <- list(
        name = "Intensity",
        minimum = as.integer(metrics$i_min),
        maximum = as.integer(metrics$i_max),
        mean = round(metrics$i_mean, 2),
        median = as.integer(metrics$i_median),
        stddev = round(metrics$i_sd, 2)
      )

      # GpsTime statistics
      stats[[length(stats) + 1]] <- list(
        name = "GpsTime",
        minimum = as.integer(metrics$t_min),
        maximum = as.integer(metrics$t_max),
        median = as.integer(metrics$t_median)
      )

      # Classification statistics
      class_counts <- metadata_content$npoints_per_class
      class_list <- as.list(as.integer(class_counts))
      names(class_list) <- names(class_counts)

      stats[[length(stats) + 1]] <- list(
        name = "Classification",
        minimum = min(as.integer(names(class_counts))),
        maximum = max(as.integer(names(class_counts))),
        `class-count` = class_list
      )

      # ReturnNumber
      return_counts <- metadata_content$npoints_per_return
      return_list <- as.list(as.integer(return_counts))
      names(return_list) <- names(return_counts)

      stats[[length(stats) + 1]] <- list(
        name = "ReturnNumber",
        minimum = min(as.integer(names(return_counts))),
        maximum = max(as.integer(names(return_counts))),
        `class-count` = return_list
      )

      new_props$`pc:statistics` <- stats

      # Merge with existing properties
      current_props <- vpc$features$properties[[1]]
      vpc$features$properties[[1]] <- c(current_props, new_props)
    }

    # add media typ to pointcloud data (missing by lasR)
    vpc$features$assets[[1]]$data$title <- "Pointcloud"
    vpc$features$assets[[1]]$data$type <- "application/vnd.laz"
    # add processing date
    vpc$features$assets[[1]]$data$created <- file_start
    # add short data description
    vpc$features$assets[[1]]$data$description <- "The pointcloud was processed with [managelidar](https://github.com/nwfva-b4/managelidar)."

    # add overview asset
    vpc$features$assets[[1]]$overview <- list(
      href = path_to_file_uri(overview_img),
      type = "image/webp",
      roles = c("overview"),
      description = "The Overview represents a basic Canopy Height Model with 1m resolution. It was created without information about surrounding data and thus might contain edge artifacts."
    )


    # write VPC to disk
    vpc_file <- fs::path(dir_vpc, fs::path_ext_set(generated_filename, ".vpc"))
    yyjsonr::write_json_file(vpc, vpc_file, pretty = TRUE, auto_unbox = TRUE)

    created_outputs <- c(created_outputs, vpc_file)


    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # cleanup memory
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    rm(las_in_memory)
    gc()

    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # validate outputs and rollback on failure
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    expected_outputs <- list(
      pointcloud = pointcloud_file,
      overview = overview_img,
      vpc = vpc_file,
      summary_in = summary_original_json,
      summary_out = summary_processed_json
    )

    missing_or_empty <- Filter(function(f) {
      !fs::file_exists(f) || fs::file_size(f) == 0
    }, expected_outputs)

    if (length(missing_or_empty) > 0) {
      # rollback is handled by the on.exit() handler above (outputs_validated
      # stays FALSE), so this only needs to report what went wrong
      missing_names <- paste(names(missing_or_empty), collapse = ", ")
      cli::cli_abort(
        "Output validation failed for {basename(lasfile)} \u2014 missing or empty: {missing_names}. All outputs rolled back."
      )
    }

    # signal on.exit to skip rollback
    outputs_validated <- TRUE

    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # Create file log entry
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    status <- if (length(warnings) > 0) "success_with_warnings" else "success"
    file_log <- create_file_log(lasfile, pointcloud_file, status, file_start, warnings)

    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    # print information
    #-------------------------------------------------------------------------------------------------------------------------------------------------#
    n_points_in <- summary_original$npoints
    n_points_out <- summary_processed$npoints

    # Count noise points (class 7 and 18)
    count_noise <- function(npoints_per_class) {
      n <- 0
      if ("7" %in% names(npoints_per_class)) n <- n + npoints_per_class[["7"]]
      if ("18" %in% names(npoints_per_class)) n <- n + npoints_per_class[["18"]]
      n
    }

    n_noise_in <- count_noise(summary_original$npoints_per_class)
    n_noise_out <- count_noise(summary_processed$npoints_per_class)

    # Print information
    if (verbose) {
      message(sprintf("Process %s", basename(lasfile)))
      message(sprintf(
        "  \u25B6 %s (points/noise: %d/%d \u2192 %d/%d)",
        basename(pointcloud_file),
        n_points_in, n_noise_in, n_points_out, n_noise_out
      ))
    }

    # Return both output path and log entry
    return(list(output = pointcloud_file, log = file_log))
  }

  # ------------------------------------------------------------------
  # Setup and apply function
  # ------------------------------------------------------------------
  # use official EPSG definition
  gdalraster::set_config_option("GTIFF_SRS_SOURCE", "EPSG")

  # do not create .aux.xml files
  gdalraster::set_config_option("GDAL_PAM_ENABLED", "NO")

  # Print header
  if (verbose) {
    message(sprintf("Process %d LASfiles", length(files)))
  }

  # apply function
  results <- map_las(files, raw_to_processed_per_file, workers = workers)

  output_paths <- lapply(results, function(x) {
    if (is.list(x) && !is.null(x$output)) x$output else NULL
  })
  file_logs <- lapply(results, function(x) {
    if (is.list(x) && !is.null(x$log)) x$log else NULL
  })


  # Finalize processing log
  processing_end <- Sys.time()
  processing_duration <- as.numeric(difftime(processing_end, processing_start, units = "secs"))

  log_data <- list(
    processing = list(
      function_call = deparse(match.call()),
      package_version = as.character(utils::packageVersion("managelidar")),
      timestamp_start = format(processing_start, "%Y-%m-%dT%H:%M:%S"),
      timestamp_end = format(processing_end, "%Y-%m-%dT%H:%M:%S"),
      duration_seconds = round(processing_duration, 1)
    ),
    system = list(
      r_version = paste(R.version$major, R.version$minor, sep = "."),
      platform = R.version$platform,
      os = Sys.info()["sysname"],
      user = Sys.info()["user"],
      hostname = Sys.info()["nodename"],
      dependencies = list(
        gdalraster = as.character(utils::packageVersion("gdalraster")),
        fs = as.character(utils::packageVersion("fs")),
        lasR = as.character(utils::packageVersion("lasR")),
        mirai = as.character(utils::packageVersion("mirai")),
        sf = as.character(utils::packageVersion("sf"))
      )
    ),
    parameters = c(
      list(
        out_dir = normalizePath(out_dir, winslash = "/", mustWork = FALSE),
        epsg = epsg,
        standard = standard,
        region = region
      ),
      if (standard == "nwfva") list(campaign = campaign, platform = platform, product = product),
      list(
        from_csv = if (!is.null(from_csv)) normalizePath(from_csv, winslash = "/", mustWork = FALSE) else NULL,
        reclassify = reclassify,
        classify_noise = classify_noise,
        classify_ground = classify_ground,
        normalize_intensity = normalize_intensity
      )
    ),
    files = file_logs
  )

  # Remove NULL values from parameters to avoid empty arrays in JSON
  log_data$parameters <- Filter(Negate(is.null), log_data$parameters)

  # Calculate summary statistics
  statuses <- sapply(file_logs, function(x) if (is.null(x)) "failed" else x$status)
  log_data$summary <- list(
    files_total = length(files),
    files_processed = sum(statuses %in% c("success", "success_with_warnings")),
    files_skipped_existing = sum(statuses == "skipped_existing"),
    files_failed = sum(statuses == "failed"),
    files_with_warnings = sum(statuses == "success_with_warnings")
  )

  # Write processing log
  log_filename <- sprintf("processing_log_%s.json", format(processing_start, "%Y-%m-%d_%H-%M-%S"))
  log_file <- fs::path(dir_logfiles, log_filename)
  yyjsonr::write_json_file(log_data, log_file, pretty = TRUE, auto_unbox = TRUE)

  if (verbose) {
    message(sprintf("\nProcessing log written to: %s", log_file))
  }

  # Return vector of output file paths (NULL for failed files)
  return(invisible(output_paths))
}
