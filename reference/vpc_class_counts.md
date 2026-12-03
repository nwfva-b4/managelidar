# Class counts per file from the `pc:statistics` of VPCs

Reads the `Classification` class counts written by
[`raw_to_processed()`](https://wiesehahn.github.io/managelidar/reference/raw_to_processed.md)
(see
[`pc_statistics()`](https://wiesehahn.github.io/managelidar/reference/pc_statistics.md))
from VPCs given as input. LAS files and directories in `path` are
ignored, since VPCs built on the fly carry no statistics.

## Usage

``` r
vpc_class_counts(path)
```

## Arguments

- path:

  Input as accepted by
  [`resolve_las_paths()`](https://wiesehahn.github.io/managelidar/reference/resolve_las_paths.md).

## Value

Named list (normalized file paths) of named integer vectors of point
counts per class. Files without class counts are omitted.
