# Data contract: the files written by Generate_data_GAPeDNA have what the app reads

test_that("each Parquet file has the columns the app uses", {
  expected <- list(
    "primers.parquet"           = c("marker_position", "marker"),
    "occurrence.parquet"        = c("taxa", "resolution", "region", "species"),
    "species_sequenced.parquet" = c("marker", "species"),
    "region_stats.parquet"      = c("taxa", "resolution", "region", "marker", "n_tot", "n_seq", "pct_seq"),
    "iucn.parquet"              = c("species", "iucn"),
    "sequences.parquet"         = c("marker", "species", "seq_order", "forward_mismatch", "reverse_mismatch", "sequence"),
    "species_names.parquet"     = c("species", "ncbi_species")
  )
  for (file in names(expected)) {
    missing <- setdiff(expected[[file]], columns_of(file))
    expect(length(missing) == 0, sprintf("%s: missing columns %s", file, paste(missing, collapse = ", ")))
  }
})

test_that("datasets.csv lists existing map layers", {
  expect_setequal(names(datasets), c("taxa", "resolution", "layer"))
  expect_false(anyDuplicated(datasets[c("taxa", "resolution")]) > 0)
  for (layer in unique(datasets$layer)) {
    expect(file.exists(data_path("layers", paste0(layer, ".parquet"))), paste("missing layer", layer))
  }
})

test_that("region_stats values are consistent", {
  x <- read_pq("region_stats.parquet", "SELECT
      count(*) FILTER (WHERE pct_seq < 0 OR pct_seq > 100) AS bad_pct,
      count(*) FILTER (WHERE n_seq > n_tot OR n_seq < 0) AS bad_n,
      count(*) FILTER (WHERE taxa IS NULL OR resolution IS NULL OR region IS NULL OR marker IS NULL) AS null_keys
    FROM t")
  expect_equal(x$bad_pct, 0)
  expect_equal(x$bad_n, 0)
  expect_equal(x$null_keys, 0)
})

test_that("every taxon x resolution of datasets.csv has statistics, and each region a polygon", {
  stats <- read_pq("region_stats.parquet", "SELECT DISTINCT taxa, resolution, region FROM t")
  for (i in seq_len(nrow(datasets))) {
    d <- datasets[i, ]
    regions <- stats$region[stats$taxa == d$taxa & stats$resolution == d$resolution]
    label <- paste(d$taxa, "/", d$resolution)
    expect(length(regions) > 0, paste(label, ": no rows in region_stats"))
    polygons <- read_pq(file.path("layers", paste0(d$layer, ".parquet")), "SELECT RegionName FROM t")$RegionName
    expect(!anyDuplicated(polygons), paste(d$layer, ": duplicated RegionName"))
    no_polygon <- setdiff(regions, polygons)
    expect(length(no_polygon) == 0,
           sprintf("%s: %d region(s) without polygon in %s, e.g. %s", label, length(no_polygon), d$layer,
                   paste(head(no_polygon, 3), collapse = ", ")))
  }
})

test_that("primers of the data files are known primers", {
  primers <- read_pq("primers.parquet")$marker
  expect_false(anyDuplicated(primers) > 0)
  for (file in c("region_stats.parquet", "species_sequenced.parquet", "sequences.parquet")) {
    unknown <- setdiff(read_pq(file, "SELECT DISTINCT marker FROM t")$marker, primers)
    expect(length(unknown) == 0, sprintf("%s: unknown primers %s", file, paste(unknown, collapse = ", ")))
  }
})

test_that("IUCN categories are the ones the app colours", {
  categories <- read_pq("iucn.parquet", "SELECT DISTINCT iucn FROM t")$iucn
  expect_true(all(categories %in% c("EX", "EW", "CR", "EN", "VU", "NT", "LC", "DD")))
})
