# Federal state boundaries of Germany, used by detect_region() to infer the
# two-letter region code of LASfiles without network access.
#
# Source: VG2500 (Verwaltungsgebiete 1:2 500 000), layer vg2500_lan,
# Bundesamt fuer Kartographie und Geodaesie (BKG)
# https://gdz.bkg.bund.de/index.php/default/verwaltungsgebiete-1-2-500-000-stand-01-01-vg2500.html
# License: Datenlizenz Deutschland - Namensnennung - Version 2.0 (dl-de/by-2-0)
#
# Changes: land areas and coastal waters of each state (geofactor GF 4 and 9)
# are merged into one polygon per state, attributes reduced to ARS, name and
# a two-letter code. Attribution and change note: inst/extdata/de_states.txt

version <- "01-01-2026"
url <- sprintf("https://daten.gdz.bkg.bund.de/produkte/vg/vg2500/aktuell/vg2500_%s.utm32s.gpkg.zip", version)

tmp <- tempfile("vg2500_")
dir.create(tmp)
zip_file <- file.path(tmp, basename(url))
utils::download.file(url, zip_file, mode = "wb")

# verify checksum published by BKG
md5_expected <- strsplit(readLines(paste0(url, ".md5"), warn = FALSE), "\\s+")[[1]][1]
stopifnot(unname(tools::md5sum(zip_file)) == md5_expected)

utils::unzip(zip_file, exdir = tmp)
gpkg <- list.files(tmp, pattern = "DE_VG2500\\.gpkg$", recursive = TRUE, full.names = TRUE)

# ARS (Amtlicher Regionalschluessel) -> two-letter codes used in filenames
state_codes <- c(
  "01" = "sh", "02" = "hh", "03" = "ni", "04" = "hb",
  "05" = "nw", "06" = "he", "07" = "rp", "08" = "bw",
  "09" = "by", "10" = "sl", "11" = "be", "12" = "bb",
  "13" = "mv", "14" = "sn", "15" = "st", "16" = "th"
)

states <- sf::st_read(gpkg, layer = "vg2500_lan", quiet = TRUE) |>
  dplyr::group_by(ars = ARS) |>
  dplyr::summarise(name = dplyr::first(GEN), do_union = TRUE, .groups = "drop") |>
  dplyr::mutate(code = unname(state_codes[ars])) |>
  dplyr::select(ars, name, code) |>
  sf::st_make_valid()

stopifnot(nrow(states) == 16, !anyNA(states$code))

out_file <- "inst/extdata/de_states.gpkg"
if (file.exists(out_file)) file.remove(out_file)
sf::st_write(states, out_file, layer = "de_states", quiet = TRUE)
