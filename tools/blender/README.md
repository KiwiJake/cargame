# Blender asset pipeline

Builds game assets with Blender 5.2 running without a window ("headless"). Nothing here
is needed to play: the project already contains working sign models and road pictures
made by plain Python. Running this replaces them with Blender's versions.

**Status:** written for Blender 5.2 but not yet run in Blender by its author. The first
run is the test. Each step prints `PASS` or `FAIL`, and a step that fails leaves your
files as they were. `test_build_assets_mock.py` checks the script's own logic against a
stand-in for Blender; it cannot check that Blender accepts each call.

## Run it (Windows)
1. Close the Godot editor (so it does not read half-written files).
2. Open the `tools\blender` folder in File Explorer, click the address bar, type `cmd`, Enter.
3. Type `run_blender_assets.bat` and press Enter. It takes about a minute.
4. Open the project in Godot. It imports the new files by itself.
5. Look at `tools\blender\previews\*.png` to see the signs and the car as Blender drew them.

If it says it cannot find Blender, run
`set BLENDER_EXE=C:\Path\To\blender.exe` first, then `run_blender_assets.bat` again.
If a step shows FAIL, copy the lines from that step and send them to me.

## What it makes
| Step | Command | Result |
|---|---|---|
| signs | `run_blender_assets.bat signs` | `assets/signs/nz_signs.glb` with rounded plate edges and smoothed posts |
| roads | `run_blender_assets.bat roads` | `assets/roads/asphalt_detail.png`, `paint_detail.png` (the game lays these over its road look), and the road kit below |
| roadkit | `run_blender_assets.bat roadkit` | `assets/roads/nz_road_kit.glb`: manhole cover, kerb drain grate and cat's eyes with smoothed edges (a plain version is already supplied) |
| previews | `run_blender_assets.bat previews` | `tools/blender/previews/signs.png`, `car_front.png`, `car_side.png` |
| car | `run_blender_assets.bat car` | **Experimental.** A copy of the Kowhai Coupe with rounded body edges in `vehicles/imported/nz_kowhai_coupe_blender`. The original is not touched. |

The default (no word) runs signs, roads and previews. The car step is separate, and it
refuses to install the copy if any node (wheel, dial, mirror) is missing from it. To
drive it, put `nz_kowhai_coupe_blender` in `vehicles/main_car.txt`. Dials, mirrors and
lights have not been checked in Godot on the Blender copy.

## Why a separate plain-Python path exists
Blender could not be run while this was written, so the signs are also written by
`tools/assets/make_sign_models.py` (Python only) and tested. The sign shapes live in one
file, `tools/assets/signs_common.py`, which both paths read, so they always match.

To change a sign picture: edit `tools/assets/make_sign_textures.py`, run it, then run
`make_sign_models.py` (or the Blender step) again.
