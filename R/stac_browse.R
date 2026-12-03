#' Browse a STAC catalog
#'
#' Opens a STAC catalog (created with [stac_create_catalog()]) in your
#' browser so you can explore its collections and items visually.
#' Uses either [STAC Map](https://github.com/developmentseed/stac-map) or [STAC Browser](https://github.com/radiantearth/stac-browser).
#'
#' The catalog is served by a local web server, which keeps running in the
#' background of the R session. Stop it with [stac_browse_stop()] (or by
#' restarting R).
#'
#' @param catalog Path to `catalog.json` (the root of the STAC tree).
#'
#' @param tool Can be either `"stac-browser"` (default) or `"stac-map"`.
#'
#' @return The httpuv server object, invisibly (called for its side effect of
#'   opening a browser).
#'
#' @seealso [stac_browse_stop()]
#'
#' @examples
#' if (interactive()) {
#'   cat <- tempfile("stac-managelidar-") |>
#'     stac_create_catalog(id = "lidar_ni")
#'   col <- cat |>
#'     stac_add_collection(id = "lidar_ni", title = "Lidar Solling")
#'   cat |> stac_browse()
#'
#'   # stop the local server when done
#'   stac_browse_stop()
#' }
#'
#' @export
stac_browse <- function(catalog, tool = c("stac-browser", "stac-map")) {
  tool <- match.arg(tool)
  if (!fs::file_exists(catalog)) {
    cli::cli_abort("Catalog file does not exist: {.path {catalog}}")
  }

  root_dir <- fs::path_dir(fs::path_abs(catalog))
  port <- httpuv::randomPort()

  app <- list(call = function(req) stac_browse_handle_request(req, root_dir))
  server <- httpuv::startServer("127.0.0.1", port, app)
  .managelidar_cache$stac_servers <- c(.managelidar_cache$stac_servers, list(server))

  browser_url <- switch(tool,
    "stac-browser" = sprintf(
      "https://radiantearth.github.io/stac-browser/#/external/http://localhost:%d/catalog.json",
      port
    ),
    "stac-map" = sprintf(
      "https://developmentseed.org/stac-map/?href=http://localhost:%d/catalog.json",
      port
    )
  )

  cli::cli_alert_success("Opening catalog in your browser...")
  cli::cli_alert_info("Serving {.path {root_dir}} on port {port}. Stop with {.run managelidar::stac_browse_stop()}.")
  utils::browseURL(browser_url)

  invisible(server)
}

#' Stop the local servers started by stac_browse()
#'
#' @return Number of stopped servers, invisibly.
#'
#' @seealso [stac_browse()]
#'
#' @export
stac_browse_stop <- function() {
  servers <- .managelidar_cache$stac_servers
  for (s in servers) {
    if (s$isRunning()) s$stop()
  }
  .managelidar_cache$stac_servers <- NULL
  cli::cli_alert_success("Stopped {length(servers)} STAC server{?s}.")
  invisible(length(servers))
}

#' Handle a single HTTP request for stac_browse()
#' @param req httpuv request object
#' @param root_dir Root directory to serve files from
#' @return httpuv response list
#' @keywords internal
stac_browse_handle_request <- function(req, root_dir) {
  if (req$REQUEST_METHOD == "OPTIONS") {
    return(list(status = 204L, headers = stac_browse_cors_headers(), body = ""))
  }

  rel_path <- utils::URLdecode(sub("^/", "", req$PATH_INFO))
  if (rel_path == "") rel_path <- "catalog.json"

  file_path <- fs::path(root_dir, rel_path)

  # fs::path_real() errors on a nonexistent path, so the existence check
  # must come first - otherwise a request for any missing/mistyped path
  # (a legitimate 404) throws inside the httpuv handler instead.
  if (!fs::file_exists(file_path) || fs::is_dir(file_path)) {
    return(list(status = 404L, headers = stac_browse_cors_headers(), body = "Not found"))
  }

  # Guard against escaping root_dir via ../
  # (path_has_parent() compares whole path components, unlike a string prefix
  # check that would also accept a sibling like "root_dir2/")
  if (!fs::path_has_parent(fs::path_real(file_path), fs::path_real(root_dir))) {
    return(list(status = 403L, headers = stac_browse_cors_headers(), body = "Forbidden"))
  }

  list(
    status = 200L,
    headers = c(
      stac_browse_cors_headers(),
      list("Content-Type" = stac_browse_mime_type(file_path))
    ),
    body = readBin(file_path, "raw", fs::file_info(file_path)$size)
  )
}

#' @keywords internal
stac_browse_cors_headers <- function() {
  list(
    "Access-Control-Allow-Origin" = "*",
    "Access-Control-Allow-Methods" = "GET, OPTIONS",
    "Access-Control-Allow-Headers" = "*"
  )
}

#' @keywords internal
stac_browse_mime_type <- function(path) {
  ext <- tolower(fs::path_ext(path))
  switch(
    ext,
    json = "application/json",
    geojson = "application/geo+json",
    html = "text/html",
    "application/octet-stream"
  )
}