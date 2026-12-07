// World maps: recolour the regions and update their labels when only the primer changes,
// without sending their polygons again (message sent by server.R)
Shiny.addCustomMessageHandler("restyle_regions", function (msg) {
  var widget = HTMLWidgets.find("#map");
  if (!widget) return;
  var layers = widget.getMap().layerManager;
  for (var i = 0; i < msg.ids.length; i++) {
    var layer = layers.getLayer("shape", msg.ids[i]);
    if (layer) {
      layer.setStyle({ fillColor: msg.colors[i] });  // the hover highlight restores the outline only
      layer.setTooltipContent(msg.labels[i]);
    }
  }
});

// World maps: hide the waiting wheel once the polygons are drawn. Called by server.R as the last leaflet call
// of an update, so it runs after the polygons, also when leaflet keeps them until the map is first displayed.
// shinycssloaders hides the wheel of an output when that output gets a new value (shiny:value event).
LeafletWidget.methods.hideSpinner = function () {
  $(this.getContainer()).trigger("shiny:value");
};
