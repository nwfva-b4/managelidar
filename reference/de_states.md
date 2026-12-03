# German federal state boundaries

Reads the state boundaries shipped with the package
(`inst/extdata/de_states.gpkg`, created by `data-raw/de_states.R` from
VG2500, © BKG (2026) dl-de/by-2-0) once per R session.

## Usage

``` r
de_states()
```

## Value

`sf` object with columns `ars`, `name`, `code` (ETRS89 / UTM 32N).
