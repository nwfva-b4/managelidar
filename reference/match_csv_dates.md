# Assign acquisition dates from a CSV table to files without GPS time

Files are matched to CSV tiles (1 km, coordinates in km) by their
lower-left corner, snapped with the same 10 m tolerance as used for
filenames (see
[`resolve_naming_components()`](https://wiesehahn.github.io/managelidar/reference/resolve_naming_components.md)),
since the first point is rarely exactly on the tile border. Per file,
the latest acquisition date that is not after the file creation date
(header date) is used. Files without a matching acquisition keep their
header date.

## Usage

``` r
match_csv_dates(dates, acquisitions)
```

## Arguments

- dates:

  data.frame with columns `filename`, `gpstime`, `date` (header date),
  `xmin`, `ymin` (file extent).

- acquisitions:

  data.frame with columns `minx`, `miny` (tile coordinates in km) and
  `date` (YYYY-MM-DD).

## Value

`dates` with columns `filename`, `gpstime`, `date`, `date_source`
(`"csv"` or `"header_creation_year"`), one row per file.
