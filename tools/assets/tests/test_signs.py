"""Checks the sign shapes, pictures and the .glb file. Run: py tests/test_signs.py"""
import json
import math
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import signs_common as sc  # noqa: E402

failures = []


def check(condition, label):
    print(("PASS  " if condition else "FAIL  ") + label)
    if not condition:
        failures.append(label)


def sub(a, b):
    return [a[i] - b[i] for i in range(3)]


def cross(a, b):
    return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def test_winding():
    """Every triangle must be anti-clockwise seen from the side its normals point to."""
    bad = 0
    total = 0
    degenerate = 0
    for model, pieces in sc.build_models().items():
        for piece in pieces:
            for t in range(0, len(piece.indices), 3):
                a, b, c = (piece.positions[i] for i in piece.indices[t:t + 3])
                n = cross(sub(b, a), sub(c, a))
                length = math.sqrt(dot(n, n))
                total += 1
                if length < 1e-9:
                    degenerate += 1
                    continue
                vertex_normal = [sum(piece.normals[i][k] for i in piece.indices[t:t + 3])
                                 for k in range(3)]
                if dot(n, vertex_normal) <= 0:
                    bad += 1
    check(bad == 0, "all %d triangles face the way their normals point (%d reversed)" % (total, bad))
    check(degenerate == 0, "no zero-area triangles (%d)" % degenerate)


def test_sizes():
    models = sc.build_models()
    check("sign_stop" in models and "sign_speed_50" in models and "sign_blade" in models,
          "models exist for stop, speed 50 and blade")
    for name, face in sc.FACES.items():
        pieces = models["sign_" + name]
        top = max(p[1] for piece in pieces for p in piece.positions)
        low = min(p[1] for piece in pieces for p in piece.positions)
        # Signs stand on the ground, and the lowest edge of a plate clears a pedestrian's head.
        plate_low = min(p[1] for p in pieces[1].positions)
        check(low == 0.0 and plate_low > 1.5 and top < 3.0, "%s: pole on the ground, plate from %.2f m up to %.2f m" % (name, plate_low, top))
    for model in ("sign_blade", "sign_blade_pole"):
        xs = [p[0] for piece in models[model] for p in piece.positions]
        check(max(xs) - min(xs) > 0.05, model + " has width")


def test_uv_range():
    for name in sc.FACES:
        front = sc.build_models()["sign_" + name][1]
        # The face is the second piece: plate() returns [front, back]; pole is first.
    models = sc.build_models()
    for name in sc.FACES:
        front = models["sign_" + name][1]
        inside = all(-1e-6 <= u <= 1 + 1e-6 and -1e-6 <= v <= 1 + 1e-6 for u, v in front.uvs)
        check(inside, "%s: picture coordinates stay inside the picture" % name)


def read_glb(path):
    data = open(path, "rb").read()
    magic, version, length = struct.unpack_from("<4sII", data, 0)
    assert magic == b"glTF" and version == 2 and length == len(data)
    json_length, json_type = struct.unpack_from("<II", data, 12)
    assert json_type == 0x4E4F534A
    document = json.loads(data[20:20 + json_length].decode())
    offset = 20 + json_length
    bin_length, bin_type = struct.unpack_from("<II", data, offset)
    assert bin_type == 0x004E4942
    return document, data[offset + 8:offset + 8 + bin_length]


def test_glb(path):
    if not os.path.exists(path):
        check(False, "glb exists: " + path)
        return
    document, blob = read_glb(path)
    names = [n["name"] for n in document["nodes"]]
    check(len(names) == len(set(names)), "node names are unique (%d nodes)" % len(names))
    for want in ("sign_stop", "sign_give_way", "sign_pedestrian", "sign_speed_50", "sign_blade",
                 "sign_blade_pole"):
        check(want in names, "node %s present" % want)
    check(all(not n.endswith(("-col", "_col", "-wheel", "_wheel", "-vehicle", "_vehicle",
                              "-noimp", "_noimp", "-loop", "_loop")) for n in names),
          "no node name triggers Godot's import renaming")
    ok = True
    for mesh in document["meshes"]:
        for prim in mesh["primitives"]:
            count = document["accessors"][prim["attributes"]["POSITION"]]["count"]
            indices = document["accessors"][prim["indices"]]
            view = document["bufferViews"][indices["bufferView"]]
            fmt = {5123: "H", 5125: "I"}[indices["componentType"]]
            values = struct.unpack_from("<%d%s" % (indices["count"], fmt), blob, view["byteOffset"])
            ok = ok and max(values) < count and indices["count"] % 3 == 0
            for key in ("NORMAL", "TEXCOORD_0"):
                ok = ok and document["accessors"][prim["attributes"][key]]["count"] == count
    check(ok, "indices and attributes agree")
    for view in document["bufferViews"]:
        ok = ok and view["byteOffset"] + view["byteLength"] <= len(blob)
    check(ok, "every buffer view lies inside the binary chunk")
    check(len(document.get("images", [])) >= len(sc.FACES), "a picture is embedded for each face")
    triangles = 0
    for mesh in document["meshes"]:
        for prim in mesh["primitives"]:
            triangles += document["accessors"][prim["indices"]]["count"] // 3
    check(triangles < 20000, "small enough: %d triangles in all" % triangles)


if __name__ == "__main__":
    test_winding()
    test_sizes()
    test_uv_range()
    root = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
    test_glb(os.path.join(root, "assets", "signs", "nz_signs.glb"))
    print("ALL PASSED" if not failures else "%d FAILED" % len(failures))
    sys.exit(1 if failures else 0)
