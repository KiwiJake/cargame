"""Traffic signal and shop lamp models as plain geometry (no Blender needed here).

Three models, each in the game's axes (+y up, the model faces +z):

  signal_pole  a 3.6 m tapered steel pole on a base plate, with a short bracket at the top.
               Origin at the foot of the pole. The head hangs on the bracket (see HEAD_AT).
  signal_head  a three-light head (red, amber, green from the top): rounded housing, dished
               lenses and a visor over each, on a white-edged backing board. Origin at the
               middle of the back of the housing.
  shop_lamp    a wall-mounted gooseneck lamp that lights a shop board from above. Origin where
               it meets the wall; the lamp reaches out along +z.

Materials: signal_body, signal_edge, signal_metal, lamp_metal, and the lamps lens_red,
lens_amber, lens_green, lens_lamp. The game paints the "lens_" ones with its own shader so
they light up in turn, and keeps the rest as made here.

The pieces have the fields build_assets.build_model expects.
"""
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from person_parts import Piece, Shape, ellipsoid, loft, moved, tube, turned_x  # noqa: E402

POLE_HEIGHT = 3.6
## Where the head's origin sits relative to the pole's origin.
HEAD_AT = (0.0, 3.05, 0.23)

MATERIALS = {
    "signal_body": {"colour": (28, 29, 31), "rough": 0.42, "metal": 0.0},
    "signal_edge": {"colour": (225, 225, 220), "rough": 0.5, "metal": 0.0},
    "signal_metal": {"colour": (96, 100, 104), "rough": 0.45, "metal": 0.8},
    "lamp_metal": {"colour": (36, 38, 40), "rough": 0.4, "metal": 0.7},
    "lens_red": {"colour": (255, 30, 20), "rough": 0.12, "metal": 0.0},
    "lens_amber": {"colour": (255, 150, 10), "rough": 0.12, "metal": 0.0},
    "lens_green": {"colour": (20, 255, 90), "rough": 0.12, "metal": 0.0},
    "lens_lamp": {"colour": (255, 214, 150), "rough": 0.15, "metal": 0.0},
}

MODEL_NAMES = ["signal_pole", "signal_head", "shop_lamp"]


def _piece(material, geometries):
    shape = Shape(material)
    for vertices, triangles in geometries:
        shape.add(vertices, triangles)
    indices = [i for triangle in shape.triangles for i in triangle]
    return Piece(material, shape.vertices, indices, [(0.0, 0.0)] * len(shape.vertices))


def _along(start, end, radius_start, radius_end, sides=12):
    """A tube between two points in the y-z plane (x is the same at both ends)."""
    dy, dz = end[1] - start[1], end[2] - start[2]
    length = math.hypot(dy, dz)
    angle = math.atan2(dz, dy)  # 0 is straight up, positive leans towards +z
    geometry = turned_x(tube([(0.0, radius_start), (length, radius_end)], sides), angle)
    return moved(geometry, start)


def signal_pole():
    metal = []
    # Base plate and a collar, then the tapered shaft.
    metal.append(loft([(0.0, 0, 0, 0.13, 0.13), (0.03, 0, 0, 0.13, 0.13)], 20, 3.0))
    metal.append(tube([(0.03, 0.085), (0.25, 0.075), (0.30, 0.066)], 20))
    metal.append(tube([(0.30, 0.066), (1.8, 0.057), (POLE_HEIGHT - 0.05, 0.046),
                       (POLE_HEIGHT, 0.050)], 20))
    # A cap, and the bracket that carries the head: out from the pole, then up and over.
    metal.append(ellipsoid((0.0, POLE_HEIGHT + 0.01, 0.0), (0.048, 0.035, 0.048), 16, 6))
    metal.append(_along((0.0, HEAD_AT[1] + 0.40, 0.0), (0.0, HEAD_AT[1] + 0.40, HEAD_AT[2] + 0.02),
                        0.022, 0.022, 10))
    metal.append(_along((0.0, HEAD_AT[1] - 0.40, 0.0), (0.0, HEAD_AT[1] - 0.40, HEAD_AT[2] + 0.02),
                        0.022, 0.022, 10))
    return [_piece("signal_metal", metal)]


def signal_head():
    body, edge = [], []
    # Backing board with a pale edge: a thin rounded plate, a slightly bigger one behind it.
    body.append(moved(_plate(0.50, 1.28, 0.012, 3.4), (0.0, 0.0, 0.028)))
    edge.append(moved(_plate(0.53, 1.31, 0.010, 3.4), (0.0, 0.0, 0.018)))
    # Housing: a rounded box, 0.30 wide, 1.0 tall, 0.24 deep.
    housing = loft([(-0.50, 0.0, 0.14, 0.135, 0.100), (-0.47, 0.0, 0.14, 0.150, 0.112),
                    (-0.40, 0.0, 0.14, 0.158, 0.118), (0.40, 0.0, 0.14, 0.158, 0.118),
                    (0.47, 0.0, 0.14, 0.150, 0.112), (0.50, 0.0, 0.14, 0.135, 0.100)], 28, 3.6)
    body.append(housing)
    lenses = {"lens_red": 0.32, "lens_amber": 0.0, "lens_green": -0.32}
    pieces = {"lens_red": [], "lens_amber": [], "lens_green": []}
    for name, y in lenses.items():
        # A ring of the housing round the lens, a dished lens, and a visor shelf above it.
        ring = _disc_ring(0.118, 0.098, 0.013)
        body.append(moved(ring, (0.0, y, 0.250)))
        pieces[name].append(moved(ellipsoid((0, 0, 0), (0.098, 0.098, 0.026), 22, 8),
                                  (0.0, y, 0.246)))
        body.append(_visor(y))
    pieces_out = [_piece("signal_body", body), _piece("signal_edge", edge)]
    for name, geometries in pieces.items():
        pieces_out.append(_piece(name, geometries))
    return pieces_out


def _plate(width, height, thickness, squareness):
    """A rounded flat plate standing in the x-y plane, thickness along z (front at +z)."""
    # loft runs along y, so lay a loft of rounded rectangle rings and turn it to face +z.
    plate = loft([(-thickness / 2.0, 0.0, 0.0, width / 2.0, height / 2.0),
                  (thickness / 2.0, 0.0, 0.0, width / 2.0, height / 2.0)], 40, squareness)
    # Rings lie in the x-z plane with half sizes (rx = width/2, rz = height/2); turn a quarter
    # about x so z becomes y: the plate then stands up facing +z.
    return turned_x(plate, math.pi / 2.0)


def _disc_ring(outer, inner, depth):
    """A flat ring (washer) facing +z: the rim round a lens."""
    ring = loft([(-depth / 2.0, 0, 0, outer, outer), (depth / 2.0, 0, 0, outer, outer)], 28, 2.0)
    return turned_x(ring, math.pi / 2.0)


def _visor(y):
    """The shelf over a lens that keeps the sun off it: a flattened scoop leaning forward."""
    shelf = ellipsoid((0.0, 0.0, 0.0), (0.135, 0.012, 0.085), 20, 6)
    return moved(turned_x(shelf, -0.18), (0.0, y + 0.118, 0.31))


def shop_lamp():
    metal, lens = [], []
    metal.append(_plate_wall(0.07, 0.10, 0.02))
    # Gooseneck: up from the wall plate, over, and down to a shade.
    path = [(0.0, 0.0, 0.015), (0.0, 0.08, 0.035), (0.0, 0.17, 0.090), (0.0, 0.215, 0.17),
            (0.0, 0.215, 0.26), (0.0, 0.19, 0.33)]
    for a, b in zip(path, path[1:]):
        metal.append(_along(a, b, 0.012, 0.012, 10))
    # Shade: a cone-ish dome hanging at the end, open side down, with a warm bulb inside.
    shade = tube([(-0.075, 0.085), (-0.045, 0.075), (0.0, 0.045), (0.04, 0.015)], 18)
    metal.append(moved(shade, (0.0, 0.19, 0.33)))
    lens.append(moved(ellipsoid((0, 0, 0), (0.045, 0.030, 0.045), 14, 6), (0.0, 0.135, 0.33)))
    return [_piece("lamp_metal", metal), _piece("lens_lamp", lens)]


def _plate_wall(width, height, thickness):
    plate = loft([(-height / 2.0, 0, 0, width / 2.0, thickness / 2.0),
                  (height / 2.0, 0, 0, width / 2.0, thickness / 2.0)], 18, 3.0)
    return moved(plate, (0.0, 0.0, thickness / 2.0))


def build_models():
    return {"signal_pole": signal_pole(), "signal_head": signal_head(), "shop_lamp": shop_lamp()}
