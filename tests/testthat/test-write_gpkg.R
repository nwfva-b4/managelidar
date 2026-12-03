test_that("write_gpkg() accepts a character vector of metrics", {
  # regression guard: `if (metrics == TRUE)` used to error with "the
  # condition has length > 1" whenever metrics was the documented
  # character-vector form instead of TRUE/NULL
  out_file <- tempfile(fileext = ".gpkg")

  result <- expect_no_error(
    suppressMessages(write_gpkg(sample_las_files(), out_file = out_file, metrics = c("z_min", "z_max")))
  )

  expect_s3_class(result, "sf")
  expect_true(all(c("z_min", "z_max") %in% names(result)))
})

test_that("write_gpkg() keeps files whose metrics fail (regression: one bad file failed the export)", {
  d <- tempfile("gpkg_bad_")
  dir.create(d)
  file.copy(sample_las_files()[1:2], d)
  files <- list.files(d, full.names = TRUE)
  # VPC is built from intact files, then the point data of one is truncated
  # (header stays valid, reading points fails)
  vpc <- exec_write_vpc(files)
  truncate_laz <- function(f) {
    raw <- readBin(f, "raw", file.size(f))
    writeBin(raw[seq_len(length(raw) %/% 3)], f)
  }
  truncate_laz(files[2])

  suppressMessages(expect_warning(
    result <- write_gpkg(vpc, out_file = tempfile(fileext = ".gpkg"), metrics = c("z_min", "z_max")),
    "could not be computed for 1 file"
  ))
  expect_equal(nrow(result), 2)
  ok <- result$id == tools::file_path_sans_ext(basename(files[1]))
  expect_false(is.na(result$z_max[ok]))
  expect_true(is.na(result$z_max[!ok]))

  # all files failing still writes the footprints
  truncate_laz(files[1])
  result <- suppressMessages(suppressWarnings(
    write_gpkg(vpc, out_file = tempfile(fileext = ".gpkg"), metrics = TRUE)
  ))
  expect_equal(nrow(result), 2)
})
