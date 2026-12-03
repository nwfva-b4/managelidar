# Check for tiles with multi-temporal coverage in LASfiles

Analyzes tiles for multi-temporal coverage. Returns a data frame with
tile information including whether each tile has multiple observations
and how many.

## Usage

``` r
is_multitemporal(
  path,
  entire_tiles = TRUE,
  tolerance = 1,
  full.names = FALSE,
  multitemporal_only = FALSE
)
```

## Arguments

- path:

  Character. Path to a LAS/LAZ/COPC file, a directory containing
  LASfiles, or a Virtual Point Cloud (.vpc) referencing LASfiles.

- entire_tiles:

  Logical. If TRUE, only considers tiles that are exactly 1000x1000 m
  and aligned to a 1000m grid (default: TRUE)

- tolerance:

  Numeric. Tolerance in coordinate units for snapping extents to grid
  (default: 1, submeter inaccuaries are ignored). If \> 0, coordinates
  within this distance of a grid line will be snapped before processing.
  Set to 0 to disable snapping.

- full.names:

  Logical. Whether to return full file paths (default: FALSE)

- multitemporal_only:

  Logical. If TRUE, only returns tiles with multiple observations
  (default: FALSE)

## Value

A data.frame with columns:

- filename:

  Name or path of the file

- tile:

  Tile identifier (xmin_ymin in km)

- date:

  Date of observation

- multitemporal:

  Logical indicating if tile has multiple observations

- observations:

  Number of observations for this tile

## Details

This function identifies tiles that have been observed multiple times
(multi-temporal coverage). It reads extent and date information from a
VPC (Virtual Point Cloud) file, optionally snaps coordinates to a
regular grid, and groups observations by spatial extent.

When `entire_tiles = TRUE`, only tiles that are 1000x1000 m and aligned
to a 1000 m grid are included in the analysis.

Dates are taken from the VPC `datetime` as is (for raw files: GPS time
of the first point, or the header date). VPCs written by
[`raw_to_processed`](https://wiesehahn.github.io/managelidar/reference/raw_to_processed.md)
contain the corrected acquisition date. A warning is given for dates
caused by wrong GPS time encoding (2011-09-14 to 2011-09-21);
[`get_temporal_extent`](https://wiesehahn.github.io/managelidar/reference/get_temporal_extent.md)
corrects these.

When `tolerance > 0`, coordinates within that distance of a grid line
are snapped to handle minor inaccuracies.

## See also

[`filter_multitemporal`](https://wiesehahn.github.io/managelidar/reference/filter_multitemporal.md)

## Examples

``` r
folder <- system.file("extdata", package = "managelidar")
las_files <- list.files(folder, full.names = TRUE, pattern = "*.laz")

las_files |> is_multitemporal(tolerance = 10)
#> # A tibble: 3 × 5
#>   filename                          tile   date       multitemporal observations
#>   <chr>                             <chr>  <date>     <lgl>                <int>
#> 1 3dm_32_548_5725_1_ni_20230904.laz 548_5… 2023-09-05 TRUE                     2
#> 2 3dm_32_548_5724_1_ni_20240327.laz 548_5… 2024-03-27 FALSE                    1
#> 3 3dm_32_548_5725_1_ni_20240327.laz 548_5… 2024-03-27 TRUE                     2
```
