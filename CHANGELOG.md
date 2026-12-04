# Changelog

All notable changes to this project will be documented in this file.

## [2.0.0] - 2026-12-04

Major release: new data format and data layer (Parquet + DuckDB instead of `.Rdata`), new
reference database and data pipeline. Data from earlier versions can no longer be read.

### Changed

- Reference database updated to MIDORI2 GenBank 274 (2026-11-12), generated with
  the updated CRABS v1.14 pipeline of `Generate_data_GAPeDNA` (MIDORI2 is now
  downloaded from Zenodo)
- More efficient data: the app reads only the Parquet files written by
  `Generate_data_GAPeDNA` in `data/` (33 MB instead of 113 MB of `.Rdata`),
  with no build step; small tables are loaded into an in-memory DuckDB at
  startup (< 1 s), sequences are read on demand
  - region polygons stored as GeoParquet in `data/layers/`
  - `.Rdata` exports, `gapedna.duckdb`, `geometries.rds` and
    `data-raw/build_db.R` no longer used
- `datasets.csv` and `primer_targets.csv` moved from `data-raw/` to `data/`;
  primer targets are checked against the data at startup

### Added

- Primer `Taberlet_12S_Chon01` (Elasmobranches)
- Extract sequences pane: column `Species_NCBI`, the name under which each sequence is stored in the
  reference database
- IUCN categories EX (Extinct) and EW (Extinct in the Wild) coloured in the species tables; the table
  caption is now a colour legend of all categories (pastel versions of the official IUCN colours)

### Fixed

- Extract sequences pane: species sequenced under a synonym (e.g. *Epinephelus quoyanus*, sequenced as
  *Epinephelus quoyans* in NCBI) were marked as sequenced but returned no sequence (289 species, 2,746
  species x primer pairs); their sequences are now found through `data/species_names.parquet`
- IUCN: old "Lower Risk" categories (LR/nt, LR/lc) mapped to NT and LC again, as before 1.2.0
- DD (Data Deficient) and "Not evaluated" now have different colours
- Extract sequences pane: an uploaded file that can't be used (empty, missing columns, separated by `;`,
  unknown primers) now gives a clear message instead of an error
- Extract sequences pane: the downloaded file is named after the uploaded file even when its name
  contains "csv" (e.g. `my_csv_species.csv` gave `my_with_sequences.csv`)

## [1.2.0] - 2026-03-05

### Changed

- Reference database updated to Midori GenBank 269 (2025-12-09) generated via
  CRABS v1.14 in silico PCR (replaces ecoPCR/ENA pipeline)
- Elasmobranches are now added, spatially and with the main primers used 
  for their detection
- IUCN Red List data refreshed (2026-03-05) using rredlist API v4; family
  classification now uses COL/GBIF backbone taxonomy
- Number of mismatches in the primers region is no longer displayed as the functionality 
  is not yet implemented in CRABS

## [1.1.2] - 2024-03-13

- Update to reference database ENA June 2023 (downloaded November 2023)

## [1.1.1] - 2022-02-25

### Changed 

- Update to reference database ENA June 2021
- Updated infos pane

## [1.1.0] - 2022-02-10

### Added 

- Operational extract sequence pane 

## [1.0.1] - 2021-02-25

### Added

- Reference database version in sidebar
- Organisation in panes
- Empty extract sequences pane

### Changed

- Title to add version number
- Improve aesthetics
- Update ENA reference database to 143 (Mars 2020)
- Improved data organisation

## [1.0.0] - 2020-07-15

### Added

- Release of operational GAPeDNA
