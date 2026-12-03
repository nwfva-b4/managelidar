# Make asset hrefs of a VPC absolute

VPC files may reference their LASfiles relative to the VPC file location
(e.g. written with `lasR::write_vpc(absolute_path = FALSE)`, lasR's
default). This resolves such hrefs against the directory of the VPC
file, so they remain valid regardless of the current working directory.

## Usage

``` r
absolutize_hrefs(vpc, vpc_file_path)
```

## Arguments

- vpc:

  List. VPC object as read by
  [`yyjsonr::read_json_file()`](https://coolbutuseless.github.io/package/yyjsonr/reference/read_json_file.html).

- vpc_file_path:

  Character. Path of the VPC file `vpc` was read from.

## Value

The VPC object with absolute asset hrefs.
