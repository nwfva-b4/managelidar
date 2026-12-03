test_that("set_names() dry run agrees with check_names() and does not error", {
  # regression guard: set_names() used to call check_names() with positional
  # arguments that no longer matched its signature, silently passing wrong
  # values (e.g. a from_csv path into the region slot) instead of erroring
  result <- expect_no_error(
    suppressMessages(set_names(sample_las_files(), region = "ni", dry_run = TRUE, verbose = TRUE))
  )

  expect_s3_class(result, "data.frame")
  expect_true(all(c("from", "to") %in% names(result)))

  expected <- check_names(sample_las_files(), region = "ni", full.names = TRUE)
  expected <- expected[!expected$correct, ]

  expect_setequal(basename(result$to), basename(expected$name_should))
})

test_that("set_names() dry run works with the NWFVA standard", {
  result <- expect_no_error(
    suppressMessages(set_names(
      sample_las_files(),
      standard = "nwfva", region = "ni", campaign = "solling_sgb4",
      dry_run = TRUE, verbose = TRUE
    ))
  )

  expect_s3_class(result, "data.frame")
  expect_true(all(c("from", "to") %in% names(result)))

  expected <- check_names(sample_las_files(), standard = "nwfva", region = "ni", campaign = "solling_sgb4", full.names = TRUE)
  expected <- expected[!expected$correct, ]

  expect_setequal(basename(result$to), basename(expected$name_should))
})

# copies `files` into a fresh directory under the given names
copy_as <- function(files, names) {
  dir <- tempfile("set_names_")
  dir.create(dir)
  file.copy(files, file.path(dir, names))
  dir
}

test_that("set_names() renames files to the expected names", {
  f <- sample_las_files()[1]
  expected <- check_names(f, region = "ni")$name_should
  dir <- copy_as(f, "wrong_name.laz")

  suppressMessages(set_names(dir, region = "ni"))

  expect_equal(list.files(dir, pattern = "\\.laz$"), expected)
})

test_that("set_names() aborts without renaming if two files map to the same name", {
  # two copies of the same tile resolve to the same expected name
  f <- sample_las_files()[1]
  dir <- copy_as(c(f, f), c("copy_a.laz", "copy_b.laz"))

  expect_error(suppressMessages(set_names(dir, region = "ni")), "same name")
  # also detected in a dry run
  expect_error(suppressMessages(set_names(dir, region = "ni", dry_run = TRUE)), "same name")
  expect_setequal(list.files(dir, pattern = "\\.laz$"), c("copy_a.laz", "copy_b.laz"))
})

test_that("set_names() aborts without renaming if the target file already exists", {
  # a correctly named file plus a wrongly named copy of it
  f <- sample_las_files()[1]
  expected <- check_names(f, region = "ni")$name_should
  dir <- copy_as(c(f, f), c(expected, "copy.laz"))

  expect_error(suppressMessages(set_names(dir, region = "ni")), "already exist")
  expect_setequal(list.files(dir, pattern = "\\.laz$"), c(expected, "copy.laz"))
})
