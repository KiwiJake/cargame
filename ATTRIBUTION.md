# Data and software credits

| Item | Used now | Licence | Required credit |
|---|---|---|---|
| OpenStreetMap data | Yes | ODbL 1.0 | "© OpenStreetMap contributors", link https://www.openstreetmap.org/copyright |
| Geofabrik map extract | Optional download | ODbL 1.0 (OpenStreetMap data) | Same as OpenStreetMap; thank Geofabrik for hosting |
| Godot Engine | Yes | MIT | Include Godot's licence notice in released builds |
| LINZ Basemaps aerial imagery | Optional (own key) | CC BY 4.0 | "LINZ CC BY 4.0 © Imagery Basemap contributors", link https://www.linz.govt.nz/data/linz-data/linz-basemaps/data-attribution (shown on screen) |
| Terrain Tiles (AWS Open Data, `elevation-tiles-prod`) | Yes | Mix of open sources; attribution required | See below |

## Terrain credits

From https://github.com/tilezen/joerd/blob/master/docs/attribution.md

- New Zealand terrain data Copyright 2011 Crown copyright (c) Land Information
  New Zealand and the New Zealand Government (All rights reserved).
- United States 3DEP (formerly NED) and global GMTED2010 and SRTM terrain data
  courtesy of the U.S. Geological Survey.
- Global ETOPO1 terrain data U.S. National Oceanic and Atmospheric Administration.

Automatic map downloads are served free of charge by Private.coffee
(https://overpass.private.coffee/), with a spare free server at
https://ovp.dresel.systems/.

Building outlines come from OpenStreetMap (covered by the OpenStreetMap row).

If you share the game together with map data, ODbL conditions apply to that data
(including share-alike for a modified database). Review this before any release.
No map data is stored in this repository.

## Street signs and road pictures

The sign drawings and the road pictures in `assets/signs` and `assets/roads` were made for
this project by the scripts in `tools/assets` and `tools/blender`. The sign lettering was drawn
with Liberation Sans Bold (SIL Open Font License) as a stand-in for the road sign typeface.
Stop, Give Way, speed limit, crossing and street name points come from OpenStreetMap
(covered by the OpenStreetMap row above).
