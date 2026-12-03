test_that("get_crs() returns a data.frame with a CRS per file", {
  result <- get_crs(sample_las_files())
  expect_s3_class(result, "data.frame")
  expect_equal(nrow(result), length(sample_las_files()))
  expect_true("filename" %in% names(result))
})

test_that("get_lasversion() returns a data.frame with a version per file", {
  result <- get_lasversion(sample_las_files())
  expect_s3_class(result, "data.frame")
  expect_equal(nrow(result), length(sample_las_files()))
  expect_true(all(grepl("^[0-9]+\\.[0-9]+$", result$lasversion)))
})

test_that("get_header() returns one LASheader per file", {
  result <- get_header(sample_las_files())
  expect_type(result, "list")
  expect_length(result, length(sample_las_files()))
})

test_that("get_extrabytes_attributes() returns a data.frame with a list-column", {
  result <- get_extrabytes_attributes(sample_las_files())
  expect_s3_class(result, "data.frame")
  expect_equal(nrow(result), length(sample_las_files()))
  expect_true("extrabytes_attributes" %in% names(result))
})

test_that("get_spatial_extent() returns per-file and combined extents", {
  per_file <- get_spatial_extent(sample_las_files(), per_file = TRUE, verbose = FALSE)
  expect_s3_class(per_file, "data.frame")
  expect_equal(nrow(per_file), length(sample_las_files()))

  combined <- get_spatial_extent(sample_las_files(), per_file = FALSE, verbose = FALSE)
  expect_s3_class(combined, "data.frame")
  expect_equal(nrow(combined), 1)
})

test_that("get_temporal_extent() returns per-file and combined date ranges", {
  per_file <- get_temporal_extent(sample_las_files(), per_file = TRUE, verbose = FALSE)
  expect_s3_class(per_file, "data.frame")
  expect_equal(nrow(per_file), length(sample_las_files()))
})

test_that("get_summary() returns a named list, one element per file", {
  result <- suppressMessages(get_summary(sample_las_files()))
  expect_type(result, "list")
  expect_length(result, length(sample_las_files()))
})

test_that("check_tiling() returns a data.frame flagging tile size/grid validity", {
  result <- check_tiling(sample_las_files(), tolerance = 10)
  expect_s3_class(result, "data.frame")
  expect_equal(nrow(result), length(sample_las_files()))
  expect_true(all(c("size_ok", "grid_ok", "valid") %in% names(result)))
})

test_that("is_classified() detects classified point clouds", {
  result <- is_classified(sample_las_files())
  expect_s3_class(result, "data.frame")
  expect_equal(nrow(result), length(sample_las_files()))
  expect_true(is.logical(result$classified))
})

test_that("is_classified() falls back to the entire file if the sample circle is empty", {
  # remove all points around the tile center so the 10 m sample circle is empty,
  # while the bounding box (and thus the center) stays the same
  f <- sample_las_files()[1]
  h <- lidR::readLASheader(f)
  xc <- (h$`Min X` + h$`Max X`) / 2
  yc <- (h$`Min Y` + h$`Max Y`) / 2
  hole_file <- tempfile(fileext = ".laz")
  invisible(lasR::exec(
    lasR::delete_points(filter = c(
      sprintf("X %%between%% %f %f", xc - 50, xc + 50),
      sprintf("Y %%between%% %f %f", yc - 50, yc + 50)
    )) + lasR::write_las(hole_file),
    on = f
  ))
  sample <- lasR::exec(lasR::reader_circles(xc, yc, 10) + lasR::summarise(), on = hole_file)
  expect_equal(sample$npoints, 0) # precondition: sample is empty

  result <- is_classified(hole_file, add_classes = TRUE)
  expect_equal(result$classified, is_classified(f, sample_based = FALSE)$classified)
  expect_true(length(result$classes[[1]]) > 0)
})

test_that("is_indexed() reports spatial indexing status", {
  result <- is_indexed(sample_las_files())
  expect_s3_class(result, "data.frame")
  expect_equal(nrow(result), length(sample_las_files()))
  expect_true(all(result$indexed)) # bundled sample files ship with .lax
})

test_that("is_multitemporal() detects tiles with multiple acquisitions", {
  result <- is_multitemporal(sample_las_files(), tolerance = 10)
  expect_s3_class(result, "data.frame")
  expect_true(any(result$multitemporal)) # sample data includes one multitemporal tile
})

test_that("match_csv_dates() matches tiles with tolerance and keeps unmatched files", {
  dates <- data.frame(
    filename = c("a.laz", "b.laz", "c.laz", "d.laz"),
    gpstime = FALSE,
    date = as.Date(c("2016-05-01", "2016-05-01", "2016-05-01", "2016-05-01")),
    # a: first point not exactly on the km border (within tolerance)
    # b: first point slightly before the border (within tolerance)
    # c: only acquisition is after the header date
    # d: no acquisition in CSV
    xmin = c(547000.37, 547999.95, 549000, 550000),
    ymin = c(5724003.1, 5724000, 5724000, 5724000)
  )
  acquisitions <- data.frame(
    minx = c(547, 547, 548, 549),
    miny = c(5724, 5724, 5724, 5724),
    date = c("2014-03-01", "2015-04-02", "2015-04-03", "2017-01-01")
  )

  res <- match_csv_dates(dates, acquisitions)
  res <- res[order(res$filename), ]

  expect_equal(nrow(res), 4) # no file dropped
  # a: latest acquisition before header date
  expect_equal(res$date[1], as.Date("2015-04-02"))
  expect_equal(res$date_source[1], "csv")
  # b: snapped to tile 548
  expect_equal(res$date[2], as.Date("2015-04-03"))
  # c and d: header date kept
  expect_equal(res$date[3:4], as.Date(c("2016-05-01", "2016-05-01")))
  expect_equal(res$date_source[3:4], c("header_creation_year", "header_creation_year"))
})
