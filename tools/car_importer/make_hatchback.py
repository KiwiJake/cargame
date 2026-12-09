"""Builds the "Hatch 3 Sport": an original, unbranded five-door sports hatchback made for
NZDriving. It has the proportions of a small 2000s Japanese hatch (4.42 m long, roof spoiler,
tinted glass, four doors, hatch), is right-hand drive and front-wheel drive. Every shape and
picture is generated here, so it holds nothing from any game or other car model, and it
carries no badges.

  py make_hatchback.py <your NZDriving folder> [--overwrite]

The car is written to vehicles/imported/nz_hatch_sport/ using the normal importer. It reuses the
coupe generator's wheels, steering wheel, dials and mesh helpers.
"""
import json
import math
import os
import struct
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, "tests")]

from PIL import Image  # noqa: E402

import make_drift_coupe as base  # noqa: E402
from acimport import pipeline  # noqa: E402
from make_test_car import IDENTITY, Node, image_bytes, material, move, part, text  # noqa: E402

mesh, flat, both, beam, block, disc, surface, curve = (
    base.mesh, base.flat, base.both, base.beam, base.block, base.disc, base.surface, base.curve)

NAME = "nz_hatch_sport"
# Axes as in Assetto Corsa: +x left, +y up, +z forward. Ground is y = 0.
RADIUS = 0.315
ARCH = 0.385
FRONT_Z, REAR_Z = 1.37, -1.27  # 2.64 m wheelbase
HALF_TRACK = 0.765
HALF_LENGTH = 2.21
CABIN_REAR, CABIN_FRONT = -2.12, 0.82
MIRROR_X, MIRROR_Y, MIRROR_Z = 0.985, 1.04, 0.80
DRIVER_X = -0.37  # right-hand drive
# The coupe's cockpit is reused, moved up and forward to suit this taller, longer cabin.
SHIFT_Y, SHIFT_Z = 0.07, 0.13
SPEED_MAX, RPM_MAX = 220, 7000

# Half widths, belt heights (top of the doors / base of the glass) and sill heights by position.
WIDTH = [(-2.21, 0.70), (-2.12, 0.80), (-1.95, 0.855), (-1.27, 0.875), (-0.50, 0.870),
         (0.40, 0.865), (1.37, 0.875), (1.90, 0.845), (2.08, 0.80), (2.21, 0.70)]
BELT = [(-2.21, 0.96), (-2.0, 0.985), (-1.27, 0.995), (-0.50, 0.985), (0.40, 0.975),
        (0.82, 0.965), (1.20, 0.89), (1.70, 0.78), (2.00, 0.71), (2.21, 0.63)]
BOTTOM = [(-2.21, 0.38), (-2.0, 0.28), (-1.6, 0.20), (1.7, 0.20), (2.0, 0.24), (2.21, 0.34)]

# The roof: position, height and half width.
ROOF = [(0.00, 1.432, 0.572), (-0.30, 1.452, 0.585), (-0.70, 1.462, 0.590),
        (-1.10, 1.457, 0.588), (-1.50, 1.438, 0.575)]

PAINT = (70, 76, 90, 255)

# The coupe's helpers (wheels, steering wheel, cockpit) read these from their own module.
for _name, _value in (("RADIUS", RADIUS), ("FRONT_Z", FRONT_Z), ("REAR_Z", REAR_Z),
                      ("HALF_TRACK", HALF_TRACK), ("DRIVER_X", DRIVER_X)):
    setattr(base, _name, _value)
if "glass_tint" not in base.MATERIALS:
    base.MATERIALS.append("glass_tint")
    base.M["glass_tint"] = len(base.MATERIALS) - 1
HANDLING = {"steer_grip_accel": 7.0, "max_drive_force": 5200.0, "front_brake_share": 0.72}


def stations():
    points = {-HALF_LENGTH + 2 * HALF_LENGTH * i / 90 for i in range(91)} | {CABIN_REAR, CABIN_FRONT}
    for wheel in (FRONT_Z, REAR_Z):
        points |= {wheel + ARCH * math.cos(math.pi * k / 20) for k in range(21)}
        points |= {wheel - ARCH - 0.001, wheel + ARCH + 0.001}
    return sorted(points)


def edge(z):
    low = curve(BOTTOM, z)
    for wheel in (FRONT_Z, REAR_Z):
        if abs(z - wheel) <= ARCH + 1e-9:
            low = max(low, RADIUS + math.sqrt(max(ARCH ** 2 - (z - wheel) ** 2, 0.0)))
    return low


def side_section(z, s, arches=True):
    w, top = curve(WIDTH, z), curve(BELT, z)
    low = edge(z) if arches else curve(BOTTOM, z)
    mid = low + 0.35 * max(top - 0.10 - low, 0.0)
    return [[s * (w - 0.045), low, z], [s * w, mid, z], [s * (w - 0.004), max(top - 0.10, mid), z],
            [s * (w - 0.035), top - 0.028, z], [s * (w - 0.10), top, z]]


def top_section(z):
    w, top = curve(WIDTH, z) - 0.10, curve(BELT, z)
    crown = 0.045 if z > 0 else 0.025
    return [[w * (1 - 2 * i / 10), top + crown * (1 - (1 - 2 * i / 10) ** 2), z] for i in range(11)]


def roof_edge(z):
    """Half width and height of the roof's side edge at position z."""
    for (z0, y0, w0), (z1, y1, w1) in zip(ROOF, ROOF[1:]):
        if z1 <= z <= z0:
            t = (z0 - z) / (z0 - z1)
            return w0 + (w1 - w0) * t, y0 + (y1 - y0) * t
    return ROOF[-1][2], ROOF[-1][1]


def body(paint, trim, interior):
    zs = stations()
    for s in (1, -1):
        surface(paint, [side_section(z, s) for z in zs], lambda r, c, s=s: [s, 0.5 if c > 1 else 0, 0],
                [side_section(z, s, False) for z in zs])
        cabin = [z for z in zs if CABIN_REAR <= z <= CABIN_FRONT]
        surface(trim, [[side_section(z, s)[4], [s * (curve(WIDTH, z) - 0.165), curve(BELT, z), z]]
                       for z in cabin], lambda r, c: [0, 1, 0])
        surface(interior, [[[s * (curve(WIDTH, z) - 0.165), curve(BELT, z), z],
                            [s * (curve(WIDTH, z) - 0.175), max(0.30, edge(z) + 0.015), z]]
                           for z in cabin],
                lambda r, c, s=s: [-s, 0, 0])
        # Door shut lines: front door, rear door.
        for z in (0.86, -0.43, -1.12):
            beam(trim, [s * (curve(WIDTH, z) + 0.001), 0.27, z],
                 [s * (curve(WIDTH, z) - 0.002), curve(BELT, z) - 0.11, z], 0.007)
        for a, b in ((-0.20, -0.05), (-0.90, -0.75)):  # door handles
            beam(trim, [s * 0.874, 0.83, a], [s * 0.874, 0.83, b], 0.025)
        beam(trim, [s * 0.85, 0.20, REAR_Z + ARCH + 0.02], [s * 0.85, 0.20, FRONT_Z - ARCH - 0.02],
             0.07, 0.05)  # side skirt
        beam(interior, [s * 0.635, 0.70, -0.40], [s * 0.635, 0.70, 0.40], 0.06, 0.04)  # armrest
    for z0, z1 in ((CABIN_FRONT, HALF_LENGTH), (-HALF_LENGTH, CABIN_REAR)):
        part_zs = [z for z in zs if z0 <= z <= z1]
        surface(paint, [top_section(z) for z in part_zs], lambda r, c: [0, 1, 0])
        for s in (1, -1):
            surface(paint, [[side_section(z, s)[4], top_section(z)[0 if s > 0 else 10]]
                            for z in part_zs], lambda r, c: [0, 1, 0])
    for z0, z1 in zip(zs, zs[1:]):
        flat(trim, [[0.45, curve(BOTTOM, z0), z0], [-0.45, curve(BOTTOM, z0), z0],
                    [-0.45, curve(BOTTOM, z1), z1], [0.45, curve(BOTTOM, z1), z1]], [0, -1, 0])
        for s in (1, -1):
            if edge((z0 + z1) / 2) <= curve(BOTTOM, (z0 + z1) / 2) + 1e-6:
                flat(trim, [[s * 0.45, curve(BOTTOM, z0), z0], side_section(z0, s)[0],
                            side_section(z1, s)[0], [s * 0.45, curve(BOTTOM, z1), z1]], [0, -1, 0])
    for z, facing in ((HALF_LENGTH, 1), (-HALF_LENGTH, -1)):
        outline = side_section(z, 1) + top_section(z)[1:-1] + side_section(z, -1)[::-1]
        flat(paint, outline, [0, 0, facing])
    for wheel in (FRONT_Z, REAR_Z):
        for s in (1, -1):
            arc = [(wheel + ARCH * math.cos(math.pi * k / 16), RADIUS + ARCH * math.sin(math.pi * k / 16))
                   for k in range(17)]
            for (za, ya), (zb, yb) in zip(arc, arc[1:]):
                quad_points = [[s * 0.45, ya, za], [s * (curve(WIDTH, za) - 0.05), ya, za],
                               [s * (curve(WIDTH, zb) - 0.05), yb, zb], [s * 0.45, yb, zb]]
                inward = [0, RADIUS - (ya + yb) / 2, wheel - (za + zb) / 2]
                both(trim, trim, quad_points, inward)
            both(trim, trim, [[s * 0.45, y, z] for z, y in arc]
                 + [[s * 0.45, 0.20, wheel - ARCH], [s * 0.45, 0.20, wheel + ARCH]], [s, 0, 0])


def exterior(add):
    paint, trim, interior, glass, tint = mesh(), mesh(), mesh(), mesh(), mesh()
    body(paint, trim, interior)
    # Cabin floor and end walls, kept clear of the rear wheels.
    tub = REAR_Z + ARCH + 0.005
    for x, z0, z1 in ((0.70, tub, CABIN_FRONT), (0.445, CABIN_REAR, tub)):
        flat(interior, [[x, 0.30, z1], [-x, 0.30, z1], [-x, 0.30, z0], [x, 0.30, z0]], [0, 1, 0])
    arch_top = RADIUS + ARCH + 0.01
    for z, facing in ((CABIN_FRONT, -1), (CABIN_REAR, 1)):
        top, w = curve(BELT, z), curve(WIDTH, z) - 0.10
        walls = [(w, 0.30, top)] if z == CABIN_FRONT else [(0.445, 0.30, arch_top), (w, arch_top, top)]
        for x, low, high in walls:
            both(interior, trim, [[x, low, z], [-x, low, z], [-x, high, z], [x, high, z]], [0, 0, facing])
    # Roof: paint outside, dark lining inside.
    rows = [[[w * (1 - 2 * i / 8), y + 0.022 * (1 - (1 - 2 * i / 8) ** 2), z] for i in range(9)]
            for z, y, w in ROOF]
    surface(paint, rows, lambda r, c: [0, 1, 0])
    surface(trim, [[[x, y - 0.018, z] for x, y, z in row] for row in rows], lambda r, c: [0, -1, 0])
    front_low, front_top = [0.72, 0.965, CABIN_FRONT], [0.572, 1.432, -0.02]
    rear_top, rear_low = [0.575, 1.438, -1.50], [0.665, 0.985, -2.06]
    mirrored = lambda p: [-p[0], p[1], p[2]]
    both(glass, glass, [front_low, mirrored(front_low), mirrored(front_top), front_top], [0, 0.8, 0.6])
    both(tint, tint, [rear_low, mirrored(rear_low), mirrored(rear_top), rear_top], [0, 0.8, -0.6])
    beam(trim, front_low, mirrored(front_low), 0.04, 0.03)
    beam(trim, rear_low, mirrored(rear_low), 0.04, 0.03)
    for z, y, w in (ROOF[0], ROOF[-1]):
        beam(trim, [w, y, z], [-w, y, z], 0.04, 0.03)
    windows = {1: mesh(), -1: mesh()}  # the two front door windows, which slide down
    for s in (1, -1):
        at = lambda p, s=s: [s * p[0], p[1], p[2]]
        inwards = lambda p, s=s: [s * (p[0] - 0.014), p[1] - 0.008, p[2] - 0.014]
        beam(paint, at(front_low), at(front_top), 0.06)  # A pillar
        beam(trim, inwards(front_low), inwards(front_top), 0.058)
        for z, width in ((-0.42, 0.09), (-1.13, 0.14)):  # B and C pillars
            ex, ey = roof_edge(z)
            low_point, top_point = [0.725, 0.99, z], [ex, ey - 0.012, z]
            beam(paint, at(low_point), at(top_point), width, 0.05)
            beam(trim, inwards(low_point), inwards(top_point), width - 0.004, 0.05)
        beam(paint, at(rear_top), at(rear_low), 0.06)  # the hatch's edge
        for (z0, y0, w0), (z1, y1, w1) in zip(ROOF, ROOF[1:]):
            beam(paint, at([w0, y0, z0]), at([w1, y1, z1]), 0.045, 0.04)
            beam(trim, at([w0 - 0.012, y0 - 0.016, z0]), at([w1 - 0.012, y1 - 0.016, z1]), 0.045, 0.04)
        both(windows[s], windows[s], [at(front_low), at(front_top), at([0.582, 1.432, -0.375]),
                                       at([0.722, 0.985, -0.375])], [s, 0.3, 0])
        both(tint, tint, [at([0.724, 0.987, -0.465]), at([0.588, 1.436, -0.465]),
                          at([0.588, 1.436, -1.065]), at([0.727, 0.992, -1.065])], [s, 0.3, 0])
        both(tint, tint, [at([0.727, 0.993, -1.205]), at([0.588, 1.440, -1.205]), at(rear_top[:]),
                          at(rear_low)], [s, 0.3, 0])
    add("BODY_shell", "paint", paint)
    add("BODY_trim", "trim", trim)
    add("INT_linings", "interior", interior)
    add("GLASS", "glass", glass)
    add("GLASS_TINT", "glass_tint", tint)
    for s, side in ((1, "L"), (-1, "R")):
        add("WINDOW_%s" % side, "glass_tint", windows[s])
        x, z = s * MIRROR_X, MIRROR_Z
        housing = block(x - 0.095, x + 0.095, MIRROR_Y - 0.055, MIRROR_Y + 0.055, z + 0.002, z + 0.082)
        beam(housing, [s * 0.84, MIRROR_Y - 0.035, z + 0.06], [s * 0.93, MIRROR_Y - 0.03, z + 0.05], 0.035)
        add("MIRROR_%s" % side, "paint", housing)
        face = mesh()
        low, high = MIRROR_Y - 0.043, MIRROR_Y + 0.043
        flat(face, [[x - 0.082, low, z], [x + 0.082, low, z], [x + 0.082, high, z],
                    [x - 0.082, high, z]], [0, 0, -1])
        add("MIRROR_glass_%s" % side, "mirror", face)
        nose = HALF_LENGTH + 0.006
        lamp = beam(mesh(), [s * 0.27, 0.515, nose], [s * 0.60, 0.535, nose], 0.012, 0.07)
        beam(lamp, [s * 0.27, 0.45, nose], [s * 0.45, 0.455, nose], 0.012, 0.045)
        add("headlight_%s" % side, "head_light", lamp)
        bezel = beam(mesh(), [s * 0.26, 0.515, nose - 0.004], [s * 0.61, 0.535, nose - 0.004], 0.012, 0.09)
        add("BUMPER_bezel_%s" % side, "trim", bezel)
        add("indicator_%s" % side, "indicator", block(s * 0.60 - 0.05, s * 0.60 + 0.05, 0.40, 0.43,
                                                      HALF_LENGTH - 0.03, HALF_LENGTH + 0.005))
        tail = block(s * 0.45 - 0.15, s * 0.45 + 0.15, 0.74, 0.91, -HALF_LENGTH - 0.015, -HALF_LENGTH)
        block(s * 0.45 - 0.15, s * 0.45 + 0.15, 0.66, 0.72, -HALF_LENGTH - 0.015, -HALF_LENGTH, tail)
        add("taillight_%s" % side, "tail_light", tail)
    add("FRONT_BUMPER", "trim", block(-0.42, 0.42, 0.33, 0.43, HALF_LENGTH - 0.005, HALF_LENGTH + 0.01))
    add("FRONT_SPLITTER", "trim", block(-0.68, 0.68, 0.265, 0.295, HALF_LENGTH - 0.14, HALF_LENGTH + 0.03))
    add("REAR_BUMPER", "trim", block(-0.72, 0.72, 0.40, 0.50, -HALF_LENGTH - 0.025, -HALF_LENGTH + 0.01))
    wing = beam(mesh(), [0, 1.452, -1.46], [0, 1.395, -1.86], 1.10, 0.045)  # roof spoiler
    beam(wing, [0, 1.385, -1.865], [0, 1.35, -1.90], 1.10, 0.05)
    for s in (1, -1):
        beam(wing, [s * 0.55, 1.43, -1.48], [s * 0.55, 1.37, -1.88], 0.04, 0.09)
    add("SPOILER_wing", "paint", wing)
    add("EXHAUST", "silver", block(-0.56, -0.46, 0.34, 0.39, -HALF_LENGTH - 0.05, -HALF_LENGTH + 0.15))
    rear_seat = block(-0.55, 0.55, 0.37, 0.47, -1.40, -0.98)
    beam(rear_seat, [0, 0.45, -1.40], [0, 0.92, -1.50], 1.10, 0.10)
    add("seat_rear", "seat", rear_seat)
    for end, s, z, low in (("front", 1, HALF_LENGTH + 0.012, 0.33), ("rear", -1, -HALF_LENGTH - 0.026, 0.56)):
        plate = mesh()
        base.quad(plate, (-0.19 * s, low + 0.085, z), (-0.19 * s, low, z), (0.19 * s, low, z),
                  (0.19 * s, low + 0.085, z))
        add("Plate_%s" % end, "silver", plate)


def interior_parts():
    """The coupe's cockpit, without the roll cage and tall handbrake, moved to suit this cabin."""
    cockpit = base.interior_parts()
    drop = {"cage", "mirror_inside", "mirror_inside_glass", "mirror_inside_stem", "gear_lever"}
    cockpit.children = [c for c in cockpit.children if c.name not in drop]
    handbrake = beam(mesh(), [-0.15, 0.42, -0.04], [-0.15, 0.55, 0.06], 0.022)
    cockpit.children.append(part("gear_lever", base.M["silver"], handbrake))
    cockpit.matrix = move(0, SHIFT_Y, SHIFT_Z)
    return cockpit


def inside_mirror():
    parts = [part("mirror_inside", base.M["trim"], block(-0.11, 0.07, 1.318, 1.386, 0.12, 0.145)),
             part("mirror_inside_glass", base.M["mirror"], block(-0.10, 0.06, 1.327, 1.377, 0.115, 0.121)),
             part("mirror_inside_stem", base.M["trim"], beam(mesh(), [-0.02, 1.384, 0.135], [-0.02, 1.425, 0.08], 0.012))]
    return parts


def steering_wheel():
    wheel = base.steering_wheel()
    matrix = list(wheel.matrix)
    matrix[12], matrix[13], matrix[14] = DRIVER_X, matrix[13] + SHIFT_Y, matrix[14] + SHIFT_Z
    wheel.matrix = matrix
    return wheel


def car_nodes():
    nodes = []
    add = lambda name, mat, m: nodes.append(part(name, base.M[mat], m))
    exterior(add)
    nodes.extend(inside_mirror())
    nodes.append(interior_parts())
    nodes.append(steering_wheel())
    nodes.extend(base.wheels())
    return Node("FBX: %s.fbx" % NAME, IDENTITY, children=nodes)


def textures():
    plain = lambda colour: Image.new("RGBA", (16, 16), colour)
    images = base.textures()
    images["paint.dds"] = plain(PAINT)
    images["accent.dds"] = plain((196, 199, 204, 255))
    images["glass.dds"] = plain((150, 175, 185, 30))
    images["glass_tint.dds"] = plain((10, 14, 18, 150))
    images["interior.dds"] = plain((52, 52, 56, 255))
    images["gauge_speed.png"] = base.dial(SPEED_MAX, 20, 10, [(v, str(v)) for v in range(0, 201, 40)], "km/h")
    images["gauge_rpm.png"] = base.dial(RPM_MAX, 1000, 500, [(v * 1000, str(v)) for v in range(8)],
                                        "x1000", red_from=6500)
    return images


def material_list():
    shine = {"paint": 140.0, "glass": 300.0, "glass_tint": 300.0, "silver": 90.0, "rim": 60.0,
             "mirror": 400.0, "head_light": 200.0, "tail_light": 120.0, "indicator": 120.0,
             "seat": 8.0, "interior": 6.0, "trim": 12.0, "tyre": 4.0}
    result = []
    for name in base.MATERIALS:
        file = name + (".png" if name.startswith("gauge_") else ".dds")
        result.append(material(name, "ksTyres" if name == "tyre" else "ksPerPixel",
                               {"txDiffuse": file}, blend=1 if name.startswith("glass") else 0,
                               ksSpecularEXP=shine.get(name, 20.0)))
    return result


FILES = {
    "ui/ui_car.json": json.dumps({
        "name": "Hatch 3 Sport", "author": "Original design made for NZDriving", "tags": ["fwd"],
        "description": "An unbranded five-door sports hatchback generated by make_hatchback.py.",
        "specs": {"bhp": "120 kW", "torque": "207 Nm", "weight": "1290 kg"}}, indent=1),
    "data/car.ini": "[BASIC]\nTOTALMASS=1290 ; kg\n[CONTROLS]\nSTEER_LOCK=480\nSTEER_RATIO=14.0\n",
    "data/suspensions.ini": "[BASIC]\nWHEELBASE=2.64\nCG_LOCATION=0.58\n"
        "[ARB]\nFRONT=12000\nREAR=6000\n"
        "[FRONT]\nTRACK=1.53\nSPRING_RATE=26000\nDAMP_BUMP=2600\nDAMP_REBOUND=3500\n"
        "[REAR]\nTRACK=1.53\nSPRING_RATE=24000\nDAMP_BUMP=2400\nDAMP_REBOUND=3300\n",
    "data/drivetrain.ini": "[TRACTION]\nTYPE=FWD\n[GEARS]\nCOUNT=5\nGEAR_R=-3.58\nGEAR_1=3.31\n"
        "GEAR_2=1.83\nGEAR_3=1.31\nGEAR_4=1.0\nGEAR_5=0.84\nFINAL=4.1\n",
    "data/engine.ini": "[HEADER]\nPOWER_CURVE=power.lut\n[ENGINE_DATA]\nLIMITER=6800\nMINIMUM=850\n",
    "data/power.lut": "1000|130\n2500|180\n4000|207\n5500|200\n6500|175\n6800|140\n",
    "data/brakes.ini": "[DATA]\nMAX_TORQUE=2200\nFRONT_SHARE=0.66\n",
    "PERMISSION.txt": "permission_from: NZDriving (original design, generated for this project)\n"
                      "permission_details: made by make_hatchback.py; free to use, change and share\n",
}


def make_car_folder(parent):
    folder = os.path.join(parent, NAME)
    os.makedirs(folder)
    for path, content in FILES.items():
        full = os.path.join(folder, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(content)
    images = textures()
    out = b"sc6969" + struct.pack("<i", 5) + struct.pack("<i", len(images))
    for name, image in images.items():
        data = image_bytes(image, name)
        out += struct.pack("<i", 1) + text(name) + struct.pack("<i", len(data)) + data
    materials = material_list()
    out += struct.pack("<i", len(materials)) + b"".join(materials) + car_nodes().pack()
    with open(os.path.join(folder, NAME + ".kn5"), "wb") as handle:
        handle.write(out)
    head = text("DRIVER:RIG_Head") + struct.pack("<16fi", *move(DRIVER_X, 1.05 + SHIFT_Y, -0.36 + SHIFT_Z), 0)
    with open(os.path.join(folder, "driver_base_pos.knh"), "wb") as handle:
        handle.write(text("SCENE_ROOT") + struct.pack("<16fi", *IDENTITY, 1) + head)
    return folder


def mirror_data(offset):
    def one(x, y, z, size, yaw, pitch, fov, pixels, near=0.05):
        return {"position": [offset[0] - x, offset[1] + y, offset[2] - z], "size": size,
                "yaw_deg": yaw, "pitch_deg": pitch, "fov": fov, "pixels": pixels, "near": near}
    face = MIRROR_Z - 0.002
    return [one(MIRROR_X, MIRROR_Y, face, [0.164, 0.086], -14.0, -3.0, 24.0, [320, 168]),
            one(-MIRROR_X, MIRROR_Y, face, [0.164, 0.086], 14.0, -3.0, 24.0, [320, 168]),
            one(-0.02, 1.352, 0.113, [0.16, 0.05], 0.0, -2.0, 14.0, [384, 120], 0.3)]


def window_data():
    """Where the sliding windows and the doors are, for car_windows.gd and car_doors.gd."""
    return ({"left": "WINDOW_L", "right": "WINDOW_R"},
            {"hinge_ahead": 0.92, "length": 1.2})


def build(project, overwrite=False):
    base.NAME = NAME
    with tempfile.TemporaryDirectory() as work:
        target, info = pipeline.import_car(make_car_folder(work), project, overwrite=overwrite)
    base.light_dials(os.path.join(target, "car.glb"))
    path = os.path.join(target, "car_data.json")
    with open(path, encoding="utf-8") as handle:
        car = json.load(handle)
    for key, value in HANDLING.items():
        car["godot_spec"][key] = value
        car["spec_notes"][key] = "set by make_hatchback.py"
    base.RPM_MAX = RPM_MAX
    car["dash"] = base.dash_data(car["source_figures"])
    car["dash"]["engine"]["shift"] = 5900
    x, y, z = car["offset"]
    car["dash"]["gear"] = [x - DRIVER_X, y + base.GEAR_Y + SHIFT_Y, z - (base.GAUGE_Z + SHIFT_Z - 0.004)]
    car["mirrors"] = mirror_data(car["offset"])
    car["window_nodes"], car["door"] = window_data()
    with open(path, "w", encoding="utf-8", newline="\n") as handle:
        json.dump(car, handle, indent=1, allow_nan=False)
    with open(os.path.join(target, "report.md"), "a", encoding="utf-8", newline="\n") as handle:
        handle.write("\n## Changed after import by make_hatchback.py\n\n"
                     "- Dials made self-lit; needle, gear indicator, mirror, window and door settings "
                     "added to car_data.json.\n")
    return target, info


if __name__ == "__main__":
    arguments = [a for a in sys.argv[1:] if a != "--overwrite"]
    if len(arguments) != 1:
        sys.exit(__doc__)
    written, report = build(arguments[0], "--overwrite" in sys.argv)
    print("Created", written)
    print(report["result"])
