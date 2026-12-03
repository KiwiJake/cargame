# NZDriving car importer

Turns one Assetto Corsa car folder into a Godot 4 test vehicle. It is separate from the
main game: it adds `tools/car_importer/` and `vehicles/`, and changes no existing file.

**Status:** the Python side is tested with a made-up car. The Godot scripts in
`vehicles/runtime/` have **not been run in Godot yet**.

## Set up (Windows, once)

1. Close Godot. Copy your `NZDriving` folder somewhere safe (or make a Git checkpoint).
2. Unzip the add-on into the `NZDriving` folder (the one holding `project.godot`).
   If Windows asks to replace a file, press Cancel: nothing should need replacing
   on a first install.
3. Install Python 3.9 or newer from https://www.python.org/downloads/ .
   Tick **Add python.exe to PATH**.
4. Open Command Prompt and run: `py -m pip install pillow`

## Try the made-up car first

1. Double-click `tools\car_importer\import_car.bat`, type `4`, press Enter.
2. Open the project in Godot and wait for it to finish importing.
3. In the FileSystem panel open `vehicles/runtime/test_drive.tscn` and press **F6**.

The car is a plain blue box shape. Check:

| Check | Expected |
|---|---|
| Size | The orange cube is 1 m wide; grid lines are 10 m apart |
| Direction | **W** drives forwards; `NZ FRONT` plate leads (press **C** for outside view) |
| Not mirrored | Plate text reads correctly; driver sits on the right |
| Wheels | **M** shows red dots at the wheel centres; wheels spin about them |
| Steering | **A** turns the front wheels and steering wheel left |
| Brake clamps | Red clamps steer but do not spin |
| Errors | No red text on screen or in the Godot Output and Debugger panels |

## Import a real car

Use only cars you made, or whose rights holders allow this use. A free download is not
permission, and a mod team cannot give permission for a model taken from another game.

1. Unzip **one** car folder somewhere outside the project.
2. Run `import_car.bat`, choose `1` (inspect). It only reads the car and writes a report to
   `tools\car_importer\reports\`.
3. Choose `2`, then fill in the new `PERMISSION.txt` and keep the proof.
4. Choose `3` to import. If a game studio is named in the car's credits, the import stays
   blocked unless `permission_from` names that studio.

The permission check records what you write. It cannot tell whether it is true.

Command line (from the `NZDriving` folder):

    py tools\car_importer\import_car.py inspect "D:\cars\my_car"
    py tools\car_importer\import_car.py permission "D:\cars\my_car"
    py tools\car_importer\import_car.py import "D:\cars\my_car" --skin red --max-texture 2048
    py tools\car_importer\import_car.py demo

Options for `import`: `--skin`, `--max-texture`, `--keep-variants`, `--keep-normal-green`,
`--overwrite`, `--project`.

## What you get

`vehicles/imported/<car>/` holds `car.glb`, `car_data.json`, `report.md` and
`vehicle.tscn`. A `.gitignore` there keeps imported cars out of Git.

To create the car from code, call `load_car(folder)` before `place()`.

## Drive an imported car in the main game

Put the car's folder name (from `vehicles/imported/`) in `vehicles/main_car.txt`, then
press **F5**. Make the file empty to get the normal car back. This needs the updated
`src/main.gd`, and has **not been run in Godot yet**.

## How it works

| File | Job |
|---|---|
| `acimport/kn5.py` | Reads KN5 versions 5 and 6 (own reader, Python standard library) |
| `acimport/carfiles.py` | Finds the model, skins, menu data, driver position |
| `acimport/components.py` | Wheels, steering wheel, lights, glass, panels, interior |
| `acimport/materials.py` | Textures and approximate materials (needs Pillow) |
| `acimport/glb.py` | Writes GLB with the node tree; renames names Godot would treat specially |
| `acimport/physics.py` | Reads figures and turns them into values for `vehicle_spec.gd` |
| `acimport/rights.py` | Permission check |
| `acimport/report.py` | Missing textures and components, and where each value came from |

Parts are recognised by Assetto Corsa node names (`WHEEL_LF`, `SUSP_LF`, `DISC_LF`,
`STEER_HR`, `COCKPIT_HR`) and, for lights, glass and panels, by words in mesh and material
names. Check those lists in the report.

## Limits

- Encrypted models are refused. `data.acd` is never opened: engine, gearbox and
  suspension figures come from an unpacked `data` folder if the author provides one,
  otherwise from the menu file, game defaults and labelled estimates.
- Assetto Corsa physics, Custom Shaders Patch effects, scripts, sounds and animations
  are not imported.
- Lights are exported as parts but do not switch on. Gauge needles do not move.
- Materials are approximate: shine maps and fine detail normal maps are left out.
- The car's collision shape is still the game's two fixed boxes.

## Self-tests

    py -m unittest discover -s tools/car_importer/tests -v
