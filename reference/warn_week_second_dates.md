# Warn about dates caused by wrong GPS time encoding

Used by functions that take dates from a VPC's `datetime` as is, see
[`is_week_second_date()`](https://wiesehahn.github.io/managelidar/reference/is_week_second_date.md).

## Usage

``` r
warn_week_second_dates(date, files)
```

## Arguments

- date:

  Vector of dates.

- files:

  Character vector of filenames (same length as `date`).

## Value

`NULL`, invisibly. Called for the warning.
