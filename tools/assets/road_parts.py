"""Road furniture as plain geometry (no Blender needed here), in the game's axes: +y up,
origin on the road surface, and the long side of each piece along z (the way the road runs).
Three pieces: a round manhole cover, a kerb drain grate and a pair of cat's eyes.
Sizes are close to real New Zealand ones: cover 0.7 m across, grate 0.6 x 0.4 m.
"""
import math

from person_parts import Piece, Shape, loft, moved
from smooth_shapes import piece

MATERIALS = {
    "road_iron": {"colour": (46, 46, 48), "rough": 0.55, "metal": 0.7},
    "road_concrete": {"colour": (150, 150, 146), "rough": 0.9, "metal": 0.0},
    "road_pit": {"colour": (8, 8, 9), "rough": 1.0, "metal": 0.0},
    "road_stud": {"colour": (120, 122, 126), "rough": 0.4, "metal": 0.8},
    "road_reflector": {"colour": (240, 240, 232), "rough": 0.12, "metal": 0.0},
}
MODEL_NAMES = ["road_manhole", "road_grate", "road_cat_eye"]


def box(centre, size, turn=0.0):
    """A box as (vertices, triangles), outside faces counter-clockwise. "turn" is about y."""
    cx, cy, cz = centre
    hx, hy, hz = (s / 2.0 for s in size)
    c, s = math.cos(turn), math.sin(turn)
    corners = [(-hx, -hy, -hz), (hx, -hy, -hz), (hx, hy, -hz), (-hx, hy, -hz),
               (-hx, -hy, hz), (hx, -hy, hz), (hx, hy, hz), (-hx, hy, hz)]
    vertices = [(cx + x * c + z * s, cy + y, cz - x * s + z * c) for x, y, z in corners]
    faces = [(0, 3, 2, 1), (4, 5, 6, 7), (0, 4, 7, 3), (1, 2, 6, 5), (3, 7, 6, 2), (0, 1, 5, 4)]
    triangles = []
    for a, b, d, e in faces:
        triangles += [(a, b, d), (a, d, e)]
    return vertices, triangles


def manhole():
    frame = loft([(0.0, 0, 0, 0.43, 0.43), (0.007, 0, 0, 0.42, 0.42),
                  (0.011, 0, 0, 0.37, 0.37)], 28)
    cover = loft([(0.008, 0, 0, 0.36, 0.36), (0.0125, 0, 0, 0.355, 0.355),
                  (0.0135, 0, 0, 0.34, 0.34)], 28)
    # A raised grid of ribs on the lid, as on a real cover.
    ribs = []
    for k in range(-3, 4):
        reach = math.sqrt(max(0.30 ** 2 - (k * 0.085) ** 2, 0.0))
        if reach > 0.05:
            ribs.append(box((k * 0.085, 0.0155, 0.0), (0.028, 0.004, reach * 2.0)))
            ribs.append(box((0.0, 0.0155, k * 0.085), (reach * 2.0, 0.004, 0.028)))
    return [piece("road_iron", [cover] + ribs), piece("road_concrete", [frame])]


def grate():
    frame = [box((0.0, 0.006, 0.0), (0.46, 0.012, 0.70))]
    pit = [box((0.0, 0.0125, 0.0), (0.34, 0.001, 0.56))]
    bars = [box((x * 0.05, 0.0175, 0.0), (0.026, 0.014, 0.56)) for x in range(-3, 4)]
    rails = [box((0.0, 0.0175, z), (0.34, 0.014, 0.03)) for z in (-0.275, 0.275)]
    return [piece("road_concrete", frame), piece("road_pit", pit),
            piece("road_iron", bars + rails)]


def cat_eye():
    housing = loft([(0.0, 0, 0, 0.060, 0.095), (0.009, 0, 0, 0.056, 0.090),
                    (0.016, 0, 0, 0.030, 0.052)], 18)
    glass = [moved(loft([(0.0, 0, 0, 0.020, 0.020), (0.008, 0, 0, 0.018, 0.018),
                         (0.012, 0, 0, 0.008, 0.008)], 12), (0.0, 0.012, z))
             for z in (-0.045, 0.045)]
    return [piece("road_stud", [housing]), piece("road_reflector", glass)]


def build_models():
    return {"road_manhole": manhole(), "road_grate": grate(), "road_cat_eye": cat_eye()}
