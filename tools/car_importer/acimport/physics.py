"""Reads engine, gearbox and suspension figures, and turns them into values for the
game's own vehicle model (vehicle_spec.gd). Assetto Corsa physics are not reproduced.
data.acd is never opened: only a data folder the author left unpacked is read."""
import math
import os
import re

from .carfiles import read_ini, read_lut

G = 9.81
# The game's defaults in src/vehicle/vehicle_spec.gd, used when the car has no figure.
BASE = {"mass": 1400.0, "inertia": [2100.0, 2400.0, 650.0], "spring": 35000.0,
        "damper_compress": 3600.0, "damper_extend": 4400.0, "anti_roll": 9000.0,
        "bump_stop": 120000.0, "brake_force": 14000.0, "front_brake_share": 0.62,
        "reverse_force": 3500.0, "drag": 0.42, "max_steer_deg": 35.0,
        "front_drive_share": 0.5, "power": 110000.0, "max_drive_force": 6500.0,
        "mount_height": 0.02, "suspension_rest": 0.35, "wheel_radius": 0.32}


def number(value):
    """First number in a value such as '1240 kg' or '333 whp'."""
    match = re.search(r"-?\d+(?:[.,]\d+)?", str(value))
    return float(match.group(0).replace(",", ".")) if match else None


def read_data(folder):
    """Raw figures from an unpacked data folder (files that are absent are skipped)."""
    result = {}
    if not folder:
        return result
    names = {f.lower(): os.path.join(folder, f) for f in os.listdir(folder)}
    for name in ("car", "suspensions", "drivetrain", "engine", "brakes", "tyres"):
        if name + ".ini" in names:
            result[name] = read_ini(names[name + ".ini"])
    curve = result.get("engine", {}).get("HEADER", {}).get("POWER_CURVE", "power.lut").lower()
    if curve in names:
        result["power_lut"] = read_lut(names[curve])
    return result


def extract(ui, data):
    """Neutral description of the car: each figure with the place it came from."""
    out = {}

    def put(key, value, source):
        if value is not None and key not in out:
            out[key] = {"value": value, "source": source}

    def get(file, section, key):
        value = data.get(file, {}).get(section, {}).get(key)
        return None if value is None else number(value)

    put("mass_kg", get("car", "BASIC", "TOTALMASS"), "data/car.ini")
    put("steer_lock_deg", get("car", "CONTROLS", "STEER_LOCK"), "data/car.ini")
    put("steer_ratio", get("car", "CONTROLS", "STEER_RATIO"), "data/car.ini")
    put("wheelbase_m", get("suspensions", "BASIC", "WHEELBASE"), "data/suspensions.ini")
    put("front_weight_share", get("suspensions", "BASIC", "CG_LOCATION"), "data/suspensions.ini")
    for end in ("FRONT", "REAR"):
        for key, name in (("SPRING_RATE", "spring_n_per_m"), ("DAMP_BUMP", "damper_bump"),
                          ("DAMP_REBOUND", "damper_rebound"), ("TRACK", "track_m")):
            put("%s_%s" % (end.lower(), name), get("suspensions", end, key), "data/suspensions.ini")
        put("%s_anti_roll" % end.lower(), get("suspensions", "ARB", end), "data/suspensions.ini")
    layout = data.get("drivetrain", {}).get("TRACTION", {}).get("TYPE")
    put("drive_layout", layout.upper() if layout else None, "data/drivetrain.ini")
    count = get("drivetrain", "GEARS", "COUNT")
    if count:
        gears = [get("drivetrain", "GEARS", "GEAR_%d" % i) for i in range(1, int(min(count, 12)) + 1)]
        if all(g is not None for g in gears):
            put("gear_ratios", gears, "data/drivetrain.ini")
    put("reverse_ratio", get("drivetrain", "GEARS", "GEAR_R"), "data/drivetrain.ini")
    put("final_drive", get("drivetrain", "GEARS", "FINAL"), "data/drivetrain.ini")
    put("limiter_rpm", get("engine", "ENGINE_DATA", "LIMITER"), "data/engine.ini")
    put("idle_rpm", get("engine", "ENGINE_DATA", "MINIMUM"), "data/engine.ini")
    put("turbo_max_boost", get("engine", "TURBO_0", "MAX_BOOST"), "data/engine.ini")
    put("engine_torque_curve_nm", data.get("power_lut") or None, "data/power.lut (without turbo boost)")
    put("brake_torque_nm", get("brakes", "DATA", "MAX_TORQUE"), "data/brakes.ini")
    put("front_brake_share", get("brakes", "DATA", "FRONT_SHARE"), "data/brakes.ini")

    specs = ui.get("specs") if isinstance(ui.get("specs"), dict) else {}
    put("mass_kg", number(specs.get("weight", "")), "ui/ui_car.json (menu figure)")
    power_text = str(specs.get("bhp", "")).lower()
    power = number(power_text)
    if power:
        factor = 1000.0 if "kw" in power_text else (735.5 if re.search(r"\b(ps|cv)\b", power_text) else 745.7)
        at_wheels = "whp" in power_text
        put("power_w", power * factor, "ui/ui_car.json (menu figure%s)" % (", at the wheels" if at_wheels else ""))
    put("peak_torque_nm", number(specs.get("torque", "")), "ui/ui_car.json (menu figure)")
    put("menu_torque_curve", ui.get("torqueCurve"), "ui/ui_car.json (menu curve)")
    put("menu_power_curve", ui.get("powerCurve"), "ui/ui_car.json (menu curve)")
    tags = {str(t).lower() for t in ui.get("tags", []) if isinstance(t, str)} \
        if isinstance(ui.get("tags"), list) else set()
    for tag in ("rwd", "fwd", "awd"):
        if tag in tags:
            put("drive_layout", tag.upper(), "ui/ui_car.json (tag)")
    return out


def godot_spec(figures, geometry, eye):
    """Values for vehicle_spec.gd. Returns (values, notes) where notes says for every
    value whether it came from the car, the model or a game default / estimate."""
    values, notes = {}, {}

    def set_value(key, value, note):
        values[key], notes[key] = value, note

    def fig(key):
        return figures[key]["value"] if key in figures else None

    def src(key):
        return figures[key]["source"]

    mass = fig("mass_kg")
    if mass and 300 <= mass <= 5000:
        set_value("mass", mass, src("mass_kg"))
    else:
        mass = BASE["mass"]
        set_value("mass", mass, "game default (car has no usable figure)")
    scale = mass / BASE["mass"]
    set_value("inertia", [round(v * scale, 1) for v in BASE["inertia"]], "game default scaled by mass")

    radius = geometry.get("wheel_radius", BASE["wheel_radius"])
    set_value("wheel_radius", round(radius, 4), "measured from the model" if geometry else "game default")
    wheelbase = geometry.get("wheelbase", 2.7)
    share = fig("front_weight_share")
    if share is not None and 0.3 <= share <= 0.7:
        share_note = "front weight share from " + src("front_weight_share")
    else:
        share, share_note = 0.53, "assumed 53 % of weight on the front"
    set_value("front_axle_z", round(-(1.0 - share) * wheelbase, 4), "model wheelbase; " + share_note)
    set_value("rear_axle_z", round(share * wheelbase, 4), "model wheelbase; " + share_note)
    track = (geometry.get("front_track", 1.56) + geometry.get("rear_track", 1.56)) / 2
    set_value("half_track", round(track / 2, 4), "model (average of front and rear)")

    def averaged(key, base_key, name, low, high):
        pair = [fig("front_" + name), fig("rear_" + name)]
        if all(p is not None and low <= p <= high for p in pair):
            set_value(key, round(sum(pair) / 2, 1), "average of front and rear, " + src("front_" + name))
        else:
            set_value(key, round(BASE[base_key] * scale, 1), "game default scaled by mass")

    averaged("spring", "spring", "spring_n_per_m", 5000, 400000)
    averaged("damper_compress", "damper_compress", "damper_bump", 300, 40000)
    averaged("damper_extend", "damper_extend", "damper_rebound", 300, 40000)
    averaged("anti_roll", "anti_roll", "anti_roll", 0, 200000)
    set_value("bump_stop", round(BASE["bump_stop"] * scale, 1), "game default scaled by mass")
    set_value("suspension_rest", BASE["suspension_rest"], "game default")
    # Soft springs must still hold the car clear of its bump stops.
    sag = mass * G / (4 * values["spring"])
    if sag > 0.6 * BASE["suspension_rest"]:
        set_value("spring", round(mass * G / (4 * 0.6 * BASE["suspension_rest"]), 1),
                  "raised so the game's suspension travel is not used up at rest")
        sag = mass * G / (4 * values["spring"])
    set_value("mount_height", BASE["mount_height"], "game default")

    layout = fig("drive_layout")
    front_share = {"RWD": 0.0, "FWD": 1.0, "AWD": 0.5}.get(layout)
    if front_share is None:
        set_value("front_drive_share", BASE["front_drive_share"], "game default (drive layout unknown)")
        front_share = BASE["front_drive_share"]
    else:
        set_value("front_drive_share", front_share, "%s, %s" % (layout, src("drive_layout")))

    power, curve = fig("power_w"), fig("engine_torque_curve_nm")
    if power:
        set_value("power", round(power), src("power_w"))
    elif curve:
        boost = 1.0 + (fig("turbo_max_boost") or 0.0)
        set_value("power", round(max(r * t for r, t in curve) * math.pi / 30 * boost),
                  "peak of data/power.lut times full boost (approximate)")
    else:
        set_value("power", round(BASE["power"] * scale), "game default scaled by mass")

    driven = share if front_share == 1.0 else (1.0 - share if front_share == 0.0 else 1.0)
    grip_limit = mass * G * driven
    gears, final, torque = fig("gear_ratios"), fig("final_drive"), fig("peak_torque_nm")
    if torque is None and curve:
        torque = max(t for _, t in curve) * (1.0 + (fig("turbo_max_boost") or 0.0))
    if gears and final and torque:
        force = min(torque * gears[0] * final / radius, grip_limit)
        set_value("max_drive_force", round(force), "peak torque in first gear, limited to the driven wheels' load")
    else:
        set_value("max_drive_force", round(0.75 * grip_limit),
                  "ESTIMATE: 75 % of the static load on the driven wheels (no gear ratios available)")

    set_value("brake_force", round(BASE["brake_force"] * scale), "game default scaled by mass")
    brake_share = fig("front_brake_share")
    if brake_share is not None and 0.3 <= brake_share <= 0.9:
        set_value("front_brake_share", brake_share, src("front_brake_share"))
    else:
        set_value("front_brake_share", BASE["front_brake_share"], "game default")
    set_value("reverse_force", round(BASE["reverse_force"] * scale), "game default scaled by mass")
    set_value("drag", BASE["drag"], "game default")

    lock, ratio = fig("steer_lock_deg"), fig("steer_ratio")
    if lock and ratio and 10 <= abs(lock / ratio) <= 75:
        set_value("max_steer_deg", round(abs(lock / ratio), 2), "steering lock / ratio, data/car.ini")
        set_value("steering_wheel_ratio", abs(ratio), "data/car.ini")
    else:
        set_value("max_steer_deg", BASE["max_steer_deg"], "game default")
        set_value("steering_wheel_ratio", 12.0, "game default")
    if eye:
        # Eye position relative to the body origin, filled in once the model is placed.
        values["eye_position_model"] = [round(v, 4) for v in eye]
    return values, notes


def placement(values, geometry, wheels):
    """Offset that puts the model on the physics body: wheel centres level with where
    the game's suspension holds them at rest, axles under the physics mounts."""
    sag = values["mass"] * G / (4 * values["spring"])
    rest_y = values["mount_height"] - values["suspension_rest"] + sag
    model_y = sum(w["centre"][1] for w in wheels.values()) / 4
    model_front_z = (wheels["LF"]["centre"][2] + wheels["RF"]["centre"][2]) / 2
    centre_x = sum(w["centre"][0] for w in wheels.values()) / 4
    return [-centre_x, rest_y - model_y, values["front_axle_z"] - model_front_z]
