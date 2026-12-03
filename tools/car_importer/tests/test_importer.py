"""Self-tests for the importer, using only the made-up car.

  py -m unittest discover -s tools/car_importer/tests -v
"""
import contextlib
import hashlib
import io
import json
import math
import os
import shutil
import struct
import sys
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [os.path.dirname(HERE), HERE]

import import_car  # noqa: E402
import make_test_car  # noqa: E402
from PIL import Image  # noqa: E402
from acimport import glb, kn5, materials, mathutil, pipeline, report, rights  # noqa: E402
from acimport.carfiles import CarFolder, CarFolderError  # noqa: E402


def snapshot(folder):
    result = {}
    for root, _, files in os.walk(folder):
        for name in files:
            path = os.path.join(root, name)
            with open(path, "rb") as handle:
                result[os.path.relpath(path, folder)] = hashlib.sha256(handle.read()).hexdigest()
    return result


def load_glb(path):
    with open(path, "rb") as handle:
        raw = handle.read()
    magic, version, total = struct.unpack_from("<4sII", raw)
    json_length = struct.unpack_from("<I", raw, 12)[0]
    document = json.loads(raw[20:20 + json_length])
    return (magic, version, total, len(raw)), document, raw[28 + json_length:]


def values(document, blob, index):
    accessor = document["accessors"][index]
    view = document["bufferViews"][accessor["bufferView"]]
    width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3}[accessor["type"]]
    code = {5126: "f", 5123: "H"}[accessor["componentType"]]
    flat = struct.unpack_from("<%d%s" % (accessor["count"] * width, code), blob, view["byteOffset"])
    return [flat[i:i + width] for i in range(0, len(flat), width)]


class Base(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.temp)
        self.car = make_test_car.make(self.temp)
        self.project = os.path.join(self.temp, "project")
        for name in pipeline.RUNTIME_FILES:
            self.write(os.path.join(self.project, name), "existing " + name)

    def write(self, path, content):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(content)

    def run_import(self, **options):
        target, info = pipeline.import_car(self.car, self.project, **options)
        with open(os.path.join(target, "car_data.json"), encoding="utf-8") as handle:
            return target, info, json.load(handle)


class Reading(unittest.TestCase):
    def test_versions_5_and_6(self):
        for version in (5, 6):
            model = kn5.parse(make_test_car.kn5_bytes(version))
            self.assertEqual(model.version, version)
            self.assertEqual(len(model.materials), len(make_test_car.MATERIALS))

    def test_bad_files_are_refused(self):
        good = make_test_car.kn5_bytes()
        bad = {
            "not kn5": b"hello" * 20,
            "cut short": good[:len(good) // 2],
            "extra bytes": good + b"\x00\x00",
            "encrypted": good + b"__AC_SHADERS_PATCH_ENC_v1__",
            "huge count": good[:10] + struct.pack("<i", 2 ** 30) + good[14:],
            "negative count": good[:10] + struct.pack("<i", -1) + good[14:],
        }
        for name, data in bad.items():
            with self.subTest(name), self.assertRaises(kn5.Kn5Error):
                kn5.parse(data)


class Permission(Base):
    def test_blank_or_absent_blocks(self):
        os.remove(os.path.join(self.car, rights.PERMISSION_FILE))
        with self.assertRaises(pipeline.Blocked):
            self.run_import()
        self.write(os.path.join(self.car, rights.PERMISSION_FILE),
                   "permission_from:\npermission_details:\n")
        with self.assertRaises(pipeline.Blocked):
            self.run_import()
        self.assertFalse(os.path.exists(os.path.join(self.project, "vehicles", "imported")))

    def test_studio_credit_blocks_unless_that_studio_gave_permission(self):
        self.write(os.path.join(self.car, "ui", "ui_car.json"),
                   json.dumps({"name": "x", "description": "Engine<br>3D model -Turn10, Someone"}))
        with self.assertRaises(pipeline.Blocked) as caught:
            self.run_import()
        self.assertIn("Turn 10", str(caught.exception))
        self.write(os.path.join(self.car, rights.PERMISSION_FILE),
                   "permission_from: a mod team\npermission_details: they said yes\n")
        self.assertFalse(rights.check(CarFolder(self.car))[0])
        self.write(os.path.join(self.car, rights.PERMISSION_FILE),
                   "permission_from: Turn 10 Studios\npermission_details: written licence\n")
        self.assertTrue(rights.check(CarFolder(self.car))[0])

    def test_inspect_writes_nothing(self):
        os.remove(os.path.join(self.car, rights.PERMISSION_FILE))
        before = snapshot(self.temp)
        _, info = pipeline.analyse(self.car)
        self.assertFalse(info["allowed"])
        self.assertIn("blocked", report.build(info).lower())
        self.assertEqual(snapshot(self.temp), before)


class Importing(Base):
    def test_only_adds_files(self):
        before = snapshot(self.temp)
        self.run_import()
        after = snapshot(self.temp)
        self.assertEqual({k: after[k] for k in before}, before)
        added = sorted(os.path.relpath(os.path.join(self.temp, k), self.project).replace(os.sep, "/")
                       for k in set(after) - set(before))
        self.assertEqual(added, ["vehicles/imported/.gitignore"] + [
            "vehicles/imported/nz_test_car/" + n
            for n in ("car.glb", "car_data.json", "report.md", "vehicle.tscn")])

    def test_demo_command(self):
        with contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(import_car.main(["demo", "--project", self.project]), 0)
            self.assertEqual(import_car.main(["demo", "--project", self.project]), 0)
        self.assertIn("converted", output.getvalue())

    def test_command_line_reports_a_blocked_car(self):
        os.remove(os.path.join(self.car, rights.PERMISSION_FILE))
        with contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(import_car.main(["import", self.car, "--project", self.project]), 3)
        self.assertIn("NOT CONVERTED", output.getvalue())

    def test_second_import_needs_overwrite(self):
        self.run_import()
        with self.assertRaises(CarFolderError):
            self.run_import()
        self.run_import(overwrite=True)

    def test_failure_leaves_nothing_half_written(self):
        original = glb.write
        self.addCleanup(setattr, glb, "write", original)

        def broken(*args):
            original(*args)
            raise OSError("disk full")

        glb.write = broken
        with self.assertRaises(OSError):
            self.run_import()
        self.assertEqual(os.listdir(os.path.join(self.project, "vehicles", "imported")), [".gitignore"])

    def test_wrong_project_is_refused(self):
        with self.assertRaises(CarFolderError):
            pipeline.import_car(self.car, self.temp)

    def test_glb_is_consistent_and_keeps_hierarchy(self):
        target, _, car = self.run_import()
        header, doc, blob = load_glb(os.path.join(target, "car.glb"))
        self.assertEqual(header[:2], (b"glTF", 2))
        self.assertEqual(header[2], header[3])
        for view in doc["bufferViews"]:
            self.assertEqual(view["byteOffset"] % 4, 0)
            self.assertLessEqual(view["byteOffset"] + view["byteLength"], doc["buffers"][0]["byteLength"])
        names = [n["name"] for n in doc["nodes"]]
        self.assertEqual(len(names), len({n.lower() for n in names}))
        for name in names:
            self.assertNotRegex(name, r'[.:@/"%$]')
            self.assertNotRegex(name.rstrip("0123456789_ "), r"(?i)[-_](wheel|col|vehicle|rigid)$")
        by_name = {n["name"]: n for n in doc["nodes"]}
        tyre_parent = [doc["nodes"][i]["name"] for i in by_name["WHEEL_LF"]["children"]]
        self.assertIn("TYRE_LF", tyre_parent)
        self.assertNotIn("COCKPIT_LR", names)
        self.assertFalse(any("BLUR" in n for n in names))
        children = [c for n in doc["nodes"] for c in n.get("children", [])]
        self.assertEqual(sorted(children), list(range(1, len(names))))  # one tree, no orphans
        for mesh in doc["meshes"]:
            primitive = mesh["primitives"][0]
            points = values(doc, blob, primitive["attributes"]["POSITION"])
            normals = values(doc, blob, primitive["attributes"]["NORMAL"])
            indices = [i[0] for i in values(doc, blob, primitive["indices"])]
            self.assertLess(max(indices), len(points))
            for a, b, c in zip(indices[::3], indices[1::3], indices[2::3]):
                u = [points[b][i] - points[a][i] for i in range(3)]
                v = [points[c][i] - points[a][i] for i in range(3)]
                face = (u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0])
                self.assertGreater(sum(face[i] * normals[a][i] for i in range(3)), 0, mesh["name"])
        for wheel in car["wheels"].values():
            self.assertIn(wheel["node"], names)

    def test_variants_can_be_kept(self):
        target, _, _ = self.run_import(keep_variants=True)
        names = [n["name"] for n in load_glb(os.path.join(target, "car.glb"))[1]["nodes"]]
        self.assertIn("COCKPIT_LR", names)

    def test_orientation_scale_and_placement(self):
        _, info, car = self.run_import()
        wheels, spec = car["wheels"], car["godot_spec"]
        self.assertAlmostEqual(info["measurements"]["wheelbase"], 2.5, 4)
        self.assertAlmostEqual(info["measurements"]["front_track"], 1.5, 4)
        self.assertAlmostEqual(spec["wheel_radius"], 0.31, 4)
        self.assertLess(wheels["LF"]["centre"][2], 0)  # front is -Z in Godot
        self.assertLess(wheels["LF"]["centre"][0], 0)  # left is -X
        self.assertGreater(spec["eye_position"][0], 0)  # right-hand drive
        sag = spec["mass"] * 9.81 / (4 * spec["spring"])
        rest_y = spec["mount_height"] - spec["suspension_rest"] + sag
        for corner, wheel in wheels.items():
            placed = [wheel["centre"][i] + car["offset"][i] for i in range(3)]
            self.assertAlmostEqual(placed[1], rest_y, 3)
            self.assertAlmostEqual(placed[2], spec["front_axle_z" if corner[1] == "F" else "rear_axle_z"], 3)
            self.assertAlmostEqual(abs(placed[0]), spec["half_track"], 3)

    def test_steering_axis_is_the_wheel_normal(self):
        target, _, car = self.run_import()
        _, doc, blob = load_glb(os.path.join(target, "car.glb"))
        node = next(n for n in doc["nodes"] if n["name"] == car["steering"]["node"])
        axis = car["steering"]["axis"]
        self.assertAlmostEqual(sum(a * a for a in axis), 1.0, 6)
        mesh = doc["meshes"][doc["nodes"][node["children"][0]]["mesh"]]
        points = values(doc, blob, mesh["primitives"][0]["attributes"]["POSITION"])
        along = [sum(p[i] * axis[i] for i in range(3)) for p in points]
        self.assertLess(max(along) - min(along), 0.03)  # thin along the axis
        # In the car the axis points back at the driver and up (column tilted 20 degrees).
        world = mathutil.point(node["matrix"][:12] + [0, 0, 0, 1], axis)
        car_axis = mathutil.to_godot(world)
        self.assertGreater(car_axis[2], 0)
        self.assertAlmostEqual(abs(math.degrees(math.atan2(car_axis[1], car_axis[2]))), 20.0, 1)

    def test_speed_readout_clears_the_steering_wheel(self):
        target, _, car = self.run_import()
        _, doc, blob = load_glb(os.path.join(target, "car.glb"))
        node = next(n for n in doc["nodes"] if n["name"] == car["steering"]["node"])
        mesh = doc["meshes"][doc["nodes"][node["children"][0]]["mesh"]]
        points = values(doc, blob, mesh["primitives"][0]["attributes"]["POSITION"])
        top = max(mathutil.point(node["matrix"], p)[1] for p in points) + car["offset"][1]
        self.assertGreater(car["dash_label"][1] - 0.015, top)  # text is about 3 cm tall
        self.assertLess(car["dash_label"][1], car["godot_spec"]["eye_position"][1])

    def test_unpacked_data_is_used(self):
        _, info, car = self.run_import()
        spec = car["godot_spec"]
        self.assertEqual(spec["mass"], 1250.0)
        self.assertEqual(spec["spring"], 34000.0)
        self.assertEqual(spec["front_drive_share"], 0.0)
        self.assertEqual(spec["max_steer_deg"], 32.0)
        self.assertEqual(info["figures"]["gear_ratios"]["value"], [3.3, 1.9, 1.3, 1.0, 0.8])
        self.assertEqual(spec["max_drive_force"], round(min(200 * 3.3 * 4.1 / 0.31,
                                                            1250 * 9.81 * 0.46)))

    def test_packed_data_is_left_alone(self):
        shutil.rmtree(os.path.join(self.car, "data"))
        self.write(os.path.join(self.car, "data.acd"), "TOTALMASS=9999")
        _, info, car = self.run_import()
        self.assertEqual(car["godot_spec"]["mass"], 1200.0)  # from the menu file
        self.assertNotIn("gear_ratios", info["figures"])
        self.assertIn("ESTIMATE", car["spec_notes"]["max_drive_force"])
        self.assertIn("does not open it", report.build(info))

    def test_missing_things_are_reported(self):
        _, info, _ = self.run_import()
        self.assertEqual(info["missing_textures"], [("seat", "txMaps", "seat_missing.dds")])
        self.assertEqual(info["missing"], [])
        data = make_test_car.kn5_bytes().replace(b"WHEEL_RR", b"XHEEL_RR").replace(b"STEER_HR", b"XTEER_HR")
        with open(os.path.join(self.car, "nz_test_car.kn5"), "wb") as handle:
            handle.write(data)
        _, info = pipeline.analyse(self.car)
        self.assertIn("wheel node WHEEL_RR", info["missing"])
        self.assertIn("steering wheel STEER_HR with geometry", info["missing"])
        with self.assertRaises(CarFolderError):
            self.run_import(overwrite=True)

    def test_damaged_texture_is_reported(self):
        self.write(os.path.join(self.car, "skins", "0_blue", "paint.dds"), "not a picture")
        _, info, _ = self.run_import()
        self.assertIn("paint.dds", info["failed_textures"])

    def paint_colour(self, target):
        _, doc, blob = load_glb(os.path.join(target, "car.glb"))
        material = next(m for m in doc["materials"] if m["name"] == "paint")
        texture = doc["textures"][material["pbrMetallicRoughness"]["baseColorTexture"]["index"]]
        view = doc["bufferViews"][doc["images"][texture["source"]]["bufferView"]]
        data = blob[view["byteOffset"]:view["byteOffset"] + view["byteLength"]]
        return Image.open(io.BytesIO(data)).getpixel((1, 1))[:3]

    def test_skin_changes_paint(self):
        target, _, _ = self.run_import()
        blue = self.paint_colour(target)
        self.run_import(skin="1_red", overwrite=True)
        red = self.paint_colour(target)
        self.assertGreater(blue[2], blue[0] + 80)
        self.assertGreater(red[0], red[2] + 80)
        with self.assertRaises(CarFolderError):
            self.run_import(skin="purple", overwrite=True)

    def test_normal_map_green_is_flipped(self):
        greens = []
        for flip in (True, False):
            target, _, _ = self.run_import(flip_green=flip, overwrite=True)
            _, doc, blob = load_glb(os.path.join(target, "car.glb"))
            material = next(m for m in doc["materials"] if "normalTexture" in m)
            source = doc["textures"][material["normalTexture"]["index"]]["source"]
            view = doc["bufferViews"][doc["images"][source]["bufferView"]]
            image = Image.open(io.BytesIO(blob[view["byteOffset"]:view["byteOffset"] + view["byteLength"]]))
            greens.append(image.getpixel((1, 1))[1])
        self.assertAlmostEqual(greens[0] + greens[1], 255, delta=1)


class Small(unittest.TestCase):
    def test_godot_safe_names(self):
        names = glb.Names()
        self.assertEqual(names.make("dash_wheel"), "dash_wheel_n")
        self.assertEqual(names.make("Steering-Wheel_02"), "Steering-Wheel_02_n")
        self.assertEqual(names.make("WHEEL_LF"), "WHEEL_LF")
        self.assertEqual(names.make("WHEEL_LF"), "WHEEL_LF_2")
        self.assertEqual(names.make("a.b:c"), "a_b_c")
        self.assertEqual(names.make("glass-alpha", material=True), "glass-alpha_n")

    def test_detail_is_applied_only_where_alpha_is_low(self):
        base = Image.new("RGBA", (8, 8), (255, 255, 255, 0))
        base.paste((255, 255, 255, 255), (0, 0, 4, 8))
        out = materials.bake_detail(base, Image.new("RGB", (4, 4), (10, 200, 30)), 2)
        self.assertEqual(out.getpixel((1, 1)), (255, 255, 255))
        self.assertEqual(out.getpixel((6, 6)), (10, 200, 30))


if __name__ == "__main__":
    unittest.main()
