# GAPeDNA

[![DOI](https://img.shields.io/badge/DOI-10.1111%2Fddi.13142-blue)](https://onlinelibrary.wiley.com/doi/10.1111/ddi.13142?af=R)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Shiny](https://img.shields.io/badge/Shiny-live%20app-brightgreen)](https://shiny.cefe.cnrs.fr/GAPeDNA/)
[![tests](https://github.com/virginiemarques/GAPeDNA/actions/workflows/tests.yml/badge.svg?branch=master)](https://github.com/virginiemarques/GAPeDNA/actions/workflows/tests.yml)

**GAPeDNA** is an interactive web application for exploring taxonomic coverage gaps in eDNA metabarcoding reference databases. For a given primer pair and taxonomic group, it maps the proportion of species represented in the reference database across spatial regions worldwide.

🌐 **Live app:** [shiny.cefe.cnrs.fr/GAPeDNA](https://shiny.cefe.cnrs.fr/GAPeDNA/)

> If the link is unavailable, the server may be under maintenance (typically resolved within a few days). Please [open an issue](https://github.com/virginiemarques/GAPeDNA/issues) if the outage persists.

---

## Overview

![](www/schema_method2.png)

Reference sequences can now be recovered even in the absence of the primer binding sites by in silico PCR. Up to 3 mismatches per primer are accepted; the number of mismatches of each sequence is not reported, as CRABS does not count them.

The database is updated periodically. Current version: **MIDORI2 GenBank 274 (2026-11-12)**.

---

## Features

- **Interactive choropleth maps** — visualise per-region primer coverage as a percentage of species with a reference sequence
- **Species table** — click any polygon to display the full species list for that region, including IUCN conservation status and sequencing status for the selected marker
- **Sequence extraction** — upload a downloaded species table to retrieve the corresponding reference sequences
- **Download** — export species tables and sequence data as CSV

---

## Taxonomic groups & spatial resolutions

| Group | Spatial resolutions | Checklist source |
|---|---|---|
| Marine fish | Ecoregions, Provinces, World | [Albouy et al. 2019](https://www.nature.com/articles/s41559-019-0950-y) |
| Freshwater fish | Drainage basins, World | [Tedesco et al. 2017](https://www.nature.com/articles/sdata2017141) |
| Elasmobranchs (sharks & rays) | Ecoregions, Provinces, Basins, World | [IUCN Red List spatial data](https://www.iucnredlist.org/resources/spatial-data-download) |

---

## How to use the app

### World maps pane

1. **Choose a taxon** — marine fish, freshwater fish, or elasmobranchs
2. **Choose a spatial resolution** — available options update automatically based on the taxon
3. **Choose a mitochondrial marker position** — 12S, 16S, CytB, or COI (elasmobranchs only)
4. **Choose a primer pair** — the interactive map renders immediately

Hover over any polygon to display the percentage of species sequenced. Click a polygon to load the full species list in the table below, with IUCN status and sequencing status per species. The table supports filtering and sorting. Use the **Download** button to export it as CSV.

### Sequence extraction pane

Upload a CSV file exported from the World maps pane. The app will join each species to its reference sequences for the corresponding marker, including those stored under a synonym (column `Species_NCBI`: name in the reference database). The full table (including complete sequences) can be downloaded.

---

## Demonstration

![GAPeDNA demo](README/GAPeDNA_demo.gif)

---

## Run locally

You need R (≥ 4.1) with the following packages installed:
`shiny`, `leaflet`, `sf`, `dplyr`, `DT`, `htmltools`, `shinythemes`, `shinycssloaders`, `DBI`, `duckdb`

**Option 1 — directly from GitHub:**

```r
library(shiny)
runGitHub("GAPeDNA", "virginiemarques")
```

**Option 2 — clone and run:**

```bash
git clone https://github.com/virginiemarques/GAPeDNA
cd GAPeDNA
```

```r
library(shiny)
runApp()
```

### Data

The app reads only Parquet files in `data/`, written by the companion pipeline
[`Generate_data_GAPeDNA`](https://github.com/virginiemarques/Generate_data_GAPeDNA) (`generate_maps/outputs/`). At startup the small tables
are loaded into an in-memory [DuckDB](https://duckdb.org) database; the sequences are read from their
Parquet file on demand.

| File | Content |
|---|---|
| `occurrence.parquet` | Species occurring in each region (`taxa, resolution, region, species`) |
| `species_sequenced.parquet` | Species with at least one sequence for each primer (`marker, species`) |
| `species_names.parquet` | Species whose sequences are stored under another (NCBI) name in `sequences.parquet` (`species, ncbi_species`) |
| `region_stats.parquet` | Number and % of species sequenced per region and primer |
| `iucn.parquet` | IUCN Red List category and family of each species |
| `primers.parquet` | Primers and their mitochondrial position |
| `sequences.parquet` | In silico PCR sequences (zstd-compressed) |
| `map_shapes.parquet` | Region polygons of each map layer, simplified and ready to be sent to the browser (`layer, region, shape`) |

To update the data, run the pipeline in `Generate_data_GAPeDNA`, then copy its outputs:

```bash
cp ../Generate_data_GAPeDNA/generate_maps/outputs/*.parquet data/
```

The taxon × resolution combinations shown in the app, and the map layer each one is drawn on, are listed in
`data/datasets.csv`. The primers offered for each taxon are listed in `data/primer_targets.csv`: one row per
primer and one `yes`/`no` column per taxon. Primer names must be those of the pipeline
(`in_silico_crabs/data/markers.csv`). When you add a primer, add a row; when you add a taxon, add a column.
The app stops at startup with a message if the file doesn't match the data (missing primer, unknown taxon,
value other than yes/no).

---

## Contributing

Contributions to expand GAPeDNA's taxonomic scope are welcome. To propose a new group, please [open an issue](https://github.com/virginiemarques/GAPeDNA/issues) labelled `enhancement` and provide:

- One or more primer pairs targeting the group
- A global, spatialised species checklist at an appropriate resolution

---

## Citation

If you use GAPeDNA in your work, please cite:

> Marques V. et al. (2021). GAPeDNA: Assessing and mapping global species gaps in genetic databases for eDNA metabarcoding. *Diversity and Distributions*, 27, 1142–1155. https://doi.org/10.1111/ddi.13142

---

## Credits

- **Development & maintenance:** Virginie Marques
- **Illustration:** P. Lopez (UMR MARBEC)
- **Server deployment:** A. Granier (CEFE)
- **In silico PCR:** [CRABS](https://github.com/gjeunen/reference_database_creator)

---

## License

MIT © Virginie Marques — see [LICENSE](LICENSE) for details.
