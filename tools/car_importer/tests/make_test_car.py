"""Creates a made-up car folder in Assetto Corsa layout, for testing the importer.
Every shape, picture and figure is generated here, so it is free to use and share.

  py make_test_car.py <folder to create it in>
"""
import io
import json
import math
import os
import struct
import sys

from PIL import Image, ImageDraw

NAME = "nz_test_car"
IDENTITY = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]


def text(value):
    raw = value.encode("utf-8")
    return struct.pack("<i", len(raw)) + raw


def move(x, y, z):
    return IDENTITY[:12] + [x, y, z, 1]


# Mesh data is a list of (position, normal, uv) vertices and a list of indices.
def quad(mesh, top_left, bottom_left, bottom_right, top_right, uv=(0, 0, 1, 1)):
    """Corners as seen from outside the surface."""
    a = [bottom_left[i] - top_left[i] for i in range(3)]
    b = [top_right[i] - top_left[i] for i in range(3)]
    n = [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
    length = math.sqrt(sum(v * v for v in n)) or 1.0
    n = [v / length for v in n]
    start = len(mesh[0])
    u0, v0, u1, v1 = uv
    for p, t in zip((top_left, bottom_left, bottom_right, top_right),
                    ((u0, v0), (u0, v1), (u1, v1), (u1, v0))):
        mesh[0].append((p, n, t))
    mesh[1].extend(start + i for i in (0, 1, 2, 0, 2, 3))


def box(x0, x1, y0, y1, z0, z1, mesh=None):
    """Axes as in Assetto Corsa: +x left, +y up, +z forward."""
    mesh = mesh or ([], [])
    quad(mesh, (x0, y1, z1), (x0, y0, z1), (x1, y0, z1), (x1, y1, z1))  # front
    quad(mesh, (x1, y1, z0), (x1, y0, z0), (x0, y0, z0), (x0, y1, z0))  # back
    quad(mesh, (x1, y1, z1), (x1, y0, z1), (x1, y0, z0), (x1, y1, z0))  # left side
    quad(mesh, (x0, y1, z0), (x0, y0, z0), (x0, y0, z1), (x0, y1, z1))  # right side
    quad(mesh, (x0, y1, z0), (x0, y1, z1), (x1, y1, z1), (x1, y1, z0))  # top
    quad(mesh, (x0, y0, z1), (x0, y0, z0), (x1, y0, z0), (x1, y0, z1))  # bottom
    return mesh


def ring(radius_out, radius_in, half_width, segments=32):
    """A closed ring around the x axis (tyre)."""
    mesh = ([], [])

    def at(x, r, k):
        a = 2 * math.pi * k / segments
        return (x, r * math.cos(a), r * math.sin(a))

    w = half_width
    for k in range(segments):
        quad(mesh, at(-w, radius_out, k), at(w, radius_out, k), at(w, radius_out, k + 1), at(-w, radius_out, k + 1))
        quad(mesh, at(w, radius_in, k), at(-w, radius_in, k), at(-w, radius_in, k + 1), at(w, radius_in, k + 1))
        quad(mesh, at(w, radius_out, k), at(w, radius_in, k), at(w, radius_in, k + 1), at(w, radius_out, k + 1))
        quad(mesh, at(-w, radius_in, k), at(-w, radius_out, k), at(-w, radius_out, k + 1), at(-w, radius_in, k + 1))
    return mesh


def steering_ring(radius=0.17, thick=0.018, segments=32):
    """A flat wheel in the node's own x-y plane, with spokes and a top marker."""
    mesh = ([], [])
    for k in range(segments):
        a, b = 2 * math.pi * k / segments, 2 * math.pi * (k + 1) / segments
        o, i = radius + thick, radius - thick
        pts = [(r * math.cos(t), r * math.sin(t)) for r, t in ((o, a), (i, a), (i, b), (o, b))]
        for z, order in ((-0.012, (3, 2, 1, 0)), (0.012, (0, 1, 2, 3))):
            quad(mesh, *[(pts[j][0], pts[j][1], z) for j in order])
    box(-radius, radius, -0.018, 0.018, -0.01, 0.01, mesh)
    box(-0.018, 0.018, -radius, 0.0, -0.01, 0.01, mesh)
    return mesh


class Node:
    def __init__(self, name, matrix=None, mesh=None, material=0, children=()):
        self.name, self.matrix, self.mesh = name, matrix, mesh
        self.material, self.children = material, list(children)

    def pack(self):
        if self.mesh is None:
            head = struct.pack("<i", 1) + text(self.name) + struct.pack("<i?", len(self.children), True)
            body = struct.pack("<16f", *(self.matrix or IDENTITY))
        else:
            vertices, indices = self.mesh
            head = struct.pack("<i", 2) + text(self.name) + struct.pack("<i?", len(self.children), True)
            body = struct.pack("<???i", True, True, False, len(vertices))
            body += b"".join(struct.pack("<11f", *p, *n, *t, 1, 0, 0) for p, n, t in vertices)
            body += struct.pack("<i%dH" % len(indices), len(indices), *indices)
            body += struct.pack("<iiff4f?", self.material, 0, 0.0, 1000.0, 0, 0, 0, 3.0, True)
        return head + body + b"".join(c.pack() for c in self.children)


def part(name, material, mesh, matrix=None):
    """A named transform with one mesh below it, the way Assetto Corsa models are built."""
    return Node(name, matrix or IDENTITY, children=[Node(name, mesh=mesh, material=material)])


def material(name, shader, samplers, blend=0, tested=False, **properties):
    out = text(name) + text(shader) + struct.pack("<B?i", blend, tested, 0)
    out += struct.pack("<i", len(properties))
    for key, value in properties.items():
        out += text(key) + struct.pack("<10f", value, *([0.0] * 9))
    out += struct.pack("<i", len(samplers))
    for slot, (sampler, texture) in enumerate(samplers.items()):
        out += text(sampler) + struct.pack("<i", slot) + text(texture)
    return out


def image_bytes(image, name):
    buffer = io.BytesIO()
    if name.endswith(".png"):
        image.save(buffer, "PNG")
    else:
        image.save(buffer, "DDS", pixel_format="DXT5")
    return buffer.getvalue()


def label(words, background, foreground):
    small = Image.new("RGBA", (64, 16), background)
    ImageDraw.Draw(small).text((5, 2), words, fill=foreground)
    return small.resize((256, 64), Image.NEAREST)


def textures():
    plain = lambda colour: Image.new("RGBA", (16, 16), colour)
    bumps = Image.new("RGBA", (64, 64), (128, 128, 255, 255))
    draw = ImageDraw.Draw(bumps)
    for x in range(0, 64, 8):
        draw.rectangle((x, 0, x + 3, 63), fill=(178, 108, 240, 255))
    return {
        "skin.dds": plain((255, 255, 255, 0)),          # alpha 0: take the paint colour
        "paint.dds": plain((30, 80, 190, 255)),
        "dark.dds": plain((18, 18, 20, 255)),
        "interior.dds": plain((70, 68, 66, 255)),
        "bumps_nm.dds": bumps,
        "glass.dds": plain((120, 150, 160, 50)),
        "metal.dds": plain((185, 188, 192, 255)),
        "lamp_white.png": plain((245, 245, 220, 255)),
        "lamp_red.png": plain((190, 10, 10, 255)),
        "plate_front.png": label("NZ FRONT", (255, 255, 255, 255), (0, 0, 0, 255)),
        "plate_rear.png": label("NZ REAR", (255, 210, 0, 255), (0, 0, 0, 255)),
    }


MATERIALS = ["paint", "trim", "interior", "glass", "tyre", "rim", "head_light", "tail_light",
             "plate_front", "plate_rear", "seat", "yellow_marker", "red_clamp"]
M = {name: i for i, name in enumerate(MATERIALS)}


def material_list():
    simple = lambda name, texture, exponent=20.0, shader="ksPerPixel": material(
        name, shader, {"txDiffuse": texture}, ksSpecularEXP=exponent)
    return [
        material("paint", "ksPerPixelMultiMap", {"txDiffuse": "skin.dds", "txDetail": "paint.dds"},
                 ksSpecularEXP=90.0, useDetail=1.0, detailUVMultiplier=4.0),
        simple("trim", "dark.dds", 10.0),
        material("interior", "ksPerPixelNM", {"txDiffuse": "interior.dds", "txNormal": "bumps_nm.dds"},
                 ksSpecularEXP=10.0),
        material("glass", "ksWindscreen", {"txDiffuse": "glass.dds"}, blend=1, ksSpecularEXP=300.0),
        simple("tyre", "dark.dds", 5.0, "ksTyres"),
        simple("rim", "metal.dds", 80.0),
        simple("head_light", "lamp_white.png", 200.0),
        simple("tail_light", "lamp_red.png", 200.0),
        simple("plate_front", "plate_front.png"),
        simple("plate_rear", "plate_rear.png"),
        # Refers to a texture that does not exist, so the report has something to find.
        material("seat", "ksPerPixel", {"txDiffuse": "interior.dds", "txMaps": "seat_missing.dds"}),
        simple("yellow_marker", "lamp_white.png", 40.0),
        simple("red_clamp", "lamp_red.png", 40.0),
    ]


def car_nodes():
    nodes = []
    add = lambda name, mat, mesh, matrix=None: nodes.append(part(name, M[mat], mesh, matrix))
    # Lower body: floor, doors, nose and tail.
    add("BODY_floor", "paint", box(-0.82, 0.82, 0.22, 0.34, -1.02, 0.86))
    add("DOOR_L", "paint", box(0.76, 0.84, 0.34, 0.90, -0.78, 0.72))
    add("DOOR_R", "paint", box(-0.84, -0.76, 0.34, 0.90, -0.78, 0.72))
    add("BODY_sill_rear", "paint", box(-0.84, 0.84, 0.34, 0.90, -1.02, -0.78))
    add("BODY_nose", "paint", box(-0.72, 0.72, 0.22, 0.56, 1.62, 2.0))
    add("MOTORHOOD", "paint", box(-0.60, 0.60, 0.72, 0.82, 0.86, 1.98))
    add("BODY_front_mid", "paint", box(-0.55, 0.55, 0.22, 0.72, 0.72, 1.62))
    add("TRUNK_lid", "paint", box(-0.82, 0.82, 0.62, 0.90, -2.0, -1.02))
    add("BODY_tail", "paint", box(-0.60, 0.60, 0.30, 0.62, -2.0, -1.58))
    add("FRONT_BUMPER", "trim", box(-0.84, 0.84, 0.20, 0.38, 2.0, 2.12))
    add("REAR_BUMPER", "trim", box(-0.84, 0.84, 0.24, 0.44, -2.12, -2.0))
    add("BODY_firewall", "trim", box(-0.76, 0.76, 0.34, 0.90, 0.73, 0.78))
    for side, (x0, x1) in (("L", (0.62, 0.84)), ("R", (-0.84, -0.62))):
        add("FENDER_%s" % side, "paint", box(x0, x1, 0.66, 0.78, 0.86, 1.98))
    add("BODY_roof", "paint", box(-0.66, 0.66, 1.30, 1.36, -0.78, 0.20))
    for side, x in (("L", 0.72), ("R", -0.72)):
        s = 1 if x > 0 else -1
        for name, z in (("a", 0.56), ("b", -0.30), ("c", -0.82)):
            top = (x - 0.08 * s, 1.31, min(z, 0.18) - 0.02)
            add("pillar_%s_%s" % (name, side), "trim",
                box(top[0] - 0.025, top[0] + 0.025, 0.90, 1.31, top[2] - 0.025, top[2] + 0.025))
        add("MIRROR_%s" % side, "trim", box(x + 0.12 * s - 0.08, x + 0.12 * s + 0.08, 0.94, 1.04, 0.52, 0.60))
    windscreen = ([], [])
    quad(windscreen, (-0.66, 1.30, 0.20), (-0.76, 0.90, 0.74), (0.76, 0.90, 0.74), (0.66, 1.30, 0.20))
    quad(windscreen, (0.66, 1.30, 0.20), (0.76, 0.90, 0.74), (-0.76, 0.90, 0.74), (-0.66, 1.30, 0.20))
    add("INT_glass", "glass", windscreen)
    # Lights and number plates.
    for side, x in (("L", 0.52), ("R", -0.52)):
        add("headlight_%s" % side, "head_light", box(x - 0.14, x + 0.14, 0.44, 0.54, 2.0, 2.03))
        add("taillight_%s" % side, "tail_light", box(x - 0.14, x + 0.14, 0.70, 0.80, -2.03, -2.0))
    front, rear = ([], []), ([], [])
    quad(front, (-0.26, 0.35, 2.125), (-0.26, 0.22, 2.125), (0.26, 0.22, 2.125), (0.26, 0.35, 2.125))
    quad(rear, (0.26, 0.41, -2.125), (0.26, 0.28, -2.125), (-0.26, 0.28, -2.125), (-0.26, 0.41, -2.125))
    add("Plate_front", "plate_front", front)
    add("Plate_rear", "plate_rear", rear)
    # Interior. "dash_wheel" would become a wheel node in Godot unless renamed.
    inside = [
        part("dash_panel", M["interior"], box(-0.76, 0.76, 0.72, 0.90, 0.50, 0.72)),
        part("dash_wheel", M["trim"], box(-0.54, -0.20, 0.62, 0.68, 0.49, 0.52)),
        part("seat_L", M["seat"], box(0.14, 0.60, 0.34, 0.95, -0.72, -0.60)),
        part("seat_R", M["seat"], box(-0.60, -0.14, 0.34, 0.95, -0.72, -0.60)),
    ]
    nodes.append(Node("COCKPIT_HR", IDENTITY, children=inside))
    nodes.append(Node("COCKPIT_LR", IDENTITY, children=[
        part("dash_low", M["trim"], box(-0.76, 0.76, 0.72, 0.95, 0.50, 0.72))]))
    # Steering wheel: tilted and scaled node, to test the axis calculation.
    tilt, k = math.radians(-20.0), 0.9
    c, s = math.cos(tilt) * k, math.sin(tilt) * k
    nodes.append(part("STEER_HR", M["trim"], steering_ring(),
                      [k, 0, 0, 0, 0, c, s, 0, 0, -s, c, 0, -0.37, 0.80, 0.36, 1]))
    for corner, x, z in (("LF", 0.75, 1.30), ("RF", -0.75, 1.30), ("LR", 0.75, -1.20), ("RR", -0.75, -1.20)):
        s = 1 if x > 0 else -1
        spokes = box(0.02 * s - 0.04, 0.02 * s + 0.04, -0.20, 0.20, -0.03, 0.03)
        box(0.02 * s - 0.04, 0.02 * s + 0.04, -0.03, 0.03, -0.20, 0.20, spokes)
        # A white mark on one spoke end shows the wheel turning.
        mark = box(0.065 * s - 0.01, 0.065 * s + 0.01, 0.13, 0.20, -0.03, 0.03)
        nodes.append(Node("WHEEL_" + corner, move(x, 0.31, z), children=[
            part("TYRE_" + corner, M["tyre"], ring(0.31, 0.205, 0.11)),
            part("RIM_" + corner, M["rim"], spokes),
            part("RIM_mark_" + corner, M["yellow_marker"], mark),
            part("RIM_BLUR_" + corner, M["rim"], box(-0.01, 0.01, -0.2, 0.2, -0.2, 0.2)),
        ]))
        nodes.append(Node("DISC_" + corner, move(x, 0.31, z), children=[
            part("disc_%s" % corner, M["rim"], box(-0.10 * s - 0.012, -0.10 * s + 0.012, -0.14, 0.14, -0.14, 0.14))]))
        nodes.append(Node("SUSP_" + corner, move(x, 0.31, z), children=[
            part("caliper_%s" % corner, M["red_clamp"],
                 box(-0.07 * s - 0.025, -0.07 * s + 0.025, -0.05, 0.12, -0.19, -0.13))]))
    return Node("FBX: nz_test_car.fbx", IDENTITY, children=nodes)


def kn5_bytes(version=5):
    out = b"sc6969" + struct.pack("<i", version)
    if version > 5:
        out += struct.pack("<i", 0)
    images = textures()
    out += struct.pack("<i", len(images))
    for name, image in images.items():
        data = image_bytes(image, name)
        out += struct.pack("<i", 1) + text(name) + struct.pack("<i", len(data)) + data
    materials = material_list()
    out += struct.pack("<i", len(materials)) + b"".join(materials)
    return out + car_nodes().pack()


FILES = {
    "ui/ui_car.json": json.dumps({
        "name": "NZ Test Car (made up)", "author": "NZDriving importer", "tags": ["rwd"],
        "description": "A made-up car for testing the importer.",
        "specs": {"bhp": "150 hp", "torque": "200 Nm", "weight": "1200 kg"}}, indent=1),
    "data/car.ini": "[BASIC]\nTOTALMASS=1250 ; kg\n[CONTROLS]\nSTEER_LOCK=480\nSTEER_RATIO=15\n",
    "data/suspensions.ini": "[BASIC]\nWHEELBASE=2.5\nCG_LOCATION=0.54\n"
        "[ARB]\nFRONT=9000\nREAR=7000\n"
        "[FRONT]\nTRACK=1.5\nSPRING_RATE=36000\nDAMP_BUMP=3400\nDAMP_REBOUND=4200\n"
        "[REAR]\nTRACK=1.5\nSPRING_RATE=32000\nDAMP_BUMP=3000\nDAMP_REBOUND=3800\n",
    "data/drivetrain.ini": "[TRACTION]\nTYPE=RWD\n[GEARS]\nCOUNT=5\nGEAR_R=-3.4\nGEAR_1=3.3\n"
        "GEAR_2=1.9\nGEAR_3=1.3\nGEAR_4=1.0\nGEAR_5=0.8\nFINAL=4.1\n",
    "data/engine.ini": "[HEADER]\nPOWER_CURVE=power.lut\n[ENGINE_DATA]\nLIMITER=7000\nMINIMUM=850\n",
    "data/power.lut": "1000|110\n2500|170\n4500|200\n6000|180\n7000|150\n",
    "data/brakes.ini": "[DATA]\nMAX_TORQUE=2400\nFRONT_SHARE=0.64\n",
    "PERMISSION.txt": "permission_from: made by the importer itself (not a real car)\n"
                      "permission_details: generated by make_test_car.py, free to use and share\n",
}


def driver_file():
    """A two-bone driver skeleton: the head sits behind the steering wheel."""
    head = text("DRIVER:RIG_Head") + struct.pack("<16fi", *move(-0.37, 1.05, -0.30), 0)
    return text("SCENE_ROOT") + struct.pack("<16fi", *IDENTITY, 1) + head


def make(parent):
    folder = os.path.join(parent, NAME)
    os.makedirs(folder)
    for path, content in FILES.items():
        full = os.path.join(folder, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(content)
    with open(os.path.join(folder, NAME + ".kn5"), "wb") as handle:
        handle.write(kn5_bytes())
    with open(os.path.join(folder, "driver_base_pos.knh"), "wb") as handle:
        handle.write(driver_file())
    for skin, colour in (("0_blue", (30, 80, 190, 255)), ("1_red", (180, 25, 20, 255))):
        os.makedirs(os.path.join(folder, "skins", skin))
        with open(os.path.join(folder, "skins", skin, "paint.dds"), "wb") as handle:
            handle.write(image_bytes(Image.new("RGBA", (16, 16), colour), "paint.dds"))
    return folder


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    print("Created", make(sys.argv[1]))
