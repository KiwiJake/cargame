"""The import steps: read, check permission, identify, convert, write, report."""
import json
import os
import re
import shutil
import tempfile

from . import components, physics, report, rights
from .carfiles import CarFolder, CarFolderError

RUNTIME_FILES = ("project.godot", "src/vehicle/car.gd", "src/vehicle/vehicle_spec.gd",
                 "vehicles/runtime/imported_car.gd")


def car_id(name):
    return re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")[:64] or "car"


def analyse(path):
    """Reads a car without writing anything. Returns (working objects, report information)."""
    folder = CarFolder(path)
    model_path, model = folder.load_model()
    scene = components.Scene(model)
    parts, missing = components.identify(scene, folder.driver_head())
    ui = folder.ui_info()
    data = physics.read_data(folder.unpacked_data())
    figures = physics.extract(ui, data)
    geometry = components.measurements(parts)
    values, notes = physics.godot_spec(figures, geometry, parts["eye"])
    allowed, reasons, permission, flags = rights.check(folder)

    def names(nodes):
        return [n.name for n in nodes]

    listed = {k: names(v) for group in ("panels", "lights") for k, v in parts[group].items()}
    listed.update({"glass": names(parts["glass"]), "interior": names(parts["interior"]),
                   "body and paint": names(parts["body"]),
                   "suspension / calipers": list(parts["suspension"]),
                   "brake discs": list(parts["brake_discs"]), "gauge needles": list(parts["gauges"]),
                   "steering wheel": ["STEER_HR"] if parts["steering"] else []})
    credits = []
    for key in ("author", "description"):
        if ui.get(key):
            credits.append("%s: %s" % (key, re.sub(r"<[^>]*>|\s+", " ", str(ui[key]))[:300]))
    textures = [(m.name, slot, t) for m in model.materials
                for slot, t in sorted(m.samplers.items()) if t not in model.textures]
    info = {
        "name": str(ui.get("name") or folder.name), "folder": folder.name,
        "model_file": os.path.basename(model_path), "version": model.version,
        "meshes": sum(1 for _ in scene.meshes()), "materials": len(model.materials),
        "textures": len(model.textures), "result": "inspected only; nothing converted",
        "allowed": allowed, "reasons": reasons, "permission": permission, "credits": credits,
        "size": parts["size"], "measurements": geometry, "figures": figures,
        "wheels": {c: {"centre": w["centre"], "radius": w["radius"]} for c, w in parts["wheels"].items()},
        "eye": parts["eye"], "eye_source": parts["eye_source"], "parts": listed,
        "missing": missing, "missing_textures": textures, "failed_textures": {},
        "packed_data": folder.packed_data(), "unpacked_data": bool(folder.unpacked_data()),
        "values": values, "notes": notes, "variants": [], "conversion": [], "renamed": [],
    }
    return (folder, scene, parts, flags), info


class Blocked(Exception):
    def __init__(self, info):
        super().__init__("; ".join(info["reasons"]))
        self.info = info


def import_car(path, project, skin=None, keep_variants=False, flip_green=True,
               max_texture=2048, overwrite=False):
    """Writes vehicles/imported/<id>/ inside the project and nothing else there
    (apart from a .gitignore beside it). Returns (output folder, report information)."""
    (folder, scene, parts, _), info = analyse(path)
    if not info["allowed"]:
        info["result"] = "blocked: no recorded permission; nothing converted"
        raise Blocked(info)
    if not all(c in parts["wheels"] for c in components.CORNERS):
        raise CarFolderError("all four wheel nodes are needed to build a vehicle: %s"
                             % "; ".join(info["missing"]))
    project = os.path.abspath(project)
    absent = [f for f in RUNTIME_FILES if not os.path.isfile(os.path.join(project, f))]
    if absent:
        raise CarFolderError("%s is not the NZDriving project with the importer add-on (missing %s)"
                             % (project, ", ".join(absent)))
    skins = folder.skins()
    if skin and skin not in skins:
        raise CarFolderError("no skin '%s'. Available: %s" % (skin, ", ".join(skins) or "none"))
    skin = skin or (skins[0] if skins else None)

    from . import glb, materials  # Pillow is needed from here on
    if materials.Image is None:
        raise CarFolderError("Pillow is not installed. Run: py -m pip install pillow")

    identifier = car_id(folder.name)
    parent = os.path.join(project, "vehicles", "imported")
    target = os.path.join(parent, identifier)
    if os.path.exists(target) and not overwrite:
        raise CarFolderError("%s already exists; add --overwrite to replace this car" % target)
    os.makedirs(parent, exist_ok=True)
    ignore = os.path.join(parent, ".gitignore")
    if not os.path.exists(ignore):  # imported cars are never committed or shared by accident
        with open(ignore, "w", newline="\n") as handle:
            handle.write("*\n!.gitignore\n")

    textures = materials.Textures(scene.model, folder.skin_files(skin), max_texture)
    skip = set()
    if not keep_variants:
        for key, (node, why) in components.variant_nodes(scene).items():
            skip.add(key)
            entry = "%s (%s)" % (node.name, why)
            if entry not in info["variants"]:
                info["variants"].append(entry)

    # Everything is built in a temporary folder, so a failed import leaves no half car.
    with tempfile.TemporaryDirectory(dir=parent, prefix=".building_") as work:
        names, notes, renamed, triangles = glb.write(
            os.path.join(work, "car.glb"), scene, skip, textures, flip_green)
        offset = physics.placement(info["values"], info["measurements"], parts["wheels"])
        values = dict(info["values"])
        eye = values.pop("eye_position_model", None)
        eye = [eye[i] + offset[i] for i in range(3)] if eye else [0.37, 0.62, 0.15]
        values["eye_position"] = [round(v, 4) for v in eye]

        def named(group):
            return {key[-2:]: names[id(node)] for key, node in parts[group].items() if id(node) in names}

        car = {
            "format": 1, "id": identifier, "name": info["name"], "model": "car.glb",
            "permission": info["permission"], "skin": skin, "offset": offset,
            "wheels": {c: {"node": names[id(w["node"])], "centre": list(w["centre"]),
                           "radius": w["radius"]} for c, w in parts["wheels"].items()},
            "suspension": named("suspension"), "discs": named("brake_discs"),
            "gauges": {k: names[id(n)] for k, n in parts["gauges"].items() if id(n) in names},
            "parts": {k: [names[id(n)] for n in v if id(n) in names]
                      for group in ("panels", "lights") for k, v in parts[group].items()},
            "godot_spec": values, "spec_notes": info["notes"], "source_figures": info["figures"],
        }
        steering = parts["steering"]
        if steering and id(steering["node"]) in names:
            car["steering"] = {"node": names[id(steering["node"])], "axis": steering["axis_local"]}
        # Digital speed readout just above and beyond the steering wheel.
        c = steering["centre"] if steering else (eye[0] - offset[0], eye[1] - offset[1] - 0.3,
                                                 eye[2] - offset[2] - 0.5)
        # Its lower edge must clear the top of the rim, or the wheel hides it.
        height = steering["top"] + 0.035 if steering else c[1] + 0.13
        car["dash_label"] = [c[0] + offset[0], height + offset[1], c[2] + offset[2] - 0.06]
        with open(os.path.join(work, "car_data.json"), "w", encoding="utf-8", newline="\n") as handle:
            json.dump(car, handle, indent=1, allow_nan=False)
        resource = "res://vehicles/imported/%s" % identifier
        with open(os.path.join(work, "vehicle.tscn"), "w", encoding="utf-8", newline="\n") as handle:
            handle.write('[gd_scene load_steps=2 format=3]\n\n'
                         '[ext_resource type="Script" path="res://vehicles/runtime/imported_car.gd" id="1"]\n\n'
                         '[node name="ImportedCar" type="RigidBody3D"]\nscript = ExtResource("1")\n'
                         'car_dir = "%s"\n' % resource)
        info["result"] = "converted: %d triangles, skin '%s'" % (triangles, skin)
        info["conversion"], info["renamed"] = notes, renamed
        info["missing_textures"] = textures.missing()
        info["failed_textures"] = textures.failed
        with open(os.path.join(work, "report.md"), "w", encoding="utf-8", newline="\n") as handle:
            handle.write(report.build(info))
        os.makedirs(target, exist_ok=True)
        for name in os.listdir(work):
            shutil.move(os.path.join(work, name), os.path.join(target, name))
    return target, info
