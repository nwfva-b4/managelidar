# Get the UTM zone of a CRS

Reads the zone from the CRS name (e.g. "ETRS89 / UTM zone 32N"), so it
works for all UTM variants, including those with the zone number
prefixed to the easting (e.g. EPSG:4647, "UTM zone 32N (zE-N)", false
easting 32 500 000 m).

## Usage

``` r
utm_zone(epsg)
```

## Arguments

- epsg:

  Integer. EPSG code.

## Value

A list with `zone` (integer) and `x_prefix` (numeric, the zone prefix in
metres to subtract from eastings, `0` for regular UTM). Aborts for
non-UTM CRS, since the naming standards require UTM.
