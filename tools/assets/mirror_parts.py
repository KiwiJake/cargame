"""Rounded door mirrors and rear-view mirror for the Kowhai Coupe, as plain geometry.

Positions are in the coupe's own model space (+y up, the dashboard at +z, the driver at
negative x). The mirror faces look towards -z. The glass sizes match the "mirrors" list
in car_data.json, and the game draws its live picture 2 mm in front of the glass with the
same rounded outline (SQUARENESS), see vehicles/runtime/mirrors.gd.
"""
from smooth_shapes import frame, piece, shell, sweep

SQUARENESS = 4.0


def _door(side):
    """side is +1 for the part called L (at +x) and -1 for R."""
    x, y = 0.930 * side, 0.915
    cup = shell(x, y, [(0.722, 0.091, 0.051), (0.732, 0.096, 0.056), (0.750, 0.095, 0.055),
                       (0.772, 0.086, 0.049), (0.790, 0.070, 0.039), (0.802, 0.046, 0.025),
                       (0.807, 0.018, 0.010)], 3.2)
    stalk = sweep([(0.736 * side, 0.850, 0.778), (0.775 * side, 0.862, 0.774),
                   (0.815 * side, 0.874, 0.768), (0.856 * side, 0.884, 0.762)],
                  [(0.024, 0.014), (0.019, 0.011), (0.018, 0.010), (0.022, 0.013)])
    bezel = frame(x, y, 0.714, 0.726, (0.0835, 0.0445), (0.092, 0.052), SQUARENESS)
    glass = shell(x, y, [(0.720, 0.082, 0.043), (0.723, 0.082, 0.043)], SQUARENESS)
    return [piece("paint", [cup, stalk]), piece("trim", [bezel])], [piece("mirror", [glass])]


def replacements():
    """{node name: [Piece, ...]} for the seven original mirror parts."""
    parts = {}
    for side, letter in ((1, "L"), (-1, "R")):
        body, glass = _door(side)
        parts["MIRROR_%s_2" % letter] = body
        parts["MIRROR_glass_%s_2" % letter] = glass
    x, y = -0.020, 1.220
    cup = shell(x, y, [(0.147, 0.086, 0.031), (0.154, 0.090, 0.034), (0.164, 0.086, 0.031),
                       (0.173, 0.068, 0.023), (0.178, 0.035, 0.012)], 3.4)
    bezel = frame(x, y, 0.140, 0.149, (0.0815, 0.0265), (0.087, 0.032), SQUARENESS)
    glass = shell(x, y, [(0.145, 0.080, 0.025), (0.148, 0.080, 0.025)], SQUARENESS)
    stem = sweep([(x, 1.248, 0.166), (x, 1.266, 0.160), (x, 1.283, 0.147), (x, 1.300, 0.130)],
                 [(0.009, 0.009), (0.006, 0.006), (0.006, 0.006), (0.012, 0.008)], 12)
    parts["mirror_inside_2"] = [piece("trim", [cup, bezel])]
    parts["mirror_inside_glass_2"] = [piece("mirror", [glass])]
    parts["mirror_inside_stem_2"] = [piece("trim", [stem])]
    return parts
