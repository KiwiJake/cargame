"""Finds the files of one car folder and reads its small metadata files."""
import json
import os
import struct

from . import kn5, mathutil


class CarFolderError(Exception):
    pass


def _child(folder, name):
    """Case-insensitive lookup, so folders made on Windows work everywhere."""
    if not os.path.isdir(folder):
        return None
    for entry in sorted(os.listdir(folder)):
        if entry.lower() == name.lower():
            return os.path.join(folder, entry)
    return None


class CarFolder:
    def __init__(self, path):
        self.path = os.path.abspath(path)
        if not os.path.isdir(self.path):
            raise CarFolderError("not a folder: %s" % path)
        self.name = os.path.basename(self.path.rstrip("\\/"))

    def find(self, *parts):
        current = self.path
        for part in parts:
            current = _child(current, part) if current else None
        return current

    def main_model(self):
        """The most detailed model: first entry of data/lods.ini if the data folder is
        unpacked, otherwise the largest .kn5 that is not the collision model."""
        lods = self.find("data", "lods.ini")
        if lods:
            name = read_ini(lods).get("LOD_0", {}).get("FILE")
            if name and self.find(name):
                return self.find(name)
        models = [os.path.join(self.path, f) for f in os.listdir(self.path)
                  if f.lower().endswith(".kn5") and f.lower() != "collider.kn5"]
        if not models:
            raise CarFolderError("no .kn5 model in this folder")
        return max(models, key=os.path.getsize)

    def skins(self):
        folder = self.find("skins")
        if not folder:
            return []
        return sorted(d for d in os.listdir(folder) if os.path.isdir(os.path.join(folder, d)))

    def skin_files(self, skin):
        """Lower-case texture name -> path, for the files that override model textures."""
        folder = self.find("skins", skin) if skin else None
        if not folder:
            return {}
        return {f.lower(): os.path.join(folder, f) for f in os.listdir(folder)}

    def ui_info(self):
        path = self.find("ui", "ui_car.json")
        if not path:
            return {}
        try:
            value = json.loads(read_text(path), strict=False)
        except ValueError:
            return {}
        return value if isinstance(value, dict) else {}

    def unpacked_data(self):
        folder = self.find("data")
        return folder if folder and os.path.isdir(folder) else None

    def packed_data(self):
        return self.find("data.acd") is not None

    def driver_head(self):
        """Position of the driver's head bone (model coordinates), or None."""
        path = self.find("driver_base_pos.knh")
        if not path:
            return None
        with open(path, "rb") as handle:
            data = handle.read()
        found = []

        def node(position, parent, depth):
            length = struct.unpack_from("<i", data, position)[0]
            if depth > 100 or not 0 <= length <= 512:
                raise ValueError("bad bone")
            name = data[position + 4:position + 4 + length].decode("utf-8", "replace")
            position += 4 + length
            matrix = list(struct.unpack_from("<16f", data, position))
            children = struct.unpack_from("<i", data, position + 64)[0]
            position += 68
            if not 0 <= children <= 1000:
                raise ValueError("bad bone count")
            world = mathutil.multiply(matrix, parent)
            if name.upper().endswith("RIG_HEAD"):
                found.append(tuple(world[12:15]))
            for _ in range(children):
                position = node(position, world, depth + 1)
            return position

        try:
            node(0, mathutil.IDENTITY, 0)
        except (ValueError, struct.error):
            return None
        return found[0] if found else None

    def load_model(self):
        path = self.main_model()
        return path, kn5.read(path)


def read_text(path, limit=2_000_000):
    with open(path, "rb") as handle:
        raw = handle.read(limit)
    for encoding in ("utf-8-sig", "cp1252"):
        try:
            return raw.decode(encoding)
        except UnicodeDecodeError:
            pass
    return raw.decode("utf-8", "replace")


def read_ini(path):
    """Assetto Corsa .ini files: [SECTION], KEY=VALUE, ';' starts a comment."""
    result, section = {}, None
    for line in read_text(path).splitlines():
        line = line.split(";", 1)[0].split("//", 1)[0].strip()
        if line.startswith("[") and line.endswith("]"):
            section = result.setdefault(line[1:-1].strip().upper(), {})
        elif "=" in line and section is not None:
            key, value = line.split("=", 1)
            section[key.strip().upper()] = value.strip()
    return result


def read_lut(path):
    """Lookup table lines 'input|output'."""
    rows = []
    for line in read_text(path).splitlines():
        parts = line.split(";", 1)[0].split("|")
        if len(parts) >= 2:
            try:
                rows.append([float(parts[0]), float(parts[1])])
            except ValueError:
                pass
    return rows
