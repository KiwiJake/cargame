"""Rounded seats and a centre console for the Kowhai Coupe, as plain geometry.

Positions are in the coupe's own model space (+y up, the dashboard at +z, the seat backs at
negative z), the same as car_interior_parts.py. Cushions are lofts with rounded-rectangle
cross sections, so they look padded instead of boxy. Uses person_parts for the shapes.
"""
import math

import person_parts as pp


def _along_z(geometry, start_z, centre_x, centre_y):
    """A loft built along y, turned to run along +z from start_z, centred on x and y."""
    turned = pp.turned_x(geometry, math.pi / 2.0)
    return pp.moved(turned, (centre_x, centre_y, start_z))


def _tilted(geometry, lean, base):
    """A loft built upwards from the origin, leaned back by "lean" radians, standing on "base"."""
    return pp.moved(pp.turned_x(geometry, -lean), base)


def _piece(material, geometries):
    return pp._piece(material, geometries)


def seat(centre_x):
    """Pieces for one seat centred on x."""
    c = centre_x
    lean = 0.20
    cushion = _along_z(pp.loft([(0.0, 0, 0, 0.215, 0.050), (0.06, 0, 0, 0.235, 0.060),
                                (0.30, 0, 0, 0.240, 0.062), (0.54, 0, 0, 0.225, 0.056),
                                (0.58, 0, 0, 0.205, 0.045)], 20, 3.4), -0.69, c, 0.405)
    bolsters = []
    for side in (-1, 1):
        bolsters.append(_along_z(pp.loft([(0.0, 0, 0, 0.040, 0.040), (0.1, 0, 0, 0.050, 0.052),
                                          (0.38, 0, 0, 0.050, 0.050), (0.48, 0, 0, 0.034, 0.036)], 12),
                                 -0.66, c + side * 0.205, 0.455))
    back = _tilted(pp.loft([(0.0, 0, 0, 0.205, 0.055), (0.08, 0, 0, 0.215, 0.062),
                            (0.30, 0, 0, 0.200, 0.058), (0.50, 0, 0, 0.195, 0.054),
                            (0.58, 0, 0, 0.170, 0.046)], 20, 3.4), lean, (c, 0.44, -0.665))
    back_bolsters = []
    for side in (-1, 1):
        back_bolsters.append(_tilted(pp.loft([(0.0, 0, 0.0, 0.038, 0.050), (0.1, 0, 0.0, 0.048, 0.060),
                                              (0.34, 0, 0.0, 0.045, 0.058), (0.46, 0, 0.0, 0.030, 0.040)],
                                             12), lean, (c + side * 0.195, 0.46, -0.635)))
    headrest = _tilted(pp.loft([(0.0, 0, 0, 0.110, 0.040), (0.05, 0, 0, 0.125, 0.052),
                                (0.16, 0, 0, 0.125, 0.054), (0.21, 0, 0, 0.100, 0.040)], 18, 3.0),
                       lean, (c, 0.99 + 0.0, -0.825))
    post_geoms = []
    for side in (-1, 1):
        post_geoms.append(_tilted(pp.tube([(0.0, 0.010), (0.08, 0.010)], 8), lean,
                                  (c + side * 0.065, 0.95, -0.815)))
    seam = _tilted(pp.loft([(0.04, 0, 0.055, 0.010, 0.006), (0.48, 0, 0.050, 0.010, 0.006)], 6),
                   lean, (c, 0.44, -0.665))
    return [_piece("NZX_seat", [cushion, back, headrest]),
            _piece("NZX_seat_side", bolsters + back_bolsters),
            _piece("silver", post_geoms),
            _piece("accent", [seam])]


def console():
    """The centre console between the seats, under the handbrake."""
    body = _along_z(pp.loft([(0.0, 0, 0, 0.095, 0.150), (0.05, 0, 0, 0.105, 0.160),
                             (0.60, 0, 0, 0.105, 0.160), (0.78, 0, 0, 0.085, 0.130)], 18, 3.2),
                    -0.62, 0.0, 0.485)
    pad = _along_z(pp.loft([(0.0, 0, 0, 0.080, 0.014), (0.3, 0, 0, 0.082, 0.016),
                            (0.34, 0, 0, 0.070, 0.012)], 14, 3.4), -0.62, 0.0, 0.648)
    return [_piece("NZX_dash", [body]), _piece("NZX_grip", [pad])]
