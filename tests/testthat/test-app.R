# The app starts and its main reactives return data (no browser needed)

app <- shiny::shinyAppDir(app_dir)  # runs global.R, including its checks of primer_targets.csv

test_that("the UI builds", {
  env <- new.env()
  ui <- withr::with_dir(app_dir, {
    sys.source("global.R", envir = env)  # ui.R uses the packages and objects of global.R
    source("ui.R", local = env)$value
  })
  dbDisconnect(env$con, shutdown = TRUE)
  expect_s3_class(ui, "shiny.tag.list")
})

test_that("World maps: every taxon x resolution x primer gives a map", {
  shiny::testServer(app, {
    for (i in seq_len(nrow(datasets))) {
      d <- datasets[i, ]
      markers <- primer_targets$marker[primer_targets$taxa == d$taxa]
      expect(length(markers) > 0, paste(d$taxa, ": no primer in primer_targets.csv"))
      for (m in markers) {
        session$setInputs(taxon_chosen = d$taxa, resolution_chosen = d$resolution, the_marker = m)
        map <- datasetInput()
        expect(inherits(map, "sf") && nrow(map) > 0, paste(d$taxa, "/", d$resolution, "/", m, ": empty map"))
      }
    }
  })
})

test_that("World maps: clicking a region gives its species table", {
  shiny::testServer(app, {
    d <- datasets[1, ]
    m <- primer_targets$marker[primer_targets$taxa == d$taxa][1]
    session$setInputs(taxon_chosen = d$taxa, resolution_chosen = d$resolution, the_marker = m)
    region <- datasetInput()$RegionName[1]
    session$setInputs(map_shape_click = list(id = region))
    tab <- table_display()
    expect_gt(nrow(tab), 0)
    expect_true(all(tab$RegionName == region))
    expect_true(all(tab$Sequenced %in% c("Yes", "No")))
    expect_true(all(tab$IUCN %in% names(iucn_colours)))
  })
})

test_that("Extract sequences: an uploaded table gets its sequences, synonyms included", {
  # A species sequenced under a synonym (data/species_names.parquet), and one of its primers
  syn <- read_pq("species_names.parquet", "
    SELECT n.species, n.ncbi_species, min(q.marker) AS marker
    FROM t n JOIN read_parquet('SEQ') q ON q.species = n.ncbi_species
    GROUP BY ALL ORDER BY n.species LIMIT 1" |> sub("SEQ", data_path("sequences.parquet"), x = _))
  skip_if(nrow(syn) == 0, "no species sequenced under a synonym")
  upload <- withr::local_tempfile(fileext = ".csv")
  write.csv(data.frame(Species = syn$species, Marker = syn$marker, IUCN = "LC", Sequenced = "Yes"),
            upload, row.names = FALSE)
  shiny::testServer(app, {
    session$setInputs(datafile_forseq = list(name = "upload.csv", datapath = upload))
    out <- data_seq_download()
    expect_gt(nrow(out), 0)
    expect_true(all(!is.na(out$sequence)))
    expect_true(syn$ncbi_species %in% out$Species_NCBI)  # sequences stored under the synonym are found
  })
})

test_that("Extract sequences: an unusable upload gives a clear message", {
  marker <- read_pq("primers.parquet")$marker[1]
  upload <- function(lines) {
    f <- withr::local_tempfile(fileext = ".csv", .local_envir = parent.frame(2))
    writeLines(lines, f)
    f
  }
  cases <- list(
    "could not be read or is empty" = upload(character(0)),
    "Missing: IUCN, Sequenced" = upload(c("Species,Marker", paste0("Gadus morhua,", marker))),
    "separated by ';'" = upload(c("RegionName;Marker;Species;IUCN;Sequenced", paste0("X;", marker, ";Gadus morhua;LC;Yes"))),
    "None of the primers" = upload(c("Species,Marker,IUCN,Sequenced", "Gadus morhua,Not_a_primer,LC,Yes"))
  )
  shiny::testServer(app, {
    for (message in names(cases)) {
      session$setInputs(datafile_forseq = list(name = "upload.csv", datapath = cases[[message]]))
      expect_error(data_seq_download(), message, fixed = TRUE, class = "shiny.silent.error")
    }
  })
})
