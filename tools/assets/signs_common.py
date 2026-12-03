"""Shared description of the NZDriving street sign models.

Used by make_sign_textures.py (the pictures), make_sign_models.py (a plain .glb
written without Blender) and tools/blender/build_assets.py (the same signs built
in Blender with rounded edges). Keeping the shapes in one place means the three
always agree.

Units are metres. Every model stands with its pole at x = 0, z = 0 and the
ground at y = 0. The sign faces +Z, which is the way a glTF/Godot model "faces".
The signs are modelled on New Zealand road signs but are simplified drawings,
not copies of the official drawings in the NZTA Traffic Control Devices Manual.
"""
import math

# Speed limits that get a sign. Mapped limits in between are rounded to the nearest.
SPEEDS = [5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 60, 70, 80, 90, 100, 110]

POLE_RADIUS = 0.034       # 68 mm round post
POLE_SIDES = 8
PLATE_THICKNESS = 0.012
PLATE_GAP = 0.004         # between the post and the back of the plate

# sRGB colours 0..255.
RED = (205, 18, 41)
WHITE = (248, 248, 246)
BLACK = (20, 20, 22)
YELLOW = (255, 209, 0)
BLADE_GREEN = (0, 92, 62)   # white lettering on green: council street name blades
METAL = (150, 154, 158)

# Face shapes. "size" is the side of the square picture that covers the face.
# "centre" is the height of the middle of the face above the ground.
FACES = {
    "stop":        {"shape": "octagon",  "size": 0.75, "centre": 2.15},
    "give_way":    {"shape": "triangle", "size": 0.90, "centre": 2.05},
    "pedestrian":  {"shape": "diamond",  "size": 0.92, "centre": 2.05},
}
for _speed in SPEEDS:
    FACES["speed_%d" % _speed] = {"shape": "disc", "size": 0.60, "centre": 2.10}

BLADE_LENGTH = 1.0   # the game stretches this to fit each street name
BLADE_HEIGHT = 0.20
BLADE_POLE = 3.2     # pole that carries street name blades


def srgb_to_linear(value):
    c = value / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def linear_colour(rgb, alpha=1.0):
    return [round(srgb_to_linear(c), 5) for c in rgb] + [alpha]


def outline(shape, size):
    """Corners of a face, going anti-clockwise as seen from the front, relative to its centre."""
    if shape == "octagon":
        radius = (size / 2.0) / math.cos(math.pi / 8.0)
        return [(radius * math.cos(math.pi / 8.0 + k * math.pi / 4.0),
                 radius * math.sin(math.pi / 8.0 + k * math.pi / 4.0)) for k in range(8)]
    if shape == "disc":
        return [(size / 2.0 * math.cos(k * math.tau / 48.0),
                 size / 2.0 * math.sin(k * math.tau / 48.0)) for k in range(48)]
    if shape == "diamond":
        half = size / 2.0
        return [(half, 0.0), (0.0, half), (-half, 0.0), (0.0, -half)]
    raise ValueError(shape)


def triangle_corners(size):
    """Anti-clockwise from the front: apex at the bottom, then top right, top left."""
    height = size * math.sqrt(3.0) / 2.0
    return [(0.0, -height / 2.0), (size / 2.0, height / 2.0), (-size / 2.0, height / 2.0)]


def face_outline(name):
    face = FACES[name]
    if face["shape"] == "triangle":
        return triangle_corners(face["size"])
    return outline(face["shape"], face["size"])


# ----------------------------------------------------------------- mesh pieces
class Primitive:
    """One drawable piece with a single material."""

    def __init__(self, material):
        self.material = material
        self.positions = []
        self.normals = []
        self.uvs = []
        self.indices = []

    def vertex(self, position, normal, uv=(0.0, 0.0)):
        self.positions.append(tuple(position))
        self.normals.append(tuple(normal))
        self.uvs.append(tuple(uv))
        return len(self.positions) - 1

    def triangle(self, a, b, c):
        self.indices.extend((a, b, c))


def pole(height, radius=POLE_RADIUS, sides=POLE_SIDES, material="metal"):
    piece = Primitive(material)
    for k in range(sides + 1):
        angle = math.tau * k / sides
        nx, nz = math.cos(angle), math.sin(angle)
        piece.vertex((nx * radius, 0.0, nz * radius), (nx, 0.0, nz), (k / sides, 1.0))
        piece.vertex((nx * radius, height, nz * radius), (nx, 0.0, nz), (k / sides, 0.0))
    for k in range(sides):
        a, b, c, d = 2 * k, 2 * k + 1, 2 * k + 2, 2 * k + 3
        # Seen from outside, anti-clockwise: bottom k+1, bottom k, top k, top k+1.
        piece.triangle(a, d, c)
        piece.triangle(a, b, d)
    top = piece.vertex((0.0, height, 0.0), (0.0, 1.0, 0.0))
    ring = [piece.vertex((math.cos(math.tau * k / sides) * radius, height,
                          math.sin(math.tau * k / sides) * radius), (0.0, 1.0, 0.0))
            for k in range(sides)]
    for k in range(sides):
        piece.triangle(top, ring[(k + 1) % sides], ring[k])
    return piece


def plate(corners, centre_y, size, face_material, back_material="plate_back",
          thickness=PLATE_THICKNESS, z_back=POLE_RADIUS + PLATE_GAP, textured=True):
    """A flat convex plate: front face, back face and edge. Returns [front, back] primitives.
    The picture is the square of side "size" centred on the face."""
    front = Primitive(face_material)
    back = Primitive(back_material)
    z_front = z_back + thickness
    cx = 0.0
    n = len(corners)

    def uv(point):
        if not textured:
            return (0.5, 0.5)
        return (0.5 + (point[0] - cx) / size, 0.5 - point[1] / size)

    centre = front.vertex((0.0, centre_y, z_front), (0.0, 0.0, 1.0), uv((0.0, 0.0)))
    ring = [front.vertex((p[0], centre_y + p[1], z_front), (0.0, 0.0, 1.0), uv(p)) for p in corners]
    for k in range(n):
        front.triangle(centre, ring[k], ring[(k + 1) % n])
    centre_b = back.vertex((0.0, centre_y, z_back), (0.0, 0.0, -1.0))
    ring_b = [back.vertex((p[0], centre_y + p[1], z_back), (0.0, 0.0, -1.0)) for p in corners]
    for k in range(n):
        back.triangle(centre_b, ring_b[(k + 1) % n], ring_b[k])
    # Edge: one quad per side with a flat outward normal.
    for k in range(n):
        p, q = corners[k], corners[(k + 1) % n]
        dx, dy = q[0] - p[0], q[1] - p[1]
        length = math.hypot(dx, dy) or 1.0
        normal = (dy / length, -dx / length, 0.0)
        a = back.vertex((p[0], centre_y + p[1], z_back), normal)
        b = back.vertex((q[0], centre_y + q[1], z_back), normal)
        c = back.vertex((q[0], centre_y + q[1], z_front), normal)
        d = back.vertex((p[0], centre_y + p[1], z_front), normal)
        back.triangle(a, b, c)
        back.triangle(a, c, d)
    return [front, back]


def build_models():
    """{model name: [Primitive, ...]}."""
    models = {}
    for name, face in FACES.items():
        corners = face_outline(name)
        top = face["centre"] + max(p[1] for p in corners)
        pieces = [pole(top + 0.05)]
        pieces.extend(plate(corners, face["centre"], face["size"], "face_" + name))
        models["sign_" + name] = pieces
    # A street name blade, one metre long, centred on the post. Plain green both sides.
    half = BLADE_LENGTH / 2.0
    height = BLADE_HEIGHT / 2.0
    # Anti-clockwise from the front: bottom right, top right, top left, bottom left.
    blade = [(half, -height), (half, height), (-half, height), (-half, -height)]
    models["sign_blade"] = plate(blade, 0.0, BLADE_LENGTH, "blade_green", "blade_green",
                                 thickness=0.014, z_back=POLE_RADIUS + 0.006, textured=False)
    models["sign_blade_pole"] = [pole(BLADE_POLE)]
    return models


def materials():
    """Material table: name -> dict(colour=sRGB or None, texture=file name or None)."""
    table = {
        "metal": {"colour": METAL, "texture": None, "glow": 0.0},
        "plate_back": {"colour": METAL, "texture": None, "glow": 0.0},
        "blade_green": {"colour": BLADE_GREEN, "texture": None, "glow": 0.15},
    }
    for name in FACES:
        table["face_" + name] = {"colour": WHITE, "texture": "face_%s.png" % name, "glow": 0.22}
    return table
