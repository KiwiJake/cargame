"""Command line for the car importer.

  py import_car.py inspect     <car folder>   read a car and write a report only
  py import_car.py permission  <car folder>   create a blank PERMISSION.txt
  py import_car.py import      <car folder>   convert one car into the Godot project
  py import_car.py demo                       import the made-up test car
"""
import argparse
import os
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from acimport import kn5, pipeline, report, rights  # noqa: E402
from acimport.carfiles import CarFolder, CarFolderError  # noqa: E402

TEMPLATE = """# Fill in both lines before importing. This is your own record; keep proof.
# Only use cars you made yourself, or whose rights holders allow this use.
# If the car's credits name a game studio, that studio must be the one who allowed it.
permission_from:
permission_details:
"""


def main(argv=None):
    parser = argparse.ArgumentParser(description="Assetto Corsa car importer for NZDriving")
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("inspect", "permission", "import"):
        sub = commands.add_parser(name)
        sub.add_argument("car", help="one unzipped car folder")
        if name == "inspect":
            sub.add_argument("--report", help="file to write (default: reports/<car>.md here)")
        if name == "import":
            sub.add_argument("--project", default=os.path.dirname(os.path.dirname(HERE)),
                             help="NZDriving folder (default: the one this tool is inside)")
            sub.add_argument("--skin", help="paint scheme folder name (default: the first)")
            sub.add_argument("--keep-variants", action="store_true",
                             help="also export blur, damage and low-detail parts")
            sub.add_argument("--keep-normal-green", action="store_true",
                             help="do not flip normal maps (try if dents look like bumps)")
            sub.add_argument("--max-texture", type=int, default=2048, choices=(512, 1024, 2048, 4096))
            sub.add_argument("--overwrite", action="store_true", help="replace an earlier import of this car")
    sub = commands.add_parser("demo")
    sub.add_argument("--project", default=os.path.dirname(os.path.dirname(HERE)),
                     help="NZDriving folder (default: the one this tool is inside)")
    args = parser.parse_args(argv)
    try:
        if args.command == "demo":
            demo(args.project)
        elif args.command == "permission":
            path = os.path.join(CarFolder(args.car).path, rights.PERMISSION_FILE)
            if os.path.exists(path):
                print("Already there, left unchanged:", path)
            else:
                with open(path, "w", encoding="utf-8") as handle:
                    handle.write(TEMPLATE)
                print("Created:", path)
        elif args.command == "inspect":
            (folder, *_), info = pipeline.analyse(args.car)
            path = args.report or os.path.join(HERE, "reports", pipeline.car_id(folder.name) + ".md")
            os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
            with open(path, "w", encoding="utf-8", newline="\n") as handle:
                handle.write(report.build(info))
            summary(info)
            print("Report:", os.path.abspath(path))
        else:
            target, info = pipeline.import_car(
                args.car, args.project, skin=args.skin, keep_variants=args.keep_variants,
                flip_green=not args.keep_normal_green, max_texture=args.max_texture,
                overwrite=args.overwrite)
            summary(info)
            print("Imported to:", target)
    except pipeline.Blocked as blocked:
        print("NOT CONVERTED.")
        for reason in blocked.info["reasons"]:
            print("  -", reason)
        return 3
    except (CarFolderError, kn5.Kn5Error, OSError) as error:
        print("ERROR:", error)
        return 1
    return 0


def demo(project):
    """Builds the made-up car in a temporary folder and imports it. Needs Pillow."""
    sys.path.insert(0, os.path.join(HERE, "tests"))
    try:
        import make_test_car
    except ImportError:
        raise CarFolderError("Pillow is not installed. Run: py -m pip install pillow")
    with tempfile.TemporaryDirectory() as temp:
        target, info = pipeline.import_car(make_test_car.make(temp), project, overwrite=True)
    summary(info)
    print("Imported to:", target)


def summary(info):
    m = info["measurements"]
    print("%s: %s" % (info["name"], info["result"]))
    if m:
        print("  wheelbase %.3f m, track %.3f / %.3f m, wheel radius %.3f m"
              % (m["wheelbase"], m["front_track"], m["rear_track"], m["wheel_radius"]))
    print("  missing components: %d, missing textures: %d, conversion allowed: %s"
          % (len(info["missing"]), len(info["missing_textures"]), "yes" if info["allowed"] else "NO"))
    for line in info["missing"]:
        print("    -", line)


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):  # car names may not fit the Windows console
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(errors="replace")
    sys.exit(main())
