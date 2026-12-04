# NZDriving

First-person New Zealand driving simulator (Godot 4). **Current stage: Phase 5, sky,
buildings, hills, trees, landmarks, bridges, tunnels and the ocean.**

**Status (28 November 2026):** On 28 November the game was reported to be working well on
Windows. **Automatic downloading and aerial photos are newer than that report and have not been run in
Godot.**
The self-tests have not been reported since Phase 2.

## Automatic downloading while you drive

Just start driving (**F5**). Missing roads, buildings, trees and hills around and ahead of the
car are fetched, saved on your PC and added to the world while you keep driving. Saved areas are
never fetched again. There is nothing to fill in.

What to know:

- **What is sent:** the game's name and the area wanted, to the free map server run by
  Private.coffee (`overpass.private.coffee`), or, when that one does not answer, to the free
  server at `ovp.dresel.systems`. Like any website, they can see your internet address. Its terms recommend, but do not require, a contact with each request; none is sent.
- Switch **Download map and hills automatically** off to stop automatic downloads.
- Daily limits (counted by UTC date): map 300 requests and 400 MB; hills 2000 files and 250 MB.
- At most one map request runs at a time, at least 10 seconds apart. After a problem it waits
  30 seconds, then longer each time (up to 10 minutes), and tries again.
- The free server can be slow or busy. At high speed you may reach the edge before the new
  squares arrive. How fast it keeps up has not been measured.

## Aerial photos (free, needs your own key)

Real photographs of New Zealand from LINZ Basemaps are laid on the ground and on roofs, which
makes the world look much closer to the real place.

1. In the game press **Esc**, click **Get a free LINZ key** and, on the LINZ page that opens,
   get a free API key. Read LINZ's
   [terms of use](https://www.linz.govt.nz/guidance/data-service/linz-basemaps-guide/linz-basemaps-terms-use)
   while you are there.
2. Copy the key. Back in the game, paste it (**Ctrl+V**) into the box under
   **Aerial photos on ground and roofs**. A whole address containing `api=` also works.
3. Press **Enter**, then **Esc**. Photos appear over the next minute or so: coarse first, then
   sharp near the car.

What to know:

- Without a key nothing is requested and the game looks as before.
- Photos need hills (elevation data), which download automatically.
- The key is saved in `secrets.cfg` on your PC, never in the project. It is sent only to
  `basemaps.linz.govt.nz`. Do not share it or screenshots of it.
- Standard keys expire (about 90 days when checked). The game tells you if LINZ refuses it.
- Daily limits: 20000 photo tiles and 600 MB. Tiles are kept in the `imagery` folder (see
  *Where files are stored*) so they are not downloaded twice. The folder grows as you explore;
  you can delete it at any time. **The terms of use page could not be read while building this,
  so check that keeping copies like this is allowed.**
- Licence CC BY 4.0. A credit is shown in the bottom right corner while photos are visible.
  **Photo credits** in the pause menu opens LINZ's attribution page.
- Photos are flat pictures: seen from the driver's seat they are softer than real life
  (about 0.5 m per dot), trees and parked cars in them lie flat, and tall buildings may not
  line up exactly on their roofs. Walls and the distant landscape do not use photos.

## Street signs

Stop, Give Way, speed limit, pedestrian crossing and street name signs stand beside the
roads. They come from OpenStreetMap, and nothing is guessed:

- **Stop / Give Way** only where the map has a stop or give way point. A junction with no
  such point has no sign. At a junction only the road that ends there gives way.
- **Pedestrian crossing** warnings at mapped zebra and marked crossings, both directions.
- **Speed limits** where a road with a mapped `maxspeed` starts and the road it continues
  from has a different (or no) mapped limit.
- **Street names** on a corner pole at junctions of differently named streets. The lettering
  is made only for blades within 60 m of the car.

New Zealand drives on the left, so signs stand on the left of the traffic that reads them.
Poles are solid. Traffic lights are not done yet.

**Squares you saved before this update are downloaded once more**, automatically, because
they lack the stop, give way and crossing points. It uses the same free server and the same
daily limits as any download. Until a square has been refreshed it shows street names and
speed limits, but not stop, give way or crossing signs.

The sign models are `assets/signs/nz_signs.glb`. If that file cannot be loaded the game runs
without signs and prints a warning. The sign drawings are simplified and are not copies of the
official NZ Transport Agency designs. Street name blades are drawn green with white lettering,
which is the council standard I found (Waimakariri District Council); Christchurch's own
colour was not checked.

### Blender
`tools/blender` builds the sign models, road pictures and a smoothed coupe in Blender 5.2
without opening its window. It has not been run in Blender yet: see `tools/blender/README.md`.
The project works without it.

## Windows setup

1. Go to https://godotengine.org/download/windows/ and download **Godot 4.7.2**,
   the standard Windows 64-bit version (**not** ".NET").
2. Unzip it, for example to `C:\Godot\`. There is no installer.
3. Unzip `NZDriving.zip` to `C:\Games\` so you have `C:\Games\NZDriving\project.godot`.
4. Run `Godot_v4.7.2-stable_win64.exe`.
5. Click **Import**, choose `C:\Games\NZDriving\project.godot`, then confirm the import/open.

## Step 1: run the tests (no internet needed)

1. In the **FileSystem** panel (bottom left), double-click `tests/test_runner.tscn`.
2. Press **F6** (run current scene).
3. Wait about a minute without pressing keys. The window should start with
   **ALL TESTS PASSED**.

If it does not, or the game pauses on an error, copy the text from the window and
from the **Output** and **Debugger** panels and send it to your developer.
Press **F8** to stop.

## Step 2: drive

1. Press **F5**. With saved map data you start in the driver's seat near Cathedral Square.
   An earlier download is split into map sections automatically, without using the internet.
2. With no saved map, click **Download map, buildings and hills**. Roads, buildings and trees come
   from the free public server `overpass-api.de`; hills come from the free AWS Open Data
   Terrain Tiles. This first download needs a click; afterwards, automatic downloading takes over.

## Step 3: download by hand (optional)

Automatic downloading does this for you. The button is still there if you prefer it.

1. While driving, press **Esc** and click **Download buildings, roads and hills around me**.
2. Hills: about 40 to 60 small files the first time. The notice counts them. When the first
   hills arrive, the world pauses for a few seconds while it is rebuilt, and the car is put
   back on the road. Later hills are added while you drive.
3. Buildings, trees, landmarks and bridges: one request covering up to 3 x 3 km around the
   car. Press the button again farther along to get more. **Areas downloaded before this
   version need downloading again** to get trees and landmark detail.

Things to look for: sky with sun and moving clouds; houses with pitched roofs and windows;
the Port Hills to the south; the Southern Alps far to the west (north is the direction of
the midday sun in the game); trees in streets, parks and woods; bridges over the Avon
(a level deck with side walls, water below). The Lyttelton road tunnel is south-east of the
city: it needs map and hills downloaded along the whole route.

How it works and what to expect:

- Only buildings that are mapped in OpenStreetMap appear. Heights and colours are mostly
  estimated.
- Landmarks are as detailed as their OpenStreetMap data: separate building parts, spires,
  domes, towers, colours and materials where mapped. There are no hand-made models.
  Courtyards are not cut out.
- Single trees and tree rows are where they are mapped. Trees inside woods and parks are
  spread evenly (an estimate), with two simple shapes. Forests mapped as multi-part areas
  have no trees. Each map square has at most 6000 trees.
- Hills use elevation data with limited detail. The ground is levelled across roads.
  Rivers and canals sit in shallow channels with an estimated width and depth.
- Bridges and tunnels are built only where hills are downloaded. Heights are even slopes
  between the two ends. Where the elevation data does not show the approach ramps, an
  overpass can sit level with the road under it. Tunnel entrances may stick out from the
  hillside. A long tunnel mapped in several pieces may get wrong heights.
- Beyond the loaded squares the landscape is coarse, with no buildings or roads, out to
  about 150 km (where it has been downloaded).
- The **ocean** appears where hills are downloaded. Where the map is downloaded too, the shore
  follows the OpenStreetMap coastline (to within about 10 m); elsewhere, and far away, it is
  estimated from elevation and may be rough. Waves are drawn on a flat surface, and tides are
  not shown. Driving into the sea puts the car back on a road. To see it, drive east to New
  Brighton or Sumner, downloading the area on the way.
- The **map file import** adds roads and water only. Use the download button for buildings
  and trees.

| Key | Action |
|---|---|
| W | Accelerate (brake while reversing) |
| S | Brake; hold when stopped to reverse |
| A / D | Steer left / right |
| Space | Handbrake |
| Hold right mouse | Look around |
| R | Reset the car onto the nearest road |
| F3 | Show frame rate, loaded map sections, memory and position |
| F11 | Full screen on / off (separate game window only) |
| Esc | Pause menu (download area, map data, licences, quit) |

Arrow keys also steer and drive. New Zealand drives on the left; the driver sits on the right.

### Window size

The game is set to 1920 x 1080. Godot normally shows the game inside the editor's own game
window, where it may be scaled down. For a separate game window: click **Game** at the top of
the editor, open the menu at the top right of the Game bar and turn off
**Embed Game on Next Play**. On a 1920 x 1080 monitor the title bar and taskbar leave less
than the full height, so press **F11** for exact full screen.

### Driving further

The map is stored in 1 km squares. Squares within 2 km of the car are loaded and squares more
than 2.5 km away are freed, with at most 32 in memory.

With automatic downloading on, more map arrives by itself. With it off, a notice appears near
the edge of your saved map. There are also two ways to get more map yourself.

**A. One small area (while driving).** Press **Esc** and click
**Download buildings, roads and hills around me**. One request fetches up to 3 x 3 km around or ahead of the car.
The map server asks for a pause between requests, so the game may count down first and then send
it by itself. Do not click again. The default limits are 100 MB and 20 requests a day with at
least 30 seconds between requests. Hills have their own limits (80 MB, 600 files a day).

**B. A large area from one map file (recommended).**

1. In the game press **Esc**, click **Map data and licences**, then
   **1. Open the map file web page** (Geofabrik's New Zealand page).
2. Download the file ending in `.osm.pbf` (`new-zealand-latest.osm.pbf`) with your browser.
3. Back in the game, choose **2. Area**. Start with **Greater Christchurch (quick trial)**.
4. Click **3. Choose the downloaded file and import** and pick the file.
5. Driving stops while it works. The panel shows the step and percentage, then the number of
   squares, the size on disk and the time taken. Click **Back to driving**.

The whole file is read whatever area you pick, so even the trial takes a while. How long, and
how much disk space Canterbury or the whole country need, has not been measured: try the small
area first. **Cancel import** stops it; squares already written are kept. Importing again with a
newer file updates the map. You can delete the `.osm.pbf` file afterwards.
The Chatham Islands are not included.

Check:

- [ ] Drive towards an area with nothing around: roads and buildings appear.
- [ ] Hills appear farther along without the car jumping.
- [ ] Switch automatic downloading off: the edge notice returns.
- [ ] Press F3. The section count changes as you drive and stays at 32 or less.
- [ ] Import Greater Christchurch. The result appears and you can drive far beyond the centre.
- [ ] No jump or jolt about 1 km from the start (the world re-centres itself there).
- [ ] No long freezes while new roads appear.
- [ ] Street names still show, and driving onto grass shows "(on grass)".

Known limits: one car built from simple shapes; automatic drive/reverse only; no mirrors,
engine sound, damage or traffic; road widths and lane lines
are estimates; underground and upper-level service lanes are left out; distant roads fade
into haze; you always start near Cathedral Square.
Car tuning is in `src/vehicle/vehicle_spec.gd`.

### A world with no people

Cafes, bars and restaurants may have tables, chairs and umbrellas outside; bus stops have a
sign and sometimes a shelter; cars are left in driveways and car parks (never on a road),
some with the driver's door open; there are shopping
trolleys by supermarkets and some litter. Doors, trolleys and litter are not solid.
**Real** (OpenStreetMap): where the places, bus stops and car parks are. **Invented:** the cars,
the furniture, seating at places that do not say, and shelters at stops that do not say.
Models: `tools/assets/make_street_models.py`. Saved squares are fetched once more, quietly,
to add bus stops and car parks.

### Front fences

Houses along town streets get a front fence, wall or hedge with a driveway gap. These are
**invented by the game** (`src/fences/fence_planner.gd`): the downloaded map has no fences, so
they will not match the real ones. About one house in five is left open. Fences are solid.

## Manual download (if the button fails)

The public server is sometimes busy.

The map data panel appears when there is no saved data, or from the pause menu. This method
covers the central Christchurch region set in the config file.

1. In the panel click **Copy query (manual download)**.
2. Open https://overpass-turbo.eu , delete the text on the left, paste, click **Run**.
3. Click **Export** and download the **raw data** from the Overpass API (JSON, not GeoJSON).
4. In the game click **Open data folder**. Save the file there, named exactly
   `christchurch_central.osm.json`.
5. Click **Load saved data**.

## Settings: `config/map_config.json`

- `region`: first download area and world origin. If you change the bounds, also change `id`
  (or click Download again), otherwise the old saved file keeps being used.
- `limits`: daily request and size caps for each source.
- `auto_download`: the server and limits used for automatic map downloading. Do not point it at
  `overpass-api.de`, whose usage policy does not suit automatic downloading by an app.
- `imagery`: the photo address, sharpness (`near_zoom`, `far_zoom`) and daily limits.
- `contact`: optional email or web address sent to the map server to identify you. It is empty
  by default and is used only for the download button, not for automatic downloads.

## Where files are stored

`%APPDATA%\Godot\app_userdata\NZDriving\` holds the downloaded map
(`map_cache`, with 1 km squares in `map_cache\cells_1km`), the hills (`elevation`), the usage
count, `settings.cfg` (your choices), `imagery` (aerial photos) and `secrets.cfg` (your
LINZ key).
These stay outside the project and are never committed.

## Costs

None. The game contacts only free services: two public Overpass map servers (`overpass-api.de`
when you click a button, `overpass.private.coffee` for automatic downloads, with
`ovp.dresel.systems` as its spare), the AWS Terrain
Tiles files and, only if you enter your own free key, LINZ Basemaps. Your internet provider's
data use still counts. The map file is downloaded by your own browser from Geofabrik's free
server. No Google service is contacted; there is no code for it.
