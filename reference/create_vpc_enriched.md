# Create enriched Virtual Point Cloud with outlines and summary metadata (deprecated)

`create_vpc_enriched()` is deprecated. It expects `metadata/<id>.json`
summaries and `outlines/<id>.geojson` files, which
[`raw_to_processed`](https://wiesehahn.github.io/managelidar/reference/raw_to_processed.md)
no longer creates. Instead,
[`raw_to_processed`](https://wiesehahn.github.io/managelidar/reference/raw_to_processed.md)
writes a per-file VPC to `metadata/` that already contains densities,
statistics and the overview asset. Merge these into a collection VPC
with
[`merge_vpcs`](https://wiesehahn.github.io/managelidar/reference/merge_vpcs.md):

    vpc_files <- list.files("processed/metadata", pattern = "[.]vpc$",
                            full.names = TRUE, recursive = TRUE)
    merge_vpcs(vpc_files, out_file = "processed/collection.vpc")

The function still works with JSON summaries created by
[`get_summary`](https://wiesehahn.github.io/managelidar/reference/get_summary.md)
and user-supplied outlines.

## Usage

``` r
create_vpc_enriched(
  path,
  outlines = NULL,
  metadata = NULL,
  out_file = NULL,
  verbose = TRUE
)
```

## Arguments

- path:

  Character. Path to LAS/LAZ/COPC file(s), directory, VPC file(s), or
  VPC object.

- outlines:

  Character or logical. Directory containing outline GeoJSON files. If
  NULL (default), looks for an 'outlines' directory adjacent to the
  input files. If FALSE, geometry will not be updated from outlines.

- metadata:

  Character or logical. Directory containing summary JSON files. If NULL
  (default), looks for a 'metadata' directory adjacent to the input
  files. If FALSE, metadata properties will not be added.

- out_file:

  Character. Output VPC file path. If NULL (default), returns the
  enriched VPC as an R object.

- verbose:

  Logical. Print progress messages (default: TRUE).

## Value

If `out_file` is NULL, returns the enriched VPC as a list. If `out_file`
is provided, saves to file and returns the file path.

## Details

This function enriches VPC features with:

- Detailed outline geometries (WGS84 polygons instead of bounding boxes)

- Point and pulse density statistics

- Per-dimension statistics (Z, Intensity, GpsTime)

- Classification and return number distributions

**Auto-detection:** When `outlines` or `metadata` are NULL, the function
looks for directories named 'outlines' and 'metadata' in the parent
directory of the input files.

**Selective enrichment:** Set `outlines = FALSE` to skip geometry
enrichment, or `metadata = FALSE` to skip metadata enrichment.

The enriched VPC follows the STAC pointcloud extension specification
(`pc:density`, `pc:statistics`), with `pc:pulse_density` as additional
property. Densities are based on the outline area if available,
otherwise on the bounding box area reported in the summary.

## See also

[`merge_vpcs`](https://wiesehahn.github.io/managelidar/reference/merge_vpcs.md),
[`raw_to_processed`](https://wiesehahn.github.io/managelidar/reference/raw_to_processed.md)

## Examples

``` r
# \donttest{
# Replacement: merge the per-file VPCs written by raw_to_processed()
folder <- system.file("extdata", package = "managelidar")
out_dir <- tempfile("processed_")
raw_to_processed(folder, out_dir = out_dir, region = "ni")
#> Process 5 LASfiles
#> Warning: GDAL Error 1: 3dm_32_547_5724_1_ni_2024.tif, band 1: Failed to compute statistics, no valid pixels found in sampling.
#> Warning: GDAL Error 1: Zero positional arguments expected
#> Warning: GDAL Error 1: 3dm_32_547_5725_1_ni_2024.tif, band 1: Failed to compute statistics, no valid pixels found in sampling.
#> Warning: GDAL Error 1: Zero positional arguments expected
#> Warning: GDAL Error 1: 3dm_32_548_5724_1_ni_2024.tif, band 1: Failed to compute statistics, no valid pixels found in sampling.
#> Warning: GDAL Error 1: Zero positional arguments expected
#> Warning: GDAL Error 1: 3dm_32_548_5725_1_ni_2023.tif, band 1: Failed to compute statistics, no valid pixels found in sampling.
#> Warning: GDAL Error 1: Zero positional arguments expected
#> Warning: GDAL Error 1: 3dm_32_548_5725_1_ni_2024.tif, band 1: Failed to compute statistics, no valid pixels found in sampling.
#> Warning: GDAL Error 1: Zero positional arguments expected
#> 
#> Processing log written to: /tmp/RtmpVGgDOT/logfiles/processing_log_2026-12-03_14-05-01.json
vpc_files <- list.files(file.path(out_dir, "metadata"),
  pattern = "[.]vpc$", full.names = TRUE
)
merge_vpcs(vpc_files)
#> Error in merge_vpcs(vpc_files): No VPC files provided.
# }
```
