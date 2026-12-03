"""Writes assets/roads/asphalt_detail.png and paint_detail.png. Needs numpy only.

    py make_road_textures.py

tools/blender/build_assets.py makes the same pictures inside Blender, which already has
numpy. The finished pictures are kept in the project.
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import road_textures as rt  # noqa: E402

OUT = os.path.abspath(os.path.join(HERE, "..", "..", "assets", "roads"))


def main():
    os.makedirs(OUT, exist_ok=True)
    rt.write_png(os.path.join(OUT, "asphalt_detail.png"), rt.asphalt_detail())
    rt.write_png(os.path.join(OUT, "paint_detail.png"), rt.paint_detail())
    print("Wrote the road pictures to", OUT)


if __name__ == "__main__":
    main()
