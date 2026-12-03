# Compute collection summaries from the combined VPC

Following the STAC best practices, numeric item properties are
summarized as ranges (`minimum`, `maximum`) and categorical ones as sets
of values. Summaries for `proj:epsg`, `pc:type`, `pc:count`,
`pc:density` and `pc:pulse_density` are (re)computed from all items;
other existing summaries are kept. Ranges for properties no item has are
removed.

## Usage

``` r
update_collection_summaries(summaries, vpc, crs)
```

## Arguments

- summaries:

  Existing collection summaries (list or `NULL`).

- vpc:

  Combined VPC of all items (see
  [`update_vpc_asset()`](https://wiesehahn.github.io/managelidar/reference/update_vpc_asset.md)).

- crs:

  Fallback EPSG code if no item has `proj:epsg`.

## Value

Updated summaries list.
