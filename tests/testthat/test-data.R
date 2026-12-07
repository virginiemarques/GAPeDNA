# Data contract: the files written by Generate_data_GAPeDNA have what the app reads

test_that("each Parquet file has the columns the app uses", {
  expected <- list(
    "primers.parquet"           = c("marker_position", "marker"),
    "occurrence.parquet"        = c("taxa", "resolution", "region", "species"),
    "species_sequenced.parquet" = c("marker", "species"),
    "region_stats.parquet"      = c("taxa", "resolution", "region", "marker", "n_tot", "n_seq", "pct_seq"),
    "iucn.parquet"              = c("species", "iucn"),
    "sequences.parquet"         = c("marker", "species", "seq_order", "forward_mismatch", "reverse_mismatch", "sequence"),
    "species_names.parquet"     = c("species", "ncbi_species"),
    "map_shapes.parquet"        = c("layer", "region", "shape")
  )
  for (file in names(expected)) {
    missing <- setdiff(expected[[file]], columns_of(file))
    expect(length(missing) == 0, sprintf("%s: missing columns %s", file, paste(missing, collapse = ", ")))
  }
})

test_that("datasets.csv lists map layers of map_shapes.parquet", {
  expect_setequal(names(datasets), c("taxa", "resolution", "layer"))
  expect_false(anyDuplicated(datasets[c("taxa", "resolution")]) > 0)
  layers <- read_pq("map_shapes.parquet", "SELECT DISTINCT layer FROM t")$layer
  for (layer in unique(datasets$layer)) expect(layer %in% layers, paste("no polygons for layer", layer))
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
    polygons <- read_pq("map_shapes.parquet", sprintf("SELECT region FROM t WHERE layer = '%s'", d$layer))$region
    expect(!anyDuplicated(polygons), paste(d$layer, ": duplicated region"))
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

test_that("species names are Genus_species, not a genus alone", {
  # e.g. "Acentrogobius": a name GBIF matched only at genus level, once listed as a sequenced species
  cols <- list("occurrence.parquet" = "species", "species_sequenced.parquet" = "species", "iucn.parquet" = "species",
               "species_names.parquet" = c("species", "ncbi_species"), "sequences.parquet" = "species")
  for (file in names(cols)) for (col in cols[[file]]) {
    bad <- read_pq(file, sprintf("SELECT DISTINCT %s AS s FROM t WHERE NOT regexp_matches(%s, '^[^ _]+_[^ ]+$')", col, col))$s
    expect(length(bad) == 0, sprintf("%s: %d %s value(s) not Genus_species, e.g. %s", file, length(bad), col,
                                     paste(head(bad, 3), collapse = ", ")))
  }
})

test_that("tables have no missing or duplicated keys", {
  keys <- list("occurrence.parquet" = c("taxa", "resolution", "region", "species"),
               "species_sequenced.parquet" = c("marker", "species"), "species_names.parquet" = c("species", "ncbi_species"),
               "region_stats.parquet" = c("taxa", "resolution", "region", "marker"), "iucn.parquet" = "species",
               "map_shapes.parquet" = c("layer", "region"))
  for (file in names(keys)) {
    k <- keys[[file]]
    tbl <- sprintf("read_parquet('%s')", data_path(file))
    x <- dbGetQuery(con_test, sprintf("SELECT
        (SELECT count(*) FROM %s WHERE %s) AS missing,
        (SELECT count(*) FROM (SELECT %s FROM %s GROUP BY ALL HAVING count(*) > 1)) AS duplicated",
      tbl, paste(k, "IS NULL", collapse = " OR "), paste(k, collapse = ", "), tbl))
    expect(x$missing == 0 && x$duplicated == 0,
           sprintf("%s: %d missing and %d duplicated %s", file, x$missing, x$duplicated, paste(k, collapse = " + ")))
  }
})

test_that("every species shown as sequenced gets sequences (own name or synonym)", {
  orphans <- dbGetQuery(con_test, sprintf("
    SELECT marker || ' ' || species AS x FROM read_parquet('%s')
    ANTI JOIN (SELECT DISTINCT marker, species FROM read_parquet('%s')
               UNION SELECT DISTINCT q.marker, n.species
                     FROM read_parquet('%s') q JOIN read_parquet('%s') n ON n.ncbi_species = q.species)
    USING (marker, species)",
    data_path("species_sequenced.parquet"), data_path("sequences.parquet"), data_path("sequences.parquet"),
    data_path("species_names.parquet")))$x
  expect(length(orphans) == 0, sprintf("%d species x primer without sequence, e.g. %s", length(orphans),
                                       paste(head(orphans, 3), collapse = ", ")))
})

test_that("map values agree with the species table of each region", {
  differ <- dbGetQuery(con_test, sprintf("
    WITH counts AS (
      SELECT o.taxa, o.resolution, o.region, p.marker, count(*) AS n_tot, count(s.species) AS n_seq
      FROM read_parquet('%s') o CROSS JOIN read_parquet('%s') p
      LEFT JOIN read_parquet('%s') s ON s.species = o.species AND s.marker = p.marker
      GROUP BY ALL)
    SELECT concat_ws(' / ', taxa, resolution, region, marker) AS x
    FROM counts c FULL JOIN read_parquet('%s') r USING (taxa, resolution, region, marker)
    WHERE r.n_tot IS DISTINCT FROM c.n_tot OR r.n_seq IS DISTINCT FROM c.n_seq
       OR r.pct_seq IS DISTINCT FROM round_even(100.0 * c.n_seq / c.n_tot, 0)",
    data_path("occurrence.parquet"), data_path("primers.parquet"), data_path("species_sequenced.parquet"),
    data_path("region_stats.parquet")))$x
  expect(length(differ) == 0, sprintf("%d region x primer differ, e.g. %s", length(differ), paste(head(differ, 3), collapse = ", ")))
})

test_that("data files are under GitHub's 100 MB limit", {
  files <- list.files(data_path(), recursive = TRUE, full.names = TRUE)
  big <- files[file.size(files) > 95e6]
  expect(length(big) == 0, paste("too large:", paste(basename(big), collapse = ", ")))
})
