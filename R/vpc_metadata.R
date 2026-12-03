#' Build `pc:statistics` from a lasR summary
#'
#' Converts the output of [lasR::summarise()] (as returned by [lasR::exec()],
#' or read back from a JSON summary) into the `pc:statistics` array of the
#' [STAC pointcloud extension](https://github.com/stac-extensions/pointcloud).
#' Used by [raw_to_processed()] and [create_vpc_enriched()], so both write
#' identical statistics.
#'
#' Keys follow the extension (`name`, `minimum`, `maximum`, `average`,
#' `stddev`); `median` and `class-count` are additional keys. Statistics whose
#' metrics are missing from the summary are omitted (e.g. `average` for `Z` in
#' summaries computed without `z_mean`).
#'
#' @param summary List. Summary with `metrics` (from `summarise(metrics = ...)`,
#'   using `z_*`, `i_*` and `t_*` metrics), `npoints_per_class` and
#'   `npoints_per_return`.
#'
#' @return A list of statistics blocks, one per attribute.
#' @keywords internal
pc_statistics <- function(summary) {
  metrics <- summary$metrics
  metrics <- if (is.data.frame(metrics)) as.list(metrics[1, , drop = FALSE]) else metrics[[1]]

  num <- function(x, digits = 2) if (length(x) == 0 || is.na(x)) NULL else round(as.numeric(x), digits)
  int <- function(x) if (length(x) == 0 || is.na(x)) NULL else as.integer(round(as.numeric(x)))
  compact <- function(x) Filter(Negate(is.null), x)

  counts <- function(x) {
    x <- unlist(x)
    out <- as.list(as.integer(x))
    names(out) <- names(x)
    out
  }
  count_stats <- function(name, x) {
    if (length(x) == 0) {
      return(NULL)
    }
    codes <- as.integer(names(unlist(x)))
    list(name = name, minimum = min(codes), maximum = max(codes), `class-count` = counts(x))
  }

  stats <- list(
    compact(list(
      name = "Z",
      minimum = num(metrics$z_min),
      maximum = num(metrics$z_max),
      average = num(metrics$z_mean),
      median = num(metrics$z_median)
    )),
    compact(list(
      name = "Intensity",
      minimum = int(metrics$i_min),
      maximum = int(metrics$i_max),
      average = num(metrics$i_mean),
      median = int(metrics$i_median),
      stddev = num(metrics$i_sd)
    )),
    compact(list(
      name = "GpsTime",
      minimum = num(metrics$t_min),
      maximum = num(metrics$t_max),
      median = num(metrics$t_median)
    )),
    count_stats("Classification", summary$npoints_per_class),
    count_stats("ReturnNumber", summary$npoints_per_return)
  )

  # drop blocks without any statistic (only `name` left) or without data
  Filter(function(s) !is.null(s) && length(s) > 1, stats)
}


#' Class counts per file from the `pc:statistics` of VPCs
#'
#' Reads the `Classification` class counts written by [raw_to_processed()]
#' (see [pc_statistics()]) from VPCs given as input. LAS files and
#' directories in `path` are ignored, since VPCs built on the fly carry no
#' statistics.
#'
#' @param path Input as accepted by [resolve_las_paths()].
#'
#' @return Named list (normalized file paths) of named integer vectors of
#'   point counts per class. Files without class counts are omitted.
#' @keywords internal
vpc_class_counts <- function(path) {
  if (is_vpc_object(path)) path <- list(path)
  vpc_inputs <- Filter(function(x) {
    is_vpc_object(x) || (is.character(x) && length(x) == 1 && tolower(fs::path_ext(x)) == "vpc")
  }, as.list(path))
  if (length(vpc_inputs) == 0) {
    return(list())
  }

  vpc <- suppressMessages(resolve_vpc(vpc_inputs))
  if (is.null(vpc) || NROW(vpc$features) == 0) {
    return(list())
  }

  class_count <- function(stats) {
    cc <- if (is.data.frame(stats)) {
      i <- match("Classification", stats$name)
      if (is.na(i) || is.null(stats$`class-count`)) NULL else stats$`class-count`[[i]]
    } else {
      block <- Filter(function(s) identical(s$name, "Classification"), stats)
      if (length(block) == 0) NULL else block[[1]]$`class-count`
    }
    if (length(cc) == 0) {
      return(NULL)
    }
    cc <- unlist(cc)
    stats::setNames(as.integer(cc), names(cc))
  }

  hrefs <- vapply(vpc$features$assets, function(x) x$data$href %||% NA_character_, character(1))
  counts <- lapply(vpc$features$properties, function(p) class_count(p$`pc:statistics`))
  names(counts) <- normalizePath(hrefs, winslash = "/", mustWork = FALSE)
  Filter(Negate(is.null), counts)
}
