# Merge multiple Virtual Point Cloud (VPC) files

`merge_vpcs()` reads one or more `.vpc` files, merges their features,
and removes duplicate tiles (based on storage location). Optionally, the
merged VPC can be written to a file.

## Usage

``` r
merge_vpcs(path, out_file = NULL, overwrite = FALSE)
```

## Arguments

- path:

  Character vector of `.vpc` files and/or directories containing `.vpc`
  files (non-recursive), or a list that may also contain VPC objects
  already loaded in R.

- out_file:

  Optional. Path to write the merged `.vpc` file. If `NULL` (default),
  nothing is written.

- overwrite:

  Logical. If `TRUE`, overwrite the output file if it exists.

## Value

Invisibly, a list representing the merged VPC (STAC FeatureCollection).
If `out_file` is provided, the merged VPC is also written there as
`.vpc` JSON.

## Details

Unlike other functions of the package, `merge_vpcs()` only works on
existing VPCs: directories are searched for `.vpc` files (not
LAS/LAZ/COPC files), and the features are kept as they are, so
additional metadata (e.g. written by
[`raw_to_processed()`](https://wiesehahn.github.io/managelidar/reference/raw_to_processed.md))
is preserved.

## Examples

``` r
folder <- system.file("extdata", package = "managelidar")
las_files <- fs::dir_ls(folder, glob = "*.laz")

# create two separate VPC files to merge
vpc_dir <- tempfile()
dir.create(vpc_dir)
vpc_file1 <- file.path(vpc_dir, "a.vpc")
vpc_file2 <- file.path(vpc_dir, "b.vpc")
invisible(lasR::exec(lasR::write_vpc(vpc_file1, absolute_path = TRUE), on = las_files[1:2]))
invisible(lasR::exec(lasR::write_vpc(vpc_file2, absolute_path = TRUE), on = las_files[3:5]))

# merge files ...
merged <- merge_vpcs(c(vpc_file1, vpc_file2))

# ... or all VPCs in a directory
merged <- merge_vpcs(vpc_dir)
```
