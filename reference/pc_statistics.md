# Build `pc:statistics` from a lasR summary

Converts the output of
[`lasR::summarise()`](https://rdrr.io/pkg/lasR/man/summarise.html) (as
returned by [`lasR::exec()`](https://rdrr.io/pkg/lasR/man/exec.html), or
read back from a JSON summary) into the `pc:statistics` array of the
[STAC pointcloud
extension](https://github.com/stac-extensions/pointcloud). Used by
[`raw_to_processed()`](https://wiesehahn.github.io/managelidar/reference/raw_to_processed.md)
and
[`create_vpc_enriched()`](https://wiesehahn.github.io/managelidar/reference/create_vpc_enriched.md),
so both write identical statistics.

## Usage

``` r
pc_statistics(summary)
```

## Arguments

- summary:

  List. Summary with `metrics` (from `summarise(metrics = ...)`, using
  `z_*`, `i_*` and `t_*` metrics), `npoints_per_class` and
  `npoints_per_return`.

## Value

A list of statistics blocks, one per attribute.

## Details

Keys follow the extension (`name`, `minimum`, `maximum`, `average`,
`stddev`); `median` and `class-count` are additional keys. Statistics
whose metrics are missing from the summary are omitted (e.g. `average`
for `Z` in summaries computed without `z_mean`).
