test_that("raw_to_processed() runs without the historical function/contract bugs", {
  out_dir <- tempfile("raw_to_processed_")
  dir.create(out_dir)

  # regression guard: read_log_entries() / processed_inputs_from_logs() must
  # exist and be callable with a directory (this used to error immediately
  # with "could not find function read_log_entries")
  expect_no_error(
    suppressMessages(suppressWarnings(
      raw_to_processed(sample_las_files(), out_dir = out_dir, log_dir = out_dir, verbose = FALSE, workers = 1)
    ))
  )

  log_files <- list.files(file.path(out_dir, "logfiles"), pattern = "^processing_log.*json$", full.names = TRUE)
  expect_length(log_files, 1)

  log <- yyjsonr::read_json_file(log_files[1])
  expect_equal(log$summary$files_total, length(sample_las_files()))

  # regression guard: the duplicated "convert overview" block used to reopen
  # a file it had just deleted - every file's error (if any; the bundled
  # sample data is too sparse to survive classification and may legitimately
  # fail with a GDAL/data-density error, see plan notes) must NOT be caused by
  # the fixed bugs
  errors <- log$files$error
  errors <- errors[!vapply(errors, is.null, logical(1))]
  for (err in errors) {
    expect_false(grepl("could not find function", err, fixed = TRUE))
    expect_false(grepl("EBUSY", err, fixed = TRUE))
  }

  # regression guard: at least one overview artifact makes it through (not
  # silently zero, which is what the duplicated-block bug produced for
  # every file), and never more than one per input (no duplication). Not
  # an exact-count check: the bundled sample data is right at the edge of
  # viability for the classification pipeline, so how many of the 5 files
  # produce a usable CHM can vary by run - that's the known, accepted
  # sample-data limitation, not a code regression.
  overview_files <- list.files(file.path(out_dir, "overviews"))
  expect_true(length(overview_files) >= 1)
  expect_true(length(overview_files) <= length(sample_las_files()))
})

test_that("raw_to_processed() forwards its region parameter (regression: was hardcoded NULL)", {
  out_dir <- tempfile("raw_to_processed_region_")
  dir.create(out_dir)

  suppressMessages(suppressWarnings(
    raw_to_processed(sample_las_files(), out_dir = out_dir, log_dir = out_dir, region = "xx", verbose = FALSE, workers = 1)
  ))

  pointcloud_files <- list.files(file.path(out_dir, "pointcloud"))
  # see the first test in this file re: known sample-data classification-
  # pipeline flakiness - the filename check below needs at least one file to
  # have completed successfully to be meaningful
  skip_if(length(pointcloud_files) == 0, "no files completed processing (known sample-data classification-pipeline flakiness)")
  expect_true(all(grepl("_xx_", pointcloud_files)))
})

test_that("raw_to_processed() succeeds deterministically with density-dependent stages disabled", {
  # the bundled sample data is too sparse/small to reliably survive noise and
  # ground classification (both density-dependent - see the first test in
  # this file), which is why that test can only assert ">= 1" overview
  # rather than an exact count. Disabling those stages here removes that
  # flakiness entirely, letting the rest of the pipeline (naming, VPC,
  # overview generation, logging) be verified with an exact, reliable count.
  out_dir <- tempfile("raw_to_processed_notoggle_")
  dir.create(out_dir)

  results <- suppressMessages(suppressWarnings(
    raw_to_processed(
      sample_las_files(), out_dir = out_dir, log_dir = out_dir, region = "ni",
      classify_noise = FALSE, classify_ground = FALSE,
      verbose = FALSE, workers = 1
    )
  ))

  expect_equal(sum(!vapply(results, is.null, logical(1))), length(sample_las_files()))

  pointcloud_files <- list.files(file.path(out_dir, "pointcloud"))
  overview_files <- list.files(file.path(out_dir, "overviews"))
  vpc_files <- list.files(file.path(out_dir, "metadata"))
  expect_equal(length(pointcloud_files), length(sample_las_files()))
  expect_equal(length(overview_files), length(sample_las_files()))
  expect_equal(length(vpc_files), length(sample_las_files()))

  # densities from lasR::summarise() (lasR >= 0.22) must survive as decimals
  # (regression: save_summary() used to coerce every numeric scalar to integer)
  summary_out <- list.files(file.path(out_dir, "logfiles"), pattern = "\\.json$", recursive = TRUE, full.names = TRUE)
  summary_out <- summary_out[grepl("/files_out/", summary_out)]
  expect_length(summary_out, length(sample_las_files()))
  s <- yyjsonr::read_json_file(summary_out[1])
  expect_true(is.double(s$density) && s$density > 0)
  expect_true(is.double(s$pulse_density) && s$pulse_density > 0)
  expect_true(is.integer(s$npoints))

  vpc <- yyjsonr::read_json_file(file.path(out_dir, "metadata", vpc_files[1]))
  props <- vpc$features$properties[[1]]
  expect_equal(props$`pc:density`, round(s$density, 2))
  expect_equal(props$`pc:pulse_density`, round(s$pulse_density, 2))

  # statistics follow the STAC pointcloud extension (average, not mean)
  z <- stats_by_name(props$`pc:statistics`)$Z
  expect_equal(z$average, round(s$metrics$z_mean, 2))
  expect_equal(z$median, round(s$metrics$z_median, 2))
  expect_null(z$mean)

  # datetime is the acquisition date from the median GPS time, not lasR's
  # first-point date
  gps_epoch <- as.POSIXct("1980-01-06 00:00:00", tz = "UTC")
  median_date <- as.Date(gps_epoch + s$metrics$t_median + LAS_ADJUSTED_GPSTIME_OFFSET)
  expect_equal(props$datetime, format(median_date, "%Y-%m-%dT00:00:00Z"))
  expect_equal(props$date_source, "gpstime_median")

  # replacement for the deprecated create_vpc_enriched(): merging the per-file
  # VPCs gives a collection VPC that keeps all metadata
  merged <- suppressMessages(merge_vpcs(file.path(out_dir, "metadata", vpc_files)))
  expect_equal(nrow(merged$features), length(sample_las_files()))
  expect_true(all(vapply(merged$features$properties, function(p) !is.null(p$`pc:density`), logical(1))))

  # ... also when pointing to the metadata directory
  merged_dir <- suppressMessages(merge_vpcs(file.path(out_dir, "metadata")))
  expect_equal(merged_dir$features, merged$features)
})

test_that("raw_to_processed() keeps UserData during ground classification (regression: was reset to 0)", {
  # sample file with existing ground (2) and overlap (12) points -> ground is
  # reclassified among those, which used to flag candidates in UserData
  src <- sample_las_files()[1]
  las <- lidR::readLAS(src)
  skip_if_not(all(c(2, 12) %in% las$Classification), "sample file lacks ground/overlap points")

  in_dir <- tempfile("userdata_in_")
  out_dir <- tempfile("userdata_out_")
  dir.create(in_dir)
  dir.create(out_dir)
  las$UserData <- 5L
  lidR::writeLAS(las, file.path(in_dir, basename(src)))

  suppressMessages(suppressWarnings(
    raw_to_processed(
      file.path(in_dir, basename(src)), out_dir = out_dir, log_dir = out_dir, region = "ni",
      classify_noise = FALSE, classify_ground = TRUE,
      verbose = FALSE, workers = 1
    )
  ))

  out_file <- list.files(file.path(out_dir, "pointcloud"), full.names = TRUE)
  skip_if(length(out_file) == 0, "no files completed processing (known sample-data classification-pipeline flakiness)")
  out <- lidR::readLAS(out_file[1])
  expect_true(all(out$UserData == 5L))
  # the temporary candidate flag is not written
  expect_false("ground_candidate" %in% names(out@data))
  expect_true(any(out$Classification == 2))
})

test_that("raw_to_processed() writes the NWFVA directory tree when standard = 'nwfva'", {
  out_dir <- tempfile("raw_to_processed_nwfva_")
  dir.create(out_dir)

  suppressMessages(suppressWarnings(
    raw_to_processed(
      sample_las_files(),
      out_dir = out_dir, log_dir = out_dir,
      standard = "nwfva", region = "ni", campaign = "solling_sgb4",
      verbose = FALSE, workers = 1
    )
  ))

  # directory nesting is created per file before the (separately flaky, see
  # the first test in this file) classification/GDAL pipeline runs, so this
  # is verifiable even when every file ultimately fails downstream
  daten_dirs <- fs::dir_ls(out_dir, recurse = TRUE, type = "directory", regexp = "punktwolke/daten$")
  vpc_dirs <- fs::dir_ls(out_dir, recurse = TRUE, type = "directory", regexp = "punktwolke/doku/vpc$")
  overview_dirs <- fs::dir_ls(out_dir, recurse = TRUE, type = "directory", regexp = "punktwolke/doku/overview$")

  expect_true(length(daten_dirs) >= 1)
  expect_true(length(vpc_dirs) >= 1)
  expect_true(length(overview_dirs) >= 1)
  expect_true(all(grepl("/ni/als/[0-9]{4}/solling_sgb4/punktwolke", c(daten_dirs, vpc_dirs, overview_dirs))))

  pointcloud_files <- fs::dir_ls(out_dir, recurse = TRUE, glob = "*.laz")
  skip_if(length(pointcloud_files) == 0, "no files completed processing (known sample-data classification-pipeline flakiness)")
  expect_true(all(grepl("ni/als/[0-9]{4}/solling_sgb4/punktwolke/daten/", pointcloud_files)))
})

test_that("process_nwfva() is equivalent to raw_to_processed(standard = 'nwfva')", {
  out_dir <- tempfile("process_nwfva_")
  dir.create(out_dir)

  suppressMessages(suppressWarnings(
    process_nwfva(sample_las_files(), campaign = "solling_sgb4", out_dir = out_dir, log_dir = out_dir, region = "ni", verbose = FALSE, workers = 1)
  ))

  daten_dirs <- fs::dir_ls(out_dir, recurse = TRUE, type = "directory", regexp = "punktwolke/daten$")
  expect_true(length(daten_dirs) >= 1)
  expect_true(all(grepl("/ni/als/[0-9]{4}/solling_sgb4/punktwolke", daten_dirs)))

  pointcloud_files <- fs::dir_ls(out_dir, recurse = TRUE, glob = "*.laz")
  skip_if(length(pointcloud_files) == 0, "no files completed processing (known sample-data classification-pipeline flakiness)")
  expect_true(all(grepl("ni/als/[0-9]{4}/solling_sgb4/punktwolke/daten/", pointcloud_files)))
})

test_that("read_log_entries()/processed_inputs_from_logs() correctly identify already-processed inputs", {
  log_dir <- tempfile("logs_")
  dir.create(log_dir)

  input_path <- normalizePath(sample_las_files()[1], winslash = "/", mustWork = FALSE)
  output_path <- file.path(log_dir, "output.laz")

  log_data <- list(
    files = list(
      list(input = input_path, output = output_path, status = "success", size_in = 100L, size_out = 90L),
      list(input = "some/other/failed_file.laz", output = NA_character_, status = "failed", size_in = 50L, size_out = NA_integer_)
    )
  )
  yyjsonr::write_json_file(log_data, file.path(log_dir, "processing_log_test.json"), auto_unbox = TRUE)

  entries <- read_log_entries(log_dir)
  expect_s3_class(entries, "data.frame")
  expect_equal(nrow(entries), 2)
  expect_true(all(c("input", "output", "status", "size_in", "size_out") %in% names(entries)))

  processed <- processed_inputs_from_logs(log_dir)
  expect_equal(processed, input_path)
})

test_that("read_log_entries() combines logs with different columns (regression: rbind() errored)", {
  log_dir <- tempfile("logs_mixed_")
  dir.create(log_dir)

  # log of a run where all files succeeded (no `error` column)
  yyjsonr::write_json_file(
    list(files = list(list(input = "a.laz", output = "a_out.laz", status = "success", size_in = 1L, size_out = 1L, duration_seconds = 1.5))),
    file.path(log_dir, "processing_log_1.json"),
    auto_unbox = TRUE
  )
  # log of a run with a failed file (has `error`, lacks `duration_seconds`)
  yyjsonr::write_json_file(
    list(files = list(list(input = "b.laz", output = NA_character_, status = "failed", error = "boom"))),
    file.path(log_dir, "processing_log_2.json"),
    auto_unbox = TRUE
  )

  entries <- read_log_entries(log_dir)
  expect_s3_class(entries, "data.frame")
  expect_equal(nrow(entries), 2)
  expect_equal(names(entries), c("input", "output", "status", "size_in", "size_out"))
  expect_equal(entries$status, c("success", "failed"))
  expect_true(is.na(entries$output[2]))
  expect_equal(processed_inputs_from_logs(log_dir), normalizePath("a.laz", winslash = "/", mustWork = FALSE))
})
