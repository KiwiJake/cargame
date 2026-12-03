"""Turns Assetto Corsa materials and textures into glTF materials. The two use
different lighting methods, so the result is an approximation."""
import io
import math
import re

try:
    from PIL import Image, ImageChops, ImageStat
except ImportError:  # inspect still works without Pillow
    Image = None


class Textures:
    """Decodes textures (skin files override those inside the model) and notes problems."""

    def __init__(self, model, skin_files, max_size):
        self.model, self.skin, self.max_size = model, skin_files, max_size
        self.cache, self.failed = {}, {}

    def source(self, name):
        path = self.skin.get(name.lower())
        if path:
            with open(path, "rb") as handle:
                return handle.read()
        texture = self.model.textures.get(name)
        return texture.data if texture else None

    def missing(self):
        """[(material, sampler, texture name)] referred to but found nowhere."""
        return [(m.name, sampler, name) for m in self.model.materials
                for sampler, name in sorted(m.samplers.items()) if self.source(name) is None]

    def image(self, name):
        if name is None:
            return None
        if name not in self.cache:
            data, result = self.source(name), None
            if data:
                try:
                    result = Image.open(io.BytesIO(data)).convert("RGBA")
                    result.thumbnail((self.max_size, self.max_size))
                except Exception as error:  # damaged or unsupported compression
                    self.failed[name] = "%s: %s" % (type(error).__name__, error)
            self.cache[name] = result
        return self.cache[name]


def bake_detail(base, detail, repeat):
    """Where the main texture's alpha is low, Assetto Corsa multiplies it with a
    repeating detail texture (this is how body paint gets its colour)."""
    width, height = base.size
    repeat = repeat if repeat > 0 else 1.0
    tile = detail.convert("RGB").resize(
        (max(1, round(width / repeat)), max(1, round(height / repeat))), Image.BOX)
    sheet = Image.new("RGB", base.size)
    for x in range(0, width, tile.width):
        for y in range(0, height, tile.height):
            sheet.paste(tile, (x, y))
    colour = base.convert("RGB")
    return Image.composite(colour, ImageChops.multiply(colour, sheet), base.getchannel("A"))


def _png(image):
    buffer = io.BytesIO()
    image.save(buffer, "PNG")
    return buffer.getvalue()


def convert(model, used, textures, flip_green, safe_name):
    """Returns (glTF materials, PNG images, {model material index: glTF index}, notes)."""
    materials, images, image_ids, index, notes = [], [], {}, {}, set()

    def add_image(key, make, name):
        if key not in image_ids:
            image_ids[key] = len(images)
            images.append((safe_name(name), _png(make())))
        return {"index": image_ids[key]}

    for number in sorted(used):
        source = model.materials[number]
        shader, label = source.shader.lower(), source.name.lower()
        samplers = source.samplers
        mode = "MASK" if source.alpha_tested else ("BLEND" if source.blend == 1 else "OPAQUE")
        pbr = {"metallicFactor": 0.0}
        result = {"name": safe_name(source.name, material=True), "pbrMetallicRoughness": pbr}

        diffuse_name = samplers.get("txDiffuse")
        diffuse = textures.image(diffuse_name)
        detail_name = samplers.get("txDetail")
        use_detail = "multimap" in shader and source.scalar("useDetail") > 0.5
        detail = textures.image(detail_name) if use_detail else None
        if diffuse is not None:
            repeat = source.scalar("detailUVMultiplier", 1.0)
            key = ("colour", diffuse_name, detail_name if detail else None, repeat if detail else 0, mode)

            def make(d=diffuse, t=detail, r=repeat, m=mode):
                colour = bake_detail(d, t, r) if t is not None else d.convert("RGB")
                if m != "OPAQUE":
                    colour = colour.convert("RGBA")
                    colour.putalpha(d.getchannel("A"))
                return colour

            pbr["baseColorTexture"] = add_image(key, make, diffuse_name.rsplit(".", 1)[0])
        else:
            pbr["baseColorFactor"] = [0.5, 0.5, 0.5, 1.0]
            notes.add("material '%s' has no usable main texture; shown plain grey" % source.name)

        exponent = max(source.scalar("ksSpecularEXP", 20.0), 0.0)
        roughness = math.sqrt(2.0 / (exponent + 2.0))
        if source.scalar("ksSpecular", 1.0) < 0.1:
            roughness = max(roughness, 0.8)
        if "tyres" in shader:
            roughness = 0.9
        if re.search(r"chrome|mirror", label):
            pbr["metallicFactor"], roughness = 1.0, 0.08
        elif detail is not None and re.search(r"body|paint", label):
            pbr["metallicFactor"], roughness = 0.35, min(roughness, 0.3)
        pbr["roughnessFactor"] = round(min(max(roughness, 0.08), 1.0), 3)

        if mode == "BLEND":
            result["alphaMode"] = mode
            glass = "windscreen" in shader or re.search(r"glass|window", label)
            if glass and diffuse is not None and diffuse.getchannel("A").getextrema()[0] == 255:
                pbr["baseColorFactor"] = [1.0, 1.0, 1.0, 0.3]
                notes.add("glass '%s' had an opaque texture; made 30 %% solid" % source.name)
        elif mode == "MASK":
            result["alphaMode"], result["alphaCutoff"] = mode, 0.5

        emissive = source.properties.get("ksEmissive")
        if emissive:
            colour = [min(max(v, 0.0), 1.0) for v in emissive[3:6]]
            if any(colour):
                result["emissiveFactor"] = colour

        normal_name = samplers.get("txNormal")
        if normal_name and "uvmult" in shader:
            notes.add("material '%s': tiled normal map left out" % source.name)
        elif normal_name:
            normal = textures.image(normal_name)
            if normal is not None and max(ImageStat.Stat(normal.convert("RGB")).stddev[:2]) > 1.0:
                def make_normal(n=normal):
                    r, g, b = n.convert("RGB").split()
                    return Image.merge("RGB", (r, ImageChops.invert(g) if flip_green else g, b))

                result["normalTexture"] = add_image(
                    ("normal", normal_name), make_normal, normal_name.rsplit(".", 1)[0] + "_normal")
        if "txNormalDetail" in samplers:
            notes.add("fine detail normal maps (txNormalDetail) are left out")
        if "txMaps" in samplers:
            notes.add("per-pixel shine maps (txMaps) are left out; each material has one roughness")
        index[number] = len(materials)
        materials.append(result)
    return materials, images, index, sorted(notes)
