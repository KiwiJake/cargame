"""Runs build_assets.py against a stand-in for Blender, on any computer with Python.

    py test_build_assets_mock.py

This only proves that the script's own Python is sound: no typing mistakes, the right
order of steps, the right files written, and that a missing node name stops a copy from
replacing your files. It cannot prove that Blender 5.2 accepts every call, which only a
real Blender run shows. Needs numpy.
"""
import os
import shutil
import sys
import tempfile
from unittest import mock

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.abspath(os.path.join(HERE, "..", ".."))
failures = []


def check(condition, label):
    print(("PASS  " if condition else "FAIL  ") + label)
    if not condition:
        failures.append(label)


def run(what, tamper=False):
    work = tempfile.mkdtemp()
    shutil.copytree(os.path.join(PROJECT, "vehicles", "imported", "nz_kowhai_coupe"),
                    os.path.join(work, "vehicles", "imported", "nz_kowhai_coupe"))
    os.makedirs(os.path.join(work, "assets", "signs"))
    plain = os.path.join(PROJECT, "assets", "signs", "nz_signs.glb")
    shutil.copy(plain, os.path.join(work, "assets", "signs", "nz_signs.glb"))
    car = os.path.join(work, "vehicles", "imported", "nz_kowhai_coupe", "car.glb")
    state = {"imported": None}
    bpy = mock.MagicMock()

    def export(filepath=None, **kwargs):
        # Pretend to be Blender's exporter: write the file it would write.
        if filepath and filepath.endswith("nz_signals_new.glb"):
            import json
            import struct
            document = {"asset": {"version": "2.0"},
                        "nodes": [{"name": n} for n in ("signal_pole", "signal_head", "shop_lamp")],
                        "materials": [{"name": n} for n in ("lens_red", "lens_amber", "lens_green", "lens_lamp")]}
            text = json.dumps(document).encode()
            text += b" " * (-len(text) % 4)
            body = b"glTF" + struct.pack("<II", 2, 20 + len(text)) + struct.pack("<II", len(text), 0x4E4F534A) + text
            open(filepath, "wb").write(body)
            return
        if filepath and filepath.endswith("nz_road_kit_new.glb"):
            import json
            import struct
            document = {"asset": {"version": "2.0"},
                        "nodes": [{"name": n} for n in ("road_manhole", "road_grate", "road_cat_eye")],
                        "materials": [{"name": n} for n in ("road_iron", "road_concrete", "road_pit",
                                                            "road_stud", "road_reflector")]}
            text = json.dumps(document).encode()
            text += b" " * (-len(text) % 4)
            body = b"glTF" + struct.pack("<II", 2, 20 + len(text)) + struct.pack("<II", len(text), 0x4E4F534A) + text
            open(filepath, "wb").write(body)
            return
        if filepath and filepath.endswith("nz_lamps_new.glb"):
            import json
            import struct
            document = {"asset": {"version": "2.0"}, "nodes": [{"name": "street_lamp"}],
                        "materials": [{"name": "lamp_post"}, {"name": "lamp_glow"}]}
            text = json.dumps(document).encode()
            text += b" " * (-len(text) % 4)
            body = b"glTF" + struct.pack("<II", 2, 20 + len(text)) + struct.pack("<II", len(text), 0x4E4F534A) + text
            open(filepath, "wb").write(body)
            return
        source = car if state["imported"] else plain
        if tamper and state["imported"]:
            import json
            import struct
            data = open(source, "rb").read()
            length = struct.unpack_from("<I", data, 12)[0]
            document = json.loads(data[20:20 + length].decode())
            document["nodes"] = document["nodes"][:-5]  # Pretend five nodes were lost.
            text = json.dumps(document).encode()
            text += b" " * (-len(text) % 4)
            data = data[:12] + struct.pack("<II", len(text), 0x4E4F534A) + text + data[20 + length:]
            open(filepath, "wb").write(data)
        else:
            shutil.copy(source, filepath)

    def import_gltf(filepath=None, **kwargs):
        state["imported"] = filepath

    def render(write_still=False):
        path = bpy.context.scene.render.filepath
        open(path, "wb").write(b"png")

    bpy.ops.export_scene.gltf.side_effect = export
    bpy.ops.import_scene.gltf.side_effect = import_gltf
    bpy.ops.render.render.side_effect = render
    bpy.ops.wm.read_factory_settings.side_effect = lambda **k: state.update(imported=None)
    bpy.context.scene.render.filepath = ""
    # A fresh stand-in scene object each time, so the render path is the last one set.
    sys.modules["bpy"] = bpy
    sys.argv = ["blender", "--", "--what", what, "--project", work, "--size", "320"]
    sys.modules.pop("build_assets", None)
    sys.path.insert(0, HERE)
    import build_assets
    build_assets.RESULTS.clear()
    code = None
    try:
        build_assets.main()
    except SystemExit as stop:
        code = stop.code
    return work, code, list(build_assets.RESULTS)


work, code, results = run("signs")
check(code == 0 and all(results), "signs step passes with a working exporter")
check(os.path.getsize(os.path.join(work, "assets", "signs", "nz_signs.glb")) > 100000,
      "sign file replaced and not empty")
check(not os.path.exists(os.path.join(work, "assets", "signs", "nz_signs.glb.new")), "no scratch file left")

work, code, results = run("signals")
check(code == 0 and all(results) and os.path.exists(os.path.join(work, "assets", "signals", "nz_signals.glb")),
      "signals step passes and writes the file")

work, code, results = run("lamps")
check(code == 0 and all(results) and os.path.exists(os.path.join(work, "assets", "lamps", "nz_lamps.glb")),
      "lamps step passes and writes the file")

work, code, results = run("roadkit")
check(code == 0 and all(results) and os.path.exists(os.path.join(work, "assets", "roads", "nz_road_kit.glb")),
      "roadkit step passes and writes the file")

work, code, results = run("smooth")
data_file = os.path.join(work, "vehicles", "imported", "nz_kowhai_coupe_blender", "car_data.json")
check(code == 0 and all(results) and '"squareness"' in open(data_file).read(),
      "smooth step builds the lamp and the car, and marks the mirrors as rounded")

work, code, results = run("roads")
check(code == 0 and os.path.exists(os.path.join(work, "assets", "roads", "asphalt_detail.png"))
      and os.path.exists(os.path.join(work, "assets", "roads", "paint_detail.png")), "roads step writes both pictures")

work, code, results = run("car")
folder = os.path.join(work, "vehicles", "imported", "nz_kowhai_coupe_blender")
check(code == 0 and os.path.exists(os.path.join(folder, "car.glb")), "car step writes the copy")
check(os.path.exists(os.path.join(folder, "car_data.json")) and "nz_kowhai_coupe_blender" in
      open(os.path.join(folder, "vehicle.tscn")).read(), "copy has its own data file and scene")
check(not any(f.endswith(".import") for f in os.listdir(folder)), "no stale .import files copied")

work, code, results = run("car", tamper=True)
folder = os.path.join(work, "vehicles", "imported", "nz_kowhai_coupe_blender")
check(code == 1 and not os.path.exists(os.path.join(folder, "car.glb")),
      "a copy that lost nodes is refused and not installed")

work, code, results = run("previews")
check(os.path.exists(os.path.join(HERE, "previews")), "previews step runs")
print("ALL PASSED" if not failures else "%d FAILED" % len(failures))
sys.exit(1 if failures else 0)
