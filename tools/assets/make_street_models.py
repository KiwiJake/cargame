"""Makes assets/street/nz_street.glb: cars, cafe furniture, bus stops, trolleys and litter.
Needs only Python with numpy (no Blender):  python make_street_models.py
All shapes are original and generic, with no real makes or logos. Units are metres,
y is up, and the front of a car or a shelter faces +z."""
import json
import os
import struct
import numpy as np

# name: (sRGB colour, roughness, metallic). "paint" and "canvas" are white: the game tints them.
MATERIALS = {
    "paint": ((1.0, 1.0, 1.0), 0.28, 0.25), "canvas": ((1.0, 1.0, 1.0), 0.85, 0.0),
    "glass": ((0.11, 0.15, 0.19), 0.06, 0.55), "tyre": ((0.07, 0.07, 0.07), 0.9, 0.0),
    "alloy": ((0.66, 0.68, 0.70), 0.35, 0.8), "trim": ((0.10, 0.10, 0.11), 0.6, 0.0),
    "headlamp": ((0.86, 0.89, 0.92), 0.08, 0.6), "taillamp": ((0.55, 0.04, 0.04), 0.2, 0.2),
    "plate": ((0.92, 0.92, 0.90), 0.5, 0.0), "steel": ((0.45, 0.47, 0.50), 0.45, 0.7),
    "wood": ((0.45, 0.30, 0.18), 0.7, 0.0), "china": ((0.93, 0.92, 0.88), 0.3, 0.0),
    "coffee": ((0.25, 0.13, 0.06), 0.3, 0.0), "sign_blue": ((0.06, 0.27, 0.55), 0.5, 0.0),
    "white": ((0.95, 0.95, 0.95), 0.5, 0.0), "pane": ((0.40, 0.52, 0.58), 0.05, 0.6),
}


class Mesh:
    def __init__(self):
        self.parts = {}  # material -> list of triangles (3x3 arrays)

    def tri(self, material, a, b, c):
        a, b, c = (np.array(v, float) for v in (a, b, c))
        if np.linalg.norm(np.cross(b - a, c - a)) > 1e-8:
            self.parts.setdefault(material, []).append(np.array([a, b, c]))

    def solid(self, material, rings, cap=True, pick=None):
        """Joins rings of points (each wound the same way) into a closed shape.
        pick(centre, outward) may give a face another material."""
        rings = [np.array(r, float) for r in rings]
        tris = []
        n = len(rings[0])
        for a, b in zip(rings, rings[1:]):
            for i in range(n):
                j = (i + 1) % n
                tris += [(a[i], a[j], b[j]), (a[i], b[j], b[i])]
        if cap:
            for ring, flip in ((rings[0], True), (rings[-1], False)):
                mid = ring.mean(axis=0)
                for i in range(n):
                    j = (i + 1) % n
                    tris.append((mid, ring[j], ring[i]) if flip else (mid, ring[i], ring[j]))
        # Counter-clockwise seen from outside: the enclosed volume must be positive.
        volume = sum(np.dot(a, np.cross(b, c)) for a, b, c in tris)
        for a, b, c in tris:
            if volume < 0:
                b, c = c, b
            out = np.cross(b - a, c - a)
            length = np.linalg.norm(out)
            if length < 1e-8:
                continue
            chosen = pick((a + b + c) / 3.0, out / length) if pick else None
            self.tri(chosen or material, a, b, c)

    def box(self, material, centre, size, turn=0.0, tilt=0.0):
        x, y, z = (s / 2.0 for s in size)
        ring = [(-x, -y, 0), (x, -y, 0), (x, y, 0), (-x, y, 0)]
        ct, st, cl, sl = np.cos(turn), np.sin(turn), np.cos(tilt), np.sin(tilt)
        yaw = np.array([[ct, 0, st], [0, 1, 0], [-st, 0, ct]])
        lean = np.array([[1, 0, 0], [0, cl, -sl], [0, sl, cl]])
        rings = [[yaw @ lean @ np.array([p[0], p[1], end]) + np.array(centre) for p in ring]
                 for end in (-z, z)]
        self.solid(material, rings)

    def tube(self, material, start, end, radius, sides=10, end_radius=None):
        start, end = np.array(start, float), np.array(end, float)
        axis = (end - start) / np.linalg.norm(end - start)
        side = np.cross(axis, [0, 1, 0] if abs(axis[1]) < 0.9 else [1, 0, 0])
        side /= np.linalg.norm(side)
        other = np.cross(axis, side)
        last = radius if end_radius is None else end_radius
        rings = [[at + (side * np.cos(t) + other * np.sin(t)) * r
                  for t in np.linspace(0, 2 * np.pi, sides, endpoint=False)]
                 for at, r in ((start, radius), (end, last))]
        self.solid(material, rings)


# ---- Cars ----

def section(z, half, low, high, round_low=0.10, round_high=0.16, narrow_top=0.0):
    """A cross-section of a car body at "z": a rectangle with rounded corners, which
    can lean inwards towards the top."""
    pts = []
    h = max(high - low, 0.02)
    rl, rh = min(round_low, h * 0.45), min(round_high, h * 0.45)
    top = half - narrow_top
    for cx, cy, r, start in ((half - rl, low + rl, rl, -90), (top - rh, high - rh, rh, 0),
                             (-(top - rh), high - rh, rh, 90), (-(half - rl), low + rl, rl, 180)):
        for k in range(4):
            t = np.radians(start + 30 * k)
            pts.append((cx + r * np.cos(t), cy + r * np.sin(t), z))
    return pts


def car(length, width, belt, nose, roof, cabin, sill=0.28, wheel=0.32, tray=False, van=False):
    """"cabin" = (back of glass base, back of roof, front of roof, front of glass base)."""
    mesh = Mesh()
    half_l, half_w = length / 2.0, width / 2.0
    front_axle, back_axle = half_l - 0.80, -half_l + 0.78
    # The lower body: (z, half width, bottom, top).
    top_back = 0.62 if tray else belt
    stations = [(-half_l, half_w * 0.80, sill + 0.12, top_back - 0.14),
                (-half_l + 0.10, half_w * 0.93, sill + 0.02, top_back - 0.02),
                (-half_l + 0.45, half_w * 0.99, sill, top_back),
                (cabin[0], half_w, sill, top_back),
                (cabin[0] + 0.05, half_w, sill, belt),
                (cabin[3], half_w, sill, belt - 0.02),
                (half_l - 0.55, half_w * 0.98, sill, nose + 0.06),
                (half_l - 0.14, half_w * 0.91, sill + 0.03, nose - 0.03),
                (half_l, half_w * 0.76, sill + 0.14, nose - 0.18)]
    mesh.solid("paint", [section(z, w, lo, hi) for z, w, lo, hi in stations])
    # The glass house, with a painted roof and pillars.
    a, b, c, d = cabin
    base = belt - 0.05
    rings = [section(a, half_w - 0.05, base, base + 0.07, 0.01, 0.03, 0.02),
             section(b, half_w - 0.07, base, roof - 0.03, 0.01, 0.12, 0.14),
             section((b + c) / 2, half_w - 0.07, base, roof, 0.01, 0.12, 0.14),
             section(c, half_w - 0.07, base, roof - 0.04, 0.01, 0.12, 0.14),
             section(d, half_w - 0.05, base, base + 0.07, 0.01, 0.03, 0.02)]

    middle = (b + c) / 2
    cuts = [middle - 0.045, middle + 0.045] + ([c - 0.9] if van else [])

    def glazing(at, out):
        if out[1] > 0.82 and b - 0.05 < at[2] < c + 0.05:
            return "paint"
        if abs(out[0]) > 0.7 and abs(at[2] - middle) < 0.045:
            return "paint"
        if van and abs(out[0]) > 0.7 and at[2] < c - 0.9:
            return "paint"
        return None
    # Extra rings where a pillar starts and ends, so that its edges are straight.
    fine = [np.array(rings[0], float)]
    for first, second in zip(rings, rings[1:]):
        z0, z1 = first[0][2], second[0][2]
        for z in sorted(cut for cut in cuts if z0 + 0.01 < cut < z1 - 0.01):
            fine.append(np.array(first) + (np.array(second) - np.array(first)) * (z - z0) / (z1 - z0))
        fine.append(np.array(second, float))
    mesh.solid("glass", fine, pick=glazing)
    if tray:
        floor = 0.66
        mesh.box("trim", (0, floor - 0.02, (-half_l + a) / 2), (width - 0.16, 0.05, a + half_l - 0.1))
        for side in (-1, 1):
            mesh.box("paint", (side * (half_w - 0.05), floor + 0.20, (-half_l + a) / 2),
                     (0.09, 0.44, a + half_l - 0.06))
        mesh.box("paint", (0, floor + 0.20, -half_l + 0.07), (width - 0.12, 0.44, 0.08))
    # Wheels, in dark arches.
    for z in (front_axle, back_axle):
        for side in (-1, 1):
            x = side * half_w
            mesh.tube("trim", (x - side * 0.20, wheel, z), (x + side * 0.004, wheel, z), wheel + 0.07, 18)
            mesh.tube("tyre", (x - side * 0.19, wheel, z), (x + side * 0.035, wheel, z), wheel, 18)
            mesh.tube("alloy", (x + side * 0.02, wheel, z), (x + side * 0.045, wheel, z), wheel * 0.62, 14)
            mesh.tube("trim", (x + side * 0.04, wheel, z), (x + side * 0.05, wheel, z), wheel * 0.20, 8)
    for side in (-1, 1):
        mesh.box("headlamp", (side * half_w * 0.50, nose - 0.17, half_l - 0.045), (0.34, 0.11, 0.09))
        mesh.box("taillamp", (side * half_w * 0.58, top_back - 0.20, -half_l + 0.035), (0.24, 0.14, 0.08))
        mesh.box("trim", (side * (half_w + 0.03), belt + 0.02, d - 0.14), (0.10, 0.05, 0.07))
        mesh.box("paint", (side * (half_w + 0.12), belt + 0.07, d - 0.16), (0.14, 0.12, 0.18))
        mesh.box("trim", (side * (half_w - 0.004), belt - 0.11, (b + c) / 2 - 0.15), (0.03, 0.035, 0.14))
    mesh.box("trim", (0, sill + 0.22, half_l - 0.02), (width * 0.55, 0.16, 0.05))
    mesh.box("plate", (0, sill + 0.24, half_l + 0.008), (0.36, 0.11, 0.015))
    mesh.box("plate", (0, top_back - 0.26, -half_l - 0.004), (0.36, 0.11, 0.015))
    return mesh


# ---- Cafe furniture and bus stop ----

def table():
    m = Mesh()
    m.tube("steel", (0, 0, 0), (0, 0.025, 0), 0.24, 16)
    m.tube("steel", (0, 0.02, 0), (0, 0.72, 0), 0.032, 10)
    m.tube("wood", (0, 0.72, 0), (0, 0.755, 0), 0.36, 24)
    # What was left behind: two cups on saucers and a plate.
    for x, z in ((0.17, 0.06), (-0.12, -0.17)):
        m.tube("china", (x, 0.755, z), (x, 0.763, z), 0.065, 14)
        m.tube("china", (x, 0.763, z), (x, 0.835, z), 0.032, 12, 0.042)
        m.tube("coffee", (x, 0.835, z), (x, 0.837, z), 0.034, 12)
    m.tube("china", (-0.08, 0.755, 0.15), (-0.08, 0.768, z + 0.32), 0.10, 18)
    return m


def chair():
    m = Mesh()  # Faces +z: the back rest is at -z.
    for x in (-0.18, 0.18):
        m.tube("steel", (x, 0, 0.18), (x * 0.92, 0.45, 0.16), 0.016, 6)
        m.tube("steel", (x, 0, -0.20), (x * 0.92, 0.45, -0.17), 0.016, 6)
        m.tube("steel", (x * 0.92, 0.45, -0.17), (x * 0.9, 0.88, -0.23), 0.016, 6)
    m.box("wood", (0, 0.46, 0), (0.42, 0.035, 0.40))
    for y in (0.68, 0.80):
        m.box("wood", (0, y, -0.205 - (y - 0.68) * 0.11), (0.40, 0.08, 0.022), tilt=-0.11)
    return m


def umbrella():
    m = Mesh()
    m.tube("steel", (0, 0, 0), (0, 0.06, 0), 0.20, 12)
    m.tube("wood", (0, 0.05, 0), (0, 2.45, 0), 0.025, 8)

    def ring(radius, y):
        return [(radius * np.cos(t), y, radius * np.sin(t))
                for t in np.linspace(0, 2 * np.pi, 8, endpoint=False)]
    m.solid("canvas", [ring(1.12, 2.02), ring(1.12, 2.10), ring(0.62, 2.31), ring(0.03, 2.47)])
    m.tube("wood", (0, 2.46, 0), (0, 2.55, 0), 0.03, 8)
    return m


def bus_pole():
    m = Mesh()
    m.tube("steel", (0, 0, 0), (0, 2.75, 0), 0.038, 10)
    m.box("sign_blue", (0, 2.50, 0), (0.46, 0.46, 0.05))
    for face in (-0.03, 0.03):
        # A plain drawing of a bus.
        m.box("white", (0, 2.52, face), (0.30, 0.20, 0.006))
        for x in (-0.085, 0.0, 0.085):
            m.box("sign_blue", (x, 2.555, face * 1.15), (0.068, 0.07, 0.006))
        for x in (-0.085, 0.085):
            m.box("white", (x, 2.40, face), (0.055, 0.05, 0.006))
    m.box("white", (0, 1.55, 0), (0.26, 0.40, 0.04))  # Timetable.
    for k in range(6):
        for face in (-0.022, 0.022):
            m.box("trim", (0, 1.67 - k * 0.05, face), (0.19, 0.008, 0.002))
    return m


def bus_shelter():
    m = Mesh()  # Open side faces +z.
    for x in (-1.55, 1.55):
        for z in (-0.62, 0.55):
            m.box("trim", (x, 1.17, z), (0.07, 2.34, 0.07))
        m.box("pane", (x, 1.25, -0.20), (0.02, 1.75, 0.75))
    for x in (-1.03, 0.0, 1.03):
        m.box("pane", (x, 1.25, -0.63), (0.98, 1.75, 0.02))
    for x in (-0.515, 0.515):
        m.box("trim", (x, 1.17, -0.62), (0.05, 2.34, 0.05))
    m.box("trim", (0, 2.38, -0.03), (3.35, 0.09, 1.42))
    m.box("sign_blue", (0, 2.38, 0.69), (3.35, 0.11, 0.03))
    for z in (-0.40, -0.27, -0.14):
        m.box("wood", (0, 0.48, z), (2.4, 0.04, 0.11))
    for x in (-1.05, 1.05):
        m.box("steel", (x, 0.23, -0.27), (0.06, 0.46, 0.34))
    return m


# ---- Left behind ----

def car_door():
    """The driver's door standing open. The car's side is the plane x = 0, the hinge is at
    z = 0, and the shut door would reach back towards -z. It swings out towards -x."""
    m = Mesh()
    m.box("trim", (-0.006, 0.66, -0.53), (0.012, 0.66, 1.02))  # The dark doorway.
    m.box("tyre", (-0.014, 0.50, -0.72), (0.012, 0.28, 0.46))  # The seat inside.
    swing = np.radians(58)
    along = np.array([-np.sin(swing), 0.0, -np.cos(swing)])

    def panel(material, start, end, low, high, thick):
        at = along * (start + end) / 2.0 + np.array([0.0, (low + high) / 2.0, 0.0])
        m.box(material, at, (thick, high - low, end - start), turn=swing)
    panel("paint", 0.0, 1.04, 0.32, 0.95, 0.06)
    panel("trim", 0.08, 0.96, 0.40, 0.86, 0.085)
    panel("paint", 0.0, 0.07, 0.95, 1.36, 0.04)
    panel("paint", 0.97, 1.04, 0.95, 1.36, 0.04)
    panel("paint", 0.0, 1.04, 1.33, 1.39, 0.045)
    panel("pane", 0.07, 0.97, 0.95, 1.33, 0.012)
    return m


def trolley():
    m = Mesh()  # The handle is at -z.
    top = [(-0.28, 0.98, -0.42), (0.28, 0.98, -0.42), (0.24, 0.94, 0.46), (-0.24, 0.94, 0.46)]
    low = [(-0.23, 0.56, -0.34), (0.23, 0.56, -0.34), (0.19, 0.62, 0.38), (-0.19, 0.62, 0.38)]
    for ring in (top, low):
        for i in range(4):
            m.tube("steel", ring[i], ring[(i + 1) % 4], 0.011, 5)
    for i in range(4):
        a, b = np.array(top[i], float), np.array(top[(i + 1) % 4], float)
        c, d = np.array(low[i], float), np.array(low[(i + 1) % 4], float)
        for k in range(6):
            m.tube("steel", a + (b - a) * k / 6, c + (d - c) * k / 6, 0.006, 4)
    for k in range(1, 5):
        x = -0.22 + 0.44 * k / 5
        m.tube("steel", (x, 0.56, -0.34), (x * 0.85, 0.62, 0.38), 0.006, 4)
    for x in (-0.22, 0.22):
        m.tube("steel", (x, 0.12, 0.34), (x, 0.60, -0.34), 0.014, 6)
        m.tube("steel", (x, 0.12, 0.34), (x, 0.12, -0.36), 0.014, 6)
        m.tube("steel", (x, 0.12, -0.36), (x * 1.2, 1.06, -0.47), 0.014, 6)
        for z in (-0.36, 0.34):
            m.tube("tyre", (x - 0.018, 0.062, z), (x + 0.018, 0.062, z), 0.062, 10)
    m.tube("taillamp", (-0.29, 1.06, -0.47), (0.29, 1.06, -0.47), 0.022, 8)
    return m


def litter():
    m = Mesh()  # Papers, a bag and a dropped cup, about a metre across.
    for k, (x, z, turn, material) in enumerate([(-0.35, 0.10, 0.4, "white"), (0.22, -0.28, 1.9, "plate"),
                                                (0.40, 0.31, 2.7, "china"), (-0.12, -0.40, 0.9, "wood")]):
        m.box(material, (x, 0.004 + 0.001 * k, z), (0.21, 0.004, 0.29), turn=turn)
    m.tube("china", (0.00, 0.036, 0.08), (0.11, 0.036, 0.14), 0.026, 10, 0.036)
    m.tube("coffee", (0.11, 0.003, 0.14), (0.24, 0.003, 0.22), 0.002, 8, 0.05)
    m.solid("white", [[(-0.52 + r * np.cos(t), y, -0.18 + r * 0.7 * np.sin(t))
                       for t in np.linspace(0, 2 * np.pi, 9, endpoint=False)]
                      for r, y in ((0.13, 0.0), (0.16, 0.07), (0.07, 0.14), (0.02, 0.17))])
    return m


MODELS = {
    "car_hatch": car(4.05, 1.76, 0.92, 0.80, 1.50, (-1.92, -1.55, 0.10, 0.88)),
    "car_sedan": car(4.60, 1.80, 0.93, 0.78, 1.44, (-1.45, -0.80, 0.35, 1.12)),
    "car_suv": car(4.50, 1.88, 1.05, 0.94, 1.76, (-2.18, -1.88, 0.20, 0.98), sill=0.34, wheel=0.36),
    "car_wagon": car(4.65, 1.80, 0.93, 0.78, 1.50, (-2.25, -1.90, 0.30, 1.10)),
    "car_ute": car(5.20, 1.88, 1.06, 0.96, 1.80, (-0.55, -0.45, 0.70, 1.45), sill=0.40, wheel=0.38, tray=True),
    "car_van": car(4.90, 1.90, 1.12, 0.98, 2.02, (-2.40, -2.28, 1.20, 1.90), sill=0.34, wheel=0.34, van=True),
    "cafe_table": table(), "cafe_chair": chair(), "umbrella": umbrella(),
    "bus_pole": bus_pole(), "bus_shelter": bus_shelter(),
    "car_door": car_door(), "trolley": trolley(), "litter": litter(),
}


def normals_of(tris):
    """Smooth where neighbouring faces meet gently, sharp where they meet at an edge."""
    face = np.cross(tris[:, 1] - tris[:, 0], tris[:, 2] - tris[:, 0])
    unit = face / np.linalg.norm(face, axis=1)[:, None]
    at = {}
    for i, tri in enumerate(tris):
        for p in tri:
            at.setdefault(tuple(np.round(p, 4)), []).append(i)
    out = np.zeros_like(tris)
    for i, tri in enumerate(tris):
        for k, p in enumerate(tri):
            near = [j for j in at[tuple(np.round(p, 4))] if np.dot(unit[i], unit[j]) > 0.72]
            total = face[near].sum(axis=0)
            out[i, k] = total / np.linalg.norm(total)
    return out


def write_glb(path, models):
    names = list(MATERIALS)

    def linear(c):
        return [v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in c]
    doc = {"asset": {"version": "2.0", "generator": "NZDriving make_street_models.py"},
           "scene": 0, "scenes": [{"nodes": list(range(len(models)))}],
           "nodes": [], "meshes": [], "accessors": [], "bufferViews": [],
           "materials": [{"name": n, "pbrMetallicRoughness": {
               "baseColorFactor": linear(MATERIALS[n][0]) + [1.0],
               "roughnessFactor": MATERIALS[n][1], "metallicFactor": MATERIALS[n][2]}}
               for n in names]}
    data = bytearray()

    def accessor(values):
        values = np.asarray(values, np.float32)
        doc["bufferViews"].append({"buffer": 0, "byteOffset": len(data),
                                   "byteLength": values.nbytes, "target": 34962})
        data.extend(values.tobytes())
        doc["accessors"].append({"bufferView": len(doc["bufferViews"]) - 1,
                                 "componentType": 5126, "count": len(values), "type": "VEC3",
                                 "min": values.min(axis=0).tolist(),
                                 "max": values.max(axis=0).tolist()})
        return len(doc["accessors"]) - 1
    for name, mesh in models.items():
        primitives = []
        for material, tris in mesh.parts.items():
            tris = np.array(tris)
            primitives.append({"attributes": {"POSITION": accessor(tris.reshape(-1, 3)),
                                              "NORMAL": accessor(normals_of(tris).reshape(-1, 3))},
                               "material": names.index(material)})
        doc["meshes"].append({"name": name, "primitives": primitives})
        doc["nodes"].append({"name": name, "mesh": len(doc["meshes"]) - 1})
    doc["buffers"] = [{"byteLength": len(data)}]
    text = json.dumps(doc).encode()
    text += b" " * (-len(text) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(data)))
        f.write(struct.pack("<I4s", len(text), b"JSON") + text)
        f.write(struct.pack("<I4s", len(data), b"BIN\0") + bytes(data))


if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    folder = os.path.join(here, "..", "..", "assets", "street")
    os.makedirs(folder, exist_ok=True)
    write_glb(os.path.join(folder, "nz_street.glb"), MODELS)
    for name, mesh in MODELS.items():
        print(name, sum(len(t) for t in mesh.parts.values()), "triangles")
