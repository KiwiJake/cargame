"""Extra interior parts for the Kowhai Coupe, as plain geometry (no Blender needed here).

Positions are in the coupe's own model space as stored in car.glb under the node
"FBX_ nz_kowhai_coupe_fbx": +y up, the dashboard at +z, the driver's seat at negative x.
Everything is built from boxes and bars; Blender rounds the edges afterwards.
"""
import math
from collections import namedtuple

# Same fields that build_assets.build_model expects.
Piece = namedtuple("Piece", "material positions indices uvs")

# Colours are sRGB 0-255. "existing" means the coupe's own material of that name is reused.
MATERIALS = {
    "NZX_headliner": {"colour": (112, 110, 105), "rough": 0.95},
    "NZX_door": {"colour": (44, 44, 48), "rough": 0.8},
    "NZX_door_dark": {"colour": (22, 22, 25), "rough": 0.9},
    "NZX_carpet": {"colour": (26, 26, 29), "rough": 1.0},
    "NZX_belt": {"colour": (12, 12, 14), "rough": 0.85},
    "NZX_rubber": {"colour": (14, 14, 15), "rough": 0.9},
    "NZX_radio": {"colour": (10, 10, 12), "rough": 0.4},
    "NZX_grip": {"colour": (18, 18, 20), "rough": 0.7},
    "NZX_seat": {"colour": (34, 34, 38), "rough": 0.85},
    "NZX_seat_side": {"colour": (20, 20, 23), "rough": 0.8},
    "NZX_dash": {"colour": (30, 30, 34), "rough": 0.7},
}
EXISTING = ("silver", "accent")


def _sub(a, b):
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def _dot(a, b):
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def _unit(a):
    length = math.sqrt(_dot(a, a)) or 1.0
    return (a[0] / length, a[1] / length, a[2] / length)


# Corner order: bit 0 = along u, bit 1 = along v, bit 2 = along the axis.
_FACES = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]


def bar(material, start, end, width, thickness):
    """A box from "start" to "end" with the given cross section."""
    axis = _unit(_sub(end, start))
    reference = (0.0, 1.0, 0.0) if abs(axis[1]) < 0.9 else (1.0, 0.0, 0.0)
    u = _unit(_cross(axis, reference))
    v = _unit(_cross(axis, u))
    corners = []
    for i in range(8):
        base = end if i & 4 else start
        su = (width / 2.0) * (1 if i & 1 else -1)
        sv = (thickness / 2.0) * (1 if i & 2 else -1)
        corners.append(tuple(base[k] + u[k] * su + v[k] * sv for k in range(3)))
    middle = tuple((start[k] + end[k]) / 2.0 for k in range(3))
    indices = []
    positions = []
    for face in _FACES:
        quad = [corners[i] for i in face]
        centre = tuple(sum(p[k] for p in quad) / 4.0 for k in range(3))
        normal = _cross(_sub(quad[1], quad[0]), _sub(quad[2], quad[0]))
        if _dot(normal, _sub(centre, middle)) < 0.0:
            quad.reverse()  # Make every face point outwards.
        first = len(positions)
        positions.extend(quad)
        indices.extend([first, first + 1, first + 2, first, first + 2, first + 3])
    return Piece(material, positions, indices, [(0.0, 0.0)] * len(positions))


def box(material, low, high):
    """An upright box between two opposite corners."""
    cx = (low[0] + high[0]) / 2.0
    cy = (low[1] + high[1]) / 2.0
    return bar(material, (cx, cy, low[2]), (cx, cy, high[2]),
               high[0] - low[0], high[1] - low[1])


def cylinder(material, start, end, radius, sides=16):
    """A round bar from "start" to "end", closed at both ends."""
    axis = _unit(_sub(end, start))
    reference = (0.0, 1.0, 0.0) if abs(axis[1]) < 0.9 else (1.0, 0.0, 0.0)
    u = _unit(_cross(axis, reference))
    v = _cross(axis, u)
    ring = []
    for i in range(sides):
        angle = 2.0 * math.pi * i / sides
        ring.append(tuple(u[k] * math.cos(angle) * radius + v[k] * math.sin(angle) * radius
                          for k in range(3)))
    positions = []
    indices = []
    middle = tuple((start[k] + end[k]) / 2.0 for k in range(3))

    def triangle(a, b, c):
        normal = _cross(_sub(b, a), _sub(c, a))
        centre = tuple((a[k] + b[k] + c[k]) / 3.0 for k in range(3))
        if _dot(normal, _sub(centre, middle)) < 0.0:
            b, c = c, b  # Make the face point outwards.
        first = len(positions)
        positions.extend([a, b, c])
        indices.extend([first, first + 1, first + 2])

    for i in range(sides):
        j = (i + 1) % sides
        a0 = tuple(start[k] + ring[i][k] for k in range(3))
        a1 = tuple(start[k] + ring[j][k] for k in range(3))
        b0 = tuple(end[k] + ring[i][k] for k in range(3))
        b1 = tuple(end[k] + ring[j][k] for k in range(3))
        triangle(a0, a1, b1)
        triangle(a0, b1, b0)
        triangle(start, a1, a0)
        triangle(end, b0, b1)
    return Piece(material, positions, indices, [(0.0, 0.0)] * len(positions))


def torus(material, major, minor, ring_steps=48, tube_steps=10):
    """A ring lying flat in the x-y plane around the origin, like a steering wheel rim."""
    def point(i, j):
        a = 2.0 * math.pi * (i % ring_steps) / ring_steps
        b = 2.0 * math.pi * (j % tube_steps) / tube_steps
        r = major + minor * math.cos(b)
        return (r * math.cos(a), r * math.sin(a), minor * math.sin(b))

    positions = []
    indices = []
    for i in range(ring_steps):
        for j in range(tube_steps):
            quad = [point(i, j), point(i + 1, j), point(i + 1, j + 1), point(i, j + 1)]
            for a, b, c in ((0, 1, 2), (0, 2, 3)):
                p, q, r = quad[a], quad[b], quad[c]
                normal = _cross(_sub(q, p), _sub(r, p))
                centre = tuple((p[k] + q[k] + r[k]) / 3.0 for k in range(3))
                angle = math.atan2(centre[1], centre[0])
                heart = (major * math.cos(angle), major * math.sin(angle), 0.0)
                if _dot(normal, _sub(centre, heart)) < 0.0:
                    q, r = r, q  # Make the face point away from the middle of the tube.
                first = len(positions)
                positions.extend([p, q, r])
                indices.extend([first, first + 1, first + 2])
    return Piece(material, positions, indices, [(0.0, 0.0)] * len(positions))


def mirrored(pieces, name_pairs):
    """Copies parts to the other side of the car (x becomes -x)."""
    result = []
    for name, piece in pieces:
        positions = [(-p[0], p[1], p[2]) for p in piece.positions]
        # Mirroring flips the winding, so turn each triangle round.
        indices = list(piece.indices)
        for t in range(0, len(indices), 3):
            indices[t + 1], indices[t + 2] = indices[t + 2], indices[t + 1]
        result.append((name_pairs[name], Piece(piece.material, positions, indices, piece.uvs)))
    return result


def parts():
    """List of (node name, Piece) for everything added to the cabin."""
    out = []
    one_side = []  # Parts built for the left side (+x), copied to the right.

    # Headliner under the roof, in light grey so the cabin is not a black box.
    import cabin_parts
    out.append(("NZX_headliner", cabin_parts.headliner()))
    out.append(("NZX_header_rail", cabin_parts.header_rail()))

    # Left door card with an accent line, armrest, handle and map pocket.
    one_side.append(("NZX_door_card", box("NZX_door", (0.700, 0.40, -0.95), (0.745, 0.93, 0.40))))
    one_side.append(("NZX_door_trim", cylinder("accent", (0.690, 0.900, -0.93), (0.690, 0.900, 0.38), 0.005, 10)))
    one_side.append(("NZX_door_sill", cylinder("NZX_grip", (0.722, 0.912, -0.95), (0.722, 0.912, 0.40), 0.028, 18)))
    one_side.append(("NZX_door_pocket", box("NZX_door_dark", (0.676, 0.42, -0.45), (0.702, 0.58, 0.15))))
    one_side.append(("NZX_door_arm", box("NZX_grip", (0.640, 0.70, -0.55), (0.702, 0.77, -0.05))))
    one_side.append(("NZX_door_handle", bar("silver", (0.670, 0.84, 0.12), (0.670, 0.84, -0.02), 0.028, 0.018)))
    one_side.append(("NZX_carpet_mat", box("NZX_carpet", (0.10, 0.300, -0.06), (0.72, 0.318, 0.42))))
    # Seat belt: shoulder to hip across the chest, and across the lap.
    one_side.append(("NZX_belt_sash", bar("NZX_belt", (0.55, 1.04, -0.74), (0.14, 0.53, -0.50), 0.05, 0.006)))
    one_side.append(("NZX_belt_lap", bar("NZX_belt", (0.60, 0.53, -0.52), (0.14, 0.53, -0.52), 0.05, 0.006)))
    one_side.append(("NZX_belt_buckle", box("silver", (0.10, 0.52, -0.56), (0.15, 0.56, -0.48))))
    names = {name: name.replace("NZX_", "NZX_R_", 1) for name, _ in one_side}
    out.extend(one_side)
    # The driver's side is the same, except that the carpet and belt are copied from the left.
    out.extend(mirrored(one_side, names))

    # Pedal pads under the dashboard (arms left out, they showed as poles), accelerator nearest the door.
    for index, x in enumerate((-0.50, -0.38, -0.26)):
        out.append(("NZX_pedal_pad_%d" % index,
                    bar("silver", (x, 0.34, 0.34), (x, 0.40, 0.42), 0.075 if index else 0.05, 0.014)))

    # Handbrake on the centre console, behind the gear lever.
    out.append(("NZX_handbrake", bar("NZX_grip", (0.0, 0.66, -0.38), (0.0, 0.76, -0.22), 0.028, 0.026)))
    out.append(("NZX_handbrake_button", box("silver", (-0.008, 0.755, -0.235), (0.008, 0.775, -0.215))))

    # Centre console between the seats, with a soft pad on top, under the handbrake.
    import seat_parts
    console_body, console_pad = seat_parts.console()
    out.append(("NZX_console", console_body))
    out.append(("NZX_console_pad", console_pad))

    # Radio on the middle of the dashboard, with two knobs.
    # A rounded surround for the radio, then the radio itself.
    from smooth_shapes import piece, shell
    out.append(("NZX_stack", piece("NZX_dash", [shell(0.11, 0.752, [
        (0.508, 0.168, 0.066), (0.514, 0.180, 0.077), (0.536, 0.182, 0.079)], 3.6)])))
    out.append(("NZX_radio", piece("NZX_radio", [shell(0.11, 0.760, [
        (0.495, 0.143, 0.040), (0.500, 0.150, 0.045), (0.515, 0.150, 0.045)], 4.0)])))
    out.append(("NZX_radio_screen", box("accent", (0.01, 0.765, 0.488), (0.15, 0.790, 0.497))))
    out.append(("NZX_radio_knob_a", bar("silver", (0.03, 0.735, 0.495), (0.03, 0.735, 0.482), 0.022, 0.022)))
    out.append(("NZX_radio_knob_b", bar("silver", (0.21, 0.735, 0.495), (0.21, 0.735, 0.482), 0.022, 0.022)))
    # Hood over the instrument cluster, with cheeks at each side, a glovebox lid and a
    # soft trim line across the dashboard.
    out.append(("NZX_cluster_hood", cabin_parts.instrument_hood("NZX_dash")))
    out.append(("NZX_glovebox", piece("NZX_door", [shell(0.46, 0.765, [
        (0.506, 0.145, 0.064), (0.512, 0.160, 0.076), (0.536, 0.162, 0.078)], 4.0)])))
    out.append(("NZX_glovebox_line", box("accent", (0.33, 0.826, 0.502), (0.59, 0.832, 0.510))))
    out.append(("NZX_glovebox_latch", box("silver", (0.44, 0.796, 0.498), (0.48, 0.812, 0.508))))

    # Panel under the steering wheel, two round air vents, and sun visors.
    out.append(("NZX_knee_panel", piece("NZX_dash", [shell(-0.36, 0.560, [
        (0.478, 0.225, 0.080), (0.492, 0.255, 0.102), (0.540, 0.262, 0.108)], 3.4)])))
    out.append(("NZX_vent_ring_a", cylinder("silver", (-0.62, 0.72, 0.512), (-0.62, 0.72, 0.490), 0.038)))
    out.append(("NZX_vent_face_a", cylinder("NZX_radio", (-0.62, 0.72, 0.490), (-0.62, 0.72, 0.486), 0.030)))
    out.append(("NZX_vent_ring_b", cylinder("silver", (-0.085, 0.73, 0.512), (-0.085, 0.73, 0.490), 0.026)))
    out.append(("NZX_vent_face_b", cylinder("NZX_radio", (-0.085, 0.73, 0.490), (-0.085, 0.73, 0.486), 0.020)))
    out.append(("NZX_visor_driver", cabin_parts.visor(-0.34)))
    out.append(("NZX_visor_passenger", cabin_parts.visor(0.34)))
    return out


def replacements():
    """Shapes that take the place of an original part's shape. Each key is the name of a node
    in the car and each value a list of Pieces in that node's own space. The node keeps its
    name and place; only what it looks like changes."""
    return {
        # A real round rim in place of the original flat shape: 0.162 + 0.018 = the old 0.18 reach.
        "STEER_rim_2": [torus("NZX_grip", 0.162, 0.018)],
        "seat_L_2": bucket_seat(0.36),
        "seat_R_2": bucket_seat(-0.36),
    }


def bucket_seat(centre_x, back_sign=1):
    """Pieces for one rounded, padded seat centred on x (see seat_parts.py). Used to replace
    the plain original seat. The seat faces +z (towards the dashboard); the back is at -z."""
    import seat_parts
    return seat_parts.seat(centre_x)
