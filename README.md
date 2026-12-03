managelidar
================

<!-- README.md is generated from README.Rmd. Please edit that file -->

# managelidar <img src="man/figures/logo.png" align="right" width = "20%"/>

<!-- badges: start -->

<!-- badges: end -->

`{managelidar}` is a LiDAR catalog processing engine for R that builds
on top of {[lasR](https://github.com/r-lidar/lasR)}. While lasR
efficiently handles individual LASfile processing and basic handling of
Virtual Point Clouds (VPC), managelidar adds catalog-level capabilities,
enabling fast metadata operations across entire collections without
reading point cloud data. Although most functions can be used on any
LASdata it was designed primarily to work with data from Germany
according to [AdV
Standard](https://www.adv-online.de/AdV-Produkte/Standards-und-Produktblaetter/Standards-der-Geotopographie/1593R3%20PQS%203D-Messdaten560c.pdf?imgUid=f663acb8-b78b-6919-fb68-66101ffcef97&uBasVariant=11111111-1111-1111-1111-111111111111).

## Key Features

- **VPC-based catalog management**: Work with collections of
  LAS/LAZ/COPC files efficiently
- **Flexible input handling**: Process any combination of folders,
  individual files, VPC files, or VPC objects
- **Metadata-first approach**: Most operations read only file headers or
  VPC metadata, not point data
- **Parallel processing**: Automatic parallelization via
  {[mirai](https://github.com/r-lib/mirai)} for large collections
- **Quality assurance pipeline**: Convert raw ALS data to standardized,
  quality-controlled outputs
- **STAC-compliant VPCs**: Create enriched Virtual Point Clouds
  following STAC specifications
- **Browsable STAC catalogs**: Organize collections into a full catalog
  → collection → item tree, with thumbnails, icons and footprint assets,
  explorable locally via `stac_browse()`

## Main Workflows

### 1. Catalog Exploration

Query and filter LiDAR collections without reading point data:

``` r
# Get CRS, extents, temporal coverage
get_crs(path)
get_spatial_extent(path)
get_temporal_extent(path)

# Plot extent on interactive map
plot_extent(path)
```

### 2. Data Harmonization

Convert incoming ALS data to standardized format:

``` r
# Process raw files: classify noise, normalize intensity, create metadata, ...
raw_to_processed(
  path = "raw_data/",
  out_dir = "processed/"
)

# Combine the per-file VPCs (with STAC-compliant metadata) into one collection VPC
vpc_files <- list.files("processed/metadata", pattern = "[.]vpc$", full.names = TRUE)
merge_vpcs(vpc_files, out_file = "processed/collection.vpc")
```

### 3. Quality Control

Validate incoming data:

``` r
# Check naming conventions (according to AdV standard)
check_names(path)

# Verify spatial tiling pattern (according to AdV standard)
check_tiling(path)

# Get detailed summaries (reads point data)
get_summary(path)

# Check if data is spatially indexed / classified / multitemporal
is_indexed(path)
is_classified(path)
is_multitemporal(path)
```

### 4. Catalog processing

Process filtered data in pipeline

``` r
# Filter by space/time and run processing pipeline
path |>
  filter_spatial(bbox) |>
  filter_temporal("2024-03") |>
  run_pipeline(dtm(10))
```

### 5. STAC Catalog Publishing

Organize processed collections into a browsable, spec-compliant
[STAC](https://stacspec.org/) catalog. See the example catalog rendered
in
[STAC-Browser](https://radiantearth.github.io/stac-browser/#/external/raw.githubusercontent.com/nwfva-b4/managelidar/refs/heads/main/inst/extdata/stac/catalog.json).

``` r
# Build a catalog -> collection -> items tree
catalog <- "path/to/root" |>
  stac_create_catalog(id = "lidar_ni", title = "Lidar Niedersachsen")

collection <- catalog |>
  stac_add_collection(
    id = "lidar_ni_2023",
    title = "Lidar Solling 2023",
    thumbnail = "path/to/preview.png",
    providers = list(list(name = "NW-FVA", roles = c("host", "processor")))
  )

collection |>
  stac_add_items(path = "processed/collection.vpc")

# Explore the catalog in a browser, no server setup needed
stac_browse(catalog)
```

## Installation

Install the development version from GitHub:

``` r
# install.packages("pak")
pak::pak("nwfva-b4/managelidar")
```

**Important:** managelidar requires
{[lasR](https://github.com/r-lidar/lasR)} (version \>= 0.21.0), which is
available on r-universe but not on CRAN. Install it first:

``` r
install.packages("lasR", repos = c("https://r-lidar.r-universe.dev", "https://cran.r-project.org"))
```

## Design Philosophy

managelidar is designed around three core principles:

1.  **Read as little as possible**: VPC files provide fast access to
    metadata without reading point clouds
2.  **Accept any input format**: Functions work seamlessly with folders,
    files, VPCs, or mixed inputs. They are internally resolved as VPC
    (handling duplicates)
3.  **Scale automatically**: Parallel processing kicks in automatically
    for large collections by many functions
4.  **Pipepable**: Output of many functions can be used as input for
    other functions

Most functions follow this pattern:

- Create VPC in background if needed (fast)
- Read metadata from VPC (very fast)
- Only read point data when absolutely necessary

## Example Usage

``` r
library(managelidar)

# Create various valid input paths
path <- system.file("extdata", package = "managelidar")

# Get spatial extent from multiple files
path |> get_spatial_extent(per_file = FALSE)
#> Get spatial extent
#>   ▼ 5 LASfiles
#>   Overall extent: 547647.97, 5724000.00, 548995.44, 5725999.90  (xmin, ymin, xmax, ymax; EPSG:25832)
#>     xmin    ymin     xmax    ymax
#> 1 547648 5724000 548995.4 5726000

# Filter by spatial extent and get names
path |>
  filter_spatial(c(547900, 5724900, 548100, 5724900)) |>
  get_names()
#> Filter spatial extent
#>   ▼ 5 LASfiles
#>   ▼ 2 LASfiles retained
#> [1] "3dm_32_547_5724_1_ni_20240327.laz" "3dm_32_548_5724_1_ni_20240327.laz"

# Combine spatial and temporal filters
path |>
  filter_temporal("2024-03") |>
  filter_spatial(c(547900, 5724900, 548100, 5724900)) |>
  get_names()
#> Filter temporal extent
#>   ▼ 5 LASfiles (2023-09-05 to 2024-03-27)
#>   ▼ 4 LASfiles retained (2024-03-27)
#> Filter spatial extent
#>   ▼ 4 LASfiles
#>   ▼ 2 LASfiles retained
#> [1] "3dm_32_547_5724_1_ni_20240327.laz" "3dm_32_548_5724_1_ni_20240327.laz"
```

## Relationship to lasR and lidR

- **lasR**: Efficient point cloud processing engine for individual files
- **managelidar**: Catalog-level operations and VPC management built on
  top of lasR
- **lidR**: Used for header reading when VPC metadata is unavailable

Think of it as: managelidar handles the catalog-level processing, then
lasR handles the point cloud processing

## License

This package is licensed under the MIT License — see [LICENSE.md](LICENSE.md).

## Acknowledgments

Built on the excellent work of the [r-lidar](https://github.com/r-lidar)
ecosystem.
