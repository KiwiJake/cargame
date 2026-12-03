"""Small matrix helpers. Matrices are flat lists of 16 numbers in KN5 order:
row vectors, translation in elements 12..14. This is also glTF's column-major order."""

IDENTITY = [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0]


def multiply(local, parent):
    return [sum(local[r * 4 + k] * parent[k * 4 + c] for k in range(4))
            for r in range(4) for c in range(4)]


def point(m, p):
    return tuple(p[0] * m[c] + p[1] * m[4 + c] + p[2] * m[8 + c] + m[12 + c] for c in range(3))


def determinant3(m):
    return (m[0] * (m[5] * m[10] - m[6] * m[9]) - m[1] * (m[4] * m[10] - m[6] * m[8])
            + m[2] * (m[4] * m[9] - m[5] * m[8]))


def to_godot(p):
    """Assetto Corsa (+Z forward, +X left) to Godot (-Z forward, +X right):
    a half turn about the vertical axis. Nothing is mirrored."""
    return (-p[0], p[1], -p[2])


def smallest_axis(points):
    """Direction in which a set of points is thinnest (Jacobi eigenvalue method)."""
    n = len(points)
    mean = [sum(p[i] for p in points) / n for i in range(3)]
    a = [[sum((p[i] - mean[i]) * (p[j] - mean[j]) for p in points) / n for j in range(3)]
         for i in range(3)]
    v = [[float(i == j) for j in range(3)] for i in range(3)]
    for _ in range(50):
        i, j = max(((0, 1), (0, 2), (1, 2)), key=lambda ij: abs(a[ij[0]][ij[1]]))
        if abs(a[i][j]) < 1e-15:
            break
        theta = (a[j][j] - a[i][i]) / (2.0 * a[i][j])
        t = (1.0 if theta >= 0 else -1.0) / (abs(theta) + (theta * theta + 1.0) ** 0.5)
        c = 1.0 / (t * t + 1.0) ** 0.5
        s = t * c
        for m in (a, v):  # rotate columns i and j
            for k in range(3):
                x, y = m[k][i], m[k][j]
                m[k][i], m[k][j] = c * x - s * y, s * x + c * y
        for k in range(3):  # rotate rows i and j of a
            x, y = a[i][k], a[j][k]
            a[i][k], a[j][k] = c * x - s * y, s * x + c * y
    best = min(range(3), key=lambda k: a[k][k])
    return [v[0][best], v[1][best], v[2][best]]
