processed_vpcs <- function() {
  out_dir <- tempfile("is_classified_")
  dir.create(out_dir)
  suppressMessages(suppressWarnings(raw_to_processed(
    sample_las_files()[1:2],
    out_dir = out_dir, log_dir = out_dir, region = "ni",
    classify_noise = FALSE, classify_ground = FALSE,
    verbose = FALSE, workers = 1
  )))
  fs::dir_ls(file.path(out_dir, "metadata"), glob = "*.vpc")
}

test_that("is_classified() uses class counts from processed VPCs without reading points", {
  vpcs <- processed_vpcs()

  expected <- suppressMessages(is_classified(vpcs, sample_based = FALSE, from_vpc = FALSE, add_classes = TRUE))

  # reading any file would go through map_las()
  local_mocked_bindings(map_las = function(...) stop("files were read"))
  from_vpc <- is_classified(vpcs, add_classes = TRUE)
  expect_equal(from_vpc, expected)

  # also for a merged VPC object
  merged <- suppressMessages(merge_vpcs(vpcs))
  expect_equal(is_classified(merged, add_classes = TRUE), expected)
})

test_that("is_classified() reads files that have no VPC statistics", {
  vpcs <- processed_vpcs()
  raw <- sample_las_files()[3]

  res <- suppressMessages(is_classified(c(as.character(vpcs), raw)))
  expect_equal(nrow(res), 3)
  expect_equal(res$file[3], basename(raw))
  expect_false(is.na(res$classified[3]))
})

test_that("vpc_class_counts() reads list and data.frame statistics", {
  stats <- pc_statistics(list(
    metrics = list(list(z_min = 1)),
    npoints_per_class = list(`0` = 5L, `2` = 3L)
  ))
  vpc <- list(
    type = "FeatureCollection",
    features = list(
      list(
        type = "Feature",
        properties = list(`pc:statistics` = stats),
        assets = list(data = list(href = "a.laz"))
      )
    )
  )
  vpc$features <- yyjsonr::read_json_str(yyjsonr::write_json_str(vpc, auto_unbox = TRUE))$features
  counts <- vpc_class_counts(vpc)
  expect_length(counts, 1)
  expect_equal(unname(counts[[1]]), c(5L, 3L))
  expect_equal(names(counts[[1]]), c("0", "2"))
})
