# Merge VPC objects

Row-binds the features of VPC objects (columns may differ between VPCs,
e.g. enriched and plain VPCs) and removes duplicate tiles based on their
asset href. Top-level fields are taken from the first VPC.

## Usage

``` r
merge_vpc_objects(vpcs)
```

## Arguments

- vpcs:

  List of VPC objects with absolute hrefs.

## Value

A VPC object.
