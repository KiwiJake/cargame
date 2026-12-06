"""Builds NZDriving game assets in Blender, without opening Blender's window.

    blender --background --python tools/blender/build_assets.py -- --what all

(run_blender_assets.bat does this for you on Windows.) Written for Blender 5.2. It has
not been run in Blender by its author: the first run is the test. Every step checks its
own result and prints PASS or FAIL, and a step that fails leaves your existing files
untouched.

--what  signs     sign models  -> assets/signs/nz_signs.glb (rounded edges, replaces the plain one)
        roads     road pictures -> assets/roads/asphalt_detail.png and paint_detail.png
        previews  pictures to look at -> tools/blender/previews/*.png
        car       EXPERIMENTAL: a smoothed copy of the Kowhai Coupe in
                  vehicles/imported/nz_kowhai_coupe_blender (the original is not touched)
        person    the walking / driving person -> assets/person/person.glb (smooth body parts
                  that the game hangs on its skeleton; without the file it draws a blocky person)
        signals   traffic lights and shop lamps -> assets/signals/nz_signals.glb (the game uses
                  them when the file is there, else plain boxes)
        lamps     the rounded street lamp -> assets/lamps/nz_lamps.glb (without the file the game
                  draws box lamps)
        smooth    lamps and car together
        all       signs, roads and previews (not car, person, signals or lamps)
--project  the game folder (default: two folders above this file)
--size     width of preview pictures in pixels (default 1280)
"""
import json
import math
import os
import shutil
import struct
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.abspath(os.path.join(HERE, "..", "assets"))
sys.path.insert(0, ASSETS)
import road_textures  # noqa: E402
import signs_common as sc  # noqa: E402
import car_interior_parts  # noqa: E402
import person_parts  # noqa: E402
import signal_parts  # noqa: E402
import lamp_parts  # noqa: E402
import road_parts  # noqa: E402
import mirror_parts  # noqa: E402
import cabin_parts  # noqa: E402

RESULTS = []

# Parts of the coupe that get rounded edges. Wheels, glass, dials and the interior are left alone.
CAR_SMOOTH = ["BODY_shell_2", "BODY_trim_2", "FRONT_BUMPER_2", "REAR_BUMPER_2",
              "FRONT_SPLITTER_2", "SPOILER_wing_2", "EXHAUST_2"]


def report(ok, label):
    RESULTS.append(bool(ok))
    print(("PASS  " if ok else "FAIL  ") + label)
    return ok


def arguments():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    options = {"what": "all", "project": os.path.abspath(os.path.join(HERE, "..", "..")),
               "size": 1280}
    for i, arg in enumerate(args):
        if arg in ("--what", "--project", "--size") and i + 1 < len(args):
            options[arg[2:]] = int(args[i + 1]) if arg == "--size" else args[i + 1]
    return options


# ------------------------------------------------------------------------------ helpers
def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def set_input(node, name, value):
    """Sets a shader input if this Blender version has it."""
    try:
        node.inputs[name].default_value = value
        return True
    except (KeyError, TypeError):
        return False


def make_material(name, info, texture_folder):
    material = bpy.data.materials.new(name)
    try:
        material.use_nodes = True  # Deprecated in newer Blender, harmless.
    except Exception:
        pass
    tree = material.node_tree
    shader = next((n for n in tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if shader is None:
        shader = tree.nodes.new("ShaderNodeBsdfPrincipled")
        output = next((n for n in tree.nodes if n.type == "OUTPUT_MATERIAL"), None)
        if output is None:
            output = tree.nodes.new("ShaderNodeOutputMaterial")
        tree.links.new(shader.outputs["BSDF"], output.inputs["Surface"])
    colour = sc.linear_colour(info["colour"])
    set_input(shader, "Base Color", colour)
    set_input(shader, "Roughness", 0.55)
    set_input(shader, "Metallic", 0.0)
    glow = info.get("glow", 0.0)
    if info["texture"]:
        picture = tree.nodes.new("ShaderNodeTexImage")
        picture.image = bpy.data.images.load(os.path.join(texture_folder, info["texture"]))
        tree.links.new(picture.outputs["Color"], shader.inputs["Base Color"])
        if glow:
            try:
                tree.links.new(picture.outputs["Color"], shader.inputs["Emission Color"])
                set_input(shader, "Emission Strength", glow)
            except KeyError:
                pass
    elif glow:
        set_input(shader, "Emission Color", colour)
        set_input(shader, "Emission Strength", glow)
    return material


def build_model(name, pieces, materials):
    """One Blender object from the pieces of signs_common. glTF is Y-up and Blender Z-up,
    so (x, y, z) in the model is (x, -z, y) here; the exporter turns it back."""
    vertices, faces, slot_of, slots, face_slots, loop_uvs = [], [], {}, [], [], []
    for piece in pieces:
        if piece.material not in slot_of:
            slot_of[piece.material] = len(slots)
            slots.append(piece.material)
        offset = len(vertices)
        vertices.extend((p[0], -p[2], p[1]) for p in piece.positions)
        for t in range(0, len(piece.indices), 3):
            corner = piece.indices[t:t + 3]
            faces.append(tuple(offset + i for i in corner))
            face_slots.append(slot_of[piece.material])
            for i in corner:
                u, v = piece.uvs[i]
                loop_uvs.extend((u, 1.0 - v))  # glTF measures v from the top.
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    for material_name in slots:
        mesh.materials.append(materials[material_name])
    mesh.polygons.foreach_set("material_index", face_slots)
    layer = mesh.uv_layers.new(name="UVMap")
    layer.data.foreach_set("uv", loop_uvs)
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    return obj


def select_only(objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    if objects:
        bpy.context.view_layer.objects.active = objects[0]


def smooth(obj, degrees=35.0):
    """Smooth shading that keeps hard edges sharp. Tries the newer operator first."""
    select_only([obj])
    try:
        bpy.ops.object.shade_smooth_by_angle(angle=math.radians(degrees))
    except Exception:
        try:
            bpy.ops.object.shade_smooth()
        except Exception as problem:
            print("  (could not smooth %s: %s)" % (obj.name, problem))


def add_bevel(obj, width, segments=2, degrees=60.0):
    modifier = obj.modifiers.new("Bevel", "BEVEL")
    modifier.width = width
    modifier.segments = segments
    modifier.limit_method = "ANGLE"
    modifier.angle_limit = math.radians(degrees)


def export_glb(path, objects=None):
    """Writes a .glb with Blender's own exporter. "objects" None means everything."""
    if objects is not None:
        select_only(objects)
    wanted = dict(filepath=path, export_format="GLB", export_apply=True, export_yup=True,
                  use_selection=objects is not None)
    try:
        bpy.ops.export_scene.gltf(**wanted)
    except TypeError:
        bpy.ops.export_scene.gltf(filepath=path, export_format="GLB")


def glb_node_names(path):
    data = open(path, "rb").read()
    length = struct.unpack_from("<I", data, 12)[0]
    document = json.loads(data[20:20 + length].decode())
    return {node.get("name", "") for node in document.get("nodes", [])}, document


# ------------------------------------------------------------------------------- signs
def build_signs(project):
    print("== Sign models")
    reset_scene()
    texture_folder = os.path.join(ASSETS, "sign_textures")
    table = sc.materials()
    materials = {name: make_material(name, info, texture_folder) for name, info in table.items()}
    models = sc.build_models()
    objects = []
    for name, pieces in models.items():
        obj = build_model(name, pieces, materials)
        if name != "sign_blade":      # The game stretches blades along their length.
            add_bevel(obj, 0.002)
        smooth(obj)
        objects.append(obj)
    target = os.path.join(project, "assets", "signs", "nz_signs.glb")
    scratch = os.path.join(os.path.dirname(target), "nz_signs_new.glb")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    export_glb(scratch, objects)
    if not report(os.path.exists(scratch), "sign models exported"):
        return
    names, document = glb_node_names(scratch)
    missing = [name for name in models if name not in names]
    if report(not missing, "every sign model is in the file (missing: %s)" % missing):
        os.replace(scratch, target)
        report(True, "wrote %s (%d KB)" % (target, os.path.getsize(target) // 1024))
    else:
        os.remove(scratch)
        print("  The existing nz_signs.glb was left as it was.")


# ----------------------------------------------------------------------------- person
def build_person(project):
    print("== Person")
    reset_scene()
    materials = {}
    for name, info in person_parts.MATERIALS.items():
        material = make_material(name, {"colour": info["colour"], "texture": None}, "")
        shader = next((n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if shader is not None:
            set_input(shader, "Roughness", info["rough"])
        try:
            material.use_backface_culling = True  # Only the outside of the skin is drawn.
        except Exception:
            pass
        materials[name] = material
    objects = []
    wanted = []
    for part, pieces in person_parts.build_parts().items():
        obj = build_model("P_" + part, pieces, materials)
        # Rounded shading, but the face keeps its small features crisp.
        smooth(obj, 80.0)
        objects.append(obj)
        wanted.append("P_" + part)
    target = os.path.join(project, "assets", "person", "person.glb")
    scratch = os.path.join(os.path.dirname(target), "person_new.glb")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    export_glb(scratch, objects)
    if not report(os.path.exists(scratch), "person exported"):
        return
    names, document = glb_node_names(scratch)
    missing = [name for name in wanted if name not in names]
    if report(not missing, "every body part is in the file (missing: %s)" % missing):
        os.replace(scratch, target)
        report(True, "wrote %s (%d KB)" % (target, os.path.getsize(target) // 1024))
    else:
        os.remove(scratch)
        print("  The existing person.glb was left as it was.")


# --------------------------------------------------------------------------- signals
def build_signals(project):
    print("== Traffic signals and shop lamps")
    reset_scene()
    materials = {}
    for name, info in signal_parts.MATERIALS.items():
        material = make_material(name, {"colour": info["colour"], "texture": None}, "")
        shader = next((n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if shader is not None:
            set_input(shader, "Roughness", info["rough"])
            set_input(shader, "Metallic", info["metal"])
        materials[name] = material
    objects = []
    for name, pieces in signal_parts.build_models().items():
        obj = build_model(name, pieces, materials)
        smooth(obj, 50.0)
        objects.append(obj)
    target = os.path.join(project, "assets", "signals", "nz_signals.glb")
    scratch = os.path.join(os.path.dirname(target), "nz_signals_new.glb")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    export_glb(scratch, objects)
    if not report(os.path.exists(scratch), "signal models exported"):
        return
    names, document = glb_node_names(scratch)
    missing = [name for name in signal_parts.MODEL_NAMES if name not in names]
    material_names = {m.get("name", "") for m in document.get("materials", [])}
    lost = [m for m in ("lens_red", "lens_amber", "lens_green", "lens_lamp") if m not in material_names]
    if report(not missing and not lost,
              "every model and lamp material is in the file (missing: %s %s)" % (missing, lost)):
        os.replace(scratch, target)
        report(True, "wrote %s (%d KB)" % (target, os.path.getsize(target) // 1024))
    else:
        os.remove(scratch)
        print("  The existing nz_signals.glb was left as it was.")


# ------------------------------------------------------------------------------- lamps
def build_lamps(project):
    print("== Street lamp")
    reset_scene()
    materials = {}
    for name, info in lamp_parts.MATERIALS.items():
        material = make_material(name, {"colour": info["colour"], "texture": None}, "")
        shader = next((n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if shader is not None:
            set_input(shader, "Roughness", info["rough"])
            set_input(shader, "Metallic", info["metal"])
        materials[name] = material
    objects = []
    for name, pieces in lamp_parts.build_models().items():
        obj = build_model(name, pieces, materials)
        smooth(obj, 50.0)
        objects.append(obj)
    target = os.path.join(project, "assets", "lamps", "nz_lamps.glb")
    scratch = os.path.join(os.path.dirname(target), "nz_lamps_new.glb")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    export_glb(scratch, objects)
    if not report(os.path.exists(scratch), "street lamp exported"):
        return
    names, document = glb_node_names(scratch)
    missing = [name for name in lamp_parts.MODEL_NAMES if name not in names]
    material_names = {m.get("name", "") for m in document.get("materials", [])}
    lost = [m for m in lamp_parts.MATERIALS if m not in material_names]
    if report(not missing and not lost,
              "lamp and its materials are in the file (missing: %s %s)" % (missing, lost)):
        os.replace(scratch, target)
        report(True, "wrote %s (%d KB)" % (target, os.path.getsize(target) // 1024))
    else:
        os.remove(scratch)
        print("  The existing nz_lamps.glb was left as it was.")


def build_roadkit(project):
    print("== Road kit (manhole, drain grate, cat's eyes)")
    reset_scene()
    materials = {}
    for name, info in road_parts.MATERIALS.items():
        material = make_material(name, {"colour": info["colour"], "texture": None}, "")
        shader = next((n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if shader is not None:
            set_input(shader, "Roughness", info["rough"])
            set_input(shader, "Metallic", info["metal"])
        materials[name] = material
    objects = []
    for name, pieces in road_parts.build_models().items():
        obj = build_model(name, pieces, materials)
        smooth(obj, 50.0)
        objects.append(obj)
    target = os.path.join(project, "assets", "roads", "nz_road_kit.glb")
    scratch = os.path.join(os.path.dirname(target), "nz_road_kit_new.glb")
    os.makedirs(os.path.dirname(target), exist_ok=True)
    export_glb(scratch, objects)
    if not report(os.path.exists(scratch), "road kit exported"):
        return
    names, document = glb_node_names(scratch)
    missing = [name for name in road_parts.MODEL_NAMES if name not in names]
    material_names = {m.get("name", "") for m in document.get("materials", [])}
    lost = [m for m in road_parts.MATERIALS if m not in material_names]
    if report(not missing and not lost,
              "road kit and its materials are in the file (missing: %s %s)" % (missing, lost)):
        os.replace(scratch, target)
        report(True, "wrote %s (%d KB)" % (target, os.path.getsize(target) // 1024))
    else:
        os.remove(scratch)
        print("  The existing nz_road_kit.glb was left as it was.")


# ------------------------------------------------------------------------------- roads
def build_roads(project):
    print("== Road pictures")
    folder = os.path.join(project, "assets", "roads")
    os.makedirs(folder, exist_ok=True)
    road_textures.write_png(os.path.join(folder, "asphalt_detail.png"), road_textures.asphalt_detail())
    road_textures.write_png(os.path.join(folder, "paint_detail.png"), road_textures.paint_detail())
    report(os.path.getsize(os.path.join(folder, "asphalt_detail.png")) > 10000
           and os.path.getsize(os.path.join(folder, "paint_detail.png")) > 2000,
           "asphalt_detail.png and paint_detail.png written in " + folder)


# ----------------------------------------------------------------------------- previews
def choose_engine(scene):
    # The name of the fast engine has changed between versions.
    for engine in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT", "BLENDER_WORKBENCH"):
        try:
            scene.render.engine = engine
            return engine
        except TypeError:
            continue
    return scene.render.engine


def set_up_view(size, camera_at, look_at, lens=35.0, sky=(0.55, 0.68, 0.85)):
    scene = bpy.context.scene
    choose_engine(scene)
    scene.render.resolution_x = size
    scene.render.resolution_y = int(size * 9 / 16)
    scene.render.image_settings.file_format = "PNG"
    world = bpy.data.worlds.new("Sky")
    try:
        world.use_nodes = True
    except Exception:
        pass
    background = world.node_tree.nodes.get("Background") if world.node_tree else None
    if background is not None:
        background.inputs["Color"].default_value = (*sky, 1.0)
        background.inputs["Strength"].default_value = 1.0
    scene.world = world
    sun_data = bpy.data.lights.new("Sun", "SUN")
    sun_data.energy = 3.0
    sun = bpy.data.objects.new("Sun", sun_data)
    sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(-35))
    scene.collection.objects.link(sun)
    target = bpy.data.objects.new("Target", None)
    target.location = look_at
    scene.collection.objects.link(target)
    camera_data = bpy.data.cameras.new("Camera")
    camera_data.lens = lens
    camera = bpy.data.objects.new("Camera", camera_data)
    camera.location = camera_at
    track = camera.constraints.new("TRACK_TO")
    track.target = target
    track.track_axis = "TRACK_NEGATIVE_Z"
    track.up_axis = "UP_Y"
    scene.collection.objects.link(camera)
    scene.camera = camera
    return scene


def render(scene, path):
    scene.render.filepath = path
    try:
        bpy.ops.render.render(write_still=True)
    except Exception as problem:
        print("  render failed: %s" % problem)
    return os.path.exists(path)


def preview_signs(project, size):
    reset_scene()
    texture_folder = os.path.join(ASSETS, "sign_textures")
    materials = {name: make_material(name, info, texture_folder)
                 for name, info in sc.materials().items()}
    models = sc.build_models()
    shown = ["sign_stop", "sign_give_way", "sign_pedestrian", "sign_speed_30", "sign_speed_50",
             "sign_speed_100", "sign_blade_pole"]
    for k, name in enumerate(shown):
        obj = build_model(name, models[name], materials)
        obj.location = (k * 1.3 - 3.9, 0.0, 0.0)
        smooth(obj)
    blade = build_model("sign_blade", models["sign_blade"], materials)
    blade.location = (3.9 + 0.0, 0.0, 2.9)
    ground = bpy.data.objects.new("Ground", bpy.data.meshes.new("Ground"))
    ground.data.from_pydata([(-8, -3, 0), (8, -3, 0), (8, 6, 0), (-8, 6, 0)], [], [(0, 1, 2, 3)])
    bpy.context.scene.collection.objects.link(ground)
    scene = set_up_view(size, (0.0, -9.5, 1.7), (0.0, 0.0, 1.5))
    path = os.path.join(HERE, "previews", "signs.png")
    report(render(scene, path), "preview " + path)


def preview_car(project, size):
    source = os.path.join(project, "vehicles", "imported", "nz_kowhai_coupe", "car.glb")
    if not os.path.exists(source):
        print("  no coupe found at %s, car previews skipped" % source)
        return
    views = {"car_front.png": ((4.6, -4.6, 1.5), (0.0, 0.0, 0.6)),
             "car_side.png": ((0.0, -7.0, 1.0), (0.0, 0.0, 0.6))}
    for filename, (camera_at, look_at) in views.items():
        reset_scene()
        bpy.ops.import_scene.gltf(filepath=source)
        scene = set_up_view(size, camera_at, look_at, lens=45.0)
        path = os.path.join(HERE, "previews", filename)
        report(render(scene, path), "preview " + path)


# --------------------------------------------------------------------------------- car
def round_parts(replacements):
    """Gives original parts (mirrors, dashboard, wheel spokes) rounded shapes. Each node keeps
    its name. No bevel here: these shapes are already rounded, and a bevel would spoil the thin
    mirror glass. Returns the names of any parts that were not found."""
    materials = {}
    wanted = {piece.material for pieces in replacements.values() for piece in pieces}
    for name in sorted(wanted):
        found = bpy.data.materials.get(name)
        materials[name] = found if found is not None else make_material(
            name, {"colour": (60, 60, 64), "texture": None}, "")
    absent = []
    for name, pieces in replacements.items():
        old = bpy.data.objects.get(name)
        if old is None:
            absent.append(name)
            continue
        fresh = build_model(name + "_new", pieces, materials)
        old.data = fresh.data
        bpy.data.objects.remove(fresh)
        smooth(old, 50.0)
    return absent


# Surface finish for coupe materials, picked by words in the material name.
# [metallic, roughness, clearcoat]. Anything not matching is left as it was.
CAR_FINISH = [("mirror", 1.0, 0.03, 0.0), ("paint", 0.55, 0.28, 1.0), ("body", 0.55, 0.28, 1.0),
              ("glass", 0.0, 0.03, 0.0), ("window", 0.0, 0.03, 0.0), ("tyre", 0.0, 0.92, 0.0),
              ("tire", 0.0, 0.92, 0.0), ("rubber", 0.0, 0.9, 0.0), ("chrome", 1.0, 0.08, 0.0),
              ("trim", 0.0, 0.45, 0.0), ("interior", 0.0, 0.75, 0.0)]


def improve_car_materials():
    """Gives paint a glossy clear coat and glass and mirrors a polished surface, so the
    car picks up reflections of the sky. Colours and transparency are not touched."""
    done = []
    for material in bpy.data.materials:
        name = material.name.lower()
        shader = None
        if material.node_tree is not None:
            shader = next((n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if shader is None:
            continue
        for word, metallic, rough, coat in CAR_FINISH:
            if word in name:
                set_input(shader, "Metallic", metallic)
                set_input(shader, "Roughness", rough)
                set_input(shader, "Coat Weight", coat)  # Blender 4 and later.
                set_input(shader, "Clearcoat", coat)  # Older name.
                set_input(shader, "Coat Roughness", 0.05)
                done.append(material.name)
                break
    return done


def add_interior():
    """Adds a headliner, door cards, carpets, seat belts, pedals, handbrake and radio to the
    coupe. They hang under the same node as the car's own parts, so they sit exactly where the
    numbers in car_interior_parts.py say. Returns how many parts were added."""
    anchor = None
    probe = bpy.data.objects.get("BODY_shell_2")
    if probe is not None and probe.parent is not None:
        anchor = probe.parent.parent or probe.parent
    if anchor is None:
        print("  could not find where the car's parts hang, so no interior was added")
        return 0
    materials = {}
    for name, info in car_interior_parts.MATERIALS.items():
        material = make_material(name, {"colour": info["colour"], "texture": None}, "")
        shader = next((n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if shader is not None:
            set_input(shader, "Roughness", info["rough"])
        materials[name] = material
    for name in car_interior_parts.EXISTING:
        found = bpy.data.materials.get(name)
        materials[name] = found if found is not None else make_material(
            name, {"colour": (200, 200, 200), "texture": None}, "")
    added = 0
    for name, piece in car_interior_parts.parts():
        obj = build_model(name, [piece], materials)
        obj.parent = anchor
        add_bevel(obj, 0.004, 2, 40.0)
        smooth(obj, 40.0)
        added += 1
    # The original seats are plain slabs and the wheel rim is flat: give them proper shapes. The
    # node keeps its name and place, only its shape changes. The old stripes go, the new
    # seats carry their own.
    for name, pieces in car_interior_parts.replacements().items():
        old = bpy.data.objects.get(name)
        if old is None:
            print("  not found, left as it was: " + name)
            continue
        fresh = build_model(name + "_new", pieces, materials)
        old.data = fresh.data
        bpy.data.objects.remove(fresh)
        add_bevel(old, 0.012, 3, 50.0)
        smooth(old, 50.0)
        added += 1
    for name in ("seat_stripe_L_2", "seat_stripe_R_2"):
        stripe = bpy.data.objects.get(name)
        if stripe is not None:
            stripe.hide_render = True
            stripe.scale = (0.001, 0.001, 0.001)  # Kept, so its name stays in the file.
    return added


def polish_car(project):
    print("== Coupe, smoothed copy (experimental)")
    folder = os.path.join(project, "vehicles", "imported", "nz_kowhai_coupe")
    source = os.path.join(folder, "car.glb")
    target = os.path.join(project, "vehicles", "imported", "nz_kowhai_coupe_blender")
    if not report(os.path.exists(source), "original coupe found"):
        return
    reset_scene()
    bpy.ops.import_scene.gltf(filepath=source)
    for name in CAR_SMOOTH:
        obj = bpy.data.objects.get(name)
        if obj is None:
            print("  part not found, skipped: " + name)
            continue
        add_bevel(obj, 0.004, 2, 40.0)
        smooth(obj, 40.0)
    report(add_interior() > 0, "interior parts added")
    absent = round_parts(mirror_parts.replacements()) + round_parts(cabin_parts.replacements())
    if not report(not absent, "mirrors, dashboard and wheel rounded (not found: %s)" % absent):
        return
    finished = improve_car_materials()
    report(True, "finish improved on %d materials: %s" % (len(finished), finished[:8]))
    os.makedirs(target, exist_ok=True)
    scratch = os.path.join(target, "car_new.glb")
    export_glb(scratch)
    if not report(os.path.exists(scratch), "car exported"):
        return
    original_names, _ = glb_node_names(source)
    new_names, _ = glb_node_names(scratch)
    missing = sorted(original_names - new_names)
    # The game finds wheels, dials and mirrors by node name, so none may go missing.
    if not report(not missing, "all %d node names kept (missing: %s)" % (len(original_names), missing[:8])):
        os.remove(scratch)
        return
    os.replace(scratch, os.path.join(target, "car.glb"))
    for item in os.listdir(folder):
        if item.endswith((".import", ".glb", ".uid")) or item in ("car_data.json", "vehicle.tscn"):
            continue
        shutil.copy2(os.path.join(folder, item), os.path.join(target, item))
    data = json.load(open(os.path.join(folder, "car_data.json")))
    data["id"] = "nz_kowhai_coupe_blender"
    data["name"] = "Kowhai Coupe (Blender polished)"
    for mirror in data.get("mirrors", []):
        mirror["squareness"] = mirror_parts.SQUARENESS  # Round the live picture to match.
    with open(os.path.join(target, "car_data.json"), "w") as handle:
        json.dump(data, handle, indent=1)
    scene_text = open(os.path.join(folder, "vehicle.tscn")).read()
    with open(os.path.join(target, "vehicle.tscn"), "w") as handle:
        handle.write(scene_text.replace("nz_kowhai_coupe\"", "nz_kowhai_coupe_blender\""))
    report(True, "wrote " + target + " (to use it, put nz_kowhai_coupe_blender in vehicles/main_car.txt)")


# -------------------------------------------------------------------------------- main
def main():
    options = arguments()
    project, what = options["project"], options["what"]
    print("Blender %s, project %s" % (getattr(bpy.app, "version_string", "?"), project))
    os.makedirs(os.path.join(HERE, "previews"), exist_ok=True)
    if what in ("signs", "all"):
        build_signs(project)
    if what in ("roads", "all"):
        build_roads(project)
    if what in ("roads", "roadkit", "all"):
        build_roadkit(project)
    if what in ("previews", "all"):
        print("== Preview pictures")
        preview_signs(project, options["size"])
        preview_car(project, options["size"])
    if what in ("lamps", "smooth"):
        build_lamps(project)
    if what in ("car", "smooth"):
        polish_car(project)
    if what == "person":
        build_person(project)
    if what == "signals":
        build_signals(project)
    failed = RESULTS.count(False)
    print("\n%s" % ("ALL STEPS PASSED" if not failed else "%d STEP(S) FAILED" % failed))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
