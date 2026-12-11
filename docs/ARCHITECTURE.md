# NZDriving architecture (researched 26 November 2026)

## Decisions
- Godot 4.7.2 stable, standard build, GDScript, Forward+, Jolt Physics selected.
- No third-party plugins yet.
- World units are metres on the NZTM2000 grid around a local origin (Cathedral Square area).
- Map sources sit behind one provider interface and return the same `MapData`.

## Data flow
    config/map_config.json
      -> provider_registry -> MapProvider (user action or auto_downloader, request_budget)
           -> user://map_cache -> osm_json_parser -> MapData (lat/lon, node ids, tags)
      -> CellStore (1 km map squares on disk)
           -> WorldStreamer -> ChunkBuilder (worker thread) -> RoadChunk (scene)

## Folders
| Path | Contents |
|---|---|
| `src/geo` | Projection and world coordinates |
| `src/map` | Providers, parser, cache, limits, secrets, config |
| `src/view` | Map data panel, driving HUD, pause menu, street-name lookup |
| `tests` | Self-test scene |
| `src/roads` | Road rules, network graph, mesh builder, 3D world and collision |
| `src/vehicle` | Car physics, tyre model, gearbox, appearance, cameras |
| `src/streaming` | Map squares, background building, loading, unloading, origin shift |
| `src/import` | Map file (`.osm.pbf`) reader and importer |
| `src/environment` | Sky, haze and sun |
| `src/buildings` | Building walls, roofs and shader |
| `src/terrain` | Elevation tiles and downloads, ground, distant landscape |
| `src/vegetation` | Tree placement, tree shapes and shader |
| `src/structures` | Bridges, tunnels and tunnel shader |

## Roads (Phase 2)
- Roads connect only at shared OpenStreetMap node ids. A node with three or more segments is an intersection.
- Each segment is a flat strip; joins and intersections are filled with a convex patch.
  Overlaps share one height and a world-space texture.
- Geometry is grouped into 256 m tiles (visual mesh and triangle collision).
- Collision layers: 1 road, 2 ground, 4 test objects. Bodies carry `surface` metadata for tyre grip.
- Without elevation data the world is flat: bridges are at ground level and underground ways
  are skipped.
- Own generator, no road plugin.

## Vehicle (Phase 3)
- The game is cockpit-only: it starts in the car. The earlier map view, street camera and
  outside camera are no longer reachable; their files remain in the project.
- RigidBody3D with four ray-cast wheels: spring, separate compression/extension damping,
  anti-roll bar and bump stop. Physics at 120 Hz with interpolation for smooth drawing.
- Tyres: slip-angle sideways force and a shared grip limit; road and grass differ.
- `vehicle_spec.gd` holds every tuning value, so further vehicles can be added.
- Parameters were checked in a Python simulation of the same equations before porting.

## Streaming (Phase 4; seen starting and driving, self-tests not yet reported)
- Squares are 1 km on the NZTM grid and named by absolute grid position, so they work
  anywhere in New Zealand. Each saved square keeps every way touching it plus a 100 m margin.
- A square is "full" if a download covered it and its margin, otherwise "part".
  A part copy never replaces a full one; part copies are merged.
- Each square builds only the geometry centred inside it, so neighbours do not duplicate.
- Reading and geometry run on one worker thread; scene nodes are added on the main thread,
  two 256 m tiles per physics step. The squares around the start load immediately.
- Load within 2000 m, free beyond 2500 m, at most 32 squares. Haze covers the distance.
- Origin shifting: when the car is 1 km from Godot's zero, the world moves back by a multiple
  of 100 m. The offset is stored in 64-bit numbers, so geographic position stays exact.
- Downloads stay user-initiated, one request for up to 3 x 3 squares, within the daily limits.
  A request made during the required pause is queued and sent once.
- Not done: saved start position, choosing where to start.

## Sky, buildings and terrain (Phase 5; not yet run in Godot)

- `environment/`: procedural sky shader, haze (600 m to 140 km) and sun.
- `buildings/`: OSM outlines become walls and hip, gable or flat roofs; a shader draws the
  windows. Walls are solid (layer 4). Walls crossed by a road are left open. Cells saved
  with full detail are listed in `detail2.cfg`, so older cells can be downloaded again.
- `terrain/`: "terrarium" PNG tiles at zooms 14, 11 and 8, cached in `user://elevation`,
  downloaded only on request. No plugin is needed.
  - Detailed cells: 10 m height grid, levelled across roads; roads and water are cut to the
    grid triangles. Collision uses the same triangles.
  - Distant landscape: one non-uniform grid to 150 km, with Earth curvature, rebuilt every
    1.5 km. Its shader discards the squares covered by detailed cells.
- Not yet done: hand-made landmark models; buildings and trees from the .pbf import.
- LINZ 1 m elevation (nz-elevation, GeoTIFF) remains an option for more detail; Godot cannot
  read it directly.

## Trees, landmarks, bridges and tunnels (not yet run in Godot)

- Landmarks use OpenStreetMap "Simple 3D Buildings" tags (parts, roof shape and height,
  minimum height, colour, material), towers, and outer rings of building relations.
- `vegetation/`: mapped trees and rows, plus an even scatter in woods and parks, kept off
  roads, water and buildings. Drawn with one MultiMesh per shape; trunks are solid.
- `structures/` (only with elevation data): bridge and tunnel ways are taken out of the ground
  road network. Ways sharing nodes form one structure; end heights come from the ground and
  the rest is interpolated. Pieces of at most 15 m are built by the cell holding their middle.
  - Bridges: deck, side walls (omitted where a road crosses at that level) and piers.
  - Tunnels: floor, lit walls and roof, entrance frame. Near the entrances the terrain shader
    discards ground inside the tunnel (at most 32 pieces per cell) and the matching collision
    triangles are removed. The out-of-world reset ignores a car inside a tunnel.
- Rivers and canals cut a channel in the ground mesh. Roads use the uncut height, so approach
  roads do not dip at a bridge.

## Ocean (not yet run in Godot)
- `height_grid.gd` classifies grid points within 100 m of a `natural=coastline` way by side
  (sea on the right of the way), then flood-fills the cell. Without a coastline, ground below
  -0.5 m elevation is sea (also very low ground in downloaded cells with nothing on land).
- Sea points are set to height 0, except within 8 m of an ordinary road.
- The terrain shader draws the water (swell and ripple normals, sky reflection, sun glint,
  surf, sand). The far landscape uses the same shader and is not lowered where it is sea.
- No water physics: a car in the sea with no road under it is reset.
- Elevation data is required; the flat world has no ocean.

## Automatic downloading (not yet run in Godot)
- `src/map/auto_downloader.gd` picks up to 2 x 2 missing squares within 2.2 km of the car or of
  a point 1.5 km ahead, ahead first, and requests them one at a time.
- Server: `overpass.private.coffee`, whose terms allow any project without a fixed rate limit
  (checked 28 November 2026). They recommend a contact in the User-Agent; at the user's request
  the game asks for none and sends only its name. `overpass-api.de` is not used for this: its guidance asks regular
  application use to stay about 100 times below its normal daily allowance, shared by all users.
- Spare server: `ovp.dresel.systems/api-oc` (Oceania only; listed on the OpenStreetMap wiki as
  free with no key, checked 3 December 2026). An empty reply from it is not saved.
- Responses are parsed and saved on a worker thread with its own `CellStore`. The streamer
  starts no new build while files are written.
- New elevation tiles rebuild only the squares they change, then the distant landscape. The car
  moves with the ground if its own square is rebuilt.
- Settings: `auto_download` in `map_config.json`; the switch in `user://settings.cfg`.

## Aerial photos (not yet run in Godot)
- Source: LINZ Basemaps aerial layer, Web Mercator WebP tiles, CC BY 4.0, with the player's own
  free key (`user://secrets.cfg` or the `LINZ_API_KEY` environment variable). Optional: without
  a key nothing is requested. Terms of use page not read (it could not be fetched).
- `src/imagery/photo_tiles.gd` finds the tiles for a 1 km square, joins them on a worker thread
  and gives an affine transform from square position to texture position (the NZTM grid is
  slightly rotated against the web map).
- `aerial_photos.gd`: zoom 18 (2048 px picture) within 500 m of the car, zoom 16 elsewhere in
  loaded squares; at most 4 requests at once, 0.08 s apart; daily limits; disk cache.
- The ground and building shaders take the photo through a per-square material copy. The sea
  keeps its drawn water. Photo memory use is unmeasured (estimated a few hundred MB).

## Map file import (Phase 4; not yet run in Godot)
- `src/import` reads OpenStreetMap `.osm.pbf` files in GDScript on one worker thread; no plugin
  or external program. Only uncompressed and zlib blocks and dense or plain nodes.
- Pass 1 keeps drivable roads and water ways (same choice as downloads); pass 2 finds their
  points by walking two sorted id lists; pass 3 writes the same 1 km square files as downloads.
- Roads are stored whole in every square they come within 100 m of; water ways are cut to the
  nearby stretch.
- The imported area is recorded in `imported_areas.cfg`, so squares with nothing in them
  count as complete and have no file.
- All squares are held in memory before writing. Time, memory and disk use for large areas
  are unmeasured.
- `tests/data/tiny_fixture.pbf` is made-up data; its encoding was checked with Google's
  protobuf library against the published schema.

## Plugin research
| Option | Finding | Decision |
|---|---|---|
| Terrain3D | 1.0.2 lists Godot 4.4 to 4.6+ | Test on 4.7 in Phase 5 |
| 3D Tiles For Godot (Battle Road) | Apache-2.0, says 4.1+, repository shows no releases; 4.7 unverified | Not needed; revisit only for optional 3D tiles |
| Geodot | GPL-3.0, Windows build needs Docker/WSL | Rejected |
| Godot Road Generator | Compatibility not checked | Evaluate in Phase 2; own generator likely needed for OSM |
| VehicleBody3D | Docs: known issues, not designed for realistic physics | Custom raycast suspension on RigidBody3D (Phase 3) |

## Data sources
| Need | Source | Notes |
|---|---|---|
| Roads, water (now) | OpenStreetMap via Overpass | Free, ODbL. Small areas only |
| Aerial photos | LINZ Basemaps | Free, CC BY 4.0, own key; visible attribution required |
| Automatic download while driving | Overpass instance run by Private.coffee | Free, OpenStreetMap data (ODbL). As-is service |
| Roads, country scale | Geofabrik New Zealand extract, imported into 1 km squares | Free, ODbL. Do not use Overpass for bulk data |
| Elevation (now) | Terrain Tiles, AWS Open Data `elevation-tiles-prod`, terrarium PNG | Free, no account; attribution required (ATTRIBUTION.md). Its docs describe the S3 address as meant mainly for use within AWS |
| Elevation (more detail, later) | LINZ 1 m DEM, `s3://nz-elevation` | Free, CC BY 4.0, GeoTIFF; needs a conversion tool (not built) |
| Buildings (now) | OpenStreetMap | Heights from tags, otherwise estimated |
| Google Photorealistic 3D Tiles | Optional, not implemented | Billing needed. Listed price: 1,000 free events/month, then US$6.00 per 1,000 (first tier). Offline use, pre-fetching and deriving models are prohibited |

## Safety rules in code
- Only the auto downloader, the hill downloader and aerial photos (with a key) send requests
  without a click, only while driving with their switch on, and never in the self-test.
- Daily request and byte limits persist; a damaged usage file blocks requests.
- A provider counts as paid unless it declares otherwise. Paid ones are refused unless
  `user://paid_approvals.cfg` approves them. No paid provider exists.
- Keys come from environment variables or `user://secrets.cfg`. This keeps them out of
  Git; it does not encrypt them, and a key shipped in a released game can be extracted.

## Coordinates and large worlds
- Godot docs recommend staying within roughly 2048 to 4096 m of the origin for
  first-person games in the standard build. Origin shifting keeps the car within about 1 km.
- No custom double-precision engine build is planned.
- OSM (WGS84) is treated as NZGD2000. Check alignment when LINZ layers are added.

## Phases and exit tests
1. Foundation: self-tests pass and Christchurch displays on the target PC.
2. Roads: meshes, intersections (shared node ids), bridges/layers, collision.
3. Vehicle: suspension, steering, brake, reverse, handbrake, cockpit, speedometer, pause.
4. Streaming: tiles load and unload with a memory ceiling.
5. Environment: terrain, buildings, vegetation, landmarks.
6. New Zealand: regional data pipeline, both islands.
7. Polish.

Known Phase 1 limits: flat map; water drawn from lines and way outlines only
(multipolygon relations such as large lakes or wide river areas are not loaded).

## Sources
- https://godotawesome.com/godot-versions/
- https://godotengine.org/download/preview/
- https://github.com/TokisanGames/Terrain3D/releases
- https://github.com/Battle-Road-Labs/3D-Tiles-For-Godot
- https://github.com/boku-ilen/geodot-plugin
- https://docs.godotengine.org/en/stable/classes/class_vehiclebody3d.html
- https://docs.godotengine.org/en/4.7/tutorials/physics/large_world_coordinates.html
- https://wiki.openstreetmap.org/wiki/Overpass_API
- https://osmfoundation.org/wiki/Attribution
- https://wiki.openstreetmap.org/wiki/PBF
- https://download.geofabrik.de/australia-oceania/new-zealand.html
- https://registry.opendata.aws/nz-elevation/
- https://www.linz.govt.nz/products-services/data/licensing-and-using-data/attributing-linz-data
- https://developers.google.com/maps/billing-and-pricing/pricing
- https://developers.google.cn/maps/documentation/tile/policies?hl=en
- https://registry.opendata.aws/terrain-tiles/
- https://github.com/tilezen/joerd/blob/master/docs/formats.md
- https://github.com/tilezen/joerd/blob/master/docs/attribution.md
- https://github.com/tilezen/joerd/blob/master/docs/use-service.md

## Railways (src/rail)

`rail_network.gd` (data, junction graph, routing, saving) <- `rail_importer.gd` (Overpass JSON and GeoJSON, NZTM or WGS84) <- `rail_downloader.gd` (free, band by band, budgeted).
`rail_planner.gd` makes one cell's track mesh and collision inside `ChunkBuilder` (worker thread); `RoadChunk._add_rails` attaches it.
`train_sim.gd` is the timetable and movement, with no nodes; `train_meshes.gd` and `rail_system.gd` draw and load. Config: `config/rail/*.json`. See `docs/RAIL.md`.
