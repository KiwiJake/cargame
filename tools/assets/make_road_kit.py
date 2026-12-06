"""Makes assets/roads/nz_road_kit.glb with plain Python and numpy (no Blender needed):

    python make_road_kit.py

The Blender step (tools/blender/build_assets.py --what roads) makes a version with rounded
edges, which replaces this one. The game works the same with either.
"""
import json
import os
import struct
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import road_parts  # noqa: E402
from make_street_models import normals_of  # noqa: E402


def srgb_to_linear(c):
    return [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c]


def write_glb(path, models):
    names = list(road_parts.MATERIALS)
    document = {"asset": {"version": "2.0", "generator": "NZDriving make_road_kit.py"},
                "scene": 0, "scenes": [{"nodes": list(range(len(models)))}],
                "nodes": [], "meshes": [], "accessors": [], "bufferViews": [],
                "materials": [{"name": n, "pbrMetallicRoughness": {
                    "baseColorFactor": srgb_to_linear([v / 255.0 for v in
                                                       road_parts.MATERIALS[n]["colour"]]) + [1.0],
                    "roughnessFactor": road_parts.MATERIALS[n]["rough"],
                    "metallicFactor": road_parts.MATERIALS[n]["metal"]}} for n in names]}
    data = bytearray()

    def accessor(values):
        values = np.asarray(values, np.float32)
        document["bufferViews"].append({"buffer": 0, "byteOffset": len(data),
                                        "byteLength": values.nbytes, "target": 34962})
        data.extend(values.tobytes())
        document["accessors"].append({"bufferView": len(document["bufferViews"]) - 1,
                                      "componentType": 5126, "count": len(values), "type": "VEC3",
                                      "min": values.min(axis=0).tolist(),
                                      "max": values.max(axis=0).tolist()})
        return len(document["accessors"]) - 1

    for name, pieces in models.items():
        primitives = []
        for item in pieces:
            positions = np.array(item.positions, float)
            triangles = positions[np.array(item.indices).reshape(-1, 3)]
            primitives.append({"attributes": {"POSITION": accessor(triangles.reshape(-1, 3)),
                                              "NORMAL": accessor(normals_of(triangles).reshape(-1, 3))},
                               "material": names.index(item.material)})
        document["meshes"].append({"name": name, "primitives": primitives})
        document["nodes"].append({"name": name, "mesh": len(document["meshes"]) - 1})
    document["buffers"] = [{"byteLength": len(data)}]
    text = json.dumps(document).encode()
    text += b" " * (-len(text) % 4)
    with open(path, "wb") as out:
        out.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(data)))
        out.write(struct.pack("<I4s", len(text), b"JSON") + text)
        out.write(struct.pack("<I4s", len(data), b"BIN\0") + bytes(data))


if __name__ == "__main__":
    folder = os.path.join(HERE, "..", "..", "assets", "roads")
    os.makedirs(folder, exist_ok=True)
    models = road_parts.build_models()
    write_glb(os.path.join(folder, "nz_road_kit.glb"), models)
    for name, pieces in models.items():
        print(name, sum(len(p.indices) // 3 for p in pieces), "triangles")
