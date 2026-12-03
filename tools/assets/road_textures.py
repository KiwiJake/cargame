"""Tileable road surface pictures, made with numpy only (Blender has numpy built in).

asphalt_detail  grey picture, average 0.5, covers 5 m. The road shader multiplies the
                road colour by it: stones, mottling and thin tar-filled cracks.
paint_detail    grey picture, 1 = paint, covers 2 m. The road shader leaves paint out
                where it is dark: scuffs and worn patches.

Both tile without a visible seam. Their sizes (5 m and 2 m) divide 100 m, which the
game needs so that moving the world back to zero is invisible.
"""
import struct
import zlib

import numpy as np

ASPHALT_SIZE = 1024
PAINT_SIZE = 512
ASPHALT_METRES = 5.0
PAINT_METRES = 2.0


def periodic_noise(size, seed, slope=2.0, low=1, high=None):
    """Noise that repeats at the edges. Larger "slope" gives smoother noise.
    Returned with values from 0 to 1."""
    rng = np.random.default_rng(seed)
    white = rng.standard_normal((size, size))
    spectrum = np.fft.fft2(white)
    fy = np.fft.fftfreq(size)[:, None] * size
    fx = np.fft.fftfreq(size)[None, :] * size
    radius = np.hypot(fx, fy)
    radius[0, 0] = 1.0
    gain = radius ** (-slope / 2.0)
    gain[radius < low] = 0.0
    if high is not None:
        gain[radius > high] = 0.0
    gain[0, 0] = 0.0
    result = np.real(np.fft.ifft2(spectrum * gain))
    result -= result.min()
    return result / max(result.max(), 1e-9)


def asphalt_detail():
    size = ASPHALT_SIZE
    stones = periodic_noise(size, 11, slope=0.6, low=60)            # fine aggregate
    grit = periodic_noise(size, 12, slope=1.2, low=20, high=200)    # larger stones
    mottle = periodic_noise(size, 13, slope=2.6, low=2, high=24)    # wear and stains
    crack_field = periodic_noise(size, 14, slope=2.2, low=3, high=40)
    cracks = np.exp(-(((crack_field - 0.5) / 0.012) ** 2))          # thin contour lines
    cracks *= np.clip((mottle - 0.45) * 4.0, 0.0, 1.0)              # only where it is worn
    value = 0.5 + (stones - 0.5) * 0.55 + (grit - 0.5) * 0.45 + (mottle - 0.5) * 0.35
    value -= cracks * 0.35
    return np.clip(value, 0.0, 1.0)


def paint_detail():
    size = PAINT_SIZE
    scuff = periodic_noise(size, 21, slope=1.0, low=30)
    patch = periodic_noise(size, 22, slope=2.8, low=2, high=14)
    paint = np.ones((size, size))
    paint -= np.clip((scuff - 0.62) * 3.0, 0.0, 1.0) * 0.8   # small scuffs
    paint -= np.clip((patch - 0.60) * 4.0, 0.0, 1.0) * 0.9   # worn patches
    return np.clip(paint, 0.0, 1.0)


def write_png(path, grey):
    """Writes a grey picture (floats 0..1, or 8-bit integers) as an 8-bit PNG."""
    data = np.asarray(grey)
    if data.dtype != np.uint8:
        data = np.round(np.clip(data, 0.0, 1.0) * 255.0).astype(np.uint8)
    height, width = data.shape
    raw = b"".join(b"\x00" + data[row].tobytes() for row in range(height))

    def chunk(kind, payload):
        body = kind + payload
        return struct.pack(">I", len(payload)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)

    with open(path, "wb") as handle:
        handle.write(b"\x89PNG\r\n\x1a\n")
        handle.write(chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)))
        handle.write(chunk(b"IDAT", zlib.compress(raw, 9)))
        handle.write(chunk(b"IEND", b""))
