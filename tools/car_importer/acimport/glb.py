"""Writes a .glb file that keeps the model's node tree."""
import array
import json
import math
import re
import struct
import sys

from . import materials as material_module
from . import mathutil

# Godot changes nodes whose names end in these words (for example "-wheel" or "_col").
NODE_SUFFIXES = ("noimp", "col", "convcol", "colonly", "convcolonly", "rigid", "occ",
                 "occonly", "navmesh", "vehicle", "wheel", "loop", "cycle")
MATERIAL_SUFFIXES = ("alpha", "vcol")


class Names:
    """Unique names that Godot imports unchanged."""

    def __init__(self, reserved=()):
        self.taken = {n.lower() for n in reserved}
        self.renamed = []

    def make(self, name, material=False):
        clean = re.sub(r'[.:@/"%$\\\x00-\x1f]', "_", name).strip() or "unnamed"
        words = MATERIAL_SUFFIXES if material else NODE_SUFFIXES
        if re.search(r"[-_](%s)$" % "|".join(words), clean.rstrip("0123456789_ "), re.I):
            clean += "_n"
        candidate, counter = clean, 1
        while candidate.lower() in self.taken:
            counter += 1
            candidate = "%s_%d" % (clean, counter)
        self.taken.add(candidate.lower())
        if candidate != name:
            self.renamed.append((name, candidate))
        return candidate


def write(path, scene, skip, textures, flip_green):
    """skip: ids of nodes left out with their children. Returns
    ({id(node): name in the file}, notes, renamed names, triangle count)."""
    model = scene.model
    kept = []

    def collect(node):
        if id(node) not in skip:
            kept.append(node)
            for child in node.children:
                collect(child)

    collect(model.root)
    node_names = Names(("AC_MODEL", "AC_ORIENT"))
    # Transform nodes are named first so WHEEL_LF and friends keep their exact names.
    names = {id(n): node_names.make(n.name) for n in sorted(kept, key=lambda n: n.kind != 1)}

    drawn = [n for n in kept if n.indices and n.renderable]
    material_names, image_names = Names(), Names()

    def safe_name(name, material=False):
        return (material_names if material else image_names).make(name, material)

    materials, images, material_index, notes = material_module.convert(
        model, {n.material for n in drawn}, textures, flip_green, safe_name)

    binary = bytearray()
    views, accessors, meshes = [], [], []
    bad_numbers = 0

    def add_view(data, target=None):
        binary.extend(b"\x00" * (-len(binary) % 4))
        view = {"buffer": 0, "byteOffset": len(binary), "byteLength": len(data)}
        if target:
            view["target"] = target
        binary.extend(data)
        views.append(view)
        return len(views) - 1

    def add_accessor(values, component, kind, per_item, target, bounds=False):
        if sys.byteorder == "big":
            values = array.array(values.typecode, values)
            values.byteswap()
        accessor = {"bufferView": add_view(values.tobytes(), target), "componentType": component,
                    "count": len(values) // per_item, "type": kind}
        if bounds:
            accessor["min"] = [min(values[i::per_item]) for i in range(per_item)]
            accessor["max"] = [max(values[i::per_item]) for i in range(per_item)]
        accessors.append(accessor)
        return len(accessors) - 1

    triangles = 0
    gltf_nodes = [{"name": "AC_MODEL", "children": [1]},
                  # Half turn about the vertical axis: Godot's forward is -Z.
                  {"name": "AC_ORIENT", "rotation": [0.0, 1.0, 0.0, 0.0], "children": []}]
    node_ids = {id(n): i + 2 for i, n in enumerate(kept)}
    if id(model.root) in node_ids:
        gltf_nodes[1]["children"].append(node_ids[id(model.root)])
    for node in kept:
        entry = {"name": names[id(node)]}
        children = [node_ids[id(c)] for c in node.children if id(c) in node_ids]
        if children:
            entry["children"] = children
        if node.matrix and node.matrix != mathutil.IDENTITY:
            matrix = list(node.matrix)
            if not all(math.isfinite(v) for v in matrix):
                matrix, bad_numbers = list(mathutil.IDENTITY), bad_numbers + 1
            matrix[3] = matrix[7] = matrix[11] = 0.0
            matrix[15] = 1.0
            entry["matrix"] = matrix
            if mathutil.determinant3(matrix) < 0:
                notes.append("node '%s' is mirrored; check it for inside-out surfaces" % node.name)
        if node in drawn and len(node.indices) >= 3:
            v, stride = node.vertices, node.stride
            count = len(v) // stride
            columns = []
            for offset, width in ((0, 3), (3, 3), (6, 2)):
                out = array.array("f", bytes(4 * width * count))
                for axis in range(width):
                    out[axis::width] = v[offset + axis::stride]
                for i, value in enumerate(out):
                    if not math.isfinite(value):
                        out[i], bad_numbers = 0.0, bad_numbers + 1
                columns.append(out)
            positions, normals, uvs = columns
            for i in range(0, len(normals), 3):
                x, y, z = normals[i:i + 3]
                length = math.sqrt(x * x + y * y + z * z)
                normals[i:i + 3] = array.array(
                    "f", (x / length, y / length, z / length) if length > 1e-8 else (0.0, 1.0, 0.0))
            indices = node.indices[:len(node.indices) // 3 * 3]
            triangles += len(indices) // 3
            primitive = {"attributes": {
                "POSITION": add_accessor(positions, 5126, "VEC3", 3, 34962, True),
                "NORMAL": add_accessor(normals, 5126, "VEC3", 3, 34962),
                "TEXCOORD_0": add_accessor(uvs, 5126, "VEC2", 2, 34962)},
                "indices": add_accessor(indices, 5123, "SCALAR", 1, 34963),
                "material": material_index[node.material]}
            entry["mesh"] = len(meshes)
            meshes.append({"name": names[id(node)], "primitives": [primitive]})
        gltf_nodes.append(entry)
    if bad_numbers:
        notes.append("%d invalid numbers in the model were replaced" % bad_numbers)
    hidden = sum(1 for n in kept if n.indices and not n.renderable)
    if hidden:
        notes.append("%d meshes marked invisible by the author were left empty" % hidden)
    if any(n.kind == 3 for n in drawn):
        notes.append("skinned meshes are exported without bones or animation")

    document = {"asset": {"version": "2.0", "generator": "NZDriving car importer"},
                "scene": 0, "scenes": [{"nodes": [0]}], "nodes": gltf_nodes}
    if meshes:
        document["meshes"] = meshes
        document["materials"] = materials
    if images:
        document["images"] = [{"name": name, "mimeType": "image/png", "bufferView": add_view(data)}
                              for name, data in images]
        document["samplers"] = [{}]
        document["textures"] = [{"source": i, "sampler": 0} for i in range(len(images))]
    binary.extend(b"\x00" * (-len(binary) % 4))
    document["accessors"] = accessors
    document["bufferViews"] = views
    document["buffers"] = [{"byteLength": len(binary)}]
    text = json.dumps(document, separators=(",", ":"), allow_nan=False).encode("utf-8")
    text += b" " * (-len(text) % 4)
    with open(path, "wb") as handle:
        handle.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(binary)))
        handle.write(struct.pack("<I4s", len(text), b"JSON") + text)
        handle.write(struct.pack("<I4s", len(binary), b"BIN\x00") + bytes(binary))
    return names, notes, node_names.renamed + material_names.renamed, triangles
