"""Reader for Assetto Corsa .kn5 model files (versions 5 and 6). Standard library only.

Car files are untrusted input: every count is checked against the file size.
Encrypted or damaged files raise Kn5Error and are never half-read.
"""
import array
import struct
import sys

MAGIC = b"sc6969"
ENCRYPTION_MARKER = b"__AC_SHADERS_PATCH_ENC"
TRANSFORM, MESH, SKINNED = 1, 2, 3
VERTEX_FLOATS = {MESH: 11, SKINNED: 19}  # position, normal, uv, tangent (+ weights, bones)
MAX_DEPTH = 200


class Kn5Error(Exception):
    pass


class Texture:
    def __init__(self, name, data):
        self.name, self.data = name, data


class Material:
    def __init__(self, name, shader, blend, alpha_tested):
        self.name, self.shader = name, shader
        self.blend, self.alpha_tested = blend, alpha_tested
        self.properties = {}  # name -> 10 floats: scalar, vec2, vec3, vec4
        self.samplers = {}    # sampler name, e.g. txDiffuse -> texture name

    def scalar(self, name, default=0.0):
        values = self.properties.get(name)
        return default if values is None else values[0]


class Node:
    def __init__(self, kind, name, active):
        self.kind, self.name, self.active = kind, name, active
        self.children = []
        self.matrix = None  # 16 floats; translation in elements 12..14 (transform nodes)
        self.vertices = None  # array('f'), stride self.stride
        self.stride = 0
        self.indices = None  # array('H')
        self.material = -1
        self.renderable = True

    def walk(self, parents=()):
        yield self, parents
        for child in self.children:
            yield from child.walk(parents + (self,))


class Model:
    def __init__(self):
        self.version = 0
        self.textures = {}
        self.materials = []
        self.root = None


class _Stream:
    def __init__(self, data):
        self.data, self.pos = data, 0

    def take(self, count):
        if count < 0 or self.pos + count > len(self.data):
            raise Kn5Error("file ends early or is damaged (at byte %d)" % self.pos)
        chunk = self.data[self.pos:self.pos + count]
        self.pos += count
        return chunk

    def unpack(self, fmt):
        return struct.unpack("<" + fmt, self.take(struct.calcsize("<" + fmt)))

    def int(self):
        return self.unpack("i")[0]

    def count(self, smallest_item):
        value = self.int()
        if value < 0 or value * smallest_item > len(self.data) - self.pos:
            raise Kn5Error("impossible item count %d (at byte %d)" % (value, self.pos - 4))
        return value

    def bool(self):
        return self.take(1) != b"\x00"

    def string(self):
        return self.take(self.count(1)).decode("utf-8", "replace")

    def array(self, code, count):
        values = array.array(code)
        values.frombytes(self.take(count * values.itemsize))
        if sys.byteorder == "big":
            values.byteswap()
        return values


def read(path):
    with open(path, "rb") as handle:
        return parse(handle.read())


def parse(data):
    if ENCRYPTION_MARKER in data:
        raise Kn5Error("this model is encrypted by its author; it will not be converted")
    s = _Stream(data)
    if s.take(6) != MAGIC:
        raise Kn5Error("not a KN5 file")
    model = Model()
    model.version = s.int()
    if model.version not in (5, 6):
        raise Kn5Error("unsupported KN5 version %d" % model.version)
    if model.version > 5:
        s.int()
    for _ in range(s.count(12)):
        s.int()
        name = s.string()
        model.textures[name] = Texture(name, s.take(s.count(1)))
    for _ in range(s.count(18)):
        name, shader = s.string(), s.string()
        blend = s.take(1)[0]
        alpha_tested = s.bool()
        s.int()  # depth mode
        material = Material(name, shader, blend, alpha_tested)
        for _ in range(s.count(44)):
            key = s.string()
            material.properties[key] = s.unpack("10f")
        for _ in range(s.count(12)):
            sampler = s.string()
            s.int()  # slot
            material.samplers[sampler] = s.string()
        model.materials.append(material)
    model.root = _node(s, model, 0)
    if s.pos != len(data):
        raise Kn5Error("%d unread bytes after the model; the file layout is not understood"
                       % (len(data) - s.pos))
    return model


def _node(s, model, depth):
    if depth > MAX_DEPTH:
        raise Kn5Error("node tree is too deep")
    kind = s.int()
    if kind not in (TRANSFORM, MESH, SKINNED):
        raise Kn5Error("unknown node type %d (at byte %d)" % (kind, s.pos - 4))
    name = s.string()
    children = s.count(10)
    node = Node(kind, name, s.bool())
    if kind == TRANSFORM:
        node.matrix = list(s.unpack("16f"))
    else:
        s.bool()  # casts shadows
        visible = s.bool()
        s.bool()  # transparent
        if kind == SKINNED:
            for _ in range(s.count(68)):
                s.string()
                s.take(64)
        node.stride = VERTEX_FLOATS[kind]
        vertex_count = s.count(node.stride * 4)
        node.vertices = s.array("f", vertex_count * node.stride)
        node.indices = s.array("H", s.count(2))
        node.material = s.int()
        s.take(12)  # layer, LOD in, LOD out
        node.renderable = visible
        if kind == MESH:
            s.take(16)  # bounding sphere
            node.renderable = s.bool() and visible
        if node.indices and max(node.indices) >= vertex_count:
            raise Kn5Error("mesh '%s' refers to a missing vertex" % name)
        if not 0 <= node.material < len(model.materials):
            raise Kn5Error("mesh '%s' refers to a missing material" % name)
    for _ in range(children):
        node.children.append(_node(s, model, depth + 1))
    return node
