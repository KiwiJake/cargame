"""The plain-text report written for every car."""
import re


def _table(rows, headings):
    lines = ["| " + " | ".join(headings) + " |", "|" + "---|" * len(headings)]
    lines += ["| " + " | ".join(str(c).replace("|", "/").replace("\n", " ") for c in r) + " |"
              for r in rows]
    return lines


def build(info):
    out = ["# Car report: %s" % info["name"], "", "Folder: `%s`  " % info["folder"],
           "Main model: `%s` (KN5 version %d, %d meshes, %d materials, %d textures)  "
           % (info["model_file"], info["version"], info["meshes"], info["materials"], info["textures"]),
           "Result: **%s**" % info["result"], ""]
    out += ["## Permission", ""]
    if info["allowed"]:
        out.append("Recorded by you in PERMISSION.txt (not verified by the importer):")
        out += ["- %s: %s" % item for item in sorted(info["permission"].items())]
    else:
        out.append("**Conversion is blocked:**")
        out += ["- %s" % reason for reason in info["reasons"]]
    if info["credits"]:
        out += ["", "Credits and tags from the car's own files:"] + ["- %s" % c for c in info["credits"]]
    out += ["", "## Size, orientation and wheels", ""]
    size, m = info["size"], info["measurements"]
    out.append("- Model length %.3f m, width %.3f m (including mirrors and anything sticking out)"
               % (size["length"], size["width"]))
    if m:
        ground = sum(w["centre"][1] - w["radius"] for w in info["wheels"].values()) / 4
        out.append("- Height %.3f m (highest point above the bottom of the tyres)"
                   % (size["height_above_origin"] - ground))
    if m:
        out.append("- Wheelbase %.3f m, front track %.3f m, rear track %.3f m, wheel radius %.3f m"
                   % (m["wheelbase"], m["front_track"], m["rear_track"], m["wheel_radius"]))
        if "wheelbase_m" in info["figures"]:
            out.append("- Wheelbase in the car's data: %.3f m" % info["figures"]["wheelbase_m"]["value"])
        rows = [(c, "%.3f" % w["centre"][0], "%.3f" % w["centre"][1], "%.3f" % w["centre"][2],
                 "%.3f" % w["radius"]) for c, w in info["wheels"].items()]
        out += [""] + _table(rows, ("Wheel", "x (right +)", "y (up)", "z (back +)", "radius"))
    if info["eye"]:
        out += ["", "- Driver eye (x, y, z): %.3f, %.3f, %.3f, %s; driver sits on the **%s**"
                % (*info["eye"], info["eye_source"], "right" if info["eye"][0] > 0 else "left")]
    out += ["", "## Parts found", ""]
    out += _table([(k, len(v), ", ".join(v[:6]) + (" ..." if len(v) > 6 else ""))
                   for k, v in info["parts"].items()], ("Part", "Count", "Names"))
    out += ["", "## Missing components", ""]
    out += ["- %s" % x for x in info["missing"]] or ["- none"]
    out += ["", "## Missing textures", ""]
    if info["missing_textures"]:
        out += _table(info["missing_textures"], ("Material", "Slot", "Texture"))
    else:
        out.append("- none: every texture named by a material is present")
    if info["failed_textures"]:
        out += ["", "## Textures that could not be read", ""]
        out += ["- %s: %s" % item for item in sorted(info["failed_textures"].items())]
    out += ["", "## Engine, gearbox and suspension figures", ""]
    if info["packed_data"] and not info["unpacked_data"]:
        out += ["The physics files are packed in `data.acd`. The importer does not open it, so "
                "gear ratios, springs, dampers and similar figures are unavailable unless the "
                "author gives you an unpacked `data` folder.", ""]

    def short(value):
        if isinstance(value, list) and len(value) > 8:
            return "%d points (saved in car_data.json when imported)" % len(value)
        return value

    out += _table([(k, short(v["value"]), v["source"]) for k, v in info["figures"].items()],
                  ("Figure", "Value", "From"))
    out += ["", "## Values for the game's vehicle model", "",
            "The game uses its own physics; these will need tuning by driving.", ""]
    out += _table([(k, info["values"][k], note) for k, note in info["notes"].items()],
                  ("Setting", "Value", "Basis"))
    # A number added to tell apart two parts with the same name is not worth listing.
    changed = ["%s -> %s" % (old, new) for old, new in info["renamed"]
               if not re.fullmatch(re.escape(old) + r"_\d+", new)]
    for title, items in (("Left out", info["variants"]), ("Conversion notes", info["conversion"]),
                         ("Renamed for Godot", changed[:60])):
        if items:
            out += ["", "## " + title, ""] + ["- %s" % x for x in items]
    return "\n".join(out) + "\n"
