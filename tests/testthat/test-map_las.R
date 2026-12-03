test_that("resolve_workers() is sequential below 20 files and uses half the cores above", {
  expect_equal(resolve_workers(5), 1L)
  expect_equal(resolve_workers(100), min(half_cores(), 100L))
  # never more workers than files, at least one
  expect_equal(resolve_workers(2, workers = 8), min(2L, parallel::detectCores(logical = TRUE)))
  expect_equal(resolve_workers(5, workers = 0), 1L)
  expect_equal(resolve_workers(5, workers = 1), 1L)
})

test_that("half_cores() is at least 1", {
  expect_true(half_cores() >= 1L)
  expect_true(half_cores() <= parallel::detectCores(logical = TRUE))
})

test_that("map_las() returns failure entries instead of erroring", {
  res <- map_las(c("a", "b"), function(f) if (f == "b") stop("boom") else f, workers = 1)
  expect_equal(res[[1]], "a")
  expect_equal(res[[2]]$log$status, "failed")
  expect_equal(res[[2]]$log$error, "boom")
})
