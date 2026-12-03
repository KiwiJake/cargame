"""Identifies wheels, steering wheel, lights, glass, panels and interior parts."""
import re

from . import kn5, mathutil

CORNERS = ("LF", "RF", "LR", "RR")
PANELS = {
    "hood": r"hood|bonnet", "trunk": r"trunk|boot|hatch", "bumpers": r"bumper",
    "doors": r"door", "mirrors": r"mirror", "spoiler": r"spoiler|wing(?!shield)",
}
LIGHTS = {
    "headlights": r"head_?light", "tail_lights": r"tail_?light", "brake_lights": r"brake_?light|glass_red_brake",
    "reverse_lights": r"reverse", "indicators": r"blinker|indicator|turn_?signal",
}


class Scene:
    """World transforms and lookups for one model (Assetto Corsa coordinates)."""

    def __init__(self, model):
        self.model = model
        self.world, self.parents, self.order = {}, {}, []
        for node, parents in model.root.walk():
            parent = self.world[id(parents[-1])] if parents else mathutil.IDENTITY
            self.world[id(node)] = mathutil.multiply(node.matrix, parent) if node.matrix else parent
            self.parents[id(node)] = parents
            self.order.append(node)

    def find(self, name):
        """First transform node with this name (any mesh of the same name comes later)."""
        matches = [n for n in self.order if n.name.upper() == name.upper()]
        matches.sort(key=lambda n: n.kind != kn5.TRANSFORM)
        return matches[0] if matches else None

    def meshes(self, node=None):
        for item, _ in (node or self.model.root).walk():
            if item.indices:
                yield item

    def points(self, mesh, step=1):
        m, v = self.world[id(mesh)], mesh.vertices
        return [mathutil.point(m, v[i:i + 3]) for i in range(0, len(v), mesh.stride * step)]


def variant_nodes(scene):
    """Parts the game swaps in at run time. Shown together with the normal parts they
    would overlap, so they are left out unless asked for. Returns {id: (node, why)}."""
    names = {n.name.upper() for n in scene.order}
    result = {}
    for node in scene.order:
        upper = node.name.upper()
        why = None
        if re.search(r"(^|_)BLUR(_|\d|$)", upper):
            why = "motion-blur version"
        elif upper.startswith("DAMAGE") or "_DAMAGE" in upper:
            why = "damage version"
        elif upper in ("COCKPIT_LR", "STEER_LR") and upper[:-2] + "HR" in names:
            why = "low-detail version"
        if why:
            result[id(node)] = (node, why)
    return result


def identify(scene, driver_head=None):
    """Returns (components, missing). Positions are in Godot axes, in metres,
    relative to the model's own origin."""
    missing, wheels = [], {}
    skipped = set()
    for node, _ in variant_nodes(scene).values():
        skipped.update(id(item) for item, _ in node.walk())
    visible = [m for m in scene.meshes() if m.renderable and id(m) not in skipped]
    for corner in CORNERS:
        node = scene.find("WHEEL_" + corner)
        if node is None:
            missing.append("wheel node WHEEL_%s" % corner)
            continue
        centre = scene.world[id(node)][12:15]
        meshes = [m for m in scene.meshes(node) if id(m) not in skipped]
        tyres = [m for m in meshes if "tyre" in scene.model.materials[m.material].shader.lower()
                 or re.search(r"ty?[ri]re", m.name, re.I)]
        if not meshes:
            missing.append("wheel geometry under WHEEL_%s" % corner)
            continue
        if not tyres:
            missing.append("separate tyre mesh under WHEEL_%s (radius taken from the whole wheel)" % corner)
        points = [p for m in (tyres or meshes) for p in scene.points(m)]
        radius = max(((p[1] - centre[1]) ** 2 + (p[2] - centre[2]) ** 2) ** 0.5 for p in points)
        wheels[corner] = {
            "node": node, "centre": mathutil.to_godot(centre), "radius": radius,
            "width": max(p[0] for p in points) - min(p[0] for p in points),
        }
    named = {}
    for key, names in (("suspension", ["SUSP_" + c for c in CORNERS]),
                       ("brake_discs", ["DISC_" + c for c in CORNERS]),
                       ("gauges", ["ARROW_SPEED", "ARROW_RPM", "ARROW_FUEL"]),
                       ("cockpit", ["COCKPIT_HR"])):
        named[key] = {}
        for name in names:
            node = scene.find(name)
            if node is not None:
                named[key][name] = node
        for name in names:
            if name not in named[key] and key in ("suspension", "cockpit"):
                missing.append("node %s" % name)

    steering = None
    node = scene.find("STEER_HR")
    meshes = list(scene.meshes(node)) if node else []
    if not meshes:
        missing.append("steering wheel STEER_HR with geometry")
    else:
        world = scene.world[id(node)]
        points = [p for m in meshes for p in scene.points(m)]
        thin = mathutil.smallest_axis(points)  # world direction of the steering column
        if mathutil.to_godot(thin)[2] < 0:     # point it towards the driver (+Z in Godot)
            thin = [-x for x in thin]
        # Express the axis in the node's own coordinates (valid for uniform scaling).
        local = [sum(thin[c] * world[r * 4 + c] for c in range(3)) for r in range(3)]
        length = sum(x * x for x in local) ** 0.5
        steering = {"node": node, "centre": mathutil.to_godot(world[12:15]),
                    "top": max(p[1] for p in points),
                    "axis_local": [x / length for x in local],
                    "axis_car": list(mathutil.to_godot(thin))}

    def matching(pattern):
        return [m for m in visible if re.search(pattern, m.name, re.I)
                or re.search(pattern, scene.model.materials[m.material].name, re.I)]

    lights = {key: matching(pattern) for key, pattern in LIGHTS.items()}
    panels = {key: matching(pattern) for key, pattern in PANELS.items()}
    glass = matching(r"glass|window|windscreen|windshield")
    interior = matching(r"cockpit|interior|seat|dash|^int_")
    body = matching(r"body|chassis|paint")
    for key in ("headlights", "tail_lights"):
        if not lights[key]:
            missing.append("%s (no mesh or material name matches)" % key.replace("_", " "))
    for found, label in ((glass, "glass"), (interior, "interior"), (body, "body")):
        if not found:
            missing.append("%s (no mesh or material name matches)" % label)

    points = [p for m in visible for p in scene.points(m)]
    if not points:
        raise kn5.Kn5Error("the model has no visible geometry")
    low = [min(p[i] for p in points) for i in range(3)]
    high = [max(p[i] for p in points) for i in range(3)]
    size = {"width": high[0] - low[0], "height_above_origin": high[1],
            "bottom": low[1], "length": high[2] - low[2]}

    eye, eye_source = None, None
    if driver_head:
        head = mathutil.to_godot(driver_head)
        eye = (head[0], head[1] + 0.07, head[2] - 0.08)
        eye_source = "estimated from the driver head bone in driver_base_pos.knh (+7 cm up, +8 cm forward)"
    elif steering:
        c = steering["centre"]
        eye = (c[0], c[1] + 0.33, c[2] + 0.48)
        eye_source = "estimated from the steering wheel position"
    else:
        missing.append("driver eye position")
    if not all(c in wheels for c in CORNERS):
        pass
    else:
        if not wheels["LF"]["centre"][2] < wheels["LR"]["centre"][2]:
            missing.append("orientation check FAILED: front wheels are not ahead of rear wheels")
        if not wheels["LF"]["centre"][0] < wheels["RF"]["centre"][0]:
            missing.append("orientation check FAILED: left wheels are not on the left")

    components = {"wheels": wheels, "steering": steering, "lights": lights, "panels": panels,
                  "glass": glass, "interior": interior, "body": body, "size": size,
                  "eye": eye, "eye_source": eye_source}
    components.update(named)
    return components, missing


def measurements(components):
    w = components["wheels"]
    if not all(c in w for c in CORNERS):
        return {}
    front_z = (w["LF"]["centre"][2] + w["RF"]["centre"][2]) / 2
    rear_z = (w["LR"]["centre"][2] + w["RR"]["centre"][2]) / 2
    return {
        "wheelbase": rear_z - front_z,
        "front_track": w["RF"]["centre"][0] - w["LF"]["centre"][0],
        "rear_track": w["RR"]["centre"][0] - w["LR"]["centre"][0],
        "wheel_radius": sum(w[c]["radius"] for c in CORNERS) / 4,
    }
