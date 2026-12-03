"""The body parts of the person, as plain geometry (no Blender needed here).

Every part is built around its own joint, in the game's axes (+y up, -z is the way the
person faces, +x is the person's right), so the game can hang each part on the matching
joint of its skeleton without any moving or turning. Parts are smooth tapered rings
("lofts"): torso, limbs, neck, head with nose, ears, eyes, brows, lips and hair, hands with
fingers, and shoes. Left parts are the right ones mirrored.

The pieces have the fields build_assets.build_model expects.
"""
import math
from collections import namedtuple

Piece = namedtuple("Piece", "material positions indices uvs")

# sRGB 0-255, roughness.
MATERIALS = {
    "skin": {"colour": (199, 152, 124), "rough": 0.62},
    "shirt": {"colour": (36, 66, 104), "rough": 0.9},
    "trousers": {"colour": (36, 38, 46), "rough": 0.9},
    "shoes": {"colour": (22, 22, 24), "rough": 0.55},
    "sole": {"colour": (58, 58, 60), "rough": 0.9},
    "hair": {"colour": (36, 26, 20), "rough": 0.8},
    "eye_white": {"colour": (236, 234, 228), "rough": 0.3},
    "iris": {"colour": (70, 48, 30), "rough": 0.25},
    "lip": {"colour": (150, 86, 82), "rough": 0.5},
}

PART_NAMES = ["pelvis", "chest", "neck", "head", "upper_arm_R", "upper_arm_L",
              "forearm_R", "forearm_L", "thigh_R", "thigh_L", "shin_R", "shin_L"]


class Shape:
    """Vertices and triangles of one material."""

    def __init__(self, material):
        self.material = material
        self.vertices = []
        self.triangles = []

    def add(self, vertices, triangles):
        offset = len(self.vertices)
        self.vertices.extend(vertices)
        self.triangles.extend((a + offset, b + offset, c + offset) for a, b, c in triangles)


def loft(sections, segments=18, squareness=2.0):
    """A closed tube through rings. Each section is (y, cx, cz, rx, rz): height, centre and
    the two half-widths. Triangles run counter-clockwise seen from outside. "squareness" 2 gives
    ellipses; 3 to 4 gives rounded rectangles (cushions)."""
    sections = sorted(sections, key=lambda s: s[0])
    vertices = []
    for y, cx, cz, rx, rz in sections:
        for i in range(segments):
            a = 2.0 * math.pi * i / segments
            c, sn = math.cos(a), math.sin(a)
            power = 2.0 / squareness
            vertices.append((cx + rx * math.copysign(abs(c) ** power, c), y,
                             cz + rz * math.copysign(abs(sn) ** power, sn)))
    triangles = []
    for k in range(len(sections) - 1):
        for i in range(segments):
            j = (i + 1) % segments
            a, b = k * segments + i, k * segments + j
            c, d = (k + 1) * segments + j, (k + 1) * segments + i
            triangles.append((a, d, c))
            triangles.append((a, c, b))
    for ring, top in ((0, False), (len(sections) - 1, True)):
        y, cx, cz = sections[ring][0], sections[ring][1], sections[ring][2]
        centre = len(vertices)
        vertices.append((cx, y, cz))
        for i in range(segments):
            j = (i + 1) % segments
            p, q = ring * segments + i, ring * segments + j
            triangles.append((centre, q, p) if top else (centre, p, q))
    return vertices, triangles


def tube(points_radii, segments=14):
    """A round tube: [(y, radius), ...]."""
    return loft([(y, 0.0, 0.0, r, r) for y, r in points_radii], segments)


def ellipsoid(centre, radii, segments=14, rings=8):
    sections = []
    for k in range(rings + 1):
        phi = -1.35 + 2.7 * k / rings
        sections.append((centre[1] + radii[1] * math.sin(phi) / math.sin(1.35), centre[0],
                         centre[2], radii[0] * math.cos(phi), radii[2] * math.cos(phi)))
    return loft(sections, segments)


def moved(geometry, offset):
    vertices, triangles = geometry
    return [(x + offset[0], y + offset[1], z + offset[2]) for x, y, z in vertices], triangles


def turned_x(geometry, angle):
    """Turned about the x axis."""
    vertices, triangles = geometry
    c, s = math.cos(angle), math.sin(angle)
    return [(x, y * c - z * s, y * s + z * c) for x, y, z in vertices], triangles


def mirror_x(geometry):
    vertices, triangles = geometry
    return [(-x, y, z) for x, y, z in vertices], [(a, c, b) for a, b, c in triangles]


def volume(geometry):
    """Signed volume: positive when the triangles face outwards."""
    vertices, triangles = geometry
    total = 0.0
    for a, b, c in triangles:
        p, q, r = vertices[a], vertices[b], vertices[c]
        total += (p[0] * (q[1] * r[2] - q[2] * r[1]) - p[1] * (q[0] * r[2] - q[2] * r[0])
                  + p[2] * (q[0] * r[1] - q[1] * r[0])) / 6.0
    return total


def _right_parts():
    """The parts that differ between the sides, as the right-hand version.
    Returns {name: {material: geometry list}}."""
    parts = {}

    def put(name, material, geometry):
        parts.setdefault(name, {}).setdefault(material, []).append(geometry)

    # Seat of the trousers; the hip joint is the origin.
    put("pelvis", "trousers", loft([(-0.14, 0, 0, 0.15, 0.10), (-0.06, 0, 0, 0.175, 0.11),
                                    (0.02, 0, 0, 0.165, 0.105), (0.08, 0, 0, 0.15, 0.10)], 22))
    # Chest, from the waist (torso joint at the hips) up to the neck.
    put("chest", "shirt", loft([(0.04, 0, 0, 0.160, 0.100), (0.14, 0, 0, 0.165, 0.102),
                                (0.26, 0, 0.004, 0.185, 0.115), (0.38, 0, 0.0, 0.200, 0.122),
                                (0.47, 0, 0.0, 0.200, 0.115), (0.53, 0, 0.0, 0.170, 0.095),
                                (0.57, 0, 0.0, 0.085, 0.070), (0.595, 0, 0.0, 0.062, 0.062)], 24))
    put("neck", "skin", tube([(0.57, 0.052), (0.64, 0.050), (0.70, 0.050)], 16))
    put("neck", "shirt", loft([(0.55, 0, 0, 0.068, 0.068), (0.585, 0, 0, 0.066, 0.066)], 16))
    # Head: the joint is the middle of the head.
    put("head", "skin", loft([(-0.125, 0, -0.02, 0.040, 0.050), (-0.095, 0, -0.02, 0.075, 0.080),
                              (-0.040, 0, 0.0, 0.098, 0.105), (0.020, 0, 0.0, 0.108, 0.115),
                              (0.070, 0, 0.0, 0.104, 0.112), (0.110, 0, 0.01, 0.080, 0.090),
                              (0.130, 0, 0.01, 0.030, 0.040)], 24))
    put("head", "skin", ellipsoid((0.0, -0.02, -0.115), (0.012, 0.022, 0.018), 10, 6))  # Nose.
    put("head", "hair", loft([(-0.02, 0, 0.02, 0.112, 0.120), (0.05, 0, 0.02, 0.110, 0.120),
                              (0.10, 0, 0.015, 0.085, 0.095), (0.137, 0, 0.012, 0.035, 0.045)], 24))
    return parts


def _right_side_features(parts):
    def put(name, material, geometry):
        parts.setdefault(name, {}).setdefault(material, []).append(geometry)

    # Face features on the right; mirrored copies are added for the left.
    put("head", "skin", ellipsoid((0.107, 0.0, 0.005), (0.012, 0.030, 0.020), 10, 6))  # Ear.
    put("head", "eye_white", ellipsoid((0.038, 0.022, -0.105), (0.013, 0.008, 0.007), 10, 6))
    put("head", "iris", ellipsoid((0.038, 0.022, -0.109), (0.0065, 0.0065, 0.004), 8, 5))
    put("head", "hair", ellipsoid((0.038, 0.048, -0.106), (0.020, 0.004, 0.006), 10, 4))  # Brow.

    # Arm: shoulder joint at the origin, hanging along -y.
    put("upper_arm_R", "shirt", ellipsoid((0.0, -0.01, 0.0), (0.054, 0.058, 0.056), 14, 8))
    put("upper_arm_R", "shirt", tube([(0.03, 0.058), (-0.05, 0.053), (-0.12, 0.050),
                                      (-0.17, 0.0515)], 16))
    put("upper_arm_R", "skin", tube([(-0.165, 0.046), (-0.22, 0.044), (-0.28, 0.043)], 16))
    # Forearm: elbow joint at the origin.
    put("forearm_R", "skin", ellipsoid((0.0, 0.0, 0.0), (0.043, 0.043, 0.043), 14, 8))
    put("forearm_R", "skin", tube([(0.0, 0.043), (-0.07, 0.042), (-0.17, 0.034),
                                   (-0.265, 0.029)], 16))
    # Hand, hanging below the wrist, palm towards the body.
    put("forearm_R", "skin", loft([(-0.262, 0, 0, 0.022, 0.034), (-0.292, 0, 0, 0.021, 0.043),
                                   (-0.332, 0, 0, 0.019, 0.042), (-0.348, 0, 0, 0.016, 0.040)], 14))
    for z in (-0.0315, -0.0105, 0.0105, 0.0315):
        put("forearm_R", "skin", moved(tube([(-0.34, 0.0085), (-0.395, 0.0078), (-0.42, 0.0055)], 8),
                                       (0.0, 0.0, z)))
    put("forearm_R", "skin", moved(turned_x(ellipsoid((0, 0, 0), (0.011, 0.030, 0.011), 8, 5), 0.4),
                                   (-0.014, -0.305, -0.040)))  # Thumb.
    # Leg: hip joint at the origin.
    put("thigh_R", "trousers", ellipsoid((0.0, 0.0, 0.0), (0.09, 0.09, 0.09), 14, 8))
    put("thigh_R", "trousers", tube([(0.04, 0.090), (-0.08, 0.087), (-0.25, 0.072),
                                     (-0.44, 0.060)], 18))
    # Shin with the shoe: knee joint at the origin.
    put("shin_R", "trousers", ellipsoid((0.0, 0.0, 0.0), (0.060, 0.060, 0.060), 14, 8))
    put("shin_R", "trousers", tube([(0.0, 0.060), (-0.11, 0.063), (-0.26, 0.047),
                                    (-0.43, 0.038)], 16))
    shoe = turned_x(loft([(-0.09, 0, 0, 0.040, 0.034), (-0.04, 0, 0, 0.048, 0.037),
                          (0.06, 0, 0, 0.052, 0.036), (0.14, 0, 0, 0.046, 0.026),
                          (0.19, 0, 0, 0.026, 0.016)], 16), -math.pi / 2.0)
    put("shin_R", "shoes", moved(shoe, (0.0, -0.455, 0.0)))
    sole = turned_x(loft([(-0.095, 0, 0, 0.042, 0.010), (0.0, 0, 0, 0.054, 0.010),
                          (0.12, 0, 0, 0.050, 0.010), (0.195, 0, 0, 0.028, 0.008)], 16),
                    -math.pi / 2.0)
    put("shin_R", "sole", moved(sole, (0.0, -0.488, 0.0)))
    put("head", "lip", ellipsoid((0.0, -0.062, -0.099), (0.022, 0.004, 0.006), 10, 4))
    return parts


def build_parts():
    """{part name: [Piece, ...]}, one piece per material."""
    right = _right_side_features(_right_parts())
    parts = {}
    for name, by_material in right.items():
        if name.endswith("_R"):
            sides = {name: by_material, name[:-2] + "_L": {
                material: [mirror_x(g) for g in geometries]
                for material, geometries in by_material.items()}}
        else:
            sides = {name: dict(by_material)}
            if name == "head":
                # Left ear, eye, iris and brow: the right-hand features mirrored.
                for material in ("skin", "eye_white", "iris", "hair"):
                    extras = [mirror_x(g) for g in right["head"][material][1 if material == "skin" else 0:]
                              if _is_feature(g)]
                    sides[name][material] = list(sides[name][material]) + extras
        for part, materials in sides.items():
            parts[part] = [_piece(material, geometries) for material, geometries in materials.items()]
    return parts


def _is_feature(geometry):
    """Face features sit to the right of the middle; the head itself and the nose are centred."""
    xs = [v[0] for v in geometry[0]]
    return sum(xs) / len(xs) > 0.02


def _piece(material, geometries):
    shape = Shape(material)
    for vertices, triangles in geometries:
        shape.add(vertices, triangles)
    indices = [i for triangle in shape.triangles for i in triangle]
    return Piece(material, shape.vertices, indices, [(0.0, 0.0)] * len(shape.vertices))
