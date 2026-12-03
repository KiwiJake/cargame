"""The street lamp as plain geometry (no Blender needed here), in the game's axes: +y up,
the arm reaches along +z towards the road, origin at the foot of the pole. About the same
size as the plain boxes in src/lamps/lamp_planner.gd: 8 m tall, head 1.6 m out.
"""
import math

from person_parts import loft, moved, tube
from smooth_shapes import piece, sweep

MATERIALS = {
    "lamp_post": {"colour": (112, 116, 120), "rough": 0.5, "metal": 0.7},
    "lamp_glow": {"colour": (247, 230, 178), "rough": 0.2, "metal": 0.0},
}
MODEL_NAMES = ["street_lamp"]


def street_lamp():
    post = [
        # Base flange, a thicker foot, then a round tapered pole.
        tube([(0.0, 0.17), (0.04, 0.17), (0.06, 0.125), (0.55, 0.11), (0.62, 0.092)], 18),
        tube([(0.62, 0.092), (4.0, 0.075), (7.35, 0.058)], 18),
        tube([(7.30, 0.068), (7.42, 0.068)], 18),
    ]
    # The arm: up out of the pole in a quarter curve, then gently rising to the head.
    path, radii = [(0.0, 7.35, 0.0)], [(0.055, 0.055)]
    for k in range(1, 9):
        a = math.radians(k * 10.0)
        path.append((0.0, 7.35 + 0.65 * math.sin(a), 0.65 * (1.0 - math.cos(a))))
        radii.append((0.052 - 0.002 * k, 0.052 - 0.002 * k))
    path.append((0.0, 8.03, 1.25))
    radii.append((0.036, 0.036))
    post.append(sweep(path, radii, 14))
    # The head: a flat teardrop, wider than it is tall.
    post.append(sweep([(0.0, 8.03, 1.18), (0.0, 8.035, 1.28), (0.0, 8.03, 1.50),
                       (0.0, 8.015, 1.75), (0.0, 7.995, 1.93), (0.0, 7.985, 1.99)],
                      [(0.055, 0.045), (0.125, 0.070), (0.185, 0.085),
                       (0.175, 0.075), (0.110, 0.045), (0.040, 0.018)], 24, 2.4))
    # The lens under it, which glows at night.
    lens = moved(loft([(-0.055, 0, 0, 0.055, 0.120), (-0.035, 0, 0, 0.105, 0.210),
                       (0.0, 0, 0, 0.130, 0.250), (0.02, 0, 0, 0.130, 0.250)], 24, 2.4),
                 (0.0, 7.95, 1.62))
    return [piece("lamp_post", post), piece("lamp_glow", [lens])]


def build_models():
    return {"street_lamp": street_lamp()}
