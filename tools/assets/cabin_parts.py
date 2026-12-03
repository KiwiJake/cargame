"""Rounded dashboard, instrument hood, wheel centre, door tops and roof lining for the
Kowhai Coupe, as plain geometry (no Blender needed here).

Positions are in the coupe's model space (+y up, the dashboard at +z, the driver at negative
x), except the steering wheel spokes, which are in the wheel's own space (driver at -z).
The dashboard's face stays at z = 0.53 and the instrument panel's at z = 0.507, so the
dials, vents and radio still sit on them.
"""
import math

from person_parts import Piece
from smooth_shapes import _skin, _unit, outline, piece, shell, sweep

DASH_HALF_WIDTH = 0.665


def _along_x(material, profile, stations):
    """A body along x with the side shape "profile" [(z, y), ...]. Each station is
    (x, scale): the shape shrinks about its middle, which rounds off the ends."""
    mid_z = sum(p[0] for p in profile) / len(profile)
    mid_y = sum(p[1] for p in profile) / len(profile)
    rings = [[(x, mid_y + (y - mid_y) * s, mid_z + (z - mid_z) * s) for z, y in profile]
             for x, s in stations]
    vertices, triangles = _skin(rings, True)
    # Make sure the faces point outwards whichever way round the profile was drawn.
    volume = 0.0
    for a, b, c in triangles:
        p, q, r = vertices[a], vertices[b], vertices[c]
        volume += (p[0] * (q[1] * r[2] - q[2] * r[1]) - p[1] * (q[0] * r[2] - q[2] * r[0])
                   + p[2] * (q[0] * r[1] - q[1] * r[0]))
    if volume < 0.0:
        triangles = [(a, c, b) for a, b, c in triangles]
    return piece(material, [(vertices, triangles)])


def dashboard():
    """A padded dashboard with a rolled front edge, in place of the plain block."""
    profile = [(0.540, 0.665), (0.532, 0.690), (0.530, 0.760), (0.530, 0.826), (0.534, 0.846),
               (0.545, 0.861), (0.563, 0.870), (0.600, 0.876), (0.660, 0.877), (0.740, 0.868),
               (0.800, 0.855), (0.800, 0.665)]
    w = DASH_HALF_WIDTH
    stations = [(-w, 0.82), (-w + 0.012, 0.95), (-w + 0.035, 1.0), (w - 0.035, 1.0),
                (w - 0.012, 0.95), (w, 0.82)]
    return _along_x("interior", profile, stations)


def instrument_panel():
    """The flat panel the dials sit on, with rounded corners."""
    return shell(-0.360, 0.814, [(0.507, 0.158, 0.087), (0.512, 0.163, 0.091),
                                 (0.535, 0.163, 0.091)], 4.0)


def instrument_hood(material):
    """A curved hood arching over both dials."""
    path = [(-0.549, 0.760), (-0.550, 0.835), (-0.543, 0.885), (-0.522, 0.915), (-0.485, 0.932),
            (-0.430, 0.940), (-0.360, 0.943), (-0.290, 0.940), (-0.235, 0.932), (-0.198, 0.915),
            (-0.177, 0.885), (-0.170, 0.835), (-0.171, 0.760)]
    rings = []
    for k, (x, y) in enumerate(path):
        before, after = path[max(k - 1, 0)], path[min(k + 1, len(path) - 1)]
        tx, ty, _ = _unit((after[0] - before[0], after[1] - before[1], 0.0))
        # The band is wide front to back (z) and thin across the arch.
        rings.append([(x + ty * v, y - tx * v, 0.512 + u)
                      for u, v in outline(0.046, 0.010, 3.0, 20)])
    vertices, triangles = _skin(rings, True)
    return piece(material, [(vertices, triangles)])


def spokes():
    """Three tapered spokes and a rounded centre pad (wheel's own space)."""
    arms = []
    for end in ((0.163, -0.006), (-0.163, -0.006), (0.0, -0.163)):
        side_arm = end[1] > -0.1
        start = (0.0, -0.006)
        path = [(start[0] + (end[0] - start[0]) * s, start[1] + (end[1] - start[1]) * s,
                 0.004) for s in (0.15, 0.45, 0.75, 1.0)]
        # Half sizes are (across the spoke, towards the driver).
        wide = [0.030, 0.019, 0.015, 0.019] if side_arm else [0.024, 0.016, 0.013, 0.017]
        arms.append(_flat_arm(path, [(w, 0.009) for w in wide]))
    pad = shell(0.0, -0.006, [(-0.017, 0.040, 0.030), (-0.013, 0.050, 0.040),
                              (-0.002, 0.056, 0.045), (0.018, 0.052, 0.042)], 3.2)
    return [piece("NZX_grip", arms), piece("NZX_dash", [pad])]


def _flat_arm(path, halves):
    """A closed flat bar in the x-y plane along "path", with (width, depth) half sizes."""
    rings = []
    for k, point in enumerate(path):
        before, after = path[max(k - 1, 0)], path[min(k + 1, len(path) - 1)]
        tx, ty, _ = _unit(tuple(after[i] - before[i] for i in range(3)))
        rings.append([(point[0] + ty * u, point[1] - tx * u, point[2] + v)
                      for u, v in outline(halves[k][0], halves[k][1], 2.6, 14)])
    vertices, triangles = _skin(rings, True)
    return vertices, [(a, c, b) for a, b, c in triangles] if _inside_out(vertices, triangles) else triangles


def _inside_out(vertices, triangles):
    total = 0.0
    for a, b, c in triangles:
        p, q, r = vertices[a], vertices[b], vertices[c]
        total += (p[0] * (q[1] * r[2] - q[2] * r[1]) - p[1] * (q[0] * r[2] - q[2] * r[0])
                  + p[2] * (q[0] * r[1] - q[1] * r[0]))
    return total < 0.0


def roof_height(x):
    """The roof lining arches: higher in the middle than at the sides."""
    return 1.252 + 0.034 * max(0.0, 1.0 - (x / 0.62) ** 2)


def headliner():
    """An arched roof lining in place of the flat slab."""
    across = [-0.62 + 1.24 * i / 24 for i in range(25)]
    section = ([(x, roof_height(x)) for x in across]
               + [(x, roof_height(x) + 0.016) for x in reversed(across)])
    rings = [[(x, y, z) for x, y in section] for z in (-1.15, 0.12)]
    n = len(section)
    vertices = rings[0] + rings[1]
    triangles = []
    for i in range(n):
        j = (i + 1) % n
        triangles.extend([(i, j, n + j), (i, n + j, n + i)])
    for i in range(24):  # Close the two ends.
        a, b, c, d = i, i + 1, n - 2 - i, n - 1 - i
        triangles.extend([(a, c, b), (a, d, c), (n + a, n + b, n + c), (n + a, n + c, n + d)])
    if _inside_out(vertices, triangles):
        triangles = [(a, c, b) for a, b, c in triangles]
    return Piece("NZX_headliner", vertices, [i for t in triangles for i in t],
                 [(0.0, 0.0)] * len(vertices))


def header_rail():
    """A soft dark edge along the front of the roof lining."""
    xs = [-0.615 + 1.23 * i / 16 for i in range(17)]
    return piece("NZX_door_dark", [sweep([(x, roof_height(x) + 0.004, 0.118) for x in xs],
                                         [(0.011, 0.011)] * len(xs), 10)])


def visor(centre_x):
    """A thin rounded sun visor, folded up against the lining and curved to match it."""
    rings = []
    for z, w in ((-0.015, 0.150), (-0.005, 0.170), (0.075, 0.170), (0.088, 0.150)):
        rings.append([(centre_x + u, roof_height(centre_x + u) - 0.005 + v * 0.4, z)
                      for u, v in outline(w, 0.008, 3.0, 28)])
    vertices, triangles = _skin(rings, True)
    return piece("NZX_headliner", [(vertices, triangles)])


def replacements():
    """{node name: [Piece, ...]} for original parts that get a new rounded shape."""
    return {"dash_main_2": [dashboard()],
            "dash_cluster_2": [piece("trim", [instrument_panel()])],
            "STEER_spokes_2": spokes()}
