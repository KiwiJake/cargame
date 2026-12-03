"""Draws the sign faces as pictures (PNG). Needs Pillow, which the car tools use too.

    py make_sign_textures.py

Writes tools/assets/sign_textures/face_<name>.png. The shapes come from signs_common.py,
so a picture always fits its model. The lettering uses Liberation Sans Bold or Arial Bold
as a stand-in for the road sign typeface, so it looks close to, not exactly like, the real
signs. The finished pictures are kept in the project, so you only need to run this to change them.
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import signs_common as sc  # noqa: E402

OUT = os.path.join(HERE, "sign_textures")
SIZE = 512
SUPER = 2  # Draw twice as large and shrink, for smooth edges.
FONT_FILES = [
    "C:/Windows/Fonts/arialbd.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
    "/Library/Fonts/Arial Bold.ttf",
]


def find_font():
    for path in FONT_FILES:
        if os.path.exists(path):
            return path
    sys.exit("No bold font found. Install Arial Bold or Liberation Sans, or add a path to FONT_FILES.")


class Canvas:
    def __init__(self, name):
        self.size = sc.FACES[name]["size"]
        self.px = SIZE * SUPER
        self.image = Image.new("RGBA", (self.px, self.px), sc.WHITE + (255,))
        self.draw = ImageDraw.Draw(self.image)

    def at(self, point):
        return ((0.5 + point[0] / self.size) * self.px, (0.5 - point[1] / self.size) * self.px)

    def polygon(self, points, fill):
        self.draw.polygon([self.at(p) for p in points], fill=fill)

    def line(self, a, b, width, fill):
        self.draw.line([self.at(a), self.at(b)], fill=fill, width=round(width / self.size * self.px))
        radius = width / 2.0
        for end in (a, b):
            x, y = self.at(end)
            r = radius / self.size * self.px
            self.draw.ellipse([x - r, y - r, x + r, y + r], fill=fill)

    def circle(self, centre, radius, fill):
        x, y = self.at(centre)
        r = radius / self.size * self.px
        self.draw.ellipse([x - r, y - r, x + r, y + r], fill=fill)

    def text(self, words, centre, max_width, max_height, fill, spacing=0.0):
        """Bold text as large as fits in the box, centred on "centre"."""
        font_file = find_font()
        low, high = 8, self.px
        while low < high:
            middle = (low + high + 1) // 2
            font = ImageFont.truetype(font_file, middle)
            box = self.draw.textbbox((0, 0), words, font=font, spacing=spacing)
            if (box[2] - box[0]) <= max_width / self.size * self.px \
                    and (box[3] - box[1]) <= max_height / self.size * self.px:
                low = middle
            else:
                high = middle - 1
        font = ImageFont.truetype(font_file, low)
        box = self.draw.textbbox((0, 0), words, font=font)
        x, y = self.at(centre)
        self.draw.text((x - (box[0] + box[2]) / 2.0, y - (box[1] + box[3]) / 2.0), words,
                       font=font, fill=fill)

    def save(self, name):
        small = self.image.resize((SIZE, SIZE), Image.LANCZOS).convert("RGB")
        small.save(os.path.join(OUT, "face_%s.png" % name), optimize=True)


def scaled(points, factor, about=(0.0, 0.0)):
    return [(about[0] + (p[0] - about[0]) * factor, about[1] + (p[1] - about[1]) * factor)
            for p in points]


def draw_stop():
    c = Canvas("stop")
    corners = sc.face_outline("stop")
    c.polygon(corners, sc.WHITE)
    c.polygon(scaled(corners, 0.955), sc.RED)
    # A thin white line inside the red, as on the real sign.
    ring = scaled(corners, 0.90)
    c.draw.line([c.at(p) for p in ring + [ring[0]]], fill=sc.WHITE, width=round(0.014 / c.size * c.px))
    c.text("STOP", (0.0, 0.0), 0.56, 0.17, sc.WHITE)
    c.save("stop")


def draw_give_way():
    c = Canvas("give_way")
    corners = sc.face_outline("give_way")
    height = c.size * 3 ** 0.5 / 2.0
    middle = (0.0, height / 6.0)  # Centre of the triangle.
    c.polygon(corners, sc.RED)
    c.polygon(scaled(corners, 0.60, middle), sc.WHITE)
    c.save("give_way")


def draw_speed(speed):
    name = "speed_%d" % speed
    c = Canvas(name)
    radius = c.size / 2.0
    c.circle((0, 0), radius, sc.RED)
    c.circle((0, 0), radius * 0.76, sc.WHITE)
    digits = str(speed)
    width = {1: 0.34, 2: 0.42, 3: 0.46}[len(digits)] * c.size
    c.text(digits, (0.0, 0.0), width, 0.36 * c.size, sc.BLACK)
    c.save(name)


def draw_pedestrian():
    c = Canvas("pedestrian")
    corners = sc.face_outline("pedestrian")
    c.polygon(corners, sc.YELLOW)
    inner = scaled(corners, 0.90)
    c.draw.line([c.at(p) for p in inner + [inner[0]]], fill=sc.BLACK, width=round(0.012 / c.size * c.px))
    s = c.size
    black = sc.BLACK
    # A walking figure: head, body, two arms and two legs.
    c.circle((0.02 * s, 0.185 * s), 0.048 * s, black)
    c.line((0.02 * s, 0.115 * s), (-0.012 * s, -0.045 * s), 0.052 * s, black)
    c.line((0.02 * s, 0.095 * s), (0.115 * s, 0.015 * s), 0.036 * s, black)
    c.line((0.02 * s, 0.095 * s), (-0.095 * s, 0.035 * s), 0.036 * s, black)
    c.line((-0.012 * s, -0.045 * s), (0.075 * s, -0.175 * s), 0.044 * s, black)
    c.line((-0.012 * s, -0.045 * s), (-0.105 * s, -0.165 * s), 0.044 * s, black)
    # Crossing stripes under the figure.
    for k in range(-2, 3):
        c.polygon([((0.045 * k - 0.016) * s, -0.235 * s), ((0.045 * k + 0.016) * s, -0.235 * s),
                   ((0.045 * k + 0.016) * s, -0.275 * s), ((0.045 * k - 0.016) * s, -0.275 * s)], black)
    c.save("pedestrian")


def main():
    os.makedirs(OUT, exist_ok=True)
    draw_stop()
    draw_give_way()
    draw_pedestrian()
    for speed in sc.SPEEDS:
        draw_speed(speed)
    print("Wrote %d pictures to %s" % (len(os.listdir(OUT)), OUT))


if __name__ == "__main__":
    main()
