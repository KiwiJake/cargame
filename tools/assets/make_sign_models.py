"""Writes assets/signs/nz_signs.glb with plain Python, without Blender.

    py make_sign_models.py

The game loads this file. Running tools/blender/build_assets.py in Blender replaces it
with a version that has rounded edges. This one is the fallback that always works.
Run make_sign_textures.py first if you changed the pictures.
"""
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import signs_common as sc  # noqa: E402

ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
TEXTURES = os.path.join(HERE, "sign_textures")
OUT = os.path.join(ROOT, "assets", "signs", "nz_signs.glb")


class Buffer:
    def __init__(self):
        self.data = bytearray()
        self.views = []

    def add(self, payload, target=None):
        while len(self.data) % 4:
            self.data.append(0)
        view = {"buffer": 0, "byteOffset": len(self.data), "byteLength": len(payload)}
        if target:
            view["target"] = target
        self.data.extend(payload)
        self.views.append(view)
        return len(self.views) - 1


def write_glb(path, models, material_table, texture_folder):
    buf = Buffer()
    accessors, meshes, nodes, materials, textures, images = [], [], [], [], [], []
    material_index, image_index = {}, {}

    def material(name):
        if name in material_index:
            return material_index[name]
        info = material_table[name]
        entry = {"name": name, "pbrMetallicRoughness": {
            "baseColorFactor": sc.linear_colour(info["colour"]),
            "metallicFactor": 0.0, "roughnessFactor": 0.55}}
        if info["texture"]:
            if info["texture"] not in image_index:
                with open(os.path.join(texture_folder, info["texture"]), "rb") as handle:
                    view = buf.add(handle.read())
                images.append({"bufferView": view, "mimeType": "image/png", "name": info["texture"]})
                textures.append({"source": len(images) - 1, "sampler": 0})
                image_index[info["texture"]] = len(textures) - 1
            slot = {"index": image_index[info["texture"]]}
            entry["pbrMetallicRoughness"]["baseColorTexture"] = slot
            entry["pbrMetallicRoughness"]["baseColorFactor"] = [1.0, 1.0, 1.0, 1.0]
            if info.get("glow"):
                entry["emissiveTexture"] = dict(slot)
                entry["emissiveFactor"] = [info["glow"]] * 3
        elif info.get("glow"):
            entry["emissiveFactor"] = [round(sc.srgb_to_linear(c) * info["glow"], 5)
                                       for c in info["colour"]]
        materials.append(entry)
        material_index[name] = len(materials) - 1
        return material_index[name]

    def accessor(values, component, kind, target, with_range=False):
        flat = [x for v in values for x in (v if isinstance(v, tuple) else (v,))]
        letter = {5126: "f", 5123: "H", 5125: "I"}[component]
        view = buf.add(struct.pack("<%d%s" % (len(flat), letter), *flat), target)
        item = {"bufferView": view, "componentType": component, "count": len(values), "type": kind}
        if with_range:
            item["min"] = [min(v[i] for v in values) for i in range(3)]
            item["max"] = [max(v[i] for v in values) for i in range(3)]
        accessors.append(item)
        return len(accessors) - 1

    for name, pieces in models.items():
        primitives = []
        for piece in pieces:
            top = max(piece.indices)
            component = 5123 if top < 65536 else 5125
            primitives.append({
                "attributes": {
                    "POSITION": accessor(piece.positions, 5126, "VEC3", 34962, True),
                    "NORMAL": accessor(piece.normals, 5126, "VEC3", 34962),
                    "TEXCOORD_0": accessor(piece.uvs, 5126, "VEC2", 34962)},
                "indices": accessor(piece.indices, component, "SCALAR", 34963),
                "material": material(piece.material), "mode": 4})
        meshes.append({"name": name, "primitives": primitives})
        nodes.append({"name": name, "mesh": len(meshes) - 1})

    document = {
        "asset": {"version": "2.0", "generator": "NZDriving make_sign_models.py"},
        "scene": 0, "scenes": [{"nodes": list(range(len(nodes)))}],
        "nodes": nodes, "meshes": meshes, "materials": materials,
        "accessors": accessors, "bufferViews": buf.views,
        "buffers": [{"byteLength": len(buf.data)}],
    }
    if images:
        document["images"] = images
        document["textures"] = textures
        document["samplers"] = [{"magFilter": 9729, "minFilter": 9987, "wrapS": 33071, "wrapT": 33071}]
    text = json.dumps(document, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    blob = bytes(buf.data) + b"\0" * (-len(buf.data) % 4)
    total = 12 + 8 + len(text) + 8 + len(blob)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as handle:
        handle.write(struct.pack("<4sII", b"glTF", 2, total))
        handle.write(struct.pack("<II", len(text), 0x4E4F534A) + text)
        handle.write(struct.pack("<II", len(blob), 0x004E4942) + blob)
    return total


def main():
    missing = [t["texture"] for t in sc.materials().values()
               if t["texture"] and not os.path.exists(os.path.join(TEXTURES, t["texture"]))]
    if missing:
        sys.exit("Pictures are missing (%s). Run make_sign_textures.py first." % missing[0])
    size = write_glb(OUT, sc.build_models(), sc.materials(), TEXTURES)
    print("Wrote %s (%d KB)" % (OUT, size // 1024))


if __name__ == "__main__":
    main()
