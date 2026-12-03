sample_data_dir <- function() {
  system.file("extdata", package = "managelidar")
}

sample_las_files <- function() {
  list.files(sample_data_dir(), pattern = "[.]laz$", full.names = TRUE)
}

# names a pc:statistics list by its `name` entries, for easier assertions;
# accepts the in-memory list or the data.frame yyjsonr returns when reading
# a VPC from disk
stats_by_name <- function(pc_stats) {
  if (is.data.frame(pc_stats)) {
    pc_stats <- lapply(seq_len(nrow(pc_stats)), function(i) {
      Filter(function(v) !(length(v) == 1 && is.na(v)), as.list(pc_stats[i, , drop = FALSE]))
    })
  }
  stats::setNames(pc_stats, vapply(pc_stats, function(s) s$name, character(1)))
}
