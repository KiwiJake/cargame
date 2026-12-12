# Railways and trains

## What you get

* Real railway track from OpenStreetMap, drawn in the right place: rails (1067 mm gauge),
  sleepers, ballast, bridges, tunnels, level crossings (with crossing signs and, where
  mapped, warning lights), platforms, station name boards, mapped signals and points, and
  overhead masts where the track is tagged as electrified.
* Level crossings that work: where OpenStreetMap says a crossing has lights
  (`crossing:light`), the two pairs of red lamps flash in turn from about 22 seconds before a
  moving train arrives until its end has passed. Where it says there is a barrier
  (`crossing:barrier`), two arms come down 3 seconds after the lights start and go up again
  when the train has passed. Crossings mapped with neither keep only their signs. There is no
  bell yet.
* Trains that run on that track by themselves, stop at stations, keep clear of each other and
  can be heard-free (no sound yet) and driven into by the player's car (they are solid).
* The **Flying Scotsman**: a modelled steam locomotive (4-6-2, apple-green with a red buffer beam, smokebox with a silver door ring, chimney, dome, cab, spoked wheels with rods), its tender and eight maroon-and-cream coaches, with steam puffing from the chimney. It runs as the Christchurch to Waipara service (`flying_scotsman` in `config/rail/trains.json`, `example_main_north_freight` in `services.json`; change `train` there to use it on any other service). Its driving wheels turn and the rods move with its speed; it has the 60103 number and FLYING SCOTSMAN name plates and LNER lettering on the tender. It chuffs (louder and faster with speed), blows its whistle when it pulls away and when a level crossing ahead starts flashing, and level crossings ring a bell while their lights flash. Sounds are in `assets/audio/rail`.
* Smoke: the Flying Scotsman puffs white steam and dark coal smoke from its chimney; diesel locomotives give a thin grey exhaust (the `smoke` and `exhaust` positions in `config/rail/trains.json`).
* Timetables and train types in two files you can edit: `config/rail/services.json` and
  `config/rail/trains.json`. They contain no geography.

## First use (Windows)

1. Start the game and press **F9**. It downloads New Zealand's railways from OpenStreetMap
   in 7 pieces (free, no key), then reads them. This takes a few minutes and the game keeps
   running. The result is saved in your Godot user folder (`%APPDATA%\Godot\app_userdata\<project name>\rail`)
   so it is done once. Press **F3** to see the railway line at the bottom.
2. The map sections are rebuilt with track when the railways have loaded. Drive near a railway.
3. **Shift+F9** downloads every piece again (to update). **F10** rebuilds the railway file from
   the saved pieces and from `rail/import` without using the internet.

## Where the data comes from, and the licence

| Source | Used | Licence / state |
|---|---|---|
| OpenStreetMap | Yes, by default | ODbL 1.0, credit "© OpenStreetMap contributors". Has two-way track, yards, sidings, bridges, tunnels, level crossings, platforms, stations. |
| KiwiRail rail line layer (data.govt.nz / ArcGIS "TIO_KiwiRailLine") | No | Described as "illustrative and indicative only"; licence not confirmed. Single line per route (no yards or sidings). Import it only after checking the terms. |
| LINZ Data Service | No | No railway layer was found or checked. |
| railmap.co.nz | No | A map website, not a data download. |

The downloader only talks to `overpass.private.coffee` (set in `config/map_config.json`,
section `rail`), only when you press F9, and is counted by the same free-use budget as the
other map downloads. No key is needed and nothing is paid.

## Importing your own file (for example KiwiRail or LINZ GeoJSON)

1. Put the `.geojson` file in `rail/import` inside the game's user folder.
2. Next to it put `<same name>.options.json`, for example:

```json
{"kind": "main", "crs": "auto", "licence": "CC BY 4.0", "credit": "Source: ...", "exclusive": false}
```

   * `crs`: `auto`, `wgs84` or `nztm` (NZTM2000, EPSG:2193).
   * `kind`: `main`, `branch`, `industrial` or `service` (how it is drawn and its default speed).
   * `points`: for Point features, what they are: `station`, `crossing`, `signal` or `switch`.
   * `exclusive: true` leaves the OpenStreetMap pieces out so the same line is not drawn twice.
3. Press **F10**.

Lines must share their end points where they join (OpenStreetMap does; some GIS layers do not).

## Timetables

`config/rail/services.json` (or a copy at `rail/services.json` in the user folder, which takes
priority) lists services. Stops are station NAMES that are looked up in the railway data. A
service whose station cannot be found, or whose stations are not joined by track, is skipped
and listed on the F3 screen. Station names in OpenStreetMap were not checked against this
file offline: if one is missing, add an alternative spelling in `names`.

* `every_minutes`: real minutes between trains. Trains already under way are placed on the
  line when the game starts.
* `departures`: game-clock times ("07:15"). The game clock can run much faster than real time,
  but trains always move at real speed.
* `train`: an id from `trains.json`. `dwell`: seconds stopped at that station.

## How trains behave

* They follow the shortest track between their stops, take junctions as the route needs, brake
  for stations and for the track's speed (OpenStreetMap `maxspeed`, otherwise 80 km/h main
  line, 60 branch, 25 industrial, 15 yards and sidings).
* They keep clear of each other (a train stops 20 m short of another one ahead, or of one
  coming the other way on the same track). On a single track two trains meeting head on can
  not pass: one is taken off the line after 90 s and the next departure runs normally.
  There are no signals or passing-loop logic.

## What is not done (so you are not surprised)

* Rail elevation is the terrain elevation: the ground is levelled along the track. Source
  elevations from other datasets are not used. Bridge and tunnel heights are a straight grade
  between their two ends, so they can differ from the ground by a metre or so at the ends.
* Tunnels are drawn as tubes with portal frames, but the terrain is not cut open to show the
  mouth, so on hills a train disappears into the slope.
* Points (switches): junctions are real track geometry. Moving blades are not modelled; a mapped
  switch gets a small marker box only.
* Signals are drawn where mapped but are unlit and not connected to the trains.
* Station buildings are only those already drawn from OpenStreetMap buildings; stations with
  no mapped platform get a name board only. Yards and freight terminals are drawn as the
  tracks that are mapped, with no extra buildings.
* All trains except the Flying Scotsman are placeholder boxes (config/rail/trains.json says so). No sound.
* Not run in Godot yet when this was written: see the test list (F6) for results.
