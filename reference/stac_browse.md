# Browse a STAC catalog

Opens a STAC catalog (created with
[`stac_create_catalog()`](https://wiesehahn.github.io/managelidar/reference/stac_create_catalog.md))
in your browser so you can explore its collections and items visually.
Uses either [STAC Map](https://github.com/developmentseed/stac-map) or
[STAC Browser](https://github.com/radiantearth/stac-browser).

## Usage

``` r
stac_browse(catalog, tool = c("stac-browser", "stac-map"))
```

## Arguments

- catalog:

  Path to `catalog.json` (the root of the STAC tree).

- tool:

  Can be either `"stac-browser"` (default) or `"stac-map"`.

## Value

The httpuv server object, invisibly (called for its side effect of
opening a browser).

## Details

The catalog is served by a local web server, which keeps running in the
background of the R session. Stop it with
[`stac_browse_stop()`](https://wiesehahn.github.io/managelidar/reference/stac_browse_stop.md)
(or by restarting R).

## See also

[`stac_browse_stop()`](https://wiesehahn.github.io/managelidar/reference/stac_browse_stop.md)

## Examples

``` r
if (interactive()) {
  cat <- tempfile("stac-managelidar-") |>
    stac_create_catalog(id = "lidar_ni")
  col <- cat |>
    stac_add_collection(id = "lidar_ni", title = "Lidar Solling")
  cat |> stac_browse()

  # stop the local server when done
  stac_browse_stop()
}
```
