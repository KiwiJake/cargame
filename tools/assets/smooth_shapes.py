"""Shared helpers for the rounded street lamp and mirrors (no Blender needed here)."""
import math

from person_parts import Piece, Shape


def piece(material, geometries):
    """One Piece of one material, in the form build_assets.build_model expects."""
    shape = Shape(material)
    for vertices, triangles in geometries:
        shape.add(vertices, triangles)
    indices = [i for triangle in shape.triangles for i in triangle]
    return Piece(material, shape.vertices, indices, [(0.0, 0.0)] * len(shape.vertices))


def _cross(a, b):
    return (a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0])


def _unit(a):
    length = math.sqrt(sum(v * v for v in a)) or 1.0
    return tuple(v / length for v in a)


def outline(half_w, half_h, squareness, segments):
    """Points of a rounded rectangle (superellipse), counter-clockwise."""
    power = 2.0 / squareness
    points = []
    for i in range(segments):
        a = 2.0 * math.pi * i / segments
        c, s = math.cos(a), math.sin(a)
        points.append((half_w * math.copysign(abs(c) ** power, c),
                       half_h * math.copysign(abs(s) ** power, s)))
    return points


def _skin(rings, closed_ends):
    """Triangles joining rings of equal length, facing outwards when the rings run
    counter-clockwise seen from the far end."""
    n = len(rings[0])
    vertices = [p for ring in rings for p in ring]
    triangles = []
    for k in range(len(rings) - 1):
        for i in range(n):
            j = (i + 1) % n
            a, b = k * n + i, k * n + j
            c, d = (k + 1) * n + j, (k + 1) * n + i
            triangles.extend([(a, b, c), (a, c, d)])
    if closed_ends:
        for k, last in ((0, False), (len(rings) - 1, True)):
            centre = len(vertices)
            vertices.append(tuple(sum(p[axis] for p in rings[k]) / n for axis in range(3)))
            for i in range(n):
                p, q = k * n + i, k * n + (i + 1) % n
                triangles.append((centre, p, q) if last else (centre, q, p))
    return vertices, triangles


def sweep(path, radii, segments=16, squareness=2.0):
    """A closed tube along "path" (points), with (sideways, upright) half sizes at each."""
    rings = []
    for k, point in enumerate(path):
        before, after = path[max(k - 1, 0)], path[min(k + 1, len(path) - 1)]
        axis = _unit(tuple(after[i] - before[i] for i in range(3)))
        up = (0.0, 1.0, 0.0) if abs(axis[1]) < 0.95 else (0.0, 0.0, -1.0)
        side = _unit(_cross(up, axis))
        over = _cross(axis, side)
        rings.append([tuple(point[i] + side[i] * x + over[i] * y for i in range(3))
                      for x, y in outline(radii[k][0], radii[k][1], squareness, segments)])
    return _skin(rings, True)


def shell(centre_x, centre_y, sections, squareness, segments=40):
    """A closed rounded body along z. Sections are (z, half width, half height), z rising."""
    rings = [[(centre_x + x, centre_y + y, z)
              for x, y in outline(w, h, squareness, segments)] for z, w, h in sections]
    return _skin(rings, True)


def frame(centre_x, centre_y, z_front, z_back, inner, outer, squareness, segments=40):
    """A rounded picture frame facing -z: "inner" and "outer" are (half width, half height)."""
    def ring(size, z):
        return [(centre_x + x, centre_y + y, z)
                for x, y in outline(size[0], size[1], squareness, segments)]
    middle = ((inner[0] + outer[0]) / 2.0, (inner[1] + outer[1]) / 2.0)
    rings = [ring(inner, z_back), ring(inner, z_front), ring(middle, z_front - 0.002),
             ring(outer, z_front), ring(outer, z_back), ring(inner, z_back)]
    return _skin(rings, False)
