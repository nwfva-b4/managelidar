#' Map a function over LAS/LAZ/COPC files
#'
#' Internal helper to apply a function to multiple LASfiles, optionally using
#' parallel processing via mirai. Errors in individual files are caught and
#' returned as structured failure entries rather than propagating.
#'
#' @param files Character vector of LAS/LAZ/COPC file paths.
#' @param FUN Function to apply to each file.
#' @param workers Integer or `NULL`. Number of parallel workers.
#'   If `NULL` (default), workers are set to half of available logical cores
#'   when 20 or more files are detected, and sequential processing is used
#'   otherwise. Set to `1` to force sequential processing regardless of file
#'   count. Set to a positive integer to force that number of workers, up to
#'   the number of logical cores (100%). Requesting more than half of
#'   available cores triggers a warning, since each worker loads its own copy
#'   of the point cloud data and may exhaust available RAM.
#'
#' @return A list with one element per file. Failed files return a list with
#'   `output = NULL` and a `log` entry with `status = "failed"`.
#' @keywords internal
map_las <- function(files, FUN, workers = NULL) {
  n <- length(files)
  if (n == 0L) {
    return(list())
  }

  safe_FUN <- function(f) {
    tryCatch(FUN(f), error = function(e) {
      list(
        output = NULL,
        log = list(
          input  = normalizePath(f, winslash = "/", mustWork = FALSE),
          output = NA_character_,
          status = "failed",
          error  = conditionMessage(e)
        )
      )
    })
  }

  if (!is.null(workers) && as.integer(workers) > half_cores()) {
    cli::cli_warn(
      "Requested {as.integer(workers)} workers exceeds the recommended maximum ({half_cores()} = half of {parallel::detectCores(logical = TRUE)} logical cores). Using more workers than this may exhaust available RAM, since each worker loads its own copy of the point cloud data."
    )
  }
  n_workers <- resolve_workers(n, workers)

  if (n_workers > 1L) {
    message("Processing ", n, " LASfiles in parallel (", n_workers, " workers)")
    mirai::daemons(
      n_workers,
      ..args = list(.expr = quote(library(managelidar)))
    )
    on.exit(mirai::daemons(0), add = TRUE)
    res <- mirai::mirai_map(files, safe_FUN)
    return(mirai::collect_mirai(res, c(".progress")))
  }

  lapply(files, safe_FUN)
}

#' Half of the available logical cores
#'
#' Default parallelism of the package (see [map_las()]).
#'
#' @return Integer, at least 1.
#' @keywords internal
half_cores <- function() {
  max(1L, as.integer(floor(parallel::detectCores(logical = TRUE) / 2L)))
}


#' Resolve the number of parallel workers used by map_las()
#'
#' @param n Integer. Number of files.
#' @param workers Integer or `NULL`, see [map_las()].
#'
#' @return Integer number of workers (1 = sequential).
#' @keywords internal
resolve_workers <- function(n, workers = NULL) {
  n_workers <- if (!is.null(workers)) {
    as.integer(workers)
  } else if (n >= 20L) {
    half_cores()
  } else {
    1L
  }
  max(1L, min(n_workers, n, parallel::detectCores(logical = TRUE)))
}
