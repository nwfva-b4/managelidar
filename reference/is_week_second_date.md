# Detect dates caused by wrong GPS time encoding

Some files set the "GPS Time Type" bit in the header although their
point timestamps are GPS week seconds (0-604800). Decoded as adjusted
standard GPS time, these always fall into one week, 2011-09-14 to
2011-09-21.

## Usage

``` r
is_week_second_date(date)
```

## Arguments

- date:

  Date, POSIXct or ISO 8601 character vector.

## Value

Logical vector, `TRUE` for dates in that week (`FALSE` for `NA`).
