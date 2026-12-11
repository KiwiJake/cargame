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

## Railways

Track, bridges, tunnels, level crossings, platforms, stations, signals and points come from
OpenStreetMap (covered by the OpenStreetMap row above: ODbL 1.0, "© OpenStreetMap
contributors"). They are downloaded on request (F9) and saved on the player's own computer
under `user://rail`; nothing is stored in this repository.

KiwiRail and LINZ layers are NOT used by default. The KiwiRail rail line layer published
through the New Zealand open data catalogue is described by its publisher as "illustrative
and indicative only", and its licence terms could not be confirmed when this was written.
You may import such a file yourself (see `docs/RAIL.md`), but check its licence and add its
credit text in the file's `.options.json` first. The credit is saved with the data.

Trains, train routes and timetables are made up for the game (config/rail/*.json). They are
not KiwiRail, Auckland Transport or Metlink timetables. The train shapes are placeholders.
