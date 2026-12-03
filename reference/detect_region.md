# Auto-detect region (German federal state) from tile centroids

Intersects each tile's centroid with German federal state boundaries
shipped with the package (`inst/extdata/de_states.gpkg`, derived from
VG2500, © BKG (2026) dl-de/by-2-0, see `inst/extdata/de_states.txt`) to
find its two-letter state code. Works offline; boundaries include
coastal waters.

## Usage

``` r
detect_region(ext, effective_crs)
```

## Arguments

- ext:

  data.frame with per-file spatial extent columns `xmin`/`xmax`/
  `ymin`/`ymax`, as returned by
  [`get_spatial_extent()`](https://wiesehahn.github.io/managelidar/reference/get_spatial_extent.md).

- effective_crs:

  Integer EPSG code the extent coordinates are expressed in.

## Value

Character vector of two-letter region codes (`"de"` where no state
matches).
