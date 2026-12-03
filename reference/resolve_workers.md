# Resolve the number of parallel workers used by map_las()

Resolve the number of parallel workers used by map_las()

## Usage

``` r
resolve_workers(n, workers = NULL)
```

## Arguments

- n:

  Integer. Number of files.

- workers:

  Integer or `NULL`, see
  [`map_las()`](https://wiesehahn.github.io/managelidar/reference/map_las.md).

## Value

Integer number of workers (1 = sequential).
