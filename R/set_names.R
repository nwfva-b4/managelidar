#' Set LASfile names according to a naming standard
#'
#' `set_names()` renames LAS/LAZ/COPC files to match either the
#' [ADV naming standard](https://www.adv-online.de/AdV-Produkte/Standards-und-Produktblaetter/Standards-der-Geotopographie/binarywriterservlet?imgUid=6b510f6e-a708-d081-505a-20954cd298e1&uBasVariant=11111111-1111-1111-1111-111111111111)
#' or the NWFVA naming standard. See [check_names()] for the exact filename
#' schemas.
#'
#' @inheritParams check_names
#' @param dry_run Logical. If `TRUE`, only preview renaming without modifying files (default `FALSE`).
#' @param verbose Logical. Print messages and a preview of renaming (default `FALSE`).
#'
#' @return Invisibly returns a `data.frame` with columns `from` and `to` showing original and new filenames.
#'
#' @details
#' To prevent data loss, `set_names()` aborts without renaming any file
#' (also in a dry run) if two files would get the same name (e.g. two
#' acquisitions of the same tile in the same reference year), or if a target
#' file already exists.
#'
#' @examples
#' f <- system.file("extdata", package = "managelidar")
#' set_names(f, verbose = TRUE, dry_run = TRUE)
#'
#' set_names(f,
#'   standard = "nwfva", region = "ni", campaign = "solling_sgb4",
#'   dry_run = TRUE, verbose = TRUE
#' )
#'
#' @export
set_names <- function(path, standard = c("adv", "nwfva"), region = NULL, from_csv = NULL,
                       epsg = 25832L, product = NULL, copc = FALSE, campaign = NULL,
                       platform = "als", dry_run = FALSE, verbose = FALSE) {
  standard <- match.arg(standard)

  # ------------------------------------------------------------------
  # Check filenames
  # ------------------------------------------------------------------
  df <- check_names(path,
    standard = standard, region = region, from_csv = from_csv, epsg = epsg,
    product = product, copc = copc, campaign = campaign, platform = platform,
    full.names = TRUE
  )
  if (is.null(df)) {
    return(invisible(NULL))
  }
  df <- subset(df, correct == FALSE)

  # rename columns for clarity
  df <- df |>
    dplyr::rename(from = name_is, to = name_should) |>
    dplyr::select(from, to)

  if (nrow(df) == 0L) {
    if (verbose) message("All filenames already match the expected naming convention.")
    return(invisible(df))
  }

  # ------------------------------------------------------------------
  # Print basenames only
  # ------------------------------------------------------------------
  if (verbose) {
    message("Files to be renamed (from \u2192 to):")
    print(data.frame(
      from = basename(df$from),
      to = basename(df$to),
      stringsAsFactors = FALSE
    ), row.names = FALSE)
  }

  # ------------------------------------------------------------------
  # Check for name conflicts (would overwrite and lose data)
  # ------------------------------------------------------------------
  # e.g. two acquisitions of the same tile in the same reference year
  # resolve to the same name. Checked before renaming anything (also for
  # dry runs), so either all files are renamed or none.
  norm <- function(p) as.character(fs::path_norm(fs::path_abs(p)))
  to_norm <- norm(df$to)

  duplicated_to <- unique(to_norm[duplicated(to_norm)])
  if (length(duplicated_to) > 0) {
    cli::cli_abort(c(
      "Multiple files would be renamed to the same name. No files were renamed.",
      stats::setNames(basename(duplicated_to), rep("x", length(duplicated_to)))
    ))
  }

  # a target may exist only if it is itself one of the files being renamed
  # (renaming chains are handled safely by the two-step rename below)
  existing_to <- to_norm[fs::file_exists(to_norm) & !to_norm %in% norm(df$from)]
  if (length(existing_to) > 0) {
    cli::cli_abort(c(
      "Target file(s) already exist. No files were renamed.",
      stats::setNames(basename(existing_to), rep("x", length(existing_to)))
    ))
  }

  # ------------------------------------------------------------------
  # Dry run check
  # ------------------------------------------------------------------
  if (dry_run) {
    if (verbose) message("Dry run enabled: no files were renamed.")
    return(invisible(df))
  }

  # ------------------------------------------------------------------
  # Perform actual renaming
  # ------------------------------------------------------------------
  # two steps (from -> temporary -> to), so a target that is itself renamed
  # (e.g. A -> B and B -> C) is moved out of the way before it is reused
  tmp <- paste0(df$from, ".renaming")
  moved <- file.rename(from = df$from, to = tmp)
  success <- moved
  success[moved] <- file.rename(from = tmp[moved], to = df$to[moved])
  # restore files whose second step failed
  failed_second <- moved & !success
  if (any(failed_second)) {
    file.rename(from = tmp[failed_second], to = df$from[failed_second])
  }
  if (!all(success)) {
    cli::cli_warn("Some files could not be renamed. Check permissions or file paths.")
  }

  message("Renaming complete: ", sum(success), " of ", nrow(df), " file(s) successfully renamed.")

  invisible(df)
}
