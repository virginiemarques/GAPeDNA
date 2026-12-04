# Libraries, data connection and shared objects are set in global.R

# SERVER
function(input, output, session){
  
  # ----------------------------------------------------------------------------------------------------------- # 
  # PANEL 1 
  # ----------------------------------------------------------------------------------------------------------- # 
  
  # ------- UI dynamic choices --------- # 
  
  # Geo choice
  output$control_resolution <- renderUI({
    selectInput("resolution_chosen", label = "Choose a geographic resolution", 
                choices = datasets %>% dplyr::filter(taxa == input$taxon_chosen) %>% dplyr::select(resolution) %>% pull())
  })
  
  # Primers designed for the chosen taxon (data/primer_targets.csv)
  taxon_primers <- reactive({
    req(input$taxon_chosen)
    primers_type %>%
      dplyr::filter(marker %in% primer_targets$marker[primer_targets$taxa == input$taxon_chosen])
  })
  
  # Keep the current choice when it is still available
  keep_selected <- function(current, choices, default = choices[1]) {
    if (!is.null(current) && current %in% choices) current else default
  }
  
  # Position choice: only positions with a primer for the chosen taxon
  output$control_position <- renderUI({
    choices <- unique(taxon_primers()$marker_position)
    selectInput("marker_position", label = "Choose a mitochondrial position", choices = choices,
                selected = keep_selected(isolate(input$marker_position), choices,
                                         default = if ("12S" %in% choices) "12S" else choices[1]))
  })
  
  # Marker choice
  output$control_marker <- renderUI({
    req(input$marker_position)
    choices <- taxon_primers() %>% dplyr::filter(marker_position == input$marker_position) %>% pull(marker)
    selectInput("the_marker", label = "Choose a primer pair", choices = choices,
                selected = keep_selected(isolate(input$the_marker), choices))
  })
  
  # ------- Dataset --------- # 
  
  # Map layer corresponding to the chosen taxon & resolution
  layer_chosen <- reactive({
    req(input$taxon_chosen, input$resolution_chosen)
    layer <- datasets %>%
      dplyr::filter(taxa == input$taxon_chosen, resolution == input$resolution_chosen) %>%
      pull(layer)
    req(length(layer) == 1)
    layer
  })

  # Percentage of sequenced species per region for the chosen taxon, resolution & primer.
  # Skipped while the primer is still the one of the previous taxon (the primer list is being updated)
  region_stats <- reactive({
    req(layer_chosen(), input$the_marker %in% taxon_primers()$marker)
    dbGetQuery(con, "
      SELECT region AS RegionName, n_tot AS nombre_tot, n_seq AS nombre_seq, pct_seq AS pourcent_seq
      FROM region_stats
      WHERE taxa = ? AND resolution = ? AND marker = ?",
      params = list(input$taxon_chosen, input$resolution_chosen, input$the_marker))
  })

  # The regions drawn on the map (those with a polygon) and their values
  datasetInput <- reactive({
    stats <- region_stats()
    stats[stats$RegionName %in% region_shapes[[paste(input$taxon_chosen, input$resolution_chosen, sep = " / ")]]$ids, ]
  })
  
  # -------- Map Leaflet ------ # 

  # Color palette
  conpal <- colorNumeric(palette = "YlOrRd", domain = c(0,100))
  
  # The leaflet map: base map drawn once, polygons are updated below
  output$map <- renderLeaflet({
    leaflet() %>%
      addProviderTiles(
        "Esri.WorldStreetMap",
        options = providerTileOptions(
          minZoom = 1,
          maxZoom = 500
        )
      ) %>%
      setView(lat = 10, lng = 0, zoom = 2) %>%
      addLegend(
        conpal, 
        c(0,100),
        opacity = 1, 
        title = "Percentage of <br>species sequenced",
        position = "bottomright"
      )
  }) # End of leaflet
  
  # Labels in %
  region_labels <- function(d) {
    sprintf("<strong>%s</strong><br/>%g %% sequenced <br/> %g / %g sequenced species",
            d$RegionName, d$pourcent_seq, d$nombre_seq, d$nombre_tot)
  }

  # Update the polygons, without reloading the map tiles. The polygons (up to 2 MB) are sent to the browser only
  # when the taxon or the resolution changes: the regions of a taxon & resolution are the same for all primers,
  # so a new primer only recolours them and updates their labels in place (www/restyle.js): the map, its tiles
  # and its zoom stay as they are. The waiting wheel is shown while new polygons are computed and drawn.
  drawn <- NULL  # taxon & resolution whose polygons are on the map
  observe({
    stats <- region_stats()
    shown <- c(input$taxon_chosen, input$resolution_chosen)
    if (identical(shown, drawn)) {
      session$sendCustomMessage("restyle_regions", list(
        ids = as.list(stats$RegionName),
        colors = as.list(conpal(stats$pourcent_seq)),
        labels = as.list(region_labels(stats))))
      return()
    }
    drawn <<- shown
    showSpinner("map")  # hidden by the last leaflet call below, once the polygons are drawn
    # Polygons converted at startup for all sessions (global.R); stats in the same order
    shapes <- region_shapes[[paste(input$taxon_chosen, input$resolution_chosen, sep = " / ")]]
    stats <- stats[match(shapes$ids, stats$RegionName), ]
    # Print polygons: what addPolygons() sends, with the polygons already converted
    leafletProxy("map") %>%
      clearShapes() %>%
      invokeMethod(
        NULL, "addPolygons", shapes$json,
        stats$RegionName,  # layerId
        "continuous",      # group
        c(pathOptions(), list(stroke = TRUE, color = "grey", weight = 1, opacity = 1, fill = TRUE,
                              fillColor = conpal(stats$pourcent_seq), fillOpacity = 1, dashArray = "1",
                              smoothFactor = 1, noClip = FALSE)),
        NULL, NULL,        # popup, popupOptions
        lapply(region_labels(stats), htmltools::HTML),
        labelOptions(
          style = list("font-weight" = "normal", padding = "3px 8px"),
          textsize = "15px",
          direction = "auto"
        ),
        highlightOptions(
          weight = 5,
          color = "#666",
          dashArray = "",
          fillOpacity = 1,
          bringToFront = TRUE
        )
      ) %>%
      invokeMethod(NULL, "hideSpinner")  # www/restyle.js
  })
  
  
  # ------- The reactive table ------ # 
  
  # Clickable object: create a null reactive value to store the ID of the layer
  SelectedID <- reactiveVal(NULL)
  
  # Observe statement
  observe({
    event <- input$map_shape_click
    req(event)
    SelectedID(event$id)
  })
  
  # The table: species of the selected polygon, with IUCN category and sequencing status for the chosen primer
  table_display <- reactive({
    req(input$taxon_chosen, input$resolution_chosen, input$the_marker, SelectedID())
    dbGetQuery(con, "
      SELECT o.region AS RegionName,
             ? AS Marker,
             o.species AS Species,
             COALESCE(i.iucn, 'Not evaluated') AS IUCN,
             CASE WHEN s.species IS NULL THEN 'No' ELSE 'Yes' END AS Sequenced
      FROM occurrence o
      LEFT JOIN iucn i ON i.species = o.species
      LEFT JOIN species_sequenced s ON s.species = o.species AND s.marker = ?
      WHERE o.taxa = ? AND o.resolution = ? AND o.region = ?
      ORDER BY o.species",
      params = list(input$the_marker, input$the_marker,
                    input$taxon_chosen, input$resolution_chosen, SelectedID())) %>%
      mutate(IUCN = as.factor(IUCN),
             Sequenced = as.factor(Sequenced))
  })
  
  # Print the DT table
  output$tableau = DT::renderDataTable({
    # Verif
    req(SelectedID())
    
    # Table
    datatable(table_display(), 
              class = 'cell-border stripe', 
              options = list(columnDefs = list(list(className = 'dt-center', targets = "_all"))),
              rownames = FALSE,
              filter='top', 
              caption = iucn_legend()) %>%
      formatStyle('Sequenced',
                  backgroundColor = styleEqual(c("No","Yes"), c('#F7FBFF', '#abf9bc'))) %>% 
      formatStyle('IUCN',
                  backgroundColor = styleEqual(names(iucn_colours), unname(iucn_colours)))
    
  })
  
  
  # ------ The download button ----- # 
  
  # Download options
  output$download <- downloadHandler(
    filename = function() {
      paste(input$taxon_chosen, "_", input$the_marker, "_", SelectedID(), ".csv", sep = "")
    },
    content = function(file) {
      write.csv( table_display(), file, row.names = FALSE)
    }
  )
  
  # ----------------------------------------------------------------------------------------------------------- # 
  # PANEL 2
  # ----------------------------------------------------------------------------------------------------------- # 
  
  # Read the uploaded table (the CSV downloaded from the World maps pane), with a clear message if it can't be used
  upload_columns <- c("Species", "Marker", "IUCN", "Sequenced")
  dataframe_sequence <- reactive({
    req(input$datafile_forseq)
    data <- tryCatch(read.csv(input$datafile_forseq$datapath, stringsAsFactors = FALSE, strip.white = TRUE),
                     error = function(e) NULL)
    validate(need(!is.null(data) && nrow(data) > 0,
                  "The file could not be read or is empty. Upload the CSV table downloaded from the World maps pane."))
    missing <- setdiff(upload_columns, names(data))
    validate(need(length(missing) == 0, paste0(
      "The file must contain the columns ", paste(upload_columns, collapse = ", "),
      " (as in the table downloaded from the World maps pane). Missing: ", paste(missing, collapse = ", "), ".",
      if (ncol(data) == 1 && grepl(";", readLines(input$datafile_forseq$datapath, n = 1, warn = FALSE)))
        " The file seems to be separated by ';': save it with ',' as separator." else "")))
    unknown <- setdiff(unique(data$Marker), primers_type$marker)
    validate(need(length(unknown) < length(unique(data$Marker)), paste0(
      "None of the primers of column Marker are in GAPeDNA (", paste(head(unknown, 5), collapse = ", "), "). ",
      "Use the primer names of the World maps pane.")))
    data
  })
  
  # Sequences of the in silico PCR for the marker(s) of the uploaded table.
  # Species = name of the occurrence data; Species_NCBI = name under which the sequence is stored in the
  # reference database: a species sequenced under a synonym also gets the sequences of that synonym (species_names)
  ecopcr_for_marker <- reactive({
    markers <- unique(dataframe_sequence()$Marker)
    in_markers <- paste0("IN (", paste(rep("?", length(markers)), collapse = ", "), ")")
    dbGetQuery(con, paste0("
      SELECT Marker, Species, Species_NCBI, sequence
      FROM (
        SELECT marker AS Marker, species AS Species, species AS Species_NCBI, seq_order, sequence
        FROM sequences WHERE marker ", in_markers, "
        UNION ALL
        SELECT q.marker, n.species, q.species, q.seq_order, q.sequence
        FROM sequences q JOIN species_names n ON n.ncbi_species = q.species
        WHERE q.marker ", in_markers, "
      )
      ORDER BY Marker, Species, Species_NCBI, seq_order"),
      params = as.list(c(markers, markers)))
  })
  
  # Merge sequence and occurrence data for download
  data_seq_download <- reactive({
    # Check input exists
    req(input$datafile_forseq)
    # Proceed to add sequences
    dataframe_sequence() %>%
      left_join(ecopcr_for_marker(), by = c("Species", "Marker"), relationship = "many-to-many") %>%
      mutate(IUCN = as.factor(IUCN),
             Sequenced = as.factor(Sequenced))
  })
  
  # Print table with DT - handle long sequences (dont print if too long)
  
  output$table_output_sequences <- DT::renderDataTable({
    datatable(data_seq_download(), 
      class = 'cell-border stripe', 
      rownames = FALSE,
      caption = htmltools::tags$caption(
        style = 'caption-side: bottom; text-align: center;',
        'Sequences are truncated for visualization purposes but are complete in the downloaded file'),
      filter='top',
       options = list(
         columnDefs = list(list(
           className = 'dt-center',
           targets = "_all",
           filter='top', 
           render = JS(
             "function(data, type, row, meta) {",
             "return type === 'display' && typeof data === 'string' && data.length > 40 ?",
             "'<span title=\"' + data + '\">' + data.substr(0, 6) + '...</span>' : data;",
             "}")
         ))), callback = JS('table.page(3).draw(false);')) %>%
      formatStyle('Sequenced',
                  backgroundColor = styleEqual(c("No","Yes"), c('#F7FBFF', '#abf9bc'))) %>% 
      formatStyle('IUCN',
                  backgroundColor = styleEqual(names(iucn_colours), unname(iucn_colours)))
  })
  
  # Download the sequence table, named after the uploaded file
  output$download_sequences <- downloadHandler(
    filename = function() {
      paste0(tools::file_path_sans_ext(input$datafile_forseq$name), "_with_sequences.csv")
    },
    content = function(file) {
      write.csv(data_seq_download(), file, row.names = FALSE)
    }
  )
  
}
