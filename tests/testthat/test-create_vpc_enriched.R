test_that("create_vpc_enriched() is deprecated", {
  f <- sample_las_files()[1]
  expect_warning(
    suppressMessages(create_vpc_enriched(f, outlines = FALSE, metadata = tempdir())),
    class = "lifecycle_warning_deprecated"
  )
})

# the remaining tests cover the (deprecated) function's behavior; the
# deprecation warning itself is tested above
quiet_deprecated <- function(expr) {
  withCallingHandlers(expr, lifecycle_warning_deprecated = function(w) invokeRestart("muffleWarning"))
}

test_that("create_vpc_enriched() detects an empty VPC via nrow(), not length()", {
  # regression guard: `length(vpc$features) == 0` checked column count (a
  # data.frame always has several columns) instead of row count, so this
  # guard never fired for a genuinely empty VPC. Passed as an in-memory VPC
  # object (not round-tripped through JSON): yyjsonr::write_json_file()
  # segfaults on a zero-row data.frame, an unrelated upstream issue.
  empty_vpc <- list(
    type = "FeatureCollection",
    features = data.frame(id = character(0), stringsAsFactors = FALSE)
  )

  expect_warning(
    result <- quiet_deprecated(create_vpc_enriched(empty_vpc)),
    "No valid VPC features found"
  )
  expect_null(result)
})

test_that("pc_statistics() builds STAC pointcloud statistics from a lasR summary", {
  summary <- lasR::exec(
    lasR::summarise(metrics = c("z_min", "z_mean", "z_median", "z_max", "i_min", "i_mean", "i_median", "i_max", "i_sd", "t_min", "t_median", "t_max")),
    on = sample_las_files()[1]
  )
  pc_stats <- pc_statistics(summary)
  by_name <- stats_by_name(pc_stats)

  expect_equal(names(by_name), c("Z", "Intensity", "GpsTime", "Classification", "ReturnNumber"))
  # regression: Z `mean` used to hold the median
  expect_equal(by_name$Z$average, round(summary$metrics$z_mean, 2))
  expect_equal(by_name$Z$median, round(summary$metrics$z_median, 2))
  expect_null(by_name$Z$mean)
  expect_equal(by_name$Intensity$average, round(summary$metrics$i_mean, 2))
  expect_equal(sum(unlist(by_name$Classification$`class-count`)), summary$npoints)
})

test_that("pc_statistics() omits statistics whose metrics are missing", {
  summary <- lasR::exec(lasR::summarise(metrics = c("z_min", "z_median", "z_max")), on = sample_las_files()[1])
  by_name <- stats_by_name(pc_statistics(summary))

  expect_null(by_name$Z$average) # no z_mean computed
  expect_null(by_name$Intensity) # no intensity metrics at all
  expect_false(is.null(by_name$Classification))
})

test_that("create_vpc_enriched() writes the same density and statistics keys as raw_to_processed()", {
  dir <- tempfile("enriched_")
  dir.create(dir)
  f <- sample_las_files()[1]
  get_summary(f, out_dir = dir, zwbin = 0, iwbin = 0)

  vpc <- suppressMessages(quiet_deprecated(create_vpc_enriched(f, outlines = FALSE, metadata = dir)))
  props <- vpc$features$properties[[1]]

  expect_true(all(c("pc:density", "pc:pulse_density", "pc:statistics") %in% names(props)))
  expect_null(props$pointdensity)
  expect_equal(names(stats_by_name(props$`pc:statistics`)), c("Z", "Intensity", "GpsTime", "Classification", "ReturnNumber"))
  expect_false(is.null(stats_by_name(props$`pc:statistics`)$Z$average))
})
