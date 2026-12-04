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
  
  # Percentage of sequenced species per region for the chosen taxon, resolution & primer, as spatial object
  datasetInput <- reactive({ 
    # Verify the input or not null before selection
    req(input$taxon_chosen, input$resolution_chosen, input$the_marker)
    # Map layer corresponding to the chosen dataset
    layer_chosen <- datasets %>%
      dplyr::filter(taxa == input$taxon_chosen, resolution == input$resolution_chosen) %>%
      pull(layer)
    req(length(layer_chosen) == 1)
    # Get dataset
    stats <- dbGetQuery(con, "
      SELECT region AS RegionName, n_tot AS nombre_tot, n_seq AS nombre_seq, pct_seq AS pourcent_seq
      FROM region_stats
      WHERE taxa = ? AND resolution = ? AND marker = ?",
      params = list(input$taxon_chosen, input$resolution_chosen, input$the_marker))
    geometries[[layer_chosen]] %>%
      inner_join(stats, by = "RegionName")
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
  
  # Swap the polygons when the dataset changes, without reloading the map tiles
  observe({
    data_map <- datasetInput()
    # Labels in %
    labels <- sprintf(
      "<strong>%s</strong><br/>%g %% sequenced <br/> %g / %g sequenced species",
      data_map$RegionName, data_map$pourcent_seq, data_map$nombre_seq, data_map$nombre_tot) %>% 
      lapply(htmltools::HTML)
    # Print polygons
    leafletProxy("map", data = data_map) %>%
      clearShapes() %>%
      addPolygons(
        layerId = ~RegionName, group = "continuous",
        smoothFactor = 1, fillOpacity = 1,
        fillColor = ~conpal(pourcent_seq),
        weight = 1,
        opacity = 1,
        color = "grey",
        dashArray = "1",
        highlight = highlightOptions(
          weight = 5,
          color = "#666",
          dashArray = "",
          fillOpacity = 1,
          bringToFront = TRUE
        ),
        label = labels,
        labelOptions = labelOptions(
          style = list("font-weight" = "normal", padding = "3px 8px"),
          textsize = "15px",
          direction = "auto"
        )
      )
  })
  
  
  # ------- The reactive table ------ # 
  
  # Clickable object: create a null reactive value to store the ID of the layer
  SelectedID <- reactiveVal(NULL)
  
  # Observe statement
  observe({
    event <- input$map_shape_click
    req(event)
    SelectedID(event$id)
    #print(event$id) # Verification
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
      SELECT Marker, Species, Species_NCBI, forward_mismatch, reverse_mismatch, sequence
      FROM (
        SELECT marker AS Marker, species AS Species, species AS Species_NCBI, seq_order,
               forward_mismatch, reverse_mismatch, sequence
        FROM sequences WHERE marker ", in_markers, "
        UNION ALL
        SELECT q.marker, n.species, q.species, q.seq_order, q.forward_mismatch, q.reverse_mismatch, q.sequence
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
  
  # Download the sequence table
  # Check the name -- input thing but before the .csv
  output$download_sequences <- downloadHandler(
    filename = function() {
      paste(strsplit(as.character(input$datafile_forseq), ".csv")[[1]], "_with_sequences", ".csv", sep = "")
    },
    content = function(file) {
      write.csv(data_seq_download(), file, row.names = FALSE)
    }
  )
  
}
