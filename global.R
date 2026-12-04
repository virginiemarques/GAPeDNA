# Libraries (also listed in DESCRIPTION)
library(shiny)
library(leaflet)
library(htmltools)
library(shinythemes)
library(DT)
library(shinycssloaders)
library(sf)
library(dplyr)
library(DBI)
library(duckdb)

# Data
# Parquet files written by the companion pipeline Generate_data_GAPeDNA (generate_maps/outputs/), copied into data/
# data/datasets.csv: taxon x resolution combinations shown in the app, and the map layer each one is drawn on
# data/primer_targets.csv: taxa each primer is designed for (one row per primer, one yes/no column per taxon)

# In-memory DuckDB connection shared by all sessions of this R process.
# The small tables are loaded in memory at startup; the sequences are read from their Parquet file on demand.
con <- dbConnect(duckdb())
onStop(function() dbDisconnect(con, shutdown = TRUE))
for (name in c("primers", "occurrence", "species_sequenced", "species_names", "region_stats", "iucn")) {
  invisible(dbExecute(con, sprintf("CREATE TABLE %s AS SELECT * FROM read_parquet('data/%s.parquet')", name, name)))
}
invisible(dbExecute(con, "CREATE VIEW sequences AS SELECT * FROM read_parquet('data/sequences.parquet')"))

# IUCN Red List categories, from the most to the least threatened, and their colour in the species tables:
# pastel versions of the official IUCN colours (black, purple, red, orange, yellow, yellow-green, green, grey, white)
iucn_colours <- c(
  "EX" = "#9b9b9b",            # Extinct
  "EW" = "#c9a7c9",            # Extinct in the Wild
  "CR" = "#f4a3a3",            # Critically Endangered
  "EN" = "#fcc89b",            # Endangered
  "VU" = "#fbeb8c",            # Vulnerable
  "NT" = "#dcef9a",            # Near Threatened
  "LC" = "#b7e4a6",            # Least Concern
  "DD" = "#e3e3e3",            # Data Deficient
  "Not evaluated" = "#F7FBFF"
)
iucn_names <- c(EX = "Extinct", EW = "Extinct in the Wild", CR = "Critically Endangered", EN = "Endangered",
                VU = "Vulnerable", NT = "Near Threatened", LC = "Least Concern", DD = "Data Deficient",
                "Not evaluated" = "Not evaluated")

# Table caption: one coloured chip per IUCN category
iucn_legend <- function() {
  htmltools::tags$caption(
    # Dark text: the theme's default caption colour is light grey and unreadable on the coloured chips
    style = "caption-side: bottom; text-align: center; color: #2c3e50; font-size: 13px; padding-top: 10px; line-height: 2;",
    htmltools::tags$b("IUCN categories: "),
    lapply(names(iucn_colours), function(k) {
      htmltools::span(style = sprintf(paste("display: inline-block; background: %s; color: #2c3e50; padding: 0 8px;",
                                            "margin: 2px; border: 1px solid rgba(0, 0, 0, 0.15); border-radius: 10px;",
                                            "line-height: 20px; white-space: nowrap;"),
                                      iucn_colours[[k]]),
                      if (k == "Not evaluated") k else paste0(k, ": ", iucn_names[[k]]))
    })
  )
}

# Small objects kept in memory
datasets <- read.csv("data/datasets.csv", stringsAsFactors = FALSE, strip.white = TRUE)
primers_type <- dbReadTable(con, "primers")

# Primer targets, wide (one column per taxon) -> long (marker, taxa); only these primers are offered for a taxon
targets_wide <- read.csv("data/primer_targets.csv", stringsAsFactors = FALSE, strip.white = TRUE, check.names = FALSE)
target_taxa <- setdiff(names(targets_wide), "marker")
check <- function(ok, ...) if (!ok) stop("data/primer_targets.csv: ", ..., call. = FALSE)
check(setequal(target_taxa, unique(datasets$taxa)),
      "taxon columns must be the taxa of data/datasets.csv (", paste(unique(datasets$taxa), collapse = ", "), ")")
check(!anyDuplicated(targets_wide$marker), "duplicated primers: ", paste(targets_wide$marker[duplicated(targets_wide$marker)], collapse = ", "))
check(all(primers_type$marker %in% targets_wide$marker), "missing primers: ", paste(setdiff(primers_type$marker, targets_wide$marker), collapse = ", "))
check(all(targets_wide$marker %in% primers_type$marker), "primers not in the data: ", paste(setdiff(targets_wide$marker, primers_type$marker), collapse = ", "))
primer_targets <- bind_rows(lapply(target_taxa, function(t) {
  data.frame(marker = targets_wide$marker, taxa = t, target = tolower(targets_wide[[t]]))
}))
check(all(primer_targets$target %in% c("yes", "no")), "values must be yes or no")
primer_targets <- primer_targets %>%
  filter(target == "yes") %>%
  select(marker, taxa)

# Region polygons: GeoParquet files (WKB geometry, WGS 84), one per map layer
read_layer <- function(layer) {
  x <- dbGetQuery(con, sprintf("SELECT RegionName, geometry FROM read_parquet('data/layers/%s.parquet')", layer))
  st_sf(RegionName = x$RegionName,
        geometry = st_as_sfc(structure(lapply(x$geometry, as.raw), class = "WKB"), crs = 4326))
}
geometries <- lapply(setNames(nm = unique(datasets$layer)), read_layer)
