test_that("check_names() works with an explicit region (no network dependency)", {
  result <- check_names(sample_las_files(), region = "ni", full.names = TRUE)

  expect_s3_class(result, "data.frame")
  expect_true(all(c("name_is", "name_should", "correct") %in% names(result)))
  expect_equal(nrow(result), length(sample_las_files()))
})

test_that("check_names() auto-detects the region from bundled state boundaries", {
  # no network needed: boundaries ship with the package (inst/extdata)
  result <- check_names(sample_las_files())
  expect_true(all(grepl("_ni_", result$name_should)))
})

test_that("detect_region() assigns state codes and 'de' outside Germany", {
  ext <- data.frame(
    # Hannover (ni), Munich (by), Sylt (sh), outside Germany
    xmin = c(549000, 690000, 470000, 300000),
    xmax = c(550000, 691000, 471000, 301000),
    ymin = c(5803000, 5334000, 6080000, 5000000),
    ymax = c(5804000, 5335000, 6081000, 5001000)
  )
  expect_equal(detect_region(ext[1:3, ], 25832), c("ni", "by", "sh"))
  expect_equal(detect_region(ext[4, ], 25832), "de")

  # other CRS, incl. zone-prefixed eastings (EPSG:4647)
  berlin <- data.frame(xmin = 391000, xmax = 392000, ymin = 5820000, ymax = 5821000)
  expect_equal(detect_region(berlin, 25833), "be")
  hannover_4647 <- transform(ext[1, ], xmin = xmin + 32e6, xmax = xmax + 32e6)
  expect_equal(detect_region(hannover_4647, 4647), "ni")
})

test_that("check_names() works with the NWFVA standard (no network dependency)", {
  adv <- check_names(sample_las_files(), region = "ni")
  nwfva <- check_names(sample_las_files(), standard = "nwfva", region = "ni", campaign = "solling_sgb4")

  expect_s3_class(nwfva, "data.frame")
  expect_equal(nrow(nwfva), length(sample_las_files()))

  # cross-check the NWFVA filename against AdV's own already-verified
  # zone/minx/miny/tilesize/region/year tokens, rather than hardcoding
  # sample-data-specific coordinates
  parts <- strsplit(fs::path_ext_remove(adv$name_should), "_")
  expected <- vapply(parts, function(p) {
    sprintf(
      "ni_als_%s_solling_sgb4_punktwolke_%d_%d.laz",
      p[7], as.integer(p[3]) * 1000L, as.integer(p[4]) * 1000L
    )
  }, character(1))

  expect_equal(basename(nwfva$name_should), expected)
})

test_that("check_names() errors if standard = 'nwfva' and campaign is missing", {
  expect_error(
    check_names(sample_las_files(), standard = "nwfva", region = "ni"),
    "campaign"
  )
})
